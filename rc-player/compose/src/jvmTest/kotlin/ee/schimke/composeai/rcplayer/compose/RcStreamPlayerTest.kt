@file:OptIn(ExperimentalRcPlayerApi::class)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.edit.RcEditStreamScenarios
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamOptions
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.editstream.RcStreamSource
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.receiveAsFlow
import org.jetbrains.skia.Image

/**
 * [RcStreamPlayer] against a real creator end ([RcStreamSource]) over an in-memory channel that
 * encodes every frame: it says hello and reports its display, follows each version by changesets,
 * acknowledges what it drew, and draws what a full reload of the same version draws.
 */
val RcStreamPlayerTest by testSuite {
  for (name in listOf("toggle", "insert-row", "typing")) {
    test("a stream player follows the creator and draws what a reload draws: $name") {
      val frames = RcEditStreamScenarios.all.getValue(name)
      val creator = Creator()
      creator.publish(frames[0])
      creator.send(creator.sender.start())
      var bytes by mutableStateOf(frames[0])
      val player = scene {
        RcStreamPlayer(creator.channel.receiveAsFlow(), creator::fromPlayer)
      }
      val reload = scene { RcComposePlayer(bytes) }
      var time = 0L
      fun settle(version: ByteArray) {
        val hash = ee.schimke.composeai.rcplayer.editstream.RcWireIndex.of(version).contentHash64
        repeat(200) {
          player.render(time++ * FRAME_NANOS).close()
          if (creator.upstream.any { it is RcStreamMessage.Ack && it.version == hash }) return
          Thread.sleep(1)
        }
        error("$name: no ack for the version")
      }
      try {
        settle(frames[0])
        for (k in 1 until 8) {
          creator.publish(frames[k])
          settle(frames[k])
          bytes = frames[k]
          val expected = reload.render(time * FRAME_NANOS).pixels()
          val actual = player.render(time * FRAME_NANOS).pixels()
          assertContentEquals(expected, actual, "$name/$k: pixels differ")
        }
      } finally {
        player.close()
        reload.close()
      }
      val hello = creator.upstream.first()
      assertEquals(
        RcStreamMessage.Hello(
          creator.source.stream,
          held = 0L,
          features = RcStreamMessage.FEATURE_REMAP,
        ),
        hello,
      )
      val display = creator.upstream.filterIsInstance<RcStreamMessage.Display>().last()
      assertEquals(
        RcStreamMessage.Display(540, 1200, 1f, 1f, dark = false, display.locale),
        display,
      )
      val versions = creator.sent.filter { it !is RcStreamMessage.Start }
      assertTrue(versions.first() is RcStreamMessage.Document, "$name: $versions")
      assertTrue(
        versions.drop(1).all { it is RcStreamMessage.Changeset },
        "$name: every later version is a changeset: $versions",
      )
      assertTrue(creator.upstream.none { it is RcStreamMessage.Resync }, "${creator.upstream}")
    }
  }

  /**
   * A player recreated with its activity, its receiver hoisted (into a `ViewModel`, say): the new
   * player shows the version it held before the creator says anything, its `Hello` names that
   * version, and the creator sends no whole document, only what is new. A player whose receiver was
   * not hoisted is sent the document whole, as before.
   */
  test("a player recreated with its receiver resumes without a whole document") {
    val frames = RcEditStreamScenarios.all.getValue("toggle")
    val source = RcStreamSource(RcStreamOptions(maxInFlight = 2))
    source.publish(frames[0])
    val receiver = RcStreamReceiver()
    var time = 0L

    // The first activity: follows the creator until it has drawn and acknowledged frames[1].
    val first = Connection(source)
    first.send(first.sender.start())
    first.play(receiver).closing { player ->
      first.settle(player, frames[0]) { time++ }
      first.publish(frames[1])
      first.settle(player, frames[1]) { time++ }
    }
    first.sender.close()

    // The activity is recreated; nothing has changed at the creator.
    val second = Connection(source)
    second.send(second.sender.start())
    second.play(receiver).closing { player ->
      // Drawn at once, from what the receiver held: the creator has sent only `Start`.
      val expected = scene { RcComposePlayer(frames[1]) }.closing { it.render(0).pixels() }
      assertContentEquals(expected, player.render(time++ * FRAME_NANOS).pixels())
      repeat(20) { player.render(time++ * FRAME_NANOS).close() }
      val held = RcWireIndex.of(frames[1]).contentHash64
      assertEquals(
        held,
        second.upstream.filterIsInstance<RcStreamMessage.Hello>().single().held,
      )
      assertEquals(listOf("Start"), second.sent.map { it::class.simpleName })

      // The next version is a changeset.
      second.publish(frames[2])
      second.settle(player, frames[2]) { time++ }
      assertEquals(listOf("Start", "Changeset"), second.sent.map { it::class.simpleName })
    }
    second.sender.close()

    // Not hoisted: a new receiver, and the document is sent whole.
    val fresh = Connection(source)
    fresh.send(fresh.sender.start())
    fresh.play(RcStreamReceiver()).closing { player ->
      fresh.settle(player, frames[2]) { time++ }
    }
    assertEquals(listOf("Start", "Document"), fresh.sent.map { it::class.simpleName })
  }
}

private class Creator {
  val source = RcStreamSource(RcStreamOptions(maxInFlight = 2))
  val sender = source.connect()
  val channel = Channel<RcStreamMessage.Downstream>(Channel.UNLIMITED)
  val upstream = ArrayList<RcStreamMessage.Upstream>()
  val sent = ArrayList<RcStreamMessage.Downstream>()

  fun send(messages: List<RcStreamMessage.Downstream>) {
    for (message in messages) {
      val frame = RcStreamMessage.decodeDownstream(message.encode())!!
      sent += frame
      channel.trySend(frame)
    }
  }

  fun publish(bytes: ByteArray) = send(source.publish(bytes)[sender].orEmpty())

  fun fromPlayer(message: RcStreamMessage.Upstream) {
    val frame = RcStreamMessage.decodeUpstream(message.encode())!!
    upstream += frame
    send(sender.onUpstream(frame))
  }
}

@OptIn(ExperimentalRcPlayerApi::class) private const val FRAME_NANOS = 16_666_667L

/** One player's connection to a shared [source], as a transport carries it. */
private class Connection(private val source: RcStreamSource) {
  val sender = source.connect()
  val channel = Channel<RcStreamMessage.Downstream>(Channel.UNLIMITED)
  val upstream = ArrayList<RcStreamMessage.Upstream>()
  val sent = ArrayList<RcStreamMessage.Downstream>()

  fun send(messages: List<RcStreamMessage.Downstream>) {
    for (message in messages) {
      val frame = RcStreamMessage.decodeDownstream(message.encode())!!
      sent += frame
      channel.trySend(frame)
    }
  }

  fun publish(bytes: ByteArray) = send(source.publish(bytes)[sender].orEmpty())

  fun fromPlayer(message: RcStreamMessage.Upstream) {
    val frame = RcStreamMessage.decodeUpstream(message.encode())!!
    upstream += frame
    send(sender.onUpstream(frame))
  }

  fun play(receiver: RcStreamReceiver): ImageComposeScene {
    val downstream = channel.receiveAsFlow()
    return scene { RcStreamPlayer(downstream, ::fromPlayer, receiver = receiver) }
  }

  fun settle(player: ImageComposeScene, version: ByteArray, tick: () -> Long) {
    val hash = RcWireIndex.of(version).contentHash64
    repeat(200) {
      player.render(tick() * FRAME_NANOS).close()
      if (upstream.any { it is RcStreamMessage.Ack && it.version == hash }) return
      Thread.sleep(1)
    }
    error("no ack for the version")
  }
}

private fun scene(content: @androidx.compose.runtime.Composable () -> Unit): ImageComposeScene =
  ImageComposeScene(width = 540, height = 1200, density = Density(1f)) {
    CompositionLocalProvider(LocalRcImageLoader provides SOLID) { content() }
  }

private inline fun <R> ImageComposeScene.closing(block: (ImageComposeScene) -> R): R =
  try {
    block(this)
  } finally {
    close()
  }

private fun Image.pixels(): ByteArray = use {
  org.jetbrains.skia.Bitmap.makeFromImage(it).readPixels()!!
}
