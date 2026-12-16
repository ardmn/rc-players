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
 * Expressions an action may compute again for a copied text: sole writer, every frame, pure, in no
 * cycle, reading only such values; others (`x = x + 1`, a skipped branch) keep the frame's value.
 */
internal object RcReplayableNumbers {
  /**
   * @param floatInputs the ids a float expression reads, or null when its value depends on more.
   * @param scoped ids written more than once or in a body that may skip frames.
   */
  fun of(
    integerExpressions: Map<Int, RcIntegerExpression>,
    floatExpressions: Map<Int, RcFloatExpression>,
    floatInputs: (RcFloatExpression) -> List<Int>?,
    scoped: Set<Int>,
  ): Set<Int> {
    fun inputs(id: Int): List<Int>? =
      integerExpressions[id]?.let(::inputs) ?: floatExpressions[id]?.let(floatInputs)
    val replayable = mutableMapOf<Int, Boolean>()
    val roots = integerExpressions.keys + floatExpressions.keys
    for (root in roots) {
      if (root in replayable) continue
      // Inputs first, with an explicit stack: a document may chain many expressions.
      val pending = ArrayDeque(listOf(root to false))
      val onPath = mutableSetOf<Int>()
      while (pending.isNotEmpty()) {
        val (id, inputsDone) = pending.removeLast()
        if (id !in integerExpressions && id !in floatExpressions) {
          replayable[id] = true
          continue
        }
        if (id in replayable) continue
        // Scoped first: reading a float's inputs builds its memo, which a skipped id must not get.
        val reads = if (id in scoped) null else inputs(id)
        when {
          reads == null -> replayable[id] = false
          inputsDone -> {
            onPath -= id
            replayable[id] = reads.all { replayable[it] == true }
          }
          // An expression met again on its own path is in a cycle.
          !onPath.add(id) -> replayable[id] = false
          else -> {
            pending.addLast(id to true)
            reads.filter { it !in replayable }.forEach { pending.addLast(it to false) }
          }
        }
      }
    }
    return roots.filter { replayable[it] == true }.toSet()
  }

  /**
   * [roots] and the ids they read through [inputs], inputs first, skipping ids in [visited] and
   * those [inputs] has none for; iterative, as a document may chain many expressions.
   */
  fun inputsFirst(
    roots: List<Int>,
    visited: MutableSet<Int>,
    inputs: (Int) -> List<Int>?,
  ): List<Int> {
    val order = mutableListOf<Int>()
    val pending = ArrayDeque(roots.reversed().map { it to false })
    while (pending.isNotEmpty()) {
      val (id, inputsQueued) = pending.removeLast()
      val reads = inputs(id) ?: continue
      if (inputsQueued) {
        order += id
      } else if (visited.add(id)) {
        pending.addLast(id to true)
        reads.filter { it !in visited }.forEach { pending.addLast(it to false) }
      }
    }
    return order
  }

  /** The ids [expression] reads. */
  fun inputs(expression: RcIntegerExpression): List<Int> =
    expression.values.filterIndexed { index, token ->
      expression.isMarked(index) && token < RcIntegerExpression.OFFSET
    }
}
