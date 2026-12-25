@file:OptIn(ExperimentalRcCreationApi::class)

package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteRow
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.editstream.RcStreamEvent
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.editstream.RcStreamValue
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.runtime.RcClickActionBlock
import ee.schimke.composeai.rcplayer.runtime.RcLinkedNode
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout

/**
 * Streams as a person uses them: a responsive screen resized, rotated and re-themed, buttons whose
 * lambdas run in the creator when the player's user taps them, and a creator that restarts and
 * carries on the same stream.
 */
val RcStreamScenarioTest by testSuite {
  /**
   * A responsive screen: one column below 600px wide and two above, labels in the player's locale,
   * text at its font scale. Most display changes reach the player as changesets, not documents.
   */
  test("a responsive document follows display changes mostly by changesets") {
    runBlocking {
      val items = List(12) { "Item $it" }
      val upstream = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
      val stream =
        rcDocumentStream(
          RemoteCreationDisplayInfo(400, 800, 160),
          upstream = upstream.receiveAsFlow(),
        ) {
          val display = LocalRcStreamDisplay.current
          val columns = if ((display?.widthPx ?: 400) >= 600) 2 else 1
          val title = if (display?.locale?.startsWith("de") == true) "Einkaufsliste" else "Shopping"
          RemoteColumn {
            RemoteText(title.rs)
            for (row in items.chunked(columns)) {
              key(row.first()) {
                RemoteRow { for (item in row) key(item) { RemoteText(item.rs) } }
              }
            }
          }
        }
      val displays =
        listOf(
          RcStreamMessage.Display(400, 800, 1f),
          RcStreamMessage.Display(410, 800, 1f), // resized a little
          RcStreamMessage.Display(420, 800, 1f),
          RcStreamMessage.Display(440, 800, 1f),
          RcStreamMessage.Display(440, 800, 1f, fontScale = 1.2f), // larger text
          RcStreamMessage.Display(
            440,
            800,
            1f,
            fontScale = 1.2f,
            locale = "de-DE",
          ), // another language
          RcStreamMessage.Display(440, 800, 1f, fontScale = 1.2f, locale = "en-US"),
          RcStreamMessage.Display(440, 800, 1f, fontScale = 1.2f, dark = true), // dark theme
          RcStreamMessage.Display(
            800,
            440,
            1f,
            fontScale = 1.2f,
            dark = true,
          ), // rotated: two columns
          RcStreamMessage.Display(440, 800, 1f, fontScale = 1.2f, dark = true), // and back
          RcStreamMessage.Display(440, 800, 2f, fontScale = 1.2f, dark = true), // denser screen
          RcStreamMessage.Display(450, 800, 2f, fontScale = 1.2f, dark = true),
        )
      val followed = FollowedScenario(stream, upstream)
      withTimeout(60_000) {
        val job = launch { followed.collect() }
        followed.awaitVersions(1)
        // A display that renders what the last one did sends nothing, so wait for quiet instead.
        for (display in displays) {
          upstream.send(display)
          followed.awaitHeader(display)
          followed.awaitQuiet()
        }
        job.cancel()
      }
      val after = followed.received.drop(2).filter { it !is RcStreamMessage.Start }
      val documents = after.count { it is RcStreamMessage.Document }
      val changesets = after.filterIsInstance<RcStreamMessage.Changeset>()
      println(
        "RESPONSIVE ${after.size} versions: ${changesets.size} changesets " +
          "(${changesets.sumOf { it.changeset.size }} bytes), $documents documents " +
          "(document ${followed.player.current!!.bytes.size} bytes)",
      )
      assertTrue(documents * 4 <= after.size, "$documents of ${after.size} were whole documents")
    }
  }

  /**
   * A button's lambda, declared through the stream's [LocalRcHostBridge], runs in the creator when
   * the player's runtime performs the click, and the version it causes reaches the player. The
   * newest lambda runs, not the one the button was first composed with; an action with no lambda
   * goes to `onPlayerEvent`.
   */
  test("a tap in the player calls the creators lambda") {
    runBlocking {
      val count = mutableIntStateOf(0)
      val step = mutableIntStateOf(1)
      val unhandled = CopyOnWriteArrayList<RcStreamEvent>()
      val upstream = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
      val stream =
        rcDocumentStream(
          RemoteCreationDisplayInfo(400, 300, 160),
          upstream = upstream.receiveAsFlow(),
          onPlayerEvent = { unhandled += it },
        ) {
          val bridge = LocalRcHostBridge.current
          val add = step.intValue
          val increment = bridge.action("increment") { count.intValue += add }
          RemoteColumn {
            RemoteText("Count ${count.intValue}".rs)
            RemoteBox(RemoteModifier.clickable(increment).padding(8.rf)) { RemoteText("+$add".rs) }
          }
        }
      val followed = FollowedScenario(stream, upstream)
      withTimeout(60_000) {
        val job = launch { followed.collect() }
        followed.awaitText("Count 0")
        followed.tap("increment")
        followed.awaitText("Count 1")
        step.intValue = 5
        followed.awaitText("+5")
        followed.tap("increment")
        followed.awaitText("Count 6")
        upstream.send(
          RcStreamMessage.Event(RcStreamEvent.HostNamedAction("other", RcStreamValue.None)),
        )
        while (unhandled.isEmpty()) delay(5)
        job.cancel()
      }
      assertEquals(
        listOf<RcStreamEvent>(RcStreamEvent.HostNamedAction("other", RcStreamValue.None)),
        unhandled,
      )
    }
  }

  /**
   * The creator restarts: it saved its stream as it stopped, without ending it, and the new one
   * resumes from that. The player reconnects to the same stream and is sent only what changed while
   * the creator was down, never the document again.
   */
  test("a restarted creator continues the same stream") {
    runBlocking {
      val count = mutableIntStateOf(0)
      val player = RcStreamReceiver()
      val content: @androidx.compose.runtime.Composable () -> Unit = {
        RemoteColumn {
          RemoteText("Title".rs)
          RemoteText("Count ${count.intValue}".rs)
        }
      }
      withTimeout(60_000) {
        val first = CoroutineScope(coroutineContext + Job())
        val before =
          first.rcDocumentHost(RemoteCreationDisplayInfo(400, 300, 160), content = content)
        val oneUp = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
        val one = FollowedScenario(before.connect(oneUp.receiveAsFlow()), oneUp, player)
        val oneJob = launch { one.collect() }
        one.awaitText("Count 0")
        count.intValue = 3
        one.awaitText("Count 3")
        val saved = before.save()
        first.cancel() // The creator goes away without ending the stream.
        oneJob.join()
        assertNull(player.endReason, "a creator that went away did not end the stream")

        // The same state when it comes back: the player holds what the creator renders.
        val second = CoroutineScope(coroutineContext + Job())
        val after =
          second.rcDocumentHost(
            RemoteCreationDisplayInfo(400, 300, 160),
            resume = saved,
            content = content,
          )
        assertEquals(before.stream, after.stream)
        val twoUp = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
        val two = FollowedScenario(after.connect(twoUp.receiveAsFlow()), twoUp, player)
        val twoJob = launch { two.collect() }
        while (two.received.none { it is RcStreamMessage.Start }) delay(5)
        count.intValue = 4
        two.awaitText("Count 4")
        twoJob.cancel()
        twoJob.join()
        second.cancel()
        assertEquals(0, two.received.count { it is RcStreamMessage.Document }, "${two.received}")

        // The state moved on while the creator was down: one changeset brings the player up to
        // date.
        val third = CoroutineScope(coroutineContext + Job())
        count.intValue = 9
        val resumed =
          third.rcDocumentHost(
            RemoteCreationDisplayInfo(400, 300, 160),
            resume = after.save(),
            content = content,
          )
        val threeUp = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
        val three = FollowedScenario(resumed.connect(threeUp.receiveAsFlow()), threeUp, player)
        val threeJob = launch { three.collect() }
        three.awaitText("Count 9")
        threeJob.cancel()
        third.cancel()
        val versions = three.received.filter { it !is RcStreamMessage.Start }
        assertEquals(0, versions.count { it is RcStreamMessage.Document }, "$versions")
      }
    }
  }
}

/** A player following [stream], answering on [upstream]. */
private class FollowedScenario(
  val stream: Flow<RcStreamMessage.Downstream>,
  val upstream: Channel<RcStreamMessage.Upstream>,
  val player: RcStreamReceiver = RcStreamReceiver(),
) {
  val received = CopyOnWriteArrayList<RcStreamMessage.Downstream>()
  @Volatile var versions = 0

  suspend fun collect() {
    stream.collect { message ->
      received += message
      val update = player.receive(message)
      update.upstream.forEach { upstream.send(it) }
      player.ack(update)?.let { upstream.send(it) }
      if (update.version != null) versions++
    }
  }

  /** Until no version has arrived for a while: what the last change caused has landed. */
  suspend fun awaitQuiet() {
    var seen = -1
    while (seen != versions) {
      seen = versions
      delay(300)
    }
  }

  suspend fun awaitVersions(n: Int) {
    while (versions < n) delay(5)
  }

  suspend fun awaitText(text: String) {
    while (player.current?.texts()?.contains(text) != true) delay(5)
  }

  suspend fun awaitHeader(display: RcStreamMessage.Display) {
    while (player.current?.document()?.header?.width != display.widthPx) delay(5)
  }

  /** The player's runtime performing the click that reports the host action [name]. */
  fun tap(name: String) {
    val document = player.current!!.document()
    val texts = document.operations.filterIsInstance<RcTextData>().associate { it.id to it.text }
    val action =
      document.operations.filterIsInstance<RcHostNamedAction>().first {
        texts[it.nameTextId] == name
      }
    val state =
      RcPlayerState(
        document,
        eventSink = { event ->
          if (event is RcPlayerEvent.HostNamedAction) {
            upstream.trySend(
              RcStreamMessage.Event(
                RcStreamEvent.HostNamedAction(event.name, RcStreamValue.None),
              ),
            )
          }
        },
      )
    state.executeClick(RcClickActionBlock(listOf(RcLinkedNode.Operation(action))))
  }

  private fun RcWireIndex.texts(): List<String> =
    document().operations.filterIsInstance<RcTextData>().map { it.text }
}
