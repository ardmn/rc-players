package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression

/** Numbers an action computed for one text, which it never writes back to the player. */
internal class RcScratchNumbers {
  private val floatValues = mutableMapOf<Int, Float>()
  private val integerValues = mutableMapOf<Int, Int>()
  val floats: Map<Int, Float> = floatValues
  val integers: Map<Int, Int> = integerValues

  /** Stores both views of a value already through [floatAsStored], as [RcPlayerState] does. */
  fun storeFloat(id: Int, value: Float) {
    floatValues[id] = value
    integerValues[id] = value.toInt()
  }

  fun storeInteger(id: Int, value: Int) {
    integerValues[id] = value
    floatValues[id] = value.toFloat()
  }
}

/**
 * The graph of text operations and number expressions an action runs again for a copied text; a
 * node that is not sole, every-frame, pure and acyclic keeps the frame's value (`x = x + 1`).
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
      if (inputsQueued) {
        order += id
      } else if (visited.add(id)) {
        // Read once per id: a list may name one input many times.
        val reads = inputs(id) ?: continue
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

/**
 * The float an id holds after [value] is written over [previous]: AndroidX writes only a value `!=`
 * the one it holds (RemoteComposeState.java:300), so a zero over a zero keeps its sign.
 */
internal fun floatAsStored(previous: Float, value: Float): Float =
  if (value == previous) previous else value
