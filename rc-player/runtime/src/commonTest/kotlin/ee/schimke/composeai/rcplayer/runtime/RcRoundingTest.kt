package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * [roundHalfUpToInt] against `Math.round(float)`, which AndroidX rounds with (`OP_ROUND`,
 * AnimatedFloatExpression.java:928; StringUtils.java:91).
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

  /**
   * Ported from AndroidX remote-core `AnimatedFloatExpressionTest` (`allOperatorsTest`, line 99,
   * and `testAdvanceOperators`, line 379, in
   * remote-core/src/test/java/androidx/compose/remote/core/ AnimatedFloatExpressionTest.java):
   * `round(4.45)` is `Math.round(4.45f)`, 4, and `1.2 ROUND` is `Math.round(1.2f)`, 1.
   */
  @Test
  fun androidxAnimatedFloatExpressionTestRoundCases() {
    val evaluator = RcFloatExpressionEvaluator()
    for ((value, expected) in ANDROIDX_ROUND_CASES) {
      assertEquals(
        expected,
        evaluator.evaluate(listOf(RcFloatWord.literal(value), ROUND)),
        "$value",
      )
    }
  }

  private companion object {
    /** AndroidX `AnimatedFloatExpressionTest`'s round inputs and their `Math.round` results. */
    val ANDROIDX_ROUND_CASES = listOf(4.45f to 4f, 1.2f to 1f)

    /** AndroidX `OP_ROUND` (AnimatedFloatExpression.java:798). */
    val ROUND = RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 17)

    /**
     * Each value and `Math.round(float)` of it (Java SE docs): ties go up (2.5 -> 3, -2.5 -> -2),
     * NaN is 0, and past `Int` saturates. 0.49999997f and 8388609f are the inputs where a float sum
     * (`+ 0.5f`) would round wrongly to 1 and 8388610.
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
      )
  }
}
