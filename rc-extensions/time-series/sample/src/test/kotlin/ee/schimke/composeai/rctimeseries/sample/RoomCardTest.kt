@file:OptIn(ExperimentalTestApi::class)

package ee.schimke.composeai.rctimeseries.sample

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PixelMap
import androidx.compose.ui.graphics.asSkiaBitmap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.v2.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rcplayer.compose.LocalRcTimeSource
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.runtime.RcTimeSnapshot
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import ee.schimke.composeai.rctimeseries.RcDrawTimeSeries
import ee.schimke.composeai.rctimeseries.RcTimeAggregate
import ee.schimke.composeai.rctimeseries.RcTimeBuckets
import ee.schimke.composeai.rctimeseries.RcTimeDrawing
import ee.schimke.composeai.rctimeseries.RcTimeEnd
import ee.schimke.composeai.rctimeseries.RcTimePoints
import ee.schimke.composeai.rctimeseries.RcTimeScale
import ee.schimke.composeai.rctimeseries.compose.RcTimeSeriesPlayerExtension
import ee.schimke.composeai.rctimeseries.compose.RcTimeSeriesStore
import java.io.File
import java.time.Instant
import java.time.ZoneOffset
import kotlin.math.abs
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.Image

/** The sample's cards in the player: what they show, and what a new reading or a drag changes. */
val RoomCardTest by testSuite {
  test("the card shows the last reading, and a graph with a gap") {
    val store = roomStore()
    playing(store, { RoomCard() }) {
      assertEquals(listOf("Living room", "17.8 °C  14:00", "14:00", "14:00", "Target"), texts())
      val pixels = captureToImage().toPixelMap()
      // The sensor was off from 9 to 12 hours into the day.
      assertEquals(0, pixels.columnsOf(BLUE, 0.39f..0.49f))
      assertTrue(pixels.columnsOf(BLUE, 0.02f..0.36f) > 200)
      assertTrue(pixels.columnsOf(BLUE, 0.52f..0.98f) > 280)
      evidence("room")
    }
  }

  test("a reading that is added is shown, and the graph makes room for it") {
    val store = roomStore()
    playing(store, { RoomCard() }) {
      val before = captureToImage().toPixelMap().topOf(ORANGE)
      runOnIdle { store.append(TEMPERATURE, NOW, 35f) }
      waitForIdle()
      assertEquals("35.0 °C  14:00", texts()[1])
      val after = captureToImage().toPixelMap().topOf(ORANGE)
      assertTrue(after > before + 40, "the target's line went from $before to $after")
      evidence("rescaled")
    }
  }

  test("a drag shows the reading under the finger, and none in the gap") {
    playing(roomStore(), { RoomCard() }) {
      drag(to = 0.75f)
      val (value, time) = texts()[1].split("  ")
      assertTrue(value.endsWith(" °C"), value)
      assertEquals("08:00", time)
      evidence("dragged")
      drag(to = 0.44f)
      assertEquals("No reading  ", texts()[1])
    }
  }

  test("the graph moves as time passes, with no new reading") {
    var now = NOW
    playing(roomStore(), { RoomCard() }, clock { now }) {
      assertEquals("14:00", texts()[2])
      now += 2 * HOUR
      // While it advances by itself, the test's clock refuses the frame each minute.
      mainClock.autoAdvance = false
      mainClock.advanceTimeBy(61_000)
      assertEquals("16:00", texts()[2])
      // Two hours is longer than a gap.
      assertEquals("No reading  ", texts()[1])
    }
  }

  test("a graph of a few minutes moves each second") {
    var now = NOW
    playing(RcTimeSeriesStore(), { LastMinute() }, clock { now }) {
      assertEquals(listOf("14:00"), texts())
      now += 60_000
      mainClock.autoAdvance = false
      mainClock.advanceTimeBy(1_100)
      assertEquals(listOf("14:01"), texts())
    }
  }

  test("a bar for each day is as high as the day's sum") {
    val store = RcTimeSeriesStore()
    store.replace(ENERGY, energy(NOW - 14 * HOUR - 6 * DAY, days = 7))
    playing(store, { WeekCard() }) {
      assertEquals("2026-12-28", texts().last())
      val pixels = captureToImage().toPixelMap()
      assertEquals(7, pixels.barsOf(BLUE))
      evidence("week")
    }
  }

  test("a band goes from the least to the most of each hour") {
    val store = RcTimeSeriesStore().also { it.replace(TEMPERATURE, day(NOW - DAY - 5 * MINUTE)) }
    playing(store, { RangeCard() }) { evidence("range") }
  }

  test("readings a host adds come after those the document starts with") {
    val store = RcTimeSeriesStore()
    val initial = RcTimePoints.of(0L to 1f, MINUTE to 2f)
    playing(store, { LastReading(initial) }) {
      assertEquals(listOf("2.0", "1970-01-01 00:01"), texts())
      // One the document has too, and one it hasn't.
      store.append("s", RcTimePoints.of(MINUTE to 2f, 2 * MINUTE to 3f))
      waitForIdle()
      assertEquals(listOf("3.0", "1970-01-01 00:02"), texts())
      store.replace("s", RcTimePoints.Empty)
      waitForIdle()
      assertEquals(listOf("0.0"), texts())
      store.clear("s")
      waitForIdle()
      assertEquals(listOf("2.0", "1970-01-01 00:01"), texts())
    }
  }

  test("a store's limit counts what the document starts with too") {
    val store = RcTimeSeriesStore(limit = 3)
    playing(store, { FirstTime(RcTimePoints.of(0L to 1f, MINUTE to 2f)) }) {
      assertEquals(listOf("00:00"), texts())
      for ((minute, first) in listOf(2 to "00:00", 3 to "00:01", 4 to "00:02", 5 to "00:03")) {
        store.append("s", minute * MINUTE, 3f)
        waitForIdle()
        assertEquals(listOf(first), texts())
      }
    }
  }

  test("buckets that are of each other have nothing in them") {
    val bytes =
      RcDocumentCodec.encode(
        RcDocument(
          RcHeader(RcVersion(1, 1, 0)),
          listOf(
            RcTimeBuckets(50, 51, HOUR, RcTimeAggregate.Sum),
            RcTimeBuckets(51, 50, HOUR, RcTimeAggregate.Sum),
            RcTimeScale(52, listOf(50), 0, RcTimeEnd.Latest, null, null, true),
            RcDrawTimeSeries(52, 50, RcTimeDrawing.Bars, RcFloatWord.literal(0f)),
          ),
        ),
      )
    runSkikoComposeUiTest(Size(100f, 100f)) {
      setContent {
        val extensions = remember {
          RcPlayerExtensions(RcTimeSeriesPlayerExtension(RcTimeSeriesStore()))
        }
        RcComposePlayer(bytes, extensions, Modifier.fillMaxSize())
      }
      waitForIdle()
    }
  }

  test("a player without the extension shows the rest of the card") {
    val bytes = runBlocking { document { RoomCard() } }
    runSkikoComposeUiTest(Size(720f, 480f), Density(2f)) {
      setContent { RcComposePlayer(bytes, RcPlayerExtensions.None, Modifier.fillMaxSize()) }
      waitForIdle()
      assertTrue("Living room" in texts() && "Target" in texts(), "${texts()}")
      evidence("none")
    }
  }
}

/** 14:00 on 28 December 2026, in UTC. */
internal val NOW = Instant.parse("2026-12-28T14:00:00Z").toEpochMilli()

private fun roomStore() =
  RcTimeSeriesStore().also {
    it.replace(TEMPERATURE, day(NOW - DAY))
    it.replace(TARGET, targets(NOW - DAY))
  }

internal fun clock(now: () -> Long) =
  object : RcTimeSource {
    override fun currentTimeMillis() = now()

    override fun snapshot(epochMillis: Long): RcTimeSnapshot {
      val time = Instant.ofEpochMilli(epochMillis).atOffset(ZoneOffset.UTC)
      return RcTimeSnapshot(
        epochMillis,
        time.year,
        time.monthValue,
        time.dayOfMonth,
        time.dayOfYear,
        time.hour,
        time.minute,
        time.second,
        time.dayOfWeek.value,
      )
    }
  }

private fun playing(
  store: RcTimeSeriesStore,
  content: @Composable @RemoteComposable () -> Unit,
  clock: RcTimeSource = clock { NOW },
  block: SkikoComposeUiTest.() -> Unit,
) {
  val bytes = runBlocking { document(content) }
  runSkikoComposeUiTest(Size(720f, 480f), Density(2f)) {
    setContent {
      val extensions = remember { RcPlayerExtensions(RcTimeSeriesPlayerExtension(store, clock)) }
      CompositionLocalProvider(LocalRcTimeSource provides clock) {
        RcComposePlayer(bytes, extensions, Modifier.fillMaxSize())
      }
    }
    waitForIdle()
    block()
  }
}

/** Drags a finger over the graph to the place [to] of its width. */
internal fun SkikoComposeUiTest.drag(to: Float) {
  onRoot().performTouchInput {
    down(Offset(LEFT + WIDTH * 0.2f, 200f))
    for (step in 1..4) moveTo(Offset(LEFT + WIDTH * (0.2f + (to - 0.2f) * step / 4), 200f))
    up()
  }
  waitForIdle()
}

private const val LEFT = 32f
private const val WIDTH = 720f - 2 * LEFT

private fun PixelMap.isColor(x: Int, y: Int, argb: Int): Boolean {
  val (a, b) = this[x, y] to Color(argb)
  return abs(a.red - b.red) < 0.02f &&
    abs(a.green - b.green) < 0.02f &&
    abs(a.blue - b.blue) < 0.02f
}

private fun PixelMap.hasInColumn(x: Int, argb: Int) = (0..<height).any { isColor(x, it, argb) }

/** How many columns of the graph, between two places of its width, have [argb] in them. */
private fun PixelMap.columnsOf(argb: Int, places: ClosedFloatingPointRange<Float>): Int =
  ((LEFT + places.start * WIDTH).toInt()..(LEFT + places.endInclusive * WIDTH).toInt()).count {
    hasInColumn(it, argb)
  }

private fun PixelMap.topOf(argb: Int): Int =
  (0..<height).first { y -> (0..<width).any { isColor(it, y, argb) } }

private fun PixelMap.barsOf(argb: Int): Int =
  (1..<width).count { hasInColumn(it, argb) && !hasInColumn(it - 1, argb) }

internal fun SkikoComposeUiTest.texts(): List<String> =
  onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.Text), useUnmergedTree = true)
    .fetchSemanticsNodes()
    .map { node -> node.config[SemanticsProperties.Text].joinToString("") }
    .filterNot { it.isEmpty() }

internal fun SkikoComposeUiTest.evidence(name: String) {
  val directory = File(System.getProperty("rc.time.series.renders") ?: return)
  val image = Image.makeFromBitmap(captureToImage().asSkiaBitmap())
  directory.mkdirs()
  directory
    .resolve("$name.png")
    .writeBytes(checkNotNull(image.encodeToData(EncodedImageFormat.PNG)).bytes)
}
