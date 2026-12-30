package ee.schimke.composeai.rctimeseries

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

// The arithmetic of a graph, with no drawing in it: what any player of these operations works out.

/** A series as it is now: its [points], and how they are read ([RcTimeSeries]). */
@ExperimentalRcTimeSeries
public class RcTimeReadings(
  public val points: RcTimePoints,
  public val gapMillis: Long = 0,
  public val holds: Boolean = false,
  /** How long each of [points] lasts, when they are of [RcTimeBuckets]; else 0. */
  public val bucketMillis: Long = 0,
) {
  /** When the last of it ends; null when there is nothing. */
  public val end: Long?
    get() = if (points.size == 0) null else points.time(points.size - 1) + bucketMillis

  /** Whether the readings at [index] and the next are joined. */
  internal fun joinsNext(index: Int): Boolean =
    index + 1 < points.size &&
      !points.value(index).isNaN() &&
      !points.value(index + 1).isNaN() &&
      (gapMillis == 0L || points.time(index + 1) - points.time(index) <= gapMillis)

  /** When the value at [index] stops holding, for a series that [holds]. */
  internal fun heldUntil(index: Int): Long {
    val next = if (index + 1 < points.size) points.time(index + 1) else Long.MAX_VALUE
    return if (gapMillis == 0L) next else min(next, points.time(index) + gapMillis)
  }

  /** The value at [time], also between two readings; NaN in a gap and outside of them all. */
  public fun valueAt(time: Long): Float {
    val before = points.firstAfter(time) - 1
    if (before < 0) return Float.NaN
    val value = points.value(before)
    if (bucketMillis > 0) {
      return if (time < points.time(before) + bucketMillis) value else Float.NaN
    }
    if (holds) return if (time < heldUntil(before)) value else Float.NaN
    if (points.time(before) == time) return value
    if (!joinsNext(before)) return Float.NaN
    val span = (points.time(before + 1) - points.time(before)).toDouble()
    val part = (time - points.time(before)) / span
    return (value + (points.value(before + 1) - value) * part).toFloat()
  }

  /**
   * The index of the reading to show for [time], among those from [from] to [to]; -1 in a gap. It
   * is the nearest one, or for buckets and a series that [holds], the one whose time it is.
   */
  public fun nearest(time: Long, from: Long, to: Long): Int {
    val before = points.firstAfter(time) - 1
    if (bucketMillis > 0 || holds) {
      if (before < 0 || points.value(before).isNaN()) return -1
      val until = if (bucketMillis > 0) points.time(before) + bucketMillis else heldUntil(before)
      // The end of the graph is still the last bucket's.
      return if (time < until || time == until && time == to) before else -1
    }
    // There is no value from a NaN until the next reading, however near that one is.
    if (before >= 0 && points.value(before).isNaN()) return -1
    val near =
      listOf(before, before + 1)
        .filter { it in 0..<points.size && points.time(it) in from..to }
        .filterNot { points.value(it).isNaN() }
        .minByOrNull { abs(points.time(it) - time) } ?: return -1
    val far = gapMillis > 0 && abs(points.time(near) - time) > gapMillis / 2
    return if (far) -1 else near
  }
}

/** One value for each [bucketMillis] of these that has any; [offsetMillis] is local time's. */
@ExperimentalRcTimeSeries
public fun RcTimeReadings.bucketed(
  bucketMillis: Long,
  aggregate: RcTimeAggregate,
  offsetMillis: Long,
): RcTimeReadings {
  val times = ArrayList<Long>()
  val values = ArrayList<Float>()
  var index = 0
  while (index < points.size) {
    val start = bucketStart(points.time(index), bucketMillis, offsetMillis)
    var count = 0
    var sum = 0.0
    var low = Float.POSITIVE_INFINITY
    var high = Float.NEGATIVE_INFINITY
    var last = Float.NaN
    while (index < points.size && points.time(index) < start + bucketMillis) {
      val value = points.value(index++)
      if (value.isNaN()) continue
      count++
      sum += value
      low = min(low, value)
      high = max(high, value)
      last = value
    }
    if (count == 0) continue
    times += start
    values +=
      when (aggregate) {
        RcTimeAggregate.Mean -> (sum / count).toFloat()
        RcTimeAggregate.Min -> low
        RcTimeAggregate.Max -> high
        RcTimeAggregate.Sum -> sum.toFloat()
        RcTimeAggregate.Last -> last
      }
  }
  return RcTimeReadings(
    RcTimePoints.of(times.toLongArray(), values.toFloatArray()),
    gapMillis = bucketMillis,
    bucketMillis = bucketMillis,
  )
}

/** When the bucket that [time] is in starts. */
@ExperimentalRcTimeSeries
public fun bucketStart(time: Long, bucketMillis: Long, offsetMillis: Long): Long =
  (time + offsetMillis).floorDiv(bucketMillis) * bucketMillis - offsetMillis

/** What a graph covers: the times from [start] to [end] and the values from [low] to [high]. */
@ExperimentalRcTimeSeries
public data class RcTimeFrame(
  val start: Long,
  val end: Long,
  val low: Float,
  val high: Float,
) {
  /** Where [time] is, from 0 at the start to 1 at the end; outside of that beyond them. */
  public fun x(time: Long): Float = ((time - start).toDouble() / (end - start)).toFloat()

  /** Where [value] is, from 0 at the top to 1 at the bottom. */
  public fun y(value: Float): Float =
    ((high.toDouble() - value) / (high.toDouble() - low)).toFloat()

  /** The time at [position], which is kept within the graph. */
  public fun time(position: Float): Long =
    if (position.isNaN()) end
    else start + ((end - start) * position.toDouble().coerceIn(0.0, 1.0)).toLong()

  public companion object {
    /**
     * The frame from [start] to [end] with the bounds given, and the others from what [series] have
     * in that time.
     */
    public fun fit(
      series: List<RcTimeReadings>,
      start: Long,
      end: Long,
      low: Float? = null,
      high: Float? = null,
      includesZero: Boolean = false,
    ): RcTimeFrame {
      val until = max(end, start + 1)
      var least = Float.POSITIVE_INFINITY
      var most = Float.NEGATIVE_INFINITY
      fun cover(value: Float) {
        if (value.isNaN()) return
        least = min(least, value)
        most = max(most, value)
      }
      for (readings in series) {
        val points = readings.points
        // What it has where the graph cuts it off, between two readings.
        cover(readings.valueAt(start))
        cover(readings.valueAt(until))
        for (i in points.firstAfter(start - 1)..<points.firstAfter(until)) cover(points.value(i))
      }
      if (least > most) {
        least = 0f
        most = if (includesZero) 0f else 1f
      }
      if (includesZero) cover(0f)
      val room = (most.toDouble() - least) * ROOM
      // A flat line is in the middle, at a scale that fits its size.
      val flat = if (most == least) max(abs(most) * FLAT, FLAT_LEAST) else 0f
      // 0 is the edge of what there can be, so it needs no room.
      var bottom = low ?: if (includesZero && least == 0f) 0f else (least - room).toFloat() - flat
      var top =
        high ?: if (includesZero && most == 0f && flat == 0f) 0f else (most + room).toFloat() + flat
      // A bound of the document's that everything else is beyond.
      if (!(top > bottom)) {
        if (high == null) top = bottom + max(abs(bottom) * FLAT, FLAT_LEAST)
        else bottom = top - max(abs(top) * FLAT, FLAT_LEAST)
      }
      return RcTimeFrame(start, until, bottom, top)
    }

    private const val ROOM = 0.08
    private const val FLAT = 0.1f
    private const val FLAT_LEAST = 0.5f
  }
}

/** A line with no gap in it: [size] places from left to right, as [RcTimeFrame.x] has them. */
@ExperimentalRcTimeSeries
public class RcTimeRun internal constructor() {
  private var xs = FloatArray(16)
  private var values = FloatArray(16)

  public var size: Int = 0
    private set

  public fun x(index: Int): Float = xs[index]

  public fun value(index: Int): Float = values[index]

  internal fun add(x: Float, value: Float) {
    if (size == xs.size) {
      xs = xs.copyOf(size * 2)
      values = values.copyOf(size * 2)
    }
    xs[size] = x
    values[size++] = value
  }
}

/**
 * The lines to draw of these in [frame], with a break at each gap, for a graph [columns] pixels
 * wide. Of the readings in one column only the first, the least, the most and the last are kept: a
 * line through those covers the same pixels as one through them all, so no peak is lost.
 */
@ExperimentalRcTimeSeries
public fun RcTimeReadings.runs(frame: RcTimeFrame, columns: Int): List<RcTimeRun> {
  if (points.size == 0) return emptyList()
  // And one on each side, for the line to go on to the edge.
  val first = max(points.firstAfter(frame.start - 1) - 1, 0)
  val last = min(points.firstAfter(frame.end), points.size - 1)
  val runs = ArrayList<RcTimeRun>()
  // Buckets are drawn at their middle.
  val middle = bucketMillis / 2
  var index = first
  while (index <= last) {
    if (points.value(index).isNaN()) {
      index++
      continue
    }
    val run = RcTimeRun()
    while (true) {
      val column = column(frame, columns, points.time(index) + middle)
      val from = index
      var least = index
      var most = index
      while (
        index < last &&
          joinsNext(index) &&
          column(frame, columns, points.time(index + 1) + middle) == column
      ) {
        index++
        if (points.value(index) < points.value(least)) least = index
        if (points.value(index) > points.value(most)) most = index
      }
      var added = -1
      for (kept in intArrayOf(from, min(least, most), max(least, most), index)) {
        if (kept == added) continue
        added = kept
        val x = frame.x(points.time(kept) + middle)
        if (holds && run.size > 0) run.add(x, run.value(run.size - 1))
        run.add(x, points.value(kept))
      }
      if (index >= last || !joinsNext(index)) break
      index++
    }
    if (holds) {
      val until = min(heldUntil(index), frame.end)
      if (until > points.time(index)) run.add(frame.x(until), points.value(index))
    }
    // The readings on each side of the graph may have nothing of theirs in it.
    if (run.x(run.size - 1) >= 0f && run.x(0) <= 1f) runs += run
    index++
  }
  return runs
}

private fun column(frame: RcTimeFrame, columns: Int, time: Long): Long =
  ((time - frame.start).toDouble() / (frame.end - frame.start) * columns).let {
    // Those before the graph are not in its first column.
    if (it < 0) -1 else it.toLong()
  }

/**
 * The band between [low] and [high] in [frame]: a run of each, with the same places, for a part.
 */
@ExperimentalRcTimeSeries
public fun bandRuns(
  low: RcTimeReadings,
  high: RcTimeReadings,
  frame: RcTimeFrame,
  columns: Int,
): List<Pair<RcTimeRun, RcTimeRun>> {
  val (lows, highs) = low.runs(frame, columns) to high.runs(frame, columns)
  val bands = ArrayList<Pair<RcTimeRun, RcTimeRun>>()
  // Both are in order of time, so each step leaves behind the run that ends first.
  var i = 0
  var j = 0
  while (i < lows.size && j < highs.size) {
    val bottom = lows[i]
    val top = highs[j]
    val from = max(bottom.x(0), top.x(0))
    val to = min(bottom.x(bottom.size - 1), top.x(top.size - 1))
    if (from <= to) bands += bottom.between(from, to) to top.between(from, to)
    if (bottom.x(bottom.size - 1) < top.x(top.size - 1)) i++ else j++
  }
  return bands
}

/** The part of this from [from] to [to], which starts and ends there. */
private fun RcTimeRun.between(from: Float, to: Float): RcTimeRun {
  val part = RcTimeRun()
  var index = firstFrom(from)
  var start = valueAt(from)
  // Of a step at the start, what is after it.
  while (index < size && x(index) == from) start = value(index++)
  part.add(from, start)
  while (index < size && x(index) < to) {
    part.add(x(index), value(index))
    index++
  }
  part.add(to, valueAt(to))
  return part
}

/** The first place that is not before [x]; [RcTimeRun.size] when all are. */
private fun RcTimeRun.firstFrom(x: Float): Int {
  var low = 0
  var high = size
  while (low < high) {
    val middle = (low + high) / 2
    if (x(middle) < x) low = middle + 1 else high = middle
  }
  return low
}

private fun RcTimeRun.valueAt(x: Float): Float {
  val i = firstFrom(x)
  if (i == size) return value(size - 1)
  if (i == 0 || x(i) == x) return value(i)
  val part = (x - x(i - 1)) / (x(i) - x(i - 1))
  return value(i - 1) + (value(i) - value(i - 1)) * part
}
