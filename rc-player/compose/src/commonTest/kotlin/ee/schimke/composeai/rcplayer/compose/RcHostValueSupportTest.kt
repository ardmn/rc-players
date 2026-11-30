package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcMarqueeModifier
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** Text sizes and marquee timings a host may write, taken as Android takes them. */
class RcHostValueSupportTest {
  /** Android's `Paint.setTextSize` ignores a NaN or negative size (Paint.cpp:1001). */
  @Test
  fun aNaNOrNegativeTextSizeKeepsThePreviousSize() {
    val ignoredSizes = listOf(Float.NaN, NEGATIVE_SIZE, -HUGE_SIZE, Float.NEGATIVE_INFINITY)

    for (ignored in ignoredSizes) {
      assertEquals(ANDROID_DEFAULT_TEXT_SIZE_PX, rcTextSizePixels(ignored), "$ignored")
      assertEquals(PREVIOUS_SIZE, rcTextSizePixels(ignored, previous = PREVIOUS_SIZE), "$ignored")
    }
  }

  @Test
  fun aZeroOrPositiveTextSizeIsTaken() {
    assertEquals(0f, rcTextSizePixels(0f))
    assertEquals(POSITIVE_SIZE, rcTextSizePixels(POSITIVE_SIZE))
  }

  /** Skia's layout throws on an infinity's metrics, so a size past the cap is capped. */
  @Test
  fun aTextSizePastTheCapIsCapped() {
    val sizesPastTheCap = listOf(HUGE_SIZE, Float.MAX_VALUE, Float.POSITIVE_INFINITY)

    for (huge in sizesPastTheCap) {
      assertEquals(TEXT_SIZE_CAP_PX, rcTextSizePixels(huge), "$huge")
    }
  }

  /** A variable's size is in pixels already, so a NaN one falls back as `setTextSize` does. */
  @Test
  fun aNaNVariableFontSizeIsAndroidsDefaultSize() {
    val variable = rcFloatReference(VARIABLE_ID)

    val pixels = rcTextFontSizePixels(variable, Float.NaN, DENSITY, RcHeader.DENSITY_BEHAVIOR_DP)

    assertEquals(ANDROID_DEFAULT_TEXT_SIZE_PX, pixels)
  }

  /**
   * AndroidX plays a marquee whatever its timing (MarqueeModifierOperation.paint, java:177-186): 0
   * and NaN stand still, -v sweeps as v. A variable reads as NaN, so it must not count as one.
   */
  @Test
  fun aMarqueeWithAnyTimingIsRenderable() {
    val timings =
      listOf(Float.NaN, 0f, NEGATIVE_VELOCITY, Float.POSITIVE_INFINITY).map(RcFloatWord::literal) +
        rcFloatReference(VARIABLE_ID)

    for (timing in timings) {
      val report = RcDocument(HEADER, listOf(marqueeTimedBy(timing))).composeSupportReport()

      assertTrue(report.issues.isEmpty(), "${timing.value}: ${report.issues}")
    }
  }

  /** A marquee whose delays, spacing and velocity are all [timing]. */
  private fun marqueeTimedBy(timing: RcFloatWord) =
    RcMarqueeModifier(
      iterations = 1,
      animationMode = 0,
      repeatDelayMillis = timing,
      initialDelayMillis = timing,
      spacing = timing,
      velocity = timing,
    )

  private companion object {
    val HEADER = RcHeader(RcVersion(0, 1, 0), modern = false)
    const val DENSITY = 2f
    const val VARIABLE_ID = 42

    /** A size the host sets before an ignored one, unlike the default. */
    const val PREVIOUS_SIZE = 20f
    const val POSITIVE_SIZE = 36f
    const val NEGATIVE_SIZE = -5f

    /** Far past the cap but finite. */
    const val HUGE_SIZE = 1e30f
    const val NEGATIVE_VELOCITY = -40f
  }
}
