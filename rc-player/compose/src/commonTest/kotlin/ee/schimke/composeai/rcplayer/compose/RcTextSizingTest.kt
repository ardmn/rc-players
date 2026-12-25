package ee.schimke.composeai.rcplayer.compose

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.runtime.rcFontWeight
import kotlin.test.assertEquals

val RcTextSizingTest by testSuite {
  testSuite("a NaN or negative text size keeps the previous size") {
    val ignoredSizes = listOf(Float.NaN, NEGATIVE_SIZE, -HUGE_SIZE, Float.NEGATIVE_INFINITY)

    for (ignored in ignoredSizes) {
      test("$ignored") {
        assertEquals(ANDROID_DEFAULT_TEXT_SIZE_PX, rcTextSizePixels(ignored), "$ignored")
        assertEquals(PREVIOUS_SIZE, rcTextSizePixels(ignored, previous = PREVIOUS_SIZE), "$ignored")
      }
    }
  }

  testSuite("a zero or finite text size is taken uncapped") {
    val takenSizes = listOf(0f, POSITIVE_SIZE, HUGE_SIZE, Float.MAX_VALUE)

    for (taken in takenSizes) {
      test("$taken") {
        assertEquals(taken, rcTextSizePixels(taken, previous = PREVIOUS_SIZE), "$taken")
      }
    }
  }

  test("an infinite text size keeps the previous size") {
    val size = rcTextSizePixels(Float.POSITIVE_INFINITY, previous = PREVIOUS_SIZE)

    assertEquals(PREVIOUS_SIZE, size)
  }

  test("a NaN variable font size is androids default size") {
    val variable = RcFloatWord(NAN_BOXED_ID_BITS or VARIABLE_ID)

    val pixels =
      rcTextFontSizePixels(
        word = variable,
        resolved = Float.NaN,
        density = DENSITY,
        densityBehavior = RcHeader.DENSITY_BEHAVIOR_DP,
      )

    assertEquals(ANDROID_DEFAULT_TEXT_SIZE_PX, pixels)
  }

  testSuite("a fractional font weight is truncated") {
    val truncatedWeights =
      mapOf(WEIGHT_ABOVE_A_HALF to TRUNCATED_ABOVE_A_HALF, WEIGHT_AT_A_HALF to TRUNCATED_AT_A_HALF)

    for ((weight, expected) in truncatedWeights) {
      test("$weight") {
        assertEquals(expected, rcFontWeight(weight), "$weight")
        assertEquals(expected.toFloat(), rcTextWeight(weight), "$weight")
      }
    }
  }

  testSuite("a font weight outside font weights range is clamped") {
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
      test("$weight") {
        assertEquals(expected, rcFontWeight(weight), "$weight")
        assertEquals(expected.toFloat(), rcTextWeight(weight), "$weight")
      }
    }
  }
}

/** Android's text size before any is set: `SkFont`'s 12 px (SkFont.cpp:47). */
private const val ANDROID_DEFAULT_TEXT_SIZE_PX = 12f

/** The bits AndroidX's `Utils.asNan(id)` ORs into an id to box it in a float (Utils.java:35). */
private const val NAN_BOXED_ID_BITS = -0x800000

private const val DENSITY = 2f

private const val VARIABLE_ID = 42

/** A size the host sets before an ignored one, unlike the default. */
private const val PREVIOUS_SIZE = 20f

private const val POSITIVE_SIZE = 36f

private const val NEGATIVE_SIZE = -5f

/** Past any screen but finite: `Paint.setTextSize` has no cap (Paint.cpp:1001). */
private const val HUGE_SIZE = 1e30f

/** A fraction above .5, which rounding half up would carry to 451. */
private const val WEIGHT_ABOVE_A_HALF = 450.7f

/** Exactly a half, which rounding half up would carry to 700. */
private const val WEIGHT_AT_A_HALF = 699.5f

private const val TRUNCATED_ABOVE_A_HALF = 450

private const val TRUNCATED_AT_A_HALF = 699

/** Below 1, where truncation gives 0 and the clamp then 1. */
private const val WEIGHT_BELOW_THE_LIGHTEST = 0.5f

/** Past 1000 by less than one: the heaviest weight either way. */
private const val WEIGHT_PAST_THE_HEAVIEST = 1000.9f

/** Compose's `FontWeight.Normal` and the ends of the range `FontWeight` accepts. */
private const val FONT_WEIGHT_NORMAL = 400

private const val FONT_WEIGHT_LIGHTEST = 1

private const val FONT_WEIGHT_HEAVIEST = 1000
