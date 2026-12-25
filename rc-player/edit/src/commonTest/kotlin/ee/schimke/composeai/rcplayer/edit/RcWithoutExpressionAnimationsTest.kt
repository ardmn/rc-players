package ee.schimke.composeai.rcplayer.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.runtime.RcFloatExpressionEvaluator
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

val RcWithoutExpressionAnimationsTest by testSuite {
  test("strips animation so optimize folds constant expression") {
    val doc =
      document(
        RcFloatConstant(42, f(0f)),
        RcFloatExpression(
          id = 43,
          expression = listOf(ref(42), f(86f), op(3 /* MUL */)),
          animation = listOf(f(0.3f)),
        ),
      )

    // With animation intact, foldConstantExpressions leaves the expression alone.
    assertTrue(doc.foldConstantExpressions().operations.any { it is RcFloatExpression })

    val stripped = assertRoundTrips(doc.withoutExpressionAnimations())
    val expr =
      assertNotNull(stripped.operations.filterIsInstance<RcFloatExpression>().singleOrNull())
    assertNull(expr.animation)

    val folded = stripped.foldConstantExpressions()
    assertTrue(folded.operations.none { it is RcFloatExpression })
    val foldedConst = folded.operations.filterIsInstance<RcFloatConstant>().first { it.id == 43 }
    assertEquals(0f, foldedConst.value.value, 1e-4f)
  }

  test("returns same document when no expression has animation") {
    val doc =
      document(
        RcFloatConstant(42, f(1f)),
        RcFloatExpression(
          id = 43,
          expression = listOf(ref(42)),
          animation = null,
        ),
      )
    assertSame(doc, doc.withoutExpressionAnimations())
  }
}

private fun f(value: Float) = RcFloatWord.literal(value)

private fun ref(id: Int) = RcFloatWord(0x7fc00000 or id)

private fun op(operator: Int) =
  RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + operator)
