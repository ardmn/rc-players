package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation

/**
 * The loop operations a frame may run in all: AndroidX `Limits.MAX_OP_COUNT` (Limits.java:24),
 * which AndroidX spends on every operation and throws past; here only loops spend it, and stop.
 * Swift twin: `NativeSwiftDocumentDecoder.maxOpCount`.
 */
private const val MAX_OP_COUNT = 20_000

/**
 * A frame's loop budget, spent per pass and body operation (LoopOperation.java:126-140) by the
 * document's loops in document order. Unlike AndroidX, only loops count, and a pass that would not
 * fit stops its loop instead of throwing; a loop outside the document has the whole budget.
 *
 * Known limitation: a loop that stops running keeps its last count, where AndroidX recounts.
 *
 * AndroidX counterpart: `RemoteContext.incrementOpCount`, remote-core
 * androidx/compose/remote/core/RemoteContext.java:1144.
 */
internal class RcLoopBudget(private val documentLoops: List<RcLoopOperation>) {
  /** How deep [run] is nested, and the operations its outermost loop has left. */
  private var depth = 0
  private var operationsLeft = 0

  /** The operations each of [documentLoops] used, with every loop in it, when it last ran. */
  private val operationsUsedByLoop = IntArray(documentLoops.size)

  /** `operationsUsedByEarlierLoops[i]`: the sum of [operationsUsedByLoop] below `i`. */
  private val operationsUsedByEarlierLoops = IntArray(documentLoops.size + 1)

  /**
   * How many of [operationsUsedByEarlierLoops] past the first are current: loops run in document
   * order, so each outermost loop extends them by one.
   */
  private var validPrefixSums = 0

  /** The ordinal of the outermost loop that ran last: the next one is usually the one after it. */
  private var lastOrdinal = -1

  /**
   * Runs [loop], whose `takePass` spends [passCost] and says whether the pass fits whole. Cost:
   * amortised O(1) per outermost loop when loops run in document order, O(L) otherwise.
   */
  fun run(operation: RcLoopOperation, passCost: Int, loop: (takePass: () -> Boolean) -> Unit) {
    val ordinal = if (depth == 0) ordinalOf(operation) else -1
    if (depth == 0) operationsLeft = MAX_OP_COUNT - operationsUsedBefore(ordinal)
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
      if (ordinal >= 0) {
        operationsUsedByLoop[ordinal] = operationsAtStart - operationsLeft
        validPrefixSums = minOf(validPrefixSums, ordinal)
        lastOrdinal = ordinal
      }
    }
  }

  /**
   * [operation]'s place in [documentLoops], or -1 for a loop outside the document: O(1) for the
   * loop after the last one or the frame's first, a scan otherwise.
   */
  private fun ordinalOf(operation: RcLoopOperation): Int {
    val next = lastOrdinal + 1
    return when {
      next < documentLoops.size && documentLoops[next] === operation -> next
      documentLoops.isNotEmpty() && documentLoops[0] === operation -> 0
      else -> documentLoops.indexOfFirst { it === operation }
    }
  }

  /** The operations the loops before [ordinal] used; none before a loop outside the document. */
  private fun operationsUsedBefore(ordinal: Int): Int {
    while (validPrefixSums < ordinal) {
      operationsUsedByEarlierLoops[validPrefixSums + 1] =
        operationsUsedByEarlierLoops[validPrefixSums] + operationsUsedByLoop[validPrefixSums]
      validPrefixSums++
    }
    return if (ordinal < 0) 0 else operationsUsedByEarlierLoops[ordinal]
  }
}
