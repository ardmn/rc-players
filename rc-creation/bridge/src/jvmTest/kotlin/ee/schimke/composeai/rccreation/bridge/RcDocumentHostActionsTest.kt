package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.rememberCoroutineScope
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.editstream.RcStreamEvent
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.editstream.RcStreamValue
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout

/**
 * Action lambdas (`LocalRcHostBridge.current.action(name) { … }`) in an [rcDocumentHost], across
 * recomposition and resumption, with edit-stream changesets: a player's tap runs the handler the
 * content declares now, on the composition's thread, and the state it changes reaches every player
 * as a changeset.
 */
@OptIn(ExperimentalRcCreationApi::class)
val RcDocumentHostActionsTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    /** A handler that captures a recomposed value sees the newest one, not the first. */
    test("a tap runs the newest lambda") {
      runBlocking {
        withTimeout(60_000) {
          val count = MutableStateFlow(0)
          val seen = CopyOnWriteArrayList<Int>()
          val scope = CoroutineScope(coroutineContext + Job())
          val host =
            scope.rcDocumentHost(display) {
              val n by count.collectAsState()
              val increment =
                LocalRcHostBridge.current.action("increment") {
                  seen += n
                  count.value = n + 1
                }
              RemoteBox(RemoteModifier.clickable(increment)) { RemoteText("Count $n".rs) }
            }
          val player = ActionsPlayer(host, this)
          player.awaitText("Count 0")
          for (n in 1..3) {
            player.tap("increment")
            player.awaitText("Count $n")
          }
          assertEquals(listOf(0, 1, 2), seen)
          assertEquals(
            listOf("Start", "Document", "Changeset", "Changeset", "Changeset"),
            player.kinds(),
          )
          player.stop()
          host.close()
          scope.cancel()
        }
      }
    }

    /**
     * One name declared at two call sites: the newest declaration runs, and when it leaves the one
     * still composed runs again, rather than the name going unhandled.
     */
    test("a name declared twice keeps a handler while either is composed") {
      runBlocking {
        withTimeout(60_000) {
          val ran = CopyOnWriteArrayList<String>()
          val unhandled = CopyOnWriteArrayList<RcStreamEvent>()
          val second = MutableStateFlow(true)
          val scope = CoroutineScope(coroutineContext + Job())
          val host =
            scope.rcDocumentHost(display, onPlayerEvent = { unhandled += it }) {
              val bridge = LocalRcHostBridge.current
              val showSecond by second.collectAsState()
              bridge.action("save") { ran += "first" }
              if (showSecond) key("second") { bridge.action("save") { ran += "second" } }
              RemoteText(if (showSecond) "Both".rs else "One".rs)
            }
          val player = ActionsPlayer(host, this)
          player.awaitText("Both")
          player.tap("save")
          while (ran.size < 1) delay(5)
          second.value = false
          player.awaitText("One")
          player.tap("save")
          while (ran.size + unhandled.size < 2) delay(5)
          assertEquals(listOf("second", "first"), ran)
          assertEquals(emptyList(), unhandled)
          player.stop()
          host.close()
          scope.cancel()
        }
      }
    }

    /**
     * A keyed list whose rows declare their own actions: a tap on a row the content no longer shows
     * (the player's tap raced the removal) goes to `onPlayerEvent`; a row put back is handled
     * again; and work a handler launched in its row's scope is cancelled when the row leaves.
     */
    test("row actions follow the rows the content shows") {
      runBlocking {
        withTimeout(60_000) {
          val rows = MutableStateFlow(listOf(1, 2, 3))
          val done = MutableStateFlow(setOf<Int>())
          val unhandled = CopyOnWriteArrayList<RcStreamEvent>()
          val started = CompletableDeferred<Unit>()
          val cancelled = CompletableDeferred<Unit>()
          val scope = CoroutineScope(coroutineContext + Job())
          val host =
            scope.rcDocumentHost(display, onPlayerEvent = { unhandled += it }) {
              val bridge = LocalRcHostBridge.current
              val shown by rows.collectAsState()
              val finished by done.collectAsState()
              RemoteColumn {
                for (row in shown) {
                  key(row) {
                    val rowScope = rememberCoroutineScope()
                    val toggle = bridge.action("toggle-$row") { done.value = finished + row }
                    // A handler that starts work: it outlives the tap, not the row.
                    bridge.action("slow-$row") {
                      rowScope.launch {
                        started.complete(Unit)
                        try {
                          awaitCancellation()
                        } finally {
                          cancelled.complete(Unit)
                        }
                      }
                    }
                    RemoteBox(RemoteModifier.clickable(toggle)) {
                      RemoteText(((if (row in finished) "[x] " else "[ ] ") + "Row $row").rs)
                    }
                  }
                }
              }
            }
          val player = ActionsPlayer(host, this)
          player.awaitText("[ ] Row 2")
          player.tap("toggle-2")
          player.awaitText("[x] Row 2")

          player.tap("slow-3")
          started.await()
          rows.value = listOf(1, 2)
          cancelled.await()
          player.awaitGone("[ ] Row 3")

          player.tap("toggle-3")
          while (unhandled.isEmpty()) delay(5)
          assertEquals(
            listOf("toggle-3"),
            unhandled.map { (it as RcStreamEvent.HostNamedAction).name },
          )

          rows.value = listOf(1, 2, 3)
          player.awaitText("[ ] Row 3")
          player.tap("toggle-3")
          player.awaitText("[x] Row 3")
          assertEquals(1, unhandled.size)
          assertTrue(player.kinds().drop(2).all { it == "Changeset" }, "${player.kinds()}")
          player.stop()
          host.close()
          scope.cancel()
        }
      }
    }

    /**
     * A handler that throws is the content failing, as an effect that throws is: every player's
     * stream ends with `End(error)`, not only the tapping one's, and the scope the host was started
     * in keeps running.
     */
    test("a handler that throws ends every player with an error") {
      runBlocking {
        withTimeout(60_000) {
          val owner = Job()
          val scope = CoroutineScope(coroutineContext + owner)
          val host =
            scope.rcDocumentHost(display) {
              LocalRcHostBridge.current.action("fail") { error("the handler failed") }
              RemoteText("Ready".rs)
            }
          val tapping = ActionsPlayer(host, this)
          val watching = ActionsPlayer(host, this)
          tapping.awaitText("Ready")
          watching.awaitText("Ready")
          tapping.tap("fail")
          tapping.job.join()
          watching.job.join()
          assertEquals(RcStreamMessage.END_ERROR, tapping.receiver.endReason)
          assertEquals(RcStreamMessage.END_ERROR, watching.receiver.endReason)
          assertTrue(owner.isActive)
          owner.cancel()
        }
      }
    }

    /** `rcDocumentStream`, one player's stream: a handler that throws sends `End(error)` too. */
    test("a single players stream ends with an error when a handler throws") {
      withTimeout(60_000) {
        val upstream = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
        val receiver = RcStreamReceiver()
        val result = runCatching {
          rcDocumentStream(display, upstream.receiveAsFlow()) {
              LocalRcHostBridge.current.action("fail") { error("the handler failed") }
              RemoteText("Ready".rs)
            }
            .collect { message ->
              val update = receiver.receive(message)
              update.upstream.forEach { upstream.send(it) }
              receiver.ack(update)?.let { upstream.send(it) }
              if (message is RcStreamMessage.Document) upstream.send(event("fail"))
            }
        }
        assertIs<IllegalStateException>(result.exceptionOrNull())
        assertEquals(RcStreamMessage.END_ERROR, receiver.endReason)
      }
    }

    /** A player still busy with an earlier message when the content fails gets `End(error)` too. */
    test("a slow player gets the end of a single players stream when a handler throws") {
      withTimeout(60_000) {
        val upstream = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
        val receiver = RcStreamReceiver()
        val failing = CompletableDeferred<Unit>()
        val result = runCatching {
          rcDocumentStream(display, upstream.receiveAsFlow()) {
              LocalRcHostBridge.current.action("fail") {
                failing.complete(Unit)
                error("the handler failed")
              }
              RemoteText("Ready".rs)
            }
            .collect { message ->
              val update = receiver.receive(message)
              update.upstream.forEach { upstream.send(it) }
              receiver.ack(update)?.let { upstream.send(it) }
              if (message is RcStreamMessage.Document) {
                upstream.send(event("fail"))
                failing.await()
                delay(200)
              }
            }
        }
        assertIs<IllegalStateException>(result.exceptionOrNull())
        assertEquals(RcStreamMessage.END_ERROR, receiver.endReason)
      }
    }

    /**
     * Actions across resumption: a player that leaves and comes back with the version it holds taps
     * as before, and so does one following a creator restarted from what it saved, whose content
     * declared its handlers again.
     */
    test("actions work after a player resumes and after the creator restarts") {
      runBlocking {
        withTimeout(60_000) {
          val count = MutableStateFlow(0)
          val content: @androidx.compose.runtime.Composable () -> Unit = {
            val n by count.collectAsState()
            LocalRcHostBridge.current.action("increment") { count.value = n + 1 }
            RemoteText("Count $n".rs)
          }
          val first = CoroutineScope(coroutineContext + Job())
          val before = first.rcDocumentHost(display, content = content)
          val receiver = RcStreamReceiver()
          var player = ActionsPlayer(before, this, receiver)
          player.awaitText("Count 0")
          player.tap("increment")
          player.awaitText("Count 1")
          player.stop()

          player = ActionsPlayer(before, this, receiver)
          player.tap("increment")
          player.awaitText("Count 2")
          assertEquals(listOf("Start", "Changeset"), player.kinds())
          player.stop()

          first.cancel()
          val saved = before.save()
          val second = CoroutineScope(coroutineContext + Job())
          val after = second.rcDocumentHost(display, resume = saved, content = content)
          player = ActionsPlayer(after, this, receiver)
          player.tap("increment")
          player.awaitText("Count 3")
          assertTrue("Document" !in player.kinds(), "${player.kinds()}")
          player.stop()
          after.close()
          second.cancel()
        }
      }
    }

    /**
     * Each display's composition has its own handlers: a French player's tap runs the French
     * composition's lambda, and the state it changes reaches the players on every display.
     */
    test("a tap runs in the players own displays composition") {
      runBlocking {
        withTimeout(60_000) {
          val votes = MutableStateFlow(0)
          val locales = CopyOnWriteArrayList<String?>()
          val scope = CoroutineScope(coroutineContext + Job())
          val host =
            scope.rcDocumentHost(display) {
              val locale = LocalRcStreamDisplay.current?.locale
              val n by votes.collectAsState()
              LocalRcHostBridge.current.action("vote") {
                locales += locale
                votes.value = n + 1
              }
              RemoteText(((if (locale == "fr-FR") "Votes " else "Votes: ") + n).rs)
            }
          val english = ActionsPlayer(host, this)
          val french = ActionsPlayer(host, this)
          english.awaitText("Votes: 0")
          french.awaitText("Votes: 0")
          french.upstream.send(RcStreamMessage.Display(400, 300, 1f, locale = "fr-FR"))
          french.awaitText("Votes 0")

          french.tap("vote")
          french.awaitText("Votes 1")
          english.awaitText("Votes: 1")
          english.tap("vote")
          english.awaitText("Votes: 2")
          assertEquals(listOf("fr-FR", null), locales)

          // A long-polling player posts its tap apart from its stream.
          host.event(RcStreamEvent.HostNamedAction("vote", RcStreamValue.None))
          english.awaitText("Votes: 3")
          english.stop()
          french.stop()
          host.close()
          scope.cancel()
        }
      }
    }
  }

private fun RcWireIndex.texts(): List<String> =
  document().operations.filterIsInstance<RcTextData>().map { it.text }

private val display = RemoteCreationDisplayInfo(400, 300, 160)

private fun event(name: String) =
  RcStreamMessage.Event(RcStreamEvent.HostNamedAction(name, RcStreamValue.None))

private class ActionsPlayer(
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

  fun tap(name: String) {
    upstream.trySend(event(name))
  }

  fun texts(): List<String> = receiver.current?.texts().orEmpty()

  suspend fun awaitText(text: String) {
    while (text !in texts()) {
      check(receiver.endReason == null) { "ended (${receiver.endReason}) after ${kinds()}" }
      delay(5)
    }
  }

  suspend fun awaitGone(text: String) {
    while (text in texts()) delay(5)
  }

  suspend fun stop() {
    job.cancel()
    job.join()
  }
}
