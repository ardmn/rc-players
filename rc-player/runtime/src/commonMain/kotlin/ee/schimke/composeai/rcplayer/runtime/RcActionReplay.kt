package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression

/** Numbers an action computed for one text, which it never writes back to the player. */
internal class RcScratchNumbers {
  val floats = mutableMapOf<Int, Float>()
  val integers = mutableMapOf<Int, Int>()
}

/**
 * The graph an action computes a copied text over: one node per output id, a text operation or a
 * number expression. A node is replayable when it is its id's sole writer, runs every frame, is
 * pure, is in no cycle and reads only unwritten or replayable ids; any other keeps the frame's
 * value, as an accumulator (`x = x + 1`) or a skipped branch must.
 */
internal object RcActionReplay {
  /**
   * The replayable ids among [candidates].
   *
   * @param isWritten whether any operation writes the id; an unwritten id is a plain value.
   * @param required the ids a node must find replayable, or null when the node itself is not.
   */
  fun replayable(
    candidates: Set<Int>,
    isWritten: (Int) -> Boolean,
    required: (Int) -> List<Int>?,
  ): Set<Int> {
    val replayable = mutableMapOf<Int, Boolean>()
    for (root in candidates) {
      if (root in replayable) continue
      // Inputs first, with an explicit stack: a document may chain many operations.
      val pending = ArrayDeque(listOf(root to false))
      val onPath = mutableSetOf<Int>()
      while (pending.isNotEmpty()) {
        val (id, inputsDone) = pending.removeLast()
        if (!isWritten(id)) {
          replayable[id] = true
          continue
        }
        if (id in replayable) continue
        val reads = required(id)
        when {
          reads == null -> replayable[id] = false
          inputsDone -> {
            onPath -= id
            replayable[id] = reads.all { replayable[it] == true }
          }
          // An operation met again on its own path is in a cycle.
          !onPath.add(id) -> replayable[id] = false
          else -> {
            pending.addLast(id to true)
            reads.filter { it !in replayable }.forEach { pending.addLast(it to false) }
          }
        }
      }
    }
    return candidates.filter { replayable[it] == true }.toSet()
  }

  /**
   * [root] and the ids it reads through [inputs], inputs first, each once; an id [inputs] has none
   * for is skipped.
   */
  fun inputsFirst(root: Int, inputs: (Int) -> List<Int>?): List<Int> {
    val order = mutableListOf<Int>()
    val visited = mutableSetOf<Int>()
    val pending = ArrayDeque(listOf(root to false))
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
