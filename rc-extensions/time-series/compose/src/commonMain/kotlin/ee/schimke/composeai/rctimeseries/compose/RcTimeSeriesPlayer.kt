package ee.schimke.composeai.rctimeseries.compose

import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import ee.schimke.composeai.rcplayer.compose.RcExtensionConnection
import ee.schimke.composeai.rcplayer.compose.RcExtensionDrawScope
import ee.schimke.composeai.rcplayer.compose.RcExtensionSession
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.runtime.RcExtensionValues
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.RcTimeSnapshot
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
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
import ee.schimke.composeai.rctimeseries.RcTimeRun
import ee.schimke.composeai.rctimeseries.RcTimeScale
import ee.schimke.composeai.rctimeseries.RcTimeSeries
import ee.schimke.composeai.rctimeseries.RcTimeSeriesExtension
import ee.schimke.composeai.rctimeseries.RcTimeSeriesMessage
import ee.schimke.composeai.rctimeseries.RcTimeText
import ee.schimke.composeai.rctimeseries.RcTimeValue
import ee.schimke.composeai.rctimeseries.bandRuns
import ee.schimke.composeai.rctimeseries.bucketStart
import ee.schimke.composeai.rctimeseries.bucketed
import ee.schimke.composeai.rctimeseries.runs
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

/**
 * The player's half of time series, over the readings in [store]: pass it to a player among its
 * `RcPlayerExtensions`. Over a stream it adds to [store] what the creator's `RcTimeSeriesFeeds`
 * sends. [timeSource] says which time zone buckets and texts are in; give a player of a fixed time
 * the same one.
 */
@ExperimentalRcTimeSeries
public class RcTimeSeriesPlayerExtension(
  private val store: RcTimeSeriesStore = RcTimeSeriesStore(),
  private val timeSource: RcTimeSource = RcTimeSource.System,
) : RcPlayerExtension {
  override val wire: RcWireExtension
    get() = RcTimeSeriesExtension

  override fun createSession(document: RcDocument, state: RcPlayerState): RcExtensionSession =
    TimeSeriesSession(document, store, timeSource)

  override fun connect(send: (payload: ByteArray) -> Unit): RcExtensionConnection {
    send(RcTimeSeriesMessage.Held(store.revisions).encode())
    return object : RcExtensionConnection {
      override fun receive(payload: ByteArray) {
        val readings =
          RcTimeSeriesMessage.decode(payload) as? RcTimeSeriesMessage.Readings ?: return
        if (!store.apply(readings)) {
          // Without the one that doesn't fit, which is then sent whole.
          val held = store.revisions - readings.series
          send(RcTimeSeriesMessage.Held(held).encode())
        }
      }
    }
  }
}

private class TimeSeriesSession(
  document: RcDocument,
  private val store: RcTimeSeriesStore,
  private val timeSource: RcTimeSource,
) : RcExtensionSession {
  private class Made<K, V>(val from: K, val value: V)

  /** What a frame was worked out from: the same instances, and the same time. */
  private data class FrameInputs(
    val scale: RcTimeScale,
    val series: List<RcTimeReadings>,
    val now: Long?,
    val low: Float?,
    val high: Float?,
  )

  private val declarations = HashMap<Int, RcExtensionOperation>()
  private val readings = HashMap<Int, Made<List<Any>, RcTimeReadings>>()

  /** The buckets whose source is being worked out. */
  private val resolving = HashSet<Int>()
  private val frames = HashMap<Int, Made<FrameInputs, RcTimeFrame>>()

  init {
    // A text may be laid out ahead of the graph whose series it reads.
    document.operations.forEach { if (it is RcExtensionOperation) declare(it) }
  }

  private fun declare(operation: RcExtensionOperation) {
    when (operation) {
      is RcTimeSeries -> declarations[operation.id] = operation
      is RcTimeBuckets -> declarations[operation.id] = operation
      is RcTimeScale -> declarations[operation.id] = operation
    }
  }

  override fun evaluate(operation: RcExtensionOperation, values: RcExtensionValues) {
    when (operation) {
      is RcTimeValue -> value(operation, values)
      is RcTimeText -> values.setText(operation.id, text(operation, values.state))
      // Those of a container's copies are in no document.
      else -> declare(operation)
    }
  }

  private fun offsetMillis(time: Long) = timeSource.snapshot(time).offsetSeconds * 1000L

  /** The series [id] as it is now; the same instance while nothing about it changed. */
  private fun readings(id: Int): RcTimeReadings =
    when (val declaration = declarations[id]) {
      is RcTimeSeries -> {
        made(id, listOf(declaration, Same(store.version(declaration.name)))) {
          RcTimeReadings(store.points(declaration), declaration.gapMillis, declaration.holds)
        }
      }
      is RcTimeBuckets -> {
        val source = source(declaration)
        val offset = offsetMillis(source.end ?: 0)
        made(id, listOf(declaration, Same(source), offset)) {
          source.bucketed(declaration.bucketMillis, declaration.aggregate, offset)
        }
      }
      else -> None
    }

  /** What [buckets] are of; nothing where a document's buckets are of each other. */
  private fun source(buckets: RcTimeBuckets): RcTimeReadings {
    if (resolving.size == MAX_NESTED || !resolving.add(buckets.id)) return None
    try {
      return readings(buckets.seriesId)
    } finally {
      resolving.remove(buckets.id)
    }
  }

  private inline fun made(id: Int, from: List<Any>, make: () -> RcTimeReadings): RcTimeReadings {
    val last = readings[id]
    if (last != null && last.from == from) return last.value
    return make().also { readings[id] = Made(from, it) }
  }

  /** What the graph of [scaleId] covers now; null when there is no such scale. */
  private fun frame(scaleId: Int, state: RcPlayerState): RcTimeFrame? {
    val scale = declarations[scaleId] as? RcTimeScale ?: return null
    val series = scale.seriesIds.map(::readings)
    val first = series.filter { it.points.size > 0 }.minOfOrNull { it.points.time(0) }
    val now =
      if (scale.end == RcTimeEnd.Latest) null
      else now(state, scale.durationMillis.takeIf { it > 0 } ?: first?.let(state::since) ?: 0)
    val inputs =
      FrameInputs(scale, series, now, scale.low?.let(state::given), scale.high?.let(state::given))
    val last = frames[scaleId]
    if (last != null && last.from == inputs) return last.value
    var end = now ?: series.mapNotNull { it.end }.maxOrNull() ?: 0
    // The bucket it is in is shown whole.
    series
      .maxOfOrNull { it.bucketMillis }
      ?.takeIf { it > 0 && now != null }
      ?.let {
        end = bucketStart(end, it, offsetMillis(end)) + it
      }
    val start = if (scale.durationMillis > 0) end - scale.durationMillis else first ?: end - 1
    val frame = RcTimeFrame.fit(series, start, end, inputs.low, inputs.high, scale.includesZero)
    frames[scaleId] = Made(inputs, frame)
    return frame
  }

  /** The player's time, to the second or the minute: whichever moves a graph of [length]. */
  private fun now(state: RcPlayerState, length: Long): Long {
    val step = if (length < SECONDS_UP_TO) 1000L else 60_000L
    // Resolved as a document's own reads are, so that the player draws again when it changes.
    val clock = if (step == 1000L) RcSystemVariables.EPOCH_SECOND else RcSystemVariables.TIME_IN_MIN
    state.resolve(RcFloatWord(QUIET_NAN or clock))
    return state.frameWallClockMillis.floorDiv(step) * step
  }

  private fun value(operation: RcTimeValue, values: RcExtensionValues) {
    val frame = frame(operation.scaleId, values.state)
    if (operation.read == RcTimeRead.Low || operation.read == RcTimeRead.High) {
      val bound = if (operation.read == RcTimeRead.Low) frame?.low else frame?.high
      values.setFloat(operation.id, bound ?: 0f)
      return
    }
    val series = readings(operation.seriesId)
    val time = frame?.time(values.state.resolve(operation.position))
    val index = if (time == null) -1 else series.nearest(time, frame.start, frame.end)
    if (frame == null || index < 0) {
      if (operation.read.isInteger) values.setInteger(operation.id, 0)
      else values.setFloat(operation.id, 0f)
      return
    }
    val points = series.points
    when (operation.read) {
      RcTimeRead.Value -> values.setFloat(operation.id, points.value(index))
      RcTimeRead.X -> {
        // Of a value that holds, the time asked for is as good as when it was set.
        val at =
          if (series.holds) checkNotNull(time) else points.time(index) + series.bucketMillis / 2
        values.setFloat(operation.id, frame.x(at).coerceIn(0f, 1f))
      }
      RcTimeRead.Y -> values.setFloat(operation.id, frame.y(points.value(index)))
      RcTimeRead.Present -> values.setInteger(operation.id, 1)
      RcTimeRead.EpochSecond ->
        values.setInteger(operation.id, points.time(index).floorDiv(1000L).toInt())
      RcTimeRead.Low,
      RcTimeRead.High -> Unit
    }
  }

  private fun text(operation: RcTimeText, state: RcPlayerState): String {
    val frame = frame(operation.scaleId, state) ?: return ""
    val position = frame.time(state.resolve(operation.position))
    val time =
      if (operation.seriesId == RcTimeValue.NoSeries) position
      else {
        val series = readings(operation.seriesId)
        val index = series.nearest(position, frame.start, frame.end)
        if (index < 0) return ""
        series.points.time(index)
      }
    return timeSource.snapshot(time).text(operation.format)
  }

  override fun draw(operation: RcExtensionOperation, scope: RcExtensionDrawScope) {
    val size = scope.size
    if (!(size.width > 0 && size.height > 0)) return
    val columns = ceil(max(size.width, scope.drawScope.size.width)).toInt()
    when (operation) {
      is RcDrawTimeSeries -> {
        val frame = frame(operation.scaleId, scope.state) ?: return
        val series = readings(operation.seriesId)
        val measure =
          scope.state.resolve(operation.size).let { if (it.isFinite()) max(it, 0f) else 0f }
        with(Graph(frame, size, Color(scope.paintColor))) {
          when (operation.drawing) {
            RcTimeDrawing.Line -> scope.drawScope.line(series.runs(frame, columns), measure)
            RcTimeDrawing.Area -> scope.drawScope.area(series.runs(frame, columns), fades = false)
            RcTimeDrawing.FadingArea ->
              scope.drawScope.area(series.runs(frame, columns), fades = true)
            RcTimeDrawing.Bars -> scope.drawScope.bars(series, measure)
          }
        }
      }
      is RcDrawTimeBand -> {
        val frame = frame(operation.scaleId, scope.state) ?: return
        val bands = bandRuns(readings(operation.lowId), readings(operation.highId), frame, columns)
        with(Graph(frame, size, Color(scope.paintColor))) { scope.drawScope.band(bands) }
      }
    }
  }

  /** Equal to another of the same instance only: no need to compare all its readings. */
  private class Same(private val of: Any?) {
    override fun equals(other: Any?) = other is Same && other.of === of

    override fun hashCode() = 0
  }

  private companion object {
    val None = RcTimeReadings(RcTimePoints.Empty)

    /** How many buckets may be of each other, such as days of hours. */
    const val MAX_NESTED = 16

    /** With an id in its low bits, a word that names a value. */
    const val QUIET_NAN = 0x7fc00000

    /** A graph of this long moves a pixel in some seconds; a longer one takes about a minute. */
    const val SECONDS_UP_TO = 3 * 3_600_000L
  }
}

private fun RcPlayerState.since(time: Long): Long = max(frameWallClockMillis - time, 1L)

/** A bound the document gives; null, so worked out, while it has no value. */
private fun RcPlayerState.given(word: RcFloatWord): Float? = resolve(word).takeIf { it.isFinite() }

private fun RcTimeSnapshot.text(format: RcTimeFormat): String {
  val time = "${two(hour)}:${two(minute)}"
  val date = "$year-${two(month)}-${two(dayOfMonth)}"
  return when (format) {
    RcTimeFormat.HourMinute -> time
    RcTimeFormat.Date -> date
    RcTimeFormat.DateTime -> "$date $time"
  }
}

private fun two(value: Int) = value.toString().padStart(2, '0')

/** Draws in [frame], over [size] in one [color]. */
private class Graph(
  private val frame: RcTimeFrame,
  private val size: Size,
  private val color: Color,
) {
  private fun x(run: RcTimeRun, index: Int) = run.x(index) * size.width

  private fun y(value: Float) = frame.y(value) * size.height

  /** Where areas and bars start: at 0, or the nearest to it there is. */
  private val base = y(0f.coerceIn(frame.low, frame.high))

  fun DrawScope.line(runs: List<RcTimeRun>, width: Float) {
    // A line on the edge of the graph keeps all its width; one that goes on beyond it is cut.
    clipRect(0f, -width, size.width, size.height + width) {
      val path = Path()
      for (run in runs) {
        if (run.size == 1) {
          drawCircle(color, width, Offset(x(run, 0), y(run.value(0))))
        } else path.trace(run, first = true)
      }
      drawPath(path, color, style = Stroke(width, cap = StrokeCap.Round, join = StrokeJoin.Round))
    }
  }

  fun DrawScope.area(runs: List<RcTimeRun>, fades: Boolean) {
    val path = Path()
    for (run in runs) {
      path.moveTo(x(run, 0), base)
      path.trace(run, first = false)
      path.lineTo(x(run, run.size - 1), base)
      path.close()
    }
    clipRect(0f, 0f, size.width, size.height) {
      if (fades) {
        val brush = Brush.verticalGradient(listOf(color, color.copy(alpha = 0f)), 0f, size.height)
        drawPath(path, brush)
      } else drawPath(path, color)
    }
  }

  fun DrawScope.band(bands: List<Pair<RcTimeRun, RcTimeRun>>) {
    val path = Path()
    for ((low, high) in bands) {
      path.trace(high, first = true)
      for (i in low.size - 1 downTo 0) path.lineTo(x(low, i), y(low.value(i)))
      path.close()
    }
    clipRect(0f, 0f, size.width, size.height) { drawPath(path, color) }
  }

  fun DrawScope.bars(series: RcTimeReadings, measure: Float) {
    val points = series.points
    val path = Path()
    for (i in 0..<points.size) {
      val value = points.value(i)
      if (value.isNaN()) continue
      var left = frame.x(points.time(i)) * size.width
      var right = frame.x(points.time(i) + series.bucketMillis) * size.width
      if (right < 0 || left > size.width) continue
      if (series.bucketMillis > 0) {
        // Bars too narrow to have space between them fill what there is.
        val space = min(measure, (right - left) / 2)
        left += space / 2
        right -= space / 2
      } else {
        left -= measure / 2
        right += measure / 2
      }
      val end = y(value)
      val round = CornerRadius(min((right - left) / 4, abs(end - base)))
      val flat = CornerRadius.Zero
      val up = end <= base
      path.addRoundRect(
        RoundRect(
          Rect(left, min(end, base), right, max(end, base)),
          topLeft = if (up) round else flat,
          topRight = if (up) round else flat,
          bottomRight = if (up) flat else round,
          bottomLeft = if (up) flat else round,
        ),
      )
    }
    clipRect(0f, 0f, size.width, size.height) { drawPath(path, color) }
  }

  private fun Path.trace(run: RcTimeRun, first: Boolean) {
    for (i in 0..<run.size) {
      if (i == 0 && first) moveTo(x(run, i), y(run.value(i)))
      else lineTo(x(run, i), y(run.value(i)))
    }
  }
}
