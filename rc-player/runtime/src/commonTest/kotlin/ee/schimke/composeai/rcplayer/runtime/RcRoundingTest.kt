package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * [roundHalfUpToInt] against `Math.round(float)`, which AndroidX rounds with (`OP_ROUND`,
 * AnimatedFloatExpression.java:936; StringUtils.java:91).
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

  private companion object {
    /** AndroidX `OP_ROUND` (AnimatedFloatExpression.java:806). */
    val ROUND = RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 17)

    /**
     * Each value and `Math.round(float)` of it (Java SE docs): ties go up (2.5 -> 3, -2.5 -> -2),
     * NaN is 0, and past `Int` saturates. 0.49999997f and 8388609f are the inputs where a float sum
     * (`+ 0.5f`) would round wrongly to 1 and 8388610. 4.45f and 1.2f are AndroidX's own cases,
     * from remote-core `AnimatedFloatExpressionTest` (`allOperatorsTest`, `testAdvanceOperators`).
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
