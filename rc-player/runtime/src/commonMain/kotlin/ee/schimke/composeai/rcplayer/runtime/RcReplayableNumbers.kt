package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcOperation

/**
 * What an action computes again when it copies a computed text: the text operations
 * ([RcPlayerState]'s `textProducers`) and the number expressions they read.
 */
internal class RcActionReplay(
  val textProducers: Map<Int, RcOperation>,
  val replayableNumbers: Set<Int>,
)

/** Numbers an action computed for one text, which it never writes back to the player. */
internal class RcScratchNumbers {
  val floats = mutableMapOf<Int, Float>()
  val integers = mutableMapOf<Int, Int>()
  val computed = mutableSetOf<Int>()
}

/**
 * The number expressions an action may compute again, by the rule text follows: an id's sole
 * writer, run every frame, not animated, reading only values no expression writes or replayable
 * ones, in no cycle. Any other keeps the value the last frame left, as an accumulator (`x = x + 1`)
 * or a branch that did not run must.
 */
internal object RcReplayableNumbers {
  /** [scoped]: ids written more than once or in a body that may skip frames. */
  fun of(
    integerExpressions: Map<Int, RcIntegerExpression>,
    floatExpressions: Map<Int, RcFloatExpression>,
    scoped: Set<Int>,
  ): Set<Int> {
    fun inputs(id: Int): List<Int>? =
      integerExpressions[id]?.let(::inputs)
        ?: floatExpressions[id]?.takeIf { it.animation == null }?.let(::inputs)
    val replayable = mutableMapOf<Int, Boolean>()
    fun isReplayable(id: Int, path: MutableSet<Int>): Boolean {
      if (id !in integerExpressions && id !in floatExpressions) return true
      replayable[id]?.let {
        return it
      }
      // An expression met again on its own path is in a cycle.
      if (!path.add(id)) return false
      val reads = inputs(id)
      val result = id !in scoped && reads != null && reads.all { isReplayable(it, path) }
      path.remove(id)
      replayable[id] = result
      return result
    }
    return (integerExpressions.keys + floatExpressions.keys)
      .filter { isReplayable(it, mutableSetOf()) }
      .toSet()
  }

  /** The ids [expression] reads. */
  fun inputs(expression: RcIntegerExpression): List<Int> =
    expression.values.filterIndexed { index, token ->
      expression.isMarked(index) && token < RcIntegerExpression.OFFSET
    }

  /** The ids [expression] reads. */
  fun inputs(expression: RcFloatExpression): List<Int> =
    expression.expression.mapNotNull { it.referencedId }
}
