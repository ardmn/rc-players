@file:OptIn(ExperimentalTestApi::class)

package ee.schimke.composeai.rctimeseries.sample

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.test.ComposeTimeoutException
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.v2.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.bridge.RcDocumentHost
import ee.schimke.composeai.rccreation.bridge.rcDocumentHost
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rcplayer.compose.LocalRcTimeSource
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcplayer.compose.RcStreamPlayer
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamOptions
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rctimeseries.RcTimePoints
import ee.schimke.composeai.rctimeseries.RcTimeSeriesExtension
import ee.schimke.composeai.rctimeseries.RcTimeSeriesMessage
import ee.schimke.composeai.rctimeseries.compose.RcTimeSeriesPlayerExtension
import ee.schimke.composeai.rctimeseries.compose.RcTimeSeriesStore
import ee.schimke.composeai.rctimeseries.creation.RcTimeSeriesFeeds
import java.util.Collections
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.receiveAsFlow

/** A creator that sends its players each reading. */
val TimeSeriesStreamTest by testSuite {
  test("a reading is sent alone, and the document not again") {
    streaming { feeds, host ->
      Player(host).play {
        shows("2.0")
        for (i in 2..20) feeds.append("s", i * MINUTE, i.toFloat())
        shows("20.0")
        feeds.append("s", 21 * MINUTE, 21f)
        shows("21.0")
        assertEquals(1, it.down.count { it is RcStreamMessage.Document })
        assertEquals(0, it.down.count { it is RcStreamMessage.Changeset })
        val last = it.readings().last()
        assertEquals(21L to RcTimePoints.of(21 * MINUTE to 21f), last.from to last.points)
        assertTrue(last.encode().size < 60, "${last.encode().size} bytes")
      }
    }
  }

  test("a player that comes back is sent what it missed") {
    streaming { feeds, host ->
      val store = RcTimeSeriesStore()
      Player(host, store).play { shows("2.0") }
      feeds.append("s", 2 * MINUTE, 3f)
      feeds.append("s", 3 * MINUTE, 4f)
      Player(host, store).play {
        shows("4.0")
        assertEquals(listOf(2), it.readings().map { sent -> sent.points.size })
      }
    }
  }

  test("a player that lost a reading asks, and has them all") {
    streaming { feeds, host ->
      val store = RcTimeSeriesStore()
      Player(host, store).play { player ->
        shows("2.0")
        player.dropping = true
        feeds.append("s", 2 * MINUTE, 3f)
        waitUntil(timeoutMillis = 10_000) { player.dropped > 0 }
        player.dropping = false
        feeds.append("s", 3 * MINUTE, 4f)
        shows("4.0")
        assertEquals(feeds["s"], store["s"])
      }
    }
  }

  test("a series that is replaced is sent whole, also to a player that comes back") {
    streaming { feeds, host ->
      val store = RcTimeSeriesStore()
      Player(host, store).play {
        shows("2.0")
        feeds.replace("s", RcTimePoints.of(0L to 9f))
        shows("9.0")
      }
      feeds.replace("s", RcTimePoints.of(0L to 8f, 1L to 7f))
      Player(host, store).play { shows("7.0") }
      assertEquals(feeds["s"], store["s"])
    }
  }

  test("a finger's place is worked out in the player of a stream too") {
    streaming(content = { RoomCard() }) { feeds, host ->
      feeds.replace(TEMPERATURE, day(NOW - DAY))
      Player(host).play {
        waitUntil(timeoutMillis = 10_000) { "17.8 °C  14:00" in texts() }
        drag(to = 0.75f)
        assertEquals("20.3 °C  08:00", texts()[1])
        assertEquals(1, it.down.count { sent -> sent is RcStreamMessage.Document })
      }
    }
  }

  test("readings beyond the limit are dropped at both ends") {
    streaming(limit = 5) { feeds, host ->
      val store = RcTimeSeriesStore(limit = 5)
      Player(host, store).play { shows("2.0") }
      for (i in 2..20) feeds.append("s", i * MINUTE, i.toFloat())
      Player(host, store).play {
        shows("20.0")
        // More were missed than the creator still has.
        assertEquals(listOf<Long?>(null), it.readings().map { sent -> sent.from })
      }
      assertEquals(5, store["s"].size)
    }
  }
}

private class Player(
  host: RcDocumentHost,
  store: RcTimeSeriesStore = RcTimeSeriesStore(),
) {
  val down: MutableList<RcStreamMessage.Downstream> = Collections.synchronizedList(ArrayList())
  @Volatile var dropping = false
  @Volatile var dropped = 0
  private val up = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
  private val extensions = RcPlayerExtensions(RcTimeSeriesPlayerExtension(store, clock { NOW }))
  private val stream =
    host.connect(up.receiveAsFlow()).filter { message ->
      val lost = dropping && message is RcStreamMessage.ToExtension
      if (lost) dropped++ else down += message
      !lost
    }

  fun readings(): List<RcTimeSeriesMessage.Readings> =
    down.toList().filterIsInstance<RcStreamMessage.ToExtension>().map {
      RcTimeSeriesMessage.decode(it.payload) as RcTimeSeriesMessage.Readings
    }

  fun play(block: SkikoComposeUiTest.(Player) -> Unit) =
    runSkikoComposeUiTest(Size(720f, 480f), Density(2f)) {
      setContent {
        CompositionLocalProvider(LocalRcTimeSource provides clock { NOW }) {
          RcStreamPlayer(stream, { up.trySend(it) }, extensions, Modifier.fillMaxSize())
        }
      }
      block(this@Player)
    }
}

private fun streaming(
  limit: Int = 1000,
  content: @Composable @RemoteComposable () -> Unit = { LastReading() },
  block: (RcTimeSeriesFeeds, RcDocumentHost) -> Unit,
) {
  val scope = CoroutineScope(Dispatchers.Default)
  val feeds = RcTimeSeriesFeeds(mapOf("s" to RcTimePoints.of(0L to 1f, MINUTE to 2f)), limit)
  val host =
    scope.rcDocumentHost(
      DISPLAY,
      options = RcStreamOptions(extensions = RcWireExtensions(RcTimeSeriesExtension)),
      profile = PROFILE,
      // The players' scenes send them, on their own thread.
      applyNotifications = false,
      extensions = listOf(feeds),
      content = content,
    )
  try {
    block(feeds, host)
  } finally {
    scope.cancel()
  }
}

/** Waits until the first text is [value]. */
private fun SkikoComposeUiTest.shows(value: String) {
  try {
    waitUntil(timeoutMillis = 10_000) { texts().firstOrNull() == value }
  } catch (_: ComposeTimeoutException) {
    assertEquals(value, texts().firstOrNull())
  }
}
