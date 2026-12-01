package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * [roundHalfUpToInt] against `Math.round(float)`, which AndroidX rounds with (`OP_ROUND`,
 * AnimatedFloatExpression.java:947; StringUtils.java:91).
 */
class RcRoundingTest {
  @Test
  fun roundHalfUpToIntRoundsAsMathRoundFloat() {
    for ((value, expected) in MATH_ROUND_RESULTS) {
      assertEquals(expected, value.roundHalfUpToInt(), "$value")
    }
  }

  @Test
  fun theExpressionRoundOperatorRoundsAsMathRoundFloat() {
    val evaluator = RcFloatExpressionEvaluator()
    for ((value, expected) in MATH_ROUND_RESULTS) {
      val rounded = evaluator.evaluate(listOf(RcFloatWord.literal(value), ROUND))

      assertEquals(expected.toFloat(), rounded, "$value")
    }
  }

  @Test
  fun textFromFloatRoundsTheScaledFractionAsMathRoundFloat() {
    // StringUtils.java:91 rounds the scaled fraction with `Math.round(float)`; 0.049999997 scaled
    // to one place is 0.49999997, just below the half.
    val justBelowAHalfAtOnePlace = 0.049999997f

    val text =
      RcTextFormatter.format(justBelowAHalfAtOnePlace, digitsBefore = 2, digitsAfter = 1, flags = 0)

    assertEquals(" 0.0", text)
  }

  @Test
  fun legacyTextFromFloatRoundsTheScaledFractionAsMathRoundFloat() {
    // StringUtils.java:60-116: the rounded fraction 0 leaves no digit, padded with a space.
    val justBelowAHalfAtOnePlace = 0.049999997f

    val text =
      RcTextFormatter.format(
        justBelowAHalfAtOnePlace,
        digitsBefore = 2,
        digitsAfter = 1,
        flags = LEGACY_MODE,
      )

    assertEquals(" 0. ", text)
  }

  private companion object {
    /** AndroidX `TextFromFloat.LEGACY_MODE` (TextFromFloat.java:81). */
    const val LEGACY_MODE = 1 shl 10

    /** AndroidX `OP_ROUND` (AnimatedFloatExpression.java:817). */
    val ROUND = RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 17)

    /**
     * `Math.round(float)` per value: ties up, NaN 0, saturation, two values a float `+ 0.5f` gets
     * wrong (0.49999997, 8388609), and AndroidX `AnimatedFloatExpressionTest`'s 4.45 and 1.2.
     */
    val MATH_ROUND_RESULTS =
      listOf(
        0.49999997f to 0,
        8_388_609f to 8_388_609,
        0.5f to 1,
        -0.5f to 0,
        -2.5f to -2,
        2.5f to 3,
        Float.NaN to 0,
        Float.POSITIVE_INFINITY to Int.MAX_VALUE,
        Float.NEGATIVE_INFINITY to Int.MIN_VALUE,
        3e9f to Int.MAX_VALUE,
        -3e9f to Int.MIN_VALUE,
        4.45f to 4,
        1.2f to 1,
      )
  }
}
