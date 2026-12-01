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
    // Times across the first cycle, and one in a later cycle.
    val sampleSeconds = listOf(1.25f, 1.6f, 2f, 7.3f)

    for (seconds in sampleSeconds) {
      assertEquals(
        offsetAt(seconds, velocity = ONE_SECOND_CYCLE_VELOCITY),
        offsetAt(seconds, velocity = -ONE_SECOND_CYCLE_VELOCITY),
        TOLERANCE_PX,
        "at $seconds s",
      )
    }
    // Three quarters into the cycle, after the hold, (1 - cos) / 2 is a half.
    val threeQuartersIn = CYCLE_START_SECONDS + 0.75f
    assertEquals(
      -OVERFLOW_PX / 2,
      offsetAt(threeQuartersIn, velocity = -ONE_SECOND_CYCLE_VELOCITY),
      TOLERANCE_PX,
      "half the overflow",
    )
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
      overflowDistance = OVERFLOW_PX,
      density = 1f,
      velocity = velocity,
      initialDelayMillis = DELAY_MILLIS,
      timeSeconds = seconds,
    )

  private companion object {
    const val OVERFLOW_PX = 100f
    const val DELAY_MILLIS = 500f

    /**
     * The cycle starts one delay after first paint (see takesItsPhaseFromFirstPaintPlusOneDelay).
     */
    const val CYCLE_START_SECONDS = DELAY_MILLIS / 1000f

    /** 100 px/s over the 100 px overflow: a one-second cycle. */
    const val ONE_SECOND_CYCLE_VELOCITY = 100f
    const val TOLERANCE_PX = .001f
  }
}
