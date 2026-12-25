@file:OptIn(ExperimentalRcCreationApi::class, ExperimentalCoroutinesApi::class)

package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import kotlinx.coroutines.withTimeout

/**
 * What an ordinary Compose UI does inside an [rcDocumentHost] composition, with keyed component ids
 * (the default: each version a player gets after its first is a changeset the creator captured from
 * the recomposition). The content runs on a recomposer, thread and frame clock of the host's own,
 * not a UI's, so these check that effects and flows behave there as they do in an app:
 * - `LaunchedEffect` starts once, keeps running while players come and go, restarts when its key
 *   changes, and is cancelled (with `DisposableEffect`s disposed) when the document closes;
 * - `withFrameNanos` runs on the host's own clock;
 * - `collectAsState` follows a flow whether or not a player is connected;
 * - `collectAsStateWithLifecycle` stops collecting while its lifecycle is stopped and, resumed,
 *   brings a connected player up to date with one changeset;
 * - content that throws, in composition or in an effect, ends every player's stream with
 *   `End(error)` rather than leaving it to reconnect to a document that is gone;
 * - a host owned by a `ViewModel` outlives the activity's player across a configuration change, and
 *   goes when the `ViewModel` is cleared.
 */
val RcDocumentHostEffectsTest by testSuite {
  test("a launched effect runs once while players come and go") {
    runBlocking {
      withTimeout(60_000) {
        val ticks = Channel<Int>(Channel.UNLIMITED)
        val starts = CopyOnWriteArrayList<Int>()
        val scope = CoroutineScope(coroutineContext + Job())
        val host =
          scope.rcDocumentHost(display) {
            var tick by remember { mutableIntStateOf(0) }
            LaunchedEffect(Unit) {
              starts += tick
              for (t in ticks) tick = t
            }
            RemoteColumn {
              RemoteText("Title".rs)
              RemoteText("Tick $tick".rs)
            }
          }
        val player = EffectsPlayer(host, this)
        ticks.send(1)
        player.awaitText("Tick 1")
        player.stop()

        // Nobody is connected: the effect keeps running, and each version it makes is kept.
        for (t in 2..5) ticks.send(t)
        host.awaitLatest("Tick 5")

        // The player comes back holding "Tick 1": one changeset for the four versions it missed.
        val back = EffectsPlayer(host, this, player.receiver)
        back.awaitText("Tick 5")
        assertEquals(listOf("Start", "Changeset"), back.kinds())
        val changeset = assertIs<RcStreamMessage.Changeset>(back.received[1]).changeset
        assertTrue(changeset.size < back.receiver.current!!.bytes.size, "smaller than the document")
        assertEquals(listOf(0), starts, "the effect started once, at the first composition")

        back.stop()
        host.close()
        scope.cancel()
      }
    }
  }

  /**
   * The content is composed once when a host starts, and once for a new display: the recomposer is
   * running before the content is set, so starting it does not compose the content again.
   */
  test("the content is composed once when a host starts") {
    runBlocking {
      withTimeout(60_000) {
        val compositions = java.util.concurrent.atomic.AtomicInteger()
        val scope = CoroutineScope(coroutineContext + Job())
        val host =
          scope.rcDocumentHost(display) {
            androidx.compose.runtime.SideEffect { compositions.incrementAndGet() }
            RemoteText("Hello".rs)
          }
        val player = EffectsPlayer(host, this)
        player.awaitText("Hello")
        delay(200)
        assertEquals(1, compositions.get())

        player.upstream.send(RcStreamMessage.Display(800, 600, 2f, locale = "fr-FR"))
        while (host.displays() != 2) delay(5)
        while (player.receiver.current?.document()?.header?.width != 800) delay(5)
        delay(200)
        assertEquals(2, compositions.get())
        player.stop()
        host.close()
        scope.cancel()
      }
    }
  }

  test("a keyed effect restarts on its key and closing disposes every effect") {
    runBlocking {
      withTimeout(60_000) {
        val log = CopyOnWriteArrayList<String>()
        val page = MutableStateFlow(1)
        val scope = CoroutineScope(coroutineContext + Job())
        val host =
          scope.rcDocumentHost(display) {
            val current by page.collectAsState()
            LaunchedEffect(current) {
              val key = current
              log += "launch $key"
              try {
                awaitCancellation()
              } finally {
                log += "cancel $key"
              }
            }
            DisposableEffect(Unit) {
              log += "enter"
              onDispose { log += "dispose" }
            }
            var frames by remember { mutableIntStateOf(0) }
            // The host's own frame clock answers `withFrameNanos`: no UI frame is needed.
            LaunchedEffect(Unit) { repeat(3) { withFrameNanos { frames++ } } }
            RemoteText("Page $current, frames $frames".rs)
          }
        val player = EffectsPlayer(host, this)
        player.awaitText("Page 1, frames 3")
        page.value = 2
        player.awaitText("Page 2, frames 3")
        assertEquals(setOf("launch 1", "enter", "cancel 1", "launch 2"), log.toSet())
        assertTrue(log.indexOf("cancel 1") < log.indexOf("launch 2"), "restarted in order: $log")

        host.close()
        player.job.join()
        assertEquals(RcStreamMessage.END_DONE, player.receiver.endReason)
        while (log.size < 6) delay(5)
        assertEquals(setOf("cancel 2", "dispose"), log.drop(4).toSet())
        scope.cancel()
      }
    }
  }

  test("an effect that throws ends every player with an error") {
    runBlocking {
      withTimeout(60_000) {
        val go = Channel<Unit>(1)
        // A plain Job, as a Service's or an Activity's own scope may be: the failure must stay in
        // the host, not cancel the scope the host was started in.
        val owner = Job()
        val scope = CoroutineScope(coroutineContext + owner)
        val host =
          scope.rcDocumentHost(display) {
            LaunchedEffect(Unit) {
              go.receive()
              error("the effect failed")
            }
            RemoteText("Hello".rs)
          }
        val player = EffectsPlayer(host, this)
        player.awaitText("Hello")
        go.send(Unit)
        player.job.join()

        assertEquals(listOf("Start", "Document", "End"), player.kinds())
        assertEquals(RcStreamMessage.END_ERROR, player.receiver.endReason)
        assertTrue(owner.isActive, "the owner's scope is not cancelled by the content's failure")

        // A player that comes later is told at once.
        val late = host.connect().toList()
        assertEquals(RcStreamMessage.End(RcStreamMessage.END_ERROR), late.last())
        owner.cancel()
      }
    }
  }

  /**
   * The host's composition provides no `LocalLifecycleOwner`: content that needs one without being
   * given one fails as any composition error does, with `End(error)`.
   */
  test("a composition that throws ends every player with an error") {
    runBlocking {
      withTimeout(60_000) {
        val flow = MutableStateFlow(0)
        val owner = Job()
        val scope = CoroutineScope(coroutineContext + owner)
        val host =
          scope.rcDocumentHost(display) {
            val value by flow.collectAsStateWithLifecycle()
            RemoteText("Value $value".rs)
          }
        val player = EffectsPlayer(host, this)
        player.job.join()
        assertEquals(listOf("Start", "End"), player.kinds())
        assertEquals(RcStreamMessage.END_ERROR, player.receiver.endReason)
        assertTrue(owner.isActive)
        owner.cancel()
      }
    }
  }

  /**
   * `collectAsStateWithLifecycle` under a lifecycle the creator owns (a `Service`'s, say): stopped,
   * it stops collecting, so the document keeps the value it had; resumed, it collects again, and a
   * player that stayed connected gets one changeset. A `collectAsState` beside it follows the flow
   * throughout. `repeatOnLifecycle` observes the lifecycle on `Dispatchers.Main`, as on Android, so
   * a JVM creator must have one; this test installs one.
   */
  test("collect as state with lifecycle stops while stopped and resumes with one changeset") {
    runBlocking {
      val main = Executors.newSingleThreadExecutor()
      Dispatchers.setMain(main.asCoroutineDispatcher())
      try {
        withTimeout(60_000) {
          val flow = MutableStateFlow(0)
          val lifecycle = TestLifecycle()
          lifecycle.set(Lifecycle.State.RESUMED)
          val scope = CoroutineScope(coroutineContext + Job())
          val host =
            scope.rcDocumentHost(display) {
              CompositionLocalProvider(LocalLifecycleOwner provides lifecycle) {
                val always by flow.collectAsState()
                val started by flow.collectAsStateWithLifecycle()
                RemoteColumn {
                  RemoteText("Always $always".rs)
                  RemoteText("Started $started".rs)
                }
              }
            }
          val player = EffectsPlayer(host, this)
          player.awaitText("Started 0")
          while (flow.subscriptionCount.value != 2) delay(5)

          lifecycle.set(Lifecycle.State.CREATED)
          while (flow.subscriptionCount.value != 1) delay(5)
          flow.value = 7
          player.awaitText("Always 7")
          assertEquals(listOf("Always 7", "Started 0"), player.texts())

          val before = player.received.size
          lifecycle.set(Lifecycle.State.RESUMED)
          player.awaitText("Started 7")
          assertEquals(listOf("Changeset"), player.kinds().drop(before))
          assertEquals(2, flow.subscriptionCount.value)

          player.stop()
          host.close()
          scope.cancel()
        }
      } finally {
        Dispatchers.resetMain()
        main.shutdown()
      }
    }
  }

  test("a view models host outlives the activity and goes when it is cleared") {
    runBlocking {
      withTimeout(60_000) {
        val store = ViewModelStore()
        // The default viewModelScope runs on Dispatchers.Main; the host keeps a thread of its own
        // whichever scope it is started in.
        val model = TasksViewModel(CoroutineScope(SupervisorJob() + Dispatchers.Default))
        store.put("tasks", model)

        // The activity: its player follows the ViewModel's document.
        val first = EffectsPlayer(model.host, this, model.receiver)
        first.awaitText("Write the stream")
        model.tasks.value += "Play it"
        first.awaitText("Play it")

        // A configuration change: the activity, and its player, go; the ViewModel stays.
        first.stop()
        model.tasks.value += "Rotate"
        val recreated = assertIs<TasksViewModel>(store["tasks"])
        assertSame(model, recreated)

        // The new activity's player holds what the old one did: one changeset, not a document.
        val second = EffectsPlayer(recreated.host, this, recreated.receiver)
        second.awaitText("Rotate")
        assertEquals(listOf("Start", "Changeset"), second.kinds())
        assertEquals(listOf("start"), model.effects, "the content was not composed again")

        // A player that kept nothing (an RcStreamPlayer left to its default receiver, recreated
        // with
        // the activity) gets the document whole.
        val fresh = EffectsPlayer(recreated.host, this)
        fresh.awaitText("Rotate")
        assertEquals(listOf("Start", "Document"), fresh.kinds())
        fresh.stop()

        // The activity finishes for good: the ViewModel is cleared, and its document goes with it.
        // Players are not sent `End`: as for a creator that went away, they may reconnect.
        store.clear()
        second.job.join()
        assertTrue(second.received.none { it is RcStreamMessage.End }, "${second.kinds()}")
        assertNull(second.receiver.endReason)
        while (model.effects.size < 2) delay(5)
        assertEquals(listOf("start", "cancel"), model.effects)
      }
    }
  }
}

/** A creator's state and document, owned by a `ViewModel` as an activity would own them. */
private class TasksViewModel(scope: CoroutineScope) : ViewModel(scope) {
  val tasks = MutableStateFlow(listOf("Write the stream"))
  val effects = CopyOnWriteArrayList<String>()
  /** What the activity's player holds, kept across the activity's recreation. */
  val receiver = RcStreamReceiver()
  val host =
    viewModelScope.rcDocumentHost(RemoteCreationDisplayInfo(400, 300, 160)) {
      val list by tasks.collectAsState()
      LaunchedEffect(Unit) {
        effects += "start"
        try {
          awaitCancellation()
        } finally {
          effects += "cancel"
        }
      }
      RemoteColumn { for (task in list) RemoteText(task.rs) }
    }
}

private class TestLifecycle : LifecycleOwner {
  private val registry = LifecycleRegistry.createUnsafe(this)
  override val lifecycle: Lifecycle
    get() = registry

  fun set(state: Lifecycle.State) {
    registry.currentState = state
  }
}

/** A player following [host] directly, as a transport would, keeping [receiver]. */
private class EffectsPlayer(
  host: RcDocumentHost,
  scope: CoroutineScope,
  val receiver: RcStreamReceiver = RcStreamReceiver(),
) {
  val upstream = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
  val received = CopyOnWriteArrayList<RcStreamMessage.Downstream>()
  val job = scope.launch {
    host.connect(upstream.receiveAsFlow()).collect { message ->
      received += message
      val update = receiver.receive(message)
      update.upstream.forEach { upstream.send(it) }
      receiver.ack(update)?.let { upstream.send(it) }
    }
  }

  fun kinds(): List<String> = received.map { it::class.simpleName!! }

  fun texts(): List<String> = receiver.current?.texts().orEmpty()

  suspend fun awaitText(text: String) {
    while (receiver.current?.texts()?.contains(text) != true) {
      check(receiver.endReason == null) { "ended (${receiver.endReason}) after ${kinds()}" }
      delay(5)
    }
  }

  suspend fun stop() {
    job.cancel()
    job.join()
  }
}

private val display = RemoteCreationDisplayInfo(400, 300, 160)

private suspend fun RcDocumentHost.awaitLatest(text: String) {
  while (latest()?.let { RcWireIndex.of(it).texts() }?.contains(text) != true) delay(5)
}

private fun RcWireIndex.texts(): List<String> =
  document().operations.filterIsInstance<RcTextData>().map { it.text }
