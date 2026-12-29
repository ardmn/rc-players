@file:OptIn(ExperimentalTestApi::class)

package ee.schimke.composeai.rctimeseries.sample

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PixelMap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.v2.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxWidth
import ee.schimke.composeai.rccreation.compose.modifier.height
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rememberNamedRemoteColor
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rclowering.lowerExtensions
import ee.schimke.composeai.rcplayer.compose.LocalRcTimeSource
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcplayer.edit.RcTargetProfiles
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcPathData
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rctimeseries.RcTimeAggregate
import ee.schimke.composeai.rctimeseries.RcTimePoints
import ee.schimke.composeai.rctimeseries.RcTimeSeriesExtension
import ee.schimke.composeai.rctimeseries.compose.RcTimeSeriesPlayerExtension
import ee.schimke.composeai.rctimeseries.compose.RcTimeSeriesStore
import ee.schimke.composeai.rctimeseries.creation.drawTimeArea
import ee.schimke.composeai.rctimeseries.creation.drawTimeBand
import ee.schimke.composeai.rctimeseries.creation.drawTimeBars
import ee.schimke.composeai.rctimeseries.creation.drawTimeLine
import ee.schimke.composeai.rctimeseries.creation.rememberBuckets
import ee.schimke.composeai.rctimeseries.creation.rememberTimeScale
import ee.schimke.composeai.rctimeseries.creation.rememberTimeSeries
import ee.schimke.composeai.rctimeseries.edit.RcTimeSeriesLowering
import java.io.File
import kotlin.math.sin
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Instant
import kotlinx.coroutines.runBlocking
import kotlinx.datetime.TimeZone

private class Card(
  val name: String,
  val readings: Map<String, RcTimePoints>,
  val content: @Composable @RemoteComposable () -> Unit,
)

/** The sample's cards lowered to built-in operations, beside what the extension draws of them. */
val LoweredCardTest by testSuite {
  val room = mapOf(TEMPERATURE to day(NOW - DAY), TARGET to targets(NOW - DAY))
  val cards =
    listOf(
      Card("room", room) { RoomCard() },
      Card("week", mapOf(ENERGY to energy(NOW - 14 * HOUR - 6 * DAY, days = 7))) { WeekCard() },
      Card("range", mapOf(TEMPERATURE to day(NOW - DAY - 5 * MINUTE))) { RangeCard() },
      Card("power", mapOf(POWER to power())) { PowerCard() },
    )
  for (card in cards) {
    // A finger on the graph, then one in the gap that the sensor was off for.
    for (finger in listOf(null, 0.75f, 0.44f).take(if (card.name == "room") 3 else 1)) {
      test("the lowered ${card.name} card is as the extension draws it, with a finger at $finger") {
        val document = extended(card.content)
        val lowered = document.lowered(card, columns = GRAPH)
        val (texts, expected) = shown(document, card, finger)
        val (loweredTexts, actual) = shown(lowered, card = null, finger, "${card.name}-$finger")
        assertEquals(texts, loweredTexts)
        val different = expected.differentFrom(actual)
        assertTrue(different < 60, "$different pixels differ")
      }
    }
    test("a plain player reads the lowered ${card.name} card, and one of API 36's widgets too") {
      val lowered = extended(card.content).lowered(card, columns = 200)
      val read = RcDocumentCodec.decode(RcDocumentCodec.encode(lowered))
      assertEquals(lowered.operations.size, read.operations.size)
      val loweredOpcodes = lowered.operations.map { it.opcode }.toSet()
      // The rest of a card has operations of its own that an old player lacks, such as core text.
      val plain = extended(card.content).operations.map { it.opcode }.toSet()
      val added = loweredOpcodes - plain
      assertEquals(emptySet(), added - RcTargetProfiles.WIDGETS_V6.supportedOpcodes)
    }
  }

  // With an operation or more for each, a player would stop drawing after 20,000.
  for (marks in Marks.entries) {
    test("thousands of $marks are all drawn") {
      val readings = dense(everyGap = if (marks == Marks.Dots) 2 else null) { wave(it) }
      val card = Card("$marks", mapOf(POWER to readings)) { MarksCard(marks) }
      val document = extended(card.content)
      val lowered = document.lowered(card, columns = 900)
      val (_, expected) = shown(document, card, finger = null)
      val (_, actual) = shown(lowered, card = null, finger = null, "$marks")
      // As one shape, the edges of marks that overlap are lighter.
      val different = expected.differentFrom(actual, reach = 1)
      assertTrue(different < 60, "$different pixels differ")
    }
  }

  test("the bars of several graphs are drawn with fewer operations than a player stops after") {
    val step = DAY / 500
    val hours =
      RcTimePoints.of(LongArray(490) { NOW - DAY + (it + 1) * step }, FloatArray(490, ::wave))
    val card = Card("several", mapOf(POWER to hours)) { SeveralCard() }
    val document = extended(card.content)
    val lowered = document.lowered(card, columns = 900)
    val bars =
      lowered.operations.filterIsInstance<RcLoopOperation>().sumOf { it.until.value.toInt() }
    assertEquals(980, bars)
    val (_, expected) = shown(document, card, finger = null)
    val (_, actual) = shown(lowered, card = null, finger = null, "several")
    val different = expected.differentFrom(actual, reach = 1)
    assertTrue(different < 60, "$different pixels differ")
  }

  for ((what, everyGap) in mapOf("dense" to null, "scattered" to 4)) for (shape in
    GraphShape.entries) {
    test("$what readings that take more words than a path has are drawn as a $shape") {
      val low = dense(everyGap) { -5f + wave(it) }
      val high = dense(everyGap) { 5f + wave(it) }
      val card = Card(what, mapOf(LOW to low, HIGH to high)) { DenseCard(shape) }
      val document = extended(card.content)
      // The most columns there are.
      val lowered = document.lowered(card, columns = 900)
      val paths = lowered.operations.filterIsInstance<RcPathData>()
      assertTrue(paths.any { it.words.size > 10_000 })
      RcDocumentCodec.encode(lowered)
      val (_, expected) = shown(document, card, finger = null)
      val (_, actual) = shown(lowered, card = null, finger = null, "$what-$shape")
      // A path too long to write has fewer columns, so its edges move by up to a pixel.
      val different = expected.differentFrom(actual, reach = 1)
      assertTrue(different < 60, "$different pixels differ")
    }
  }
}

private enum class GraphShape {
  Band,
  Area,
  Line,
}

private const val LOW = "low"
private const val HIGH = "high"

/** 9,000 readings in a day, with nothing for the last of every [everyGap]. */
private fun dense(everyGap: Int?, value: (Int) -> Float): RcTimePoints =
  RcTimePoints.of(
    LongArray(9_000) { NOW - DAY + it * DAY / 9_000 },
    FloatArray(9_000) {
      if (everyGap != null && it % everyGap == everyGap - 1) Float.NaN else value(it)
    },
  )

/** A slow wave that also goes up and down a little from each reading to the next. */
private fun wave(reading: Int): Float = sin(reading / 900f) + reading % 7 * 0.002f

@Composable
@RemoteComposable
private fun DenseCard(shape: GraphShape) {
  val low = rememberTimeSeries(LOW, holds = true)
  val high = rememberTimeSeries(HIGH, holds = true)
  val scale = rememberTimeScale(low, high, includesZero = true)
  val paint = RemotePaint { color = RemoteColor(0xff287a3c.toInt()) }
  RemoteCanvas(RemoteModifier.fillMaxSize().background(RemoteColor(-1))) {
    when (shape) {
      GraphShape.Band -> drawTimeBand(scale, low, high, paint)
      GraphShape.Area -> drawTimeArea(scale, low, paint)
      GraphShape.Line -> drawTimeLine(scale, high, 2f.rf, paint)
    }
  }
}

private enum class Marks {
  Bars,
  Buckets,
  Dots,
}

@Composable
@RemoteComposable
private fun MarksCard(marks: Marks) {
  val power = rememberTimeSeries(POWER)
  val shown =
    if (marks == Marks.Buckets) rememberBuckets(power, 1.minutes, RcTimeAggregate.Mean) else power
  val scale = rememberTimeScale(shown, includesZero = true)
  val paint = RemotePaint { color = RemoteColor(0xff287a3c.toInt()) }
  RemoteCanvas(RemoteModifier.fillMaxSize().background(RemoteColor(-1))) {
    if (marks == Marks.Dots) drawTimeLine(scale, shown, 2f.rf, paint)
    else drawTimeBars(scale, shown, 2f.rf, paint)
  }
}

/** Four graphs that each have few enough bars to draw them apart. */
@Composable
@RemoteComposable
private fun SeveralCard() {
  val power = rememberTimeSeries(POWER)
  val scale = rememberTimeScale(power, includesZero = true)
  val paint = RemotePaint { color = RemoteColor(0xff287a3c.toInt()) }
  RemoteColumn(RemoteModifier.fillMaxSize().background(RemoteColor(-1))) {
    repeat(4) {
      RemoteCanvas(RemoteModifier.fillMaxWidth().height(50.rdp)) {
        drawTimeBars(scale, power, 1f.rf, paint)
      }
    }
  }
}

private const val POWER = "power"

/** What a house takes and, below 0, gives back, with a gap after the hour that stands alone. */
private fun power(): RcTimePoints {
  val hours = (0..<24).filter { it != 11 && it != 13 }
  return RcTimePoints.of(
    LongArray(hours.size) { NOW - DAY + hours[it] * HOUR },
    FloatArray(hours.size) { 2 * sin(hours[it] / 3f) - 0.5f },
  )
}

/** Graphs on both sides of 0, in a colour that the host sets. */
@Composable
@RemoteComposable
private fun PowerCard() {
  val power = rememberTimeSeries(POWER, gapAfter = 90.minutes)
  val scale = rememberTimeScale(power, includesZero = true)
  val colour = rememberNamedRemoteColor("theme.power", RemoteColor(0xff287a3c.toInt()))
  RemoteCanvas(RemoteModifier.fillMaxSize().background(RemoteColor(-1))) {
    drawTimeArea(scale, power, RemotePaint { color = colour }, fades = true)
    drawTimeBars(scale, power, 8f.rf, RemotePaint { color = colour })
    drawTimeLine(scale, power, 6f.rf, RemotePaint { color = RemoteColor(0xff202020.toInt()) })
  }
}

/** Keeps [bytes] beside the pictures, for another player to play. */
private fun keep(name: String, bytes: ByteArray) {
  val directory = File(System.getProperty("rc.time.series.renders") ?: return)
  directory.mkdirs()
  directory.resolve("$name.rc").writeBytes(bytes)
}

/** The width of the cards' graphs. */
private const val GRAPH = 656

private fun extended(content: @Composable @RemoteComposable () -> Unit): RcDocument =
  RcDocumentCodec.decode(
    runBlocking { document(content) },
    RcWireExtensions(RcTimeSeriesExtension),
  )

private fun RcDocument.lowered(card: Card, columns: Int): RcDocument =
  lowerExtensions(
      listOf(
        RcTimeSeriesLowering(
          card.readings,
          Instant.fromEpochMilliseconds(NOW),
          TimeZone.UTC,
          columns,
        ),
      ),
    )
    .document

/** The texts and the picture of [document], with the extension when there is a [card]. */
private fun shown(
  document: RcDocument,
  card: Card?,
  finger: Float?,
  evidence: String? = null,
): Pair<List<String>, PixelMap> {
  val clock = clock { NOW }
  val extensions =
    if (card == null) RcPlayerExtensions.None
    else {
      val store = RcTimeSeriesStore()
      card.readings.forEach { (name, points) -> store.replace(name, points) }
      RcPlayerExtensions(RcTimeSeriesPlayerExtension(store, clock))
    }
  val wire = if (card == null) RcWireExtensions.None else RcWireExtensions(RcTimeSeriesExtension)
  val bytes = RcDocumentCodec.encode(document, wire)
  var result: Pair<List<String>, PixelMap>? = null
  runSkikoComposeUiTest(Size(720f, 480f), Density(2f)) {
    setContent {
      CompositionLocalProvider(LocalRcTimeSource provides clock) {
        RcComposePlayer(bytes, extensions, Modifier.fillMaxSize())
      }
    }
    waitForIdle()
    if (finger != null) drag(finger)
    result = texts() to captureToImage().toPixelMap()
    if (evidence != null) {
      evidence("lowered-$evidence")
      keep("lowered-$evidence", bytes)
    }
  }
  return checkNotNull(result)
}

/**
 * How many pixels are clearly another colour, more than the edge of a line that is drawn twice,
 * than what [other] has there, or than all between what it has at most [reach] pixels away.
 */
private fun PixelMap.differentFrom(other: PixelMap, reach: Int = 0): Int =
  (0..<width).sumOf { x ->
    (0..<height).count { y ->
      val near =
        (x - reach..x + reach).flatMap { column ->
          (y - reach..y + reach).map { row ->
            other[column.coerceIn(0, width - 1), row.coerceIn(0, height - 1)]
          }
        }
      val color = this[x, y]
      listOf(Color::red, Color::green, Color::blue).any { part ->
        val least = near.minOf { part(it) }
        val most = near.maxOf { part(it) }
        part(color) !in least - 0.1f..most + 0.1f
      }
    }
  }
