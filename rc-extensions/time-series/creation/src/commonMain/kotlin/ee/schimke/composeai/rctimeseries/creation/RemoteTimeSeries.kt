package ee.schimke.composeai.rctimeseries.creation

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.remember
import ee.schimke.composeai.rccreation.compose.layout.RemoteExtensionScope
import ee.schimke.composeai.rccreation.compose.layout.remoteExtensionBoolean
import ee.schimke.composeai.rccreation.compose.layout.remoteExtensionFloat
import ee.schimke.composeai.rccreation.compose.layout.remoteExtensionInt
import ee.schimke.composeai.rccreation.compose.layout.remoteExtensionString
import ee.schimke.composeai.rccreation.compose.state.RemoteBoolean
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteInt
import ee.schimke.composeai.rccreation.compose.state.RemoteString
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rctimeseries.ExperimentalRcTimeSeries
import ee.schimke.composeai.rctimeseries.RcTimeAggregate
import ee.schimke.composeai.rctimeseries.RcTimeBuckets
import ee.schimke.composeai.rctimeseries.RcTimeEnd
import ee.schimke.composeai.rctimeseries.RcTimeFormat
import ee.schimke.composeai.rctimeseries.RcTimePoints
import ee.schimke.composeai.rctimeseries.RcTimeRead
import ee.schimke.composeai.rctimeseries.RcTimeScale
import ee.schimke.composeai.rctimeseries.RcTimeSeries
import ee.schimke.composeai.rctimeseries.RcTimeText
import ee.schimke.composeai.rctimeseries.RcTimeValue
import kotlin.time.Duration

/** A series of readings in a document: [rememberTimeSeries], or one [rememberBuckets] makes. */
@Stable
@ExperimentalRcTimeSeries
public class RemoteTimeSeries
internal constructor(
  /** What its operation declares. */
  internal val id: RemoteInt,
)

/**
 * The readings the host has under [name]; [initial] is what the document shows until it has any.
 *
 * Two readings more than [gapAfter] apart have a gap between them, such as one while a sensor was
 * off. By default only a reading of NaN makes a gap. A series that [holds] has each value until the
 * next one: for a sensor that reports changes only, or a target that someone sets.
 *
 * The document's profile has to allow a vendor's operations (`profile.withVendorExtensions()`). A
 * series that nothing reads is not in the document.
 */
@Composable
@ExperimentalRcTimeSeries
public fun rememberTimeSeries(
  name: String,
  initial: RcTimePoints = RcTimePoints.Empty,
  gapAfter: Duration = Duration.ZERO,
  holds: Boolean = false,
): RemoteTimeSeries =
  remember(name, initial, gapAfter, holds) {
    RemoteTimeSeries(
      remoteExtensionInt { id ->
        RcTimeSeries(id, name, gapAfter.inWholeMilliseconds, holds, initial)
      },
    )
  }

/**
 * One value for each [length] of [series] that has readings, such as each day's total. A length of
 * 24 hours is a day where the document plays.
 */
@Composable
@ExperimentalRcTimeSeries
public fun rememberBuckets(
  series: RemoteTimeSeries,
  length: Duration,
  aggregate: RcTimeAggregate,
): RemoteTimeSeries {
  require(length.inWholeMilliseconds > 0) { "A bucket of $length has no time in it" }
  return remember(series, length, aggregate) {
    RemoteTimeSeries(
      remoteExtensionInt { id ->
        RcTimeBuckets(id, id(series.id), length.inWholeMilliseconds, aggregate)
      },
    )
  }
}

/**
 * What the drawings of one graph share: the times it covers, and the values from its bottom to its
 * top. What is read of it ([at], [low], …) is worked out by the player.
 */
@Stable
@ExperimentalRcTimeSeries
public class RemoteTimeScale
internal constructor(
  /** What its operation declares. */
  internal val id: RemoteInt,
) {
  /** The value at the bottom of the graph. */
  public val low: RemoteFloat by lazy { float(RcTimeRead.Low) }

  /** The value at the top of the graph. */
  public val high: RemoteFloat by lazy { float(RcTimeRead.High) }

  private fun float(read: RcTimeRead) = remoteExtensionFloat { id ->
    RcTimeValue(id, id(this@RemoteTimeScale.id), RcTimeValue.NoSeries, float(0f.rf), read)
  }
}

/**
 * The scale of a graph of [series]: the [length] of time up to [end], or all there is of them when
 * it is zero.
 *
 * The player works out [low] and [high] where they are null, from the readings the graph shows, and
 * again as those change. With [includesZero] what it works out has 0 in it, as bars need.
 */
@Composable
@ExperimentalRcTimeSeries
public fun rememberTimeScale(
  vararg series: RemoteTimeSeries,
  length: Duration = Duration.ZERO,
  end: RcTimeEnd = RcTimeEnd.Latest,
  low: RemoteFloat? = null,
  high: RemoteFloat? = null,
  includesZero: Boolean = false,
): RemoteTimeScale =
  remember(series.toList(), length, end, low, high, includesZero) {
    RemoteTimeScale(
      remoteExtensionInt { id ->
        RcTimeScale(
          id = id,
          seriesIds = series.map { id(it.id) },
          durationMillis = length.inWholeMilliseconds,
          end = end,
          low = low?.let(::float),
          high = high?.let(::float),
          includesZero = includesZero,
        )
      },
    )
  }

/** One reading of a graph, whichever is at a position in it: see [rememberReading]. */
@Stable
@ExperimentalRcTimeSeries
public class RemoteTimeReading
internal constructor(
  private val scale: RemoteTimeScale,
  private val series: RemoteTimeSeries,
  private val position: RemoteFloat,
) {
  /** Its value, or 0 where there is none ([isPresent]). */
  public val value: RemoteFloat by lazy { remoteExtensionFloat(read(RcTimeRead.Value)) }

  /** Where it is in the graph, from 0 at the left to 1. */
  public val x: RemoteFloat by lazy { remoteExtensionFloat(read(RcTimeRead.X)) }

  /** Where it is in the graph, from 0 at the top to 1. */
  public val y: RemoteFloat by lazy { remoteExtensionFloat(read(RcTimeRead.Y)) }

  /** Whether there is one: false in a gap. */
  public val isPresent: RemoteBoolean by lazy { remoteExtensionBoolean(read(RcTimeRead.Present)) }

  /** When it was taken, in seconds since 1970. */
  public val epochSecond: RemoteInt by lazy { remoteExtensionInt(read(RcTimeRead.EpochSecond)) }

  private val times = HashMap<RcTimeFormat, RemoteString>()

  /** When it was taken, where the document plays; empty where there is none. */
  public fun time(format: RcTimeFormat = RcTimeFormat.HourMinute): RemoteString =
    times.getOrPut(format) {
      remoteExtensionString { id ->
        RcTimeText(id, id(scale.id), id(series.id), float(position), format)
      }
    }

  private fun read(read: RcTimeRead): RemoteExtensionScope.(id: Int) -> RcExtensionOperation =
    { id ->
      RcTimeValue(id, id(scale.id), id(series.id), float(position), read)
    }
}

/**
 * The reading of [series] nearest to [position] in the graph of [scale], from 0 at its left to 1 at
 * its right: with 1 it is the last one the graph shows.
 */
@Composable
@ExperimentalRcTimeSeries
public fun rememberReading(
  scale: RemoteTimeScale,
  series: RemoteTimeSeries,
  position: RemoteFloat = 1f.rf,
): RemoteTimeReading =
  remember(scale, series, position) { RemoteTimeReading(scale, series, position) }

/** The time at [position] of the graph of [scale] itself, to put under its left or right end. */
@Composable
@ExperimentalRcTimeSeries
public fun rememberTimeAt(
  scale: RemoteTimeScale,
  position: RemoteFloat,
  format: RcTimeFormat = RcTimeFormat.HourMinute,
): RemoteString =
  remember(scale, position, format) {
    remoteExtensionString { id ->
      RcTimeText(id, id(scale.id), RcTimeValue.NoSeries, float(position), format)
    }
  }
