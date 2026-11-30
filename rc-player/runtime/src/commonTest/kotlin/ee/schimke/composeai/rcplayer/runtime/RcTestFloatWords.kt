package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcFloatWord

/** The NaN bits AndroidX's `Utils.asNan` ORs a variable id into (`v | -0x800000`). */
internal const val NAN_REFERENCE_BITS = 0xff800000.toInt()

/** A word that reads float variable [id], as `Utils.asNan(id)` encodes it. */
internal fun variableReference(id: Int): RcFloatWord = RcFloatWord(NAN_REFERENCE_BITS or id)

/** AndroidX `AnimatedFloatExpression.MUL` (AnimatedFloatExpression.java:44) as an operator word. */
internal val EXPRESSION_MULTIPLY: RcFloatWord =
  RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 3)
