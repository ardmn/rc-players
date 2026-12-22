package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcVersion

/** The quiet-NaN bits AndroidX `Utils.asNan` ORs a value id into to make a float reference. */
internal const val NAN_REFERENCE_BITS = 0x7fc00000

/** A float word that reads the value at [valueId] instead of carrying a literal. */
internal fun floatReference(valueId: Int) = RcFloatWord(NAN_REFERENCE_BITS or valueId)

/** AndroidX's float operator numbers (`AnimatedFloatExpression.java:38-56`). */
internal object RcFloatOperator {
  const val ADD = RcFloatExpressionEvaluator.OFFSET + 1
  const val SUB = RcFloatExpressionEvaluator.OFFSET + 2
  const val MUL = RcFloatExpressionEvaluator.OFFSET + 3
  const val DIV = RcFloatExpressionEvaluator.OFFSET + 4
  const val MIN = RcFloatExpressionEvaluator.OFFSET + 6
  const val MAX = RcFloatExpressionEvaluator.OFFSET + 7
}

/** A document of [operations] under the version-0.1 header the runtime tests use. */
internal fun valueDocument(vararg operations: RcOperation) =
  RcDocument(RcHeader(RcVersion(0, 1, 0)), operations.toList())

/** Applies [operations] as the content pass of the current frame. */
internal fun RcPlayerState.applyAll(vararg operations: RcOperation) =
  applyContentStateOperations(operations.map { RcLinkedNode.Operation(it) })

/** Begins a frame and applies [operations] as its content pass. */
internal fun RcPlayerState.runPass(vararg operations: RcOperation) {
  beginFrame()
  applyAll(*operations)
}

/** `outputId = left + right`. */
internal fun floatSum(outputId: Int, left: RcFloatWord, right: RcFloatWord) =
  RcFloatExpression(outputId, listOf(left, right, operator(RcFloatOperator.ADD)), null)

/** `outputId = left * right`. */
internal fun floatProduct(outputId: Int, left: RcFloatWord, right: RcFloatWord) =
  RcFloatExpression(outputId, listOf(left, right, operator(RcFloatOperator.MUL)), null)

/** `outputId = dividend / divisor`. */
internal fun floatQuotient(outputId: Int, dividend: RcFloatWord, divisor: RcFloatWord) =
  RcFloatExpression(outputId, listOf(dividend, divisor, operator(RcFloatOperator.DIV)), null)

/** A float expression whose only word is the literal [result]. */
internal fun floatExpressionOf(outputId: Int, result: Float) =
  RcFloatExpression(outputId, listOf(RcFloatWord.literal(result)), null)

/** `outputId = [sourceId]`: the integer view of whatever [sourceId] holds. */
internal fun integerCopy(outputId: Int, sourceId: Int) =
  RcIntegerExpression(outputId, markedSlots(0), listOf(sourceId))

/** `outputId = [sourceId] + addend`. */
internal fun integerSum(outputId: Int, sourceId: Int, addend: Int) =
  RcIntegerExpression(
    outputId,
    markedSlots(0, 2),
    listOf(sourceId, addend, RcIntegerExpression.ADD),
  )

/** `outputId = [sourceId] xor mask`. */
internal fun integerXor(outputId: Int, sourceId: Int, mask: Int) =
  RcIntegerExpression(
    outputId,
    markedSlots(0, 2),
    listOf(sourceId, mask, RcIntegerExpression.XOR),
  )

/** `outputId = left operator right`, both operands literals. */
internal fun integerOfLiterals(outputId: Int, left: Int, right: Int, operator: Int) =
  RcIntegerExpression(outputId, markedSlots(2), listOf(left, right, operator))

/** An [RcIntegerExpression] mask marking [slots] as ids or operators rather than literals. */
private fun markedSlots(vararg slots: Int) = slots.fold(0) { mask, slot -> mask or (1 shl slot) }

private fun operator(operator: Int) = RcFloatExpressionEvaluator.operatorWord(operator)
