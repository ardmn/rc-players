package ee.schimke.composeai.rctimeseries

import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter

/**
 * How far a copy of a series is: it has the first [count] readings of [feed]. A creator that
 * replaces a series, or starts again, starts another feed.
 */
@ExperimentalRcTimeSeries public data class RcTimeRevision(val feed: Long, val count: Long)

/** What the two halves of the extension say to each other over a stream. */
@ExperimentalRcTimeSeries
public sealed interface RcTimeSeriesMessage {
  /** From the player: what it has of each series. The creator sends what it lacks. */
  public data class Held(val revisions: Map<String, RcTimeRevision>) : RcTimeSeriesMessage

  /**
   * From the creator: [points] of [series], after which the player is at [to]. They follow the
   * reading number [from], or are the whole of what there is when it is null.
   */
  public data class Readings(
    val series: String,
    val from: Long?,
    val to: RcTimeRevision,
    val points: RcTimePoints,
  ) : RcTimeSeriesMessage

  public fun encode(): ByteArray {
    val output = RcWireWriter()
    when (this) {
      is Held -> {
        output.writeU8(HELD)
        output.writeInt(revisions.size)
        for ((series, revision) in revisions) {
          output.writeUtf8(series)
          output.writeLong(revision.feed)
          output.writeLong(revision.count)
        }
      }
      is Readings -> {
        output.writeU8(READINGS)
        output.writeUtf8(series)
        output.writeBoolean(from != null)
        if (from != null) output.writeLong(from)
        output.writeLong(to.feed)
        output.writeLong(to.count)
        RcTimePoints.encode(output, points)
      }
    }
    return output.toByteArray()
  }

  public companion object {
    private const val HELD = 0
    private const val READINGS = 1
    private const val MAX_SERIES = 1000

    /** Null for bytes that are no message: they are from outside. */
    public fun decode(payload: ByteArray): RcTimeSeriesMessage? =
      try {
        val input = RcWireReader(payload)
        val message =
          when (val kind = input.readU8("kind")) {
            HELD ->
              Held(
                List(input.readCount("revisions", MAX_SERIES)) {
                    input.readUtf8("series") to input.readRevision()
                  }
                  .toMap(),
              )
            READINGS ->
              Readings(
                series = input.readUtf8("series"),
                from = if (input.readBoolean("follows")) input.readLong("from") else null,
                to = input.readRevision(),
                points = RcTimePoints.decode(input),
              )
            else -> input.fail("kind", "Unknown message $kind")
          }
        input.ensureExhausted()
        message
      } catch (_: IllegalArgumentException) {
        null
      }

    private fun RcWireReader.readRevision() = RcTimeRevision(readLong("feed"), readLong("count"))
  }
}
