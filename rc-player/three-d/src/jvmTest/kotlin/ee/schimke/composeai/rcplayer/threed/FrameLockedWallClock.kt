package ee.schimke.composeai.rcplayer.threed

import ee.schimke.composeai.rcplayer.runtime.RcTimeSnapshot
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import kotlin.time.Duration.Companion.nanoseconds

/** A wall clock that stands where [advanceTo] last put it, so it moves only with the frame time. */
internal class FrameLockedWallClock : RcTimeSource {
  private var nowMillis = EPOCH_MILLIS

  /** Moves the clock to the instant of the frame at [frameNanos]. */
  fun advanceTo(frameNanos: Long) {
    nowMillis = EPOCH_MILLIS + frameNanos.nanoseconds.inWholeMilliseconds
  }

  override fun currentTimeMillis(): Long = nowMillis

  override fun snapshot(epochMillis: Long): RcTimeSnapshot =
    RcTimeSource.System.snapshot(epochMillis)

  private companion object {
    /** 45 s past a minute in every zone: frames stay in one second, far from the hour wrap. */
    const val EPOCH_MILLIS = 1_787_157_045_000L
  }
}
