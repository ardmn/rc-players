package ee.schimke.composeai.rctimeseries.creation

import ee.schimke.composeai.rccreation.bridge.RcStreamExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rctimeseries.ExperimentalRcTimeSeries
import ee.schimke.composeai.rctimeseries.RcTimePoints
import ee.schimke.composeai.rctimeseries.RcTimeRevision
import ee.schimke.composeai.rctimeseries.RcTimeSeriesExtension
import ee.schimke.composeai.rctimeseries.RcTimeSeriesMessage
import kotlin.random.Random
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.flow.update

/**
 * The readings of a streamed document, on the creator's side: give it to `rcDocumentHost` among its
 * extensions, and [append] each new reading. The document is sent once, and then the readings each
 * player lacks: one at a time to a player that follows, and those it missed to one that comes back.
 *
 * It keeps the last [limit] readings of each series. It may be used from any thread.
 *
 * A player without the extension leaves the graphs out. For one, lower the document with the
 * readings there are: see docs/design/RC_EXTENSION_LOWERING.md.
 */
@ExperimentalRcTimeSeries
public class RcTimeSeriesFeeds(
  series: Map<String, RcTimePoints> = emptyMap(),
  private val limit: Int = 10_000,
) : RcStreamExtension {
  private class Feed(val points: RcTimePoints, val revision: RcTimeRevision)

  init {
    require(limit in 1..RcTimePoints.MAX_SIZE) { "$limit readings are not in 1 to 100000" }
  }

  private val feeds = MutableStateFlow(series.mapValues { (_, points) -> start(points) })

  override val wire: RcWireExtension
    get() = RcTimeSeriesExtension

  /** The readings there are of [series]. */
  public operator fun get(series: String): RcTimePoints =
    feeds.value[series]?.points ?: RcTimePoints.Empty

  /** Adds a reading of [value] at [time], or that there is none from then on with NaN. */
  public fun append(series: String, time: Long, value: Float): Unit =
    append(series, RcTimePoints.of(time to value))

  /** Adds [points], none of which may be older than the last there is. */
  public fun append(series: String, points: RcTimePoints) {
    if (points.size == 0) return
    feeds.update { feeds ->
      val last = feeds[series] ?: start(RcTimePoints.Empty)
      val revision = last.revision.copy(count = last.revision.count + points.size)
      feeds + (series to Feed((last.points + points).takeLast(limit), revision))
    }
  }

  /** Replaces all there is of [series] by [points]. */
  public fun replace(series: String, points: RcTimePoints) {
    feeds.update { it + (series to start(points)) }
  }

  private fun start(points: RcTimePoints) =
    Feed(points.takeLast(limit), RcTimeRevision(Random.nextLong(), points.size.toLong()))

  override fun connect(player: Flow<ByteArray>?): Flow<ByteArray> = flow {
    // What the player has. One that cannot say is sent everything.
    var held: Map<String, RcTimeRevision>? = if (player == null) emptyMap() else null
    val events: Flow<ByteArray?> = merge(player ?: emptyFlow(), feeds.map { null })
    events.collect { payload ->
      if (payload != null) {
        val message = RcTimeSeriesMessage.decode(payload)
        held = (message as? RcTimeSeriesMessage.Held ?: return@collect).revisions
      }
      val known = held ?: return@collect
      val now = feeds.value
      for ((series, feed) in now) lacking(series, feed, known[series])?.let { emit(it.encode()) }
      held = now.mapValues { it.value.revision }
    }
  }

  private fun lacking(
    series: String,
    feed: Feed,
    held: RcTimeRevision?,
  ): RcTimeSeriesMessage.Readings? {
    val behind = feed.revision.count - (held?.count ?: 0)
    val follows = held?.feed == feed.revision.feed && behind in 0..feed.points.size
    if (follows && behind == 0L) return null
    return RcTimeSeriesMessage.Readings(
      series = series,
      from = held?.count.takeIf { follows },
      to = feed.revision,
      points = if (follows) feed.points.takeLast(behind.toInt()) else feed.points,
    )
  }
}
