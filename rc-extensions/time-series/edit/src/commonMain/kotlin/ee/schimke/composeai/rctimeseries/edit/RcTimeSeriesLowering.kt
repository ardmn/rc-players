package ee.schimke.composeai.rctimeseries.edit

import ee.schimke.composeai.rclowering.RcExtensionLowering
import ee.schimke.composeai.rclowering.RcFloats
import ee.schimke.composeai.rclowering.RcInt
import ee.schimke.composeai.rclowering.RcLoweringNote.Change
import ee.schimke.composeai.rclowering.RcLoweringScope
import ee.schimke.composeai.rclowering.plus
import ee.schimke.composeai.rclowering.rc
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLookup
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rctimeseries.ExperimentalRcTimeSeries
import ee.schimke.composeai.rctimeseries.RcDrawTimeBand
import ee.schimke.composeai.rctimeseries.RcDrawTimeSeries
import ee.schimke.composeai.rctimeseries.RcTimeBuckets
import ee.schimke.composeai.rctimeseries.RcTimeDrawing
import ee.schimke.composeai.rctimeseries.RcTimeEnd
import ee.schimke.composeai.rctimeseries.RcTimeFormat
import ee.schimke.composeai.rctimeseries.RcTimeFrame
import ee.schimke.composeai.rctimeseries.RcTimePoints
import ee.schimke.composeai.rctimeseries.RcTimeRead
import ee.schimke.composeai.rctimeseries.RcTimeReadings
import ee.schimke.composeai.rctimeseries.RcTimeScale
import ee.schimke.composeai.rctimeseries.RcTimeSeries
import ee.schimke.composeai.rctimeseries.RcTimeSeriesExtension
import ee.schimke.composeai.rctimeseries.RcTimeSeriesOperation
import ee.schimke.composeai.rctimeseries.RcTimeText
import ee.schimke.composeai.rctimeseries.RcTimeValue
import ee.schimke.composeai.rctimeseries.bucketStart
import ee.schimke.composeai.rctimeseries.bucketed
import kotlin.time.Clock
import kotlin.time.Instant
import kotlinx.datetime.LocalDateTime
import kotlinx.datetime.TimeZone
import kotlinx.datetime.number
import kotlinx.datetime.offsetAt
import kotlinx.datetime.toLocalDateTime

/**
 * Draws graphs with built-in operations: a picture, at any size, of [readings] by the name of their
 * series, or of those the document starts with where there are none here, as they are at [now] in
 * [zone]. Lower the document again for later ones.
 *
 * A graph keeps the detail of one [columns] pixels wide, and what a finger on it reads moves in as
 * many steps. A line, area or band too long for one path to hold has less detail.
 */
@ExperimentalRcTimeSeries
public class RcTimeSeriesLowering(
  private val readings: Map<String, RcTimePoints> = emptyMap(),
  private val now: Instant = Clock.System.now(),
  private val zone: TimeZone = TimeZone.currentSystemDefault(),
  private val columns: Int = 200,
) : RcExtensionLowering {
  init {
    require(columns in 2..MAX_COLUMNS) { "$columns columns are not in 2 to $MAX_COLUMNS" }
  }

  override val extension: RcWireExtension
    get() = RcTimeSeriesExtension

  override fun lower(operation: RcExtensionOperation, scope: RcLoweringScope) {
    val graphs = Graphs(scope)
    when (operation as RcTimeSeriesOperation) {
      // They are part of what is drawn and read, which is worked out here.
      is RcTimeSeries,
      is RcTimeBuckets,
      is RcTimeScale -> scope.note(Change.Fixed, "a graph is of the readings there are now")
      is RcDrawTimeSeries -> draw(operation as RcDrawTimeSeries, graphs, scope)
      is RcDrawTimeBand -> {
        val band = operation as RcDrawTimeBand
        val frame = graphs.frame(band.scaleId) ?: return
        LoweredGraph(scope, frame, columns)
          .band(graphs.readings(band.lowId), graphs.readings(band.highId))
      }
      is RcTimeValue -> value(operation as RcTimeValue, graphs, scope)
      is RcTimeText -> text(operation as RcTimeText, graphs, scope)
    }
  }

  private fun draw(operation: RcDrawTimeSeries, graphs: Graphs, scope: RcLoweringScope) {
    val graph = LoweredGraph(scope, graphs.frame(operation.scaleId) ?: return, columns)
    val series = graphs.readings(operation.seriesId)
    when (operation.drawing) {
      RcTimeDrawing.Line -> graph.line(series, operation.size)
      RcTimeDrawing.Area -> graph.area(series, fades = false)
      RcTimeDrawing.FadingArea -> graph.area(series, fades = true)
      RcTimeDrawing.Bars -> graph.bars(series, operation.size)
    }
  }

  private fun value(operation: RcTimeValue, graphs: Graphs, scope: RcLoweringScope) {
    val frame = graphs.frame(operation.scaleId)
    val series = graphs.readings(operation.seriesId)
    fun read(position: Float): Long? {
      if (frame == null) return null
      val time = frame.time(position)
      val index = series.nearest(time, frame.start, frame.end)
      if (index < 0) return null
      return when (operation.read) {
        RcTimeRead.Present -> 1
        RcTimeRead.EpochSecond -> series.points.time(index).floorDiv(1000L)
        else -> null
      }
    }
    fun readFloat(position: Float): Float {
      if (frame == null) return 0f
      if (operation.read == RcTimeRead.Low) return frame.low
      if (operation.read == RcTimeRead.High) return frame.high
      val time = frame.time(position)
      val index = series.nearest(time, frame.start, frame.end)
      if (index < 0) return 0f
      val value = series.points.value(index)
      return when (operation.read) {
        RcTimeRead.X -> {
          val at = if (series.holds) time else series.points.time(index) + series.bucketMillis / 2
          frame.x(at).coerceIn(0f, 1f)
        }
        RcTimeRead.Y -> frame.y(value)
        else -> value
      }
    }
    val always = scope.constantFloat(operation.position)
    if (operation.read.isInteger) {
      if (always != null) return scope.emitInt(operation.id, (read(always) ?: 0).toInt().rc())
      // A float in a list has no room for all the seconds since 1970: it is from the first here.
      val all = steps().map(::read)
      val first = all.filterNotNull().minOrNull()?.takeIf { it > 1 } ?: 0
      val list = scope.numbers(all.map { ((it ?: -1) - if (it == null) -1 else first).toFloat() })
      val at = scope.newId()
      scope.emitFloat(
        at,
        listOf(RcFloats.value(list)) + step(operation.position) + RcFloats.ELEMENT,
      )
      if (first == 0L) return scope.emitInt(operation.id, RcInt.Variable(at) + 0)
      val present = scope.numbers(all.map { if (it == null) 0f else 1f })
      val there = scope.newId()
      scope.emitFloat(
        there,
        listOf(RcFloats.value(present)) + step(operation.position) + RcFloats.ELEMENT,
      )
      val seconds = RcInt.Variable(at) + first.toInt()
      return scope.emitInt(
        operation.id,
        ee.schimke.composeai.rclowering.ifPositive(RcInt.Variable(there), seconds, 0.rc()),
      )
    }
    val values = if (always != null) listOf(readFloat(always)) else steps().map(::readFloat)
    if (values.distinct().size == 1) {
      return scope.emit(RcFloatConstant(operation.id, RcFloatWord.literal(values.first())))
    }
    noteSteps(scope)
    val list = RcFloats.value(scope.numbers(values))
    scope.emitFloat(operation.id, listOf(list) + step(operation.position) + RcFloats.ELEMENT)
  }

  private fun text(operation: RcTimeText, graphs: Graphs, scope: RcLoweringScope) {
    val frame = graphs.frame(operation.scaleId)
    val series = graphs.readings(operation.seriesId)
    fun read(position: Float): String {
      if (frame == null) return ""
      val time = frame.time(position)
      if (operation.seriesId == RcTimeValue.NoSeries) return time.text(operation.format)
      val index = series.nearest(time, frame.start, frame.end)
      return if (index < 0) "" else series.points.time(index).text(operation.format)
    }
    val always = scope.constantFloat(operation.position)
    val texts = if (always != null) listOf(read(always)) else steps().map(::read)
    if (texts.distinct().size == 1) return scope.emit(RcTextData(operation.id, texts.first()))
    noteSteps(scope)
    val at = scope.newId()
    scope.emitFloat(at, step(operation.position))
    scope.emit(RcTextLookup(operation.id, scope.texts(texts), RcFloats.value(at)))
  }

  private fun noteSteps(scope: RcLoweringScope) =
    scope.note(Change.Approximate, "what is read along a graph moves in $columns steps")

  /** The places along a graph that are read, from its left to its right. */
  private fun steps(): List<Float> = List(columns + 1) { it.toFloat() / columns }

  /** Which of [steps] is nearest to [position]. */
  private fun step(position: RcFloatWord): List<RcFloatWord> =
    listOf(
      position,
      RcFloats.literal(0f),
      RcFloats.MAX,
      RcFloats.literal(1f),
      RcFloats.MIN,
      RcFloats.literal(columns.toFloat()),
      RcFloats.MULTIPLY,
      RcFloats.ROUND,
    )

  private fun Long.text(format: RcTimeFormat): String {
    val time = Instant.fromEpochMilliseconds(this).toLocalDateTime(zone)
    val clock = "${two(time.hour)}:${two(time.minute)}"
    val date = time.date()
    return when (format) {
      RcTimeFormat.HourMinute -> clock
      RcTimeFormat.Date -> date
      RcTimeFormat.DateTime -> "$date $clock"
    }
  }

  private fun LocalDateTime.date() = "$year-${two(month.number)}-${two(day)}"

  private fun two(value: Int) = value.toString().padStart(2, '0')

  /** The series and the scales of a document, with its readings in them. */
  private inner class Graphs(private val scope: RcLoweringScope) {
    /** The declarations of [scope]'s document. What is asked for twice is worked out twice. */
    private inline fun <reified T> declaration(isIt: (T) -> Boolean): T? =
      scope.document.operations.firstNotNullOfOrNull { (it as? T)?.takeIf(isIt) }

    fun readings(id: Int, nested: Int = 0): RcTimeReadings {
      declaration<RcTimeSeries> { it.id == id }
        ?.let {
          return RcTimeReadings(readings[it.name] ?: it.initial, it.gapMillis, it.holds)
        }
      val buckets = declaration<RcTimeBuckets> { it.id == id }
      if (buckets == null || nested == MAX_NESTED) return RcTimeReadings(RcTimePoints.Empty)
      val source = readings(buckets.seriesId, nested + 1)
      return source.bucketed(buckets.bucketMillis, buckets.aggregate, offset(source.end ?: 0))
    }

    /** What the graph of [scaleId] covers, as the player works it out. */
    fun frame(scaleId: Int): RcTimeFrame? {
      val scale = declaration<RcTimeScale> { it.id == scaleId } ?: return null
      val series = scale.seriesIds.map { readings(it) }
      val time = now.toEpochMilliseconds().takeIf { scale.end == RcTimeEnd.Now }
      val first = series.filter { it.points.size > 0 }.minOfOrNull { it.points.time(0) }
      var end = time ?: series.mapNotNull { it.end }.maxOrNull() ?: 0
      val bucket = series.maxOfOrNull { it.bucketMillis } ?: 0
      if (bucket > 0 && time != null) end = bucketStart(end, bucket, offset(end)) + bucket
      val start = if (scale.durationMillis > 0) end - scale.durationMillis else first ?: (end - 1)
      return RcTimeFrame.fit(
        series,
        start,
        end,
        bound(scale.low),
        bound(scale.high),
        scale.includesZero,
      )
    }

    private fun bound(word: RcFloatWord?): Float? {
      if (word == null) return null
      val value = scope.constantFloat(word)
      if (value == null) {
        scope.note(Change.Approximate, "a bound that can change is worked out from the readings")
      }
      return value?.takeIf { it.isFinite() }
    }

    private fun offset(time: Long): Long =
      zone.offsetAt(Instant.fromEpochMilliseconds(time)).totalSeconds * 1000L
  }

  private companion object {
    /** How many buckets may be of each other, as in the player. */
    const val MAX_NESTED = 16

    /**
     * More detail than a path of 20,000 words has room for, and well within a list's 2,000 values.
     */
    const val MAX_COLUMNS = 900
  }
}
