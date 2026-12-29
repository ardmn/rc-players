package ee.schimke.composeai.rctimeseries.compose

import androidx.compose.runtime.Stable
import androidx.compose.runtime.mutableStateMapOf
import ee.schimke.composeai.rctimeseries.ExperimentalRcTimeSeries
import ee.schimke.composeai.rctimeseries.RcTimePoints
import ee.schimke.composeai.rctimeseries.RcTimeRevision
import ee.schimke.composeai.rctimeseries.RcTimeSeries
import ee.schimke.composeai.rctimeseries.RcTimeSeriesMessage

/**
 * The readings the host has, by the name documents read each series by. A document that plays shows
 * each reading as it is added, with nothing captured or decoded again.
 *
 * It keeps the last [limit] readings of each series. Compose observes it: change it on the main
 * thread, as other state that a composition reads.
 */
@Stable
@ExperimentalRcTimeSeries
public class RcTimeSeriesStore(private val limit: Int = 10_000) {
  private class Held(
    val points: RcTimePoints,
    /** Whether they come after what a document starts with, rather than in its place. */
    val follows: Boolean,
    /** What a stream's creator last made them; null for the host's own. */
    val revision: RcTimeRevision? = null,
  )

  init {
    require(limit in 1..RcTimePoints.MAX_SIZE) { "$limit readings are not in 1 to 100000" }
  }

  private val held = mutableStateMapOf<String, Held>()

  /** The readings added of [series], without those a document starts with. */
  public operator fun get(series: String): RcTimePoints = held[series]?.points ?: RcTimePoints.Empty

  /** Adds a reading of [value] at [time], or that there is none from then on with NaN. */
  public fun append(series: String, time: Long, value: Float): Unit =
    append(series, RcTimePoints.of(time to value))

  /**
   * Adds [points], none of which may be older than the last there is. Until the host has replaced a
   * series they come after what the document starts with; any it already has are not shown twice.
   */
  public fun append(series: String, points: RcTimePoints) {
    val last = held[series]
    held[series] =
      Held(
        ((last?.points ?: RcTimePoints.Empty) + points).takeLast(limit),
        follows = last?.follows ?: true,
      )
  }

  /** Replaces all there is of [series] by [points], what the document starts with included. */
  public fun replace(series: String, points: RcTimePoints) {
    held[series] = Held(points.takeLast(limit), follows = false)
  }

  /** Shows what the document starts with again. */
  public fun clear(series: String) {
    held.remove(series)
  }

  /** What is held of [series]: another instance whenever that changes, and null for nothing. */
  internal fun version(series: String): Any? = held[series]

  internal fun points(series: RcTimeSeries): RcTimePoints {
    val held = held[series.name] ?: return series.initial
    val initial = series.initial
    if (!held.follows || initial.size == 0) return held.points
    val added = held.points.after(initial.time(initial.size - 1))
    // The limit is on both together, and the oldest go first.
    return initial.takeLast(limit - added.size) + added
  }

  internal val revisions: Map<String, RcTimeRevision>
    get() = buildMap { held.forEach { (name, value) -> value.revision?.let { put(name, it) } } }

  /** Takes what a stream's creator sent; false when readings before it are missing. */
  internal fun apply(readings: RcTimeSeriesMessage.Readings): Boolean {
    val last = held[readings.series]
    val from = readings.from
    if (from == null) {
      held[readings.series] = Held(readings.points.takeLast(limit), false, readings.to)
      return true
    }
    if (last?.revision != RcTimeRevision(readings.to.feed, from)) return false
    // A creator checks the order as it adds them; one that didn't is asked for them all.
    val points =
      try {
        last.points + readings.points
      } catch (_: IllegalArgumentException) {
        return false
      }
    held[readings.series] = Held(points.takeLast(limit), false, readings.to)
    return true
  }
}
