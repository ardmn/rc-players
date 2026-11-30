package ee.schimke.composeai.rcplayer.threed

import ee.schimke.composeai.rcplayer.runtime.RcTimeSnapshot
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import java.time.Instant
import kotlin.time.Duration.Companion.nanoseconds

/** A wall clock that stands where [moveTo] last put it, so it moves only with the frame time. */
internal class FrameLockedWallClock : RcTimeSource {
  private var nowMillis = START_EPOCH_MILLIS

  /** Sets the clock to the instant of the frame at [frameNanos]. */
  fun moveTo(frameNanos: Long) {
    nowMillis = START_EPOCH_MILLIS + frameNanos.nanoseconds.inWholeMilliseconds
  }

  override fun currentTimeMillis(): Long = nowMillis

  override fun snapshot(epochMillis: Long): RcTimeSnapshot =
    RcTimeSource.System.snapshot(epochMillis)

  private companion object {
    /** On a whole second in every zone, so no frame of a test crosses a minute or the hour wrap. */
    val START_EPOCH_MILLIS = Instant.parse("2026-08-19T16:30:45Z").toEpochMilli()
  }
}
