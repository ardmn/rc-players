package ee.schimke.composeai.rcplayer.threed

import ee.schimke.composeai.rcplayer.runtime.RcTimeSnapshot
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import kotlin.time.Duration.Companion.nanoseconds

/** A wall clock that stands at the frame time last passed to [at], like AndroidX's FakeClock. */
internal class FrameClock : RcTimeSource {
  private var nowMillis = EPOCH_MILLIS

  /**
   * Moves the clock to the frame at [frameNanos] and returns it, for `ImageComposeScene.render`.
   */
  fun at(frameNanos: Long): Long {
    nowMillis = EPOCH_MILLIS + frameNanos.nanoseconds.inWholeMilliseconds
    return frameNanos
  }

  override fun currentTimeMillis(): Long = nowMillis

  override fun snapshot(epochMillis: Long): RcTimeSnapshot =
    RcTimeSource.System.snapshot(epochMillis)

  private companion object {
    /** A whole second, so the frames of one test fall within one second of the clock. */
    const val EPOCH_MILLIS = 1_787_157_045_000L
  }
}
