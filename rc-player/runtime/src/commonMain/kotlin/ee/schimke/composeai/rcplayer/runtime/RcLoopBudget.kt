package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation

/**
 * The loop operations a frame may run in all: AndroidX `Limits.MAX_OP_COUNT` (Limits.java:24),
 * where AndroidX throws and this player stops the loop. Swift twin:
 * `NativeSwiftDocumentDecoder.maximumLoopOperationsPerDocument`.
 */
private const val MAX_LOOP_OPERATIONS_PER_FRAME = 20_000

/**
 * A frame's loop budget, spent as AndroidX spends it: every pass and body operation at every depth
 * (LoopOperation.java:126-140), the document's loops in document order.
 *
 * Compose redraws only what changed, so an outermost loop gets what the loops before it left when
 * they last ran; a loop that stops running (false conditional, GONE) keeps its last count, where
 * AndroidX recounts each paint (a known limitation).
 */
internal class RcLoopBudget(private val documentLoops: List<RcLoopOperation>) {
  /** How deep [run] is nested, and the operations its outermost loop has left. */
  private var depth = 0
  private var operationsLeft = 0

  /** The operations each of [documentLoops] used, with every loop in it, when it last ran. */
  private val operationsUsedByLoop = IntArray(documentLoops.size)

  /**
   * Runs [loop], whose `takePass` spends [passCost] and says whether the pass fits whole. Cost:
   * O(L) per outermost loop for L document loops.
   */
  fun run(operation: RcLoopOperation, passCost: Int, loop: (takePass: () -> Boolean) -> Unit) {
    val ordinal = if (depth == 0) documentLoops.indexOfFirst { it === operation } else -1
    if (depth == 0) {
      val usedByEarlierLoops = (0 until ordinal).sumOf { operationsUsedByLoop[it] }
      operationsLeft = MAX_LOOP_OPERATIONS_PER_FRAME - usedByEarlierLoops
    }
    val operationsAtStart = operationsLeft
    depth++
    try {
      loop {
        val fits = operationsLeft >= passCost
        if (fits) operationsLeft -= passCost
        fits
      }
    } finally {
      depth--
      if (ordinal >= 0) operationsUsedByLoop[ordinal] = operationsAtStart - operationsLeft
    }
  }
}
