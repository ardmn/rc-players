package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcMarqueeModifier
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.runtime.rcFontWeight
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** Text sizes, font weights and marquee timings a host may write, taken as AndroidX takes them. */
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
   * AndroidX truncates a fractional weight toward zero on both players: `weight.toInt()` in
   * RcPlayerTextLayout.kt:354 and `(int) mFontWeightValue` in CoreText.java:517.
   */
  @Test
  fun aFractionalFontWeightIsTruncated() {
    val truncatedWeights = mapOf(WEIGHT_ABOVE_A_HALF to 450, WEIGHT_AT_A_HALF to 699)

    for ((weight, expected) in truncatedWeights) {
      assertEquals(expected, rcFontWeight(weight), "$weight")
      assertEquals(expected.toFloat(), rcTextWeight(weight), "$weight")
    }
  }

  /** NaN is `FontWeight.Normal` and other weights are held to `FontWeight`'s 1..1000. */
  @Test
  fun aFontWeightOutsideFontWeightsRangeIsClamped() {
    val clampedWeights =
      mapOf(
        Float.NaN to FONT_WEIGHT_NORMAL,
        Float.NEGATIVE_INFINITY to FONT_WEIGHT_LIGHTEST,
        -1f to FONT_WEIGHT_LIGHTEST,
        WEIGHT_BELOW_THE_LIGHTEST to FONT_WEIGHT_LIGHTEST,
        WEIGHT_PAST_THE_HEAVIEST to FONT_WEIGHT_HEAVIEST,
        Float.POSITIVE_INFINITY to FONT_WEIGHT_HEAVIEST,
      )

    for ((weight, expected) in clampedWeights) {
      assertEquals(expected, rcFontWeight(weight), "$weight")
      assertEquals(expected.toFloat(), rcTextWeight(weight), "$weight")
    }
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

    /** A fraction above .5, which rounding half up would carry to 451. */
    const val WEIGHT_ABOVE_A_HALF = 450.7f
    /** Exactly a half, which rounding half up would carry to 700. */
    const val WEIGHT_AT_A_HALF = 699.5f
    /** Below 1, where truncation gives 0 and the clamp then 1. */
    const val WEIGHT_BELOW_THE_LIGHTEST = 0.5f
    /** Past 1000 by less than one: the heaviest weight either way. */
    const val WEIGHT_PAST_THE_HEAVIEST = 1000.9f

    /** Compose's `FontWeight.Normal` and the ends of the range `FontWeight` accepts. */
    const val FONT_WEIGHT_NORMAL = 400
    const val FONT_WEIGHT_LIGHTEST = 1
    const val FONT_WEIGHT_HEAVIEST = 1000
  }
}
