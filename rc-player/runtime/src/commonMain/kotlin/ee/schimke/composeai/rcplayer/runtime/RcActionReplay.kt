package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcOperation

/**
 * The float and integer view AndroidX `RemoteComposeState` keeps per id. The player's store and an
 * action's scratch store both write through [writeFloat] and [writeInteger].
 */
internal interface RcNumberViews {
  fun float(id: Int): Float?

  fun integer(id: Int): Int?

  fun put(id: Int, float: Float, integer: Int)
}

/** `updateFloat`: both views, the float through [floatAsStored]. */
internal fun RcNumberViews.writeFloat(id: Int, value: Float) =
  put(id, float = floatAsStored(previous = float(id) ?: 0f, value = value), integer = value.toInt())

/** `updateInteger`: an integer equal to the one held changes neither view. */
internal fun RcNumberViews.writeInteger(id: Int, value: Int) {
  if (integer(id) == value) return
  put(id, float = value.toFloat(), integer = value)
}

/** Numbers an action computed for one text over [stored], which it never writes back. */
internal class RcScratchNumbers(private val stored: RcNumberViews) : RcNumberViews {
  private val floatValues = mutableMapOf<Int, Float>()
  private val integerValues = mutableMapOf<Int, Int>()
  val computedFloats: Map<Int, Float> = floatValues
  val computedIntegers: Map<Int, Int> = integerValues

  override fun float(id: Int): Float? = floatValues[id] ?: stored.float(id)

  override fun integer(id: Int): Int? = integerValues[id] ?: stored.integer(id)

  override fun put(id: Int, float: Float, integer: Int) {
    floatValues[id] = float
    integerValues[id] = integer
  }
}

/**
 * The producer that wrote each id in the frames so far, and when it last ran; an id two producers
 * wrote has none. An action runs again only what a frame runs.
 */
internal class RcFrameWriters {
  private val writers = mutableMapOf<Int, RcOperation?>()
  private val lastRuns = mutableMapOf<Int, Long>()
  private var runs = 0L

  val ids: Set<Int>
    get() = writers.keys

  /** Notes that [operation] just wrote [id]. */
  fun record(id: Int, operation: RcOperation) {
    lastRuns[id] = ++runs
    if (!writers.containsKey(id)) writers[id] = operation
    else if (writers[id] != operation) writers[id] = null
  }

  /** The one producer that wrote [id], or null when none or several did. */
  fun sole(id: Int): RcOperation? = writers[id]

  /**
   * Whether [id]'s producer read each of [inputs] as it stands: none was written since, or by it,
   * as a frame that reads a value a later operation writes reads the last frame's.
   */
  fun readCurrent(id: Int, inputs: List<Int>): Boolean {
    val ran = lastRuns[id] ?: return false
    return inputs.none { (lastRuns[it] ?: return@none false) >= ran }
  }

  fun clear() {
    writers.clear()
    lastRuns.clear()
  }
}

/**
 * The graph of text operations and number expressions an action runs again for a copied text; a
 * node a frame did not run, or that is not sole, pure and acyclic, keeps the frame's value.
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
