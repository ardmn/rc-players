@file:Suppress("DEPRECATION")

package ee.schimke.composeai.rcplayer.runtime

import kotlin.test.Test
import kotlin.test.assertEquals

class RcMarqueeTimelineTest {
  @Test
  fun holdsForTwiceTheInitialDelay() {
    assertEquals(0f, androidXMarqueeOffset(100f, 1f, 100f, 500f, .999f))
    assertEquals(0f, androidXMarqueeOffset(100f, 1f, 100f, 500f, 1f))
  }

  @Test
  fun takesItsPhaseFromFirstPaintPlusOneDelay() {
    // One-second cycle, started at 0.5 s: 1.25 s is a quarter in, 1.5 s is back at rest, 2 s is
    // the far end. Phasing from the end of the hold instead would put 1.5 s at the far end.
    assertEquals(-50f, androidXMarqueeOffset(100f, 1f, 100f, 500f, 1.25f), .001f)
    assertEquals(0f, androidXMarqueeOffset(100f, 1f, 100f, 500f, 1.5f), .001f)
    assertEquals(-100f, androidXMarqueeOffset(100f, 1f, 100f, 500f, 2f), .001f)
  }

  @Test
  fun matchesTheConformanceTickerAtItsCapturedFrames() {
    // modifier_marquee_ticker: 240 px of overflow at 60 px/s with a 500 ms delay, first painted at
    // 9 s and sampled from 10 s.
    fun at(seconds: Float) = androidXMarqueeOffset(240f, 1f, 60f, 500f, seconds - 9f)
    assertEquals(-120f, at(10.5f), .01f)
    assertEquals(-204.85f, at(11f), .01f)
    assertEquals(-240f, at(11.5f), .01f)
    assertEquals(-35.15f, at(14f), .01f)
  }

  /**
   * MarqueeModifierOperation.java:180-184: a negative duration flips the phase's sign, and the
   * cosine is even, so AndroidX scrolls the same way at -v as at v.
   */
  @Test
  fun aNegativeVelocitySweepsAsItsMagnitude() {
    // Times across the one-second cycle that starts at 0.5 s, and a later cycle.
    val sampleSeconds = listOf(1.25f, 1.6f, 2f, 7.3f)

    for (seconds in sampleSeconds) {
      assertEquals(
        offsetAt(seconds, velocity = ONE_SECOND_CYCLE_VELOCITY),
        offsetAt(seconds, velocity = -ONE_SECOND_CYCLE_VELOCITY),
        TOLERANCE_PX,
        "at $seconds s",
      )
    }
    // A quarter of the cycle in: half the overflow.
    assertEquals(-50f, offsetAt(1.25f, velocity = -ONE_SECOND_CYCLE_VELOCITY), TOLERANCE_PX)
  }

  @Test
  fun aVelocityThatGivesNoFiniteDurationStandsStill() {
    val velocities = listOf(Float.NaN, 0f, Float.NEGATIVE_INFINITY, Float.POSITIVE_INFINITY)

    for (velocity in velocities) {
      assertEquals(0f, offsetAt(seconds = 1.25f, velocity = velocity), "$velocity")
    }
  }

  /** The offset of a 100 px overflow at density 1 with a 500 ms delay. */
  private fun offsetAt(seconds: Float, velocity: Float): Float =
    androidXMarqueeOffset(
      overflowDistance = 100f,
      density = 1f,
      velocity = velocity,
      initialDelayMillis = 500f,
      timeSeconds = seconds,
    )

  private companion object {
    /** 100 px/s over the 100 px overflow: a one-second cycle. */
    const val ONE_SECOND_CYCLE_VELOCITY = 100f
    const val TOLERANCE_PX = .001f
  }
}
