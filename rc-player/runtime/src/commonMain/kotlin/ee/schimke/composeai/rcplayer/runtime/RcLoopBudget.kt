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

  /**
   * Runs [loop], whose `takePass` spends [passCost] and says whether the pass fits whole. Cost:
   * O(L) per outermost loop for L document loops.
   */
  fun run(operation: RcLoopOperation, passCost: Int, loop: (takePass: () -> Boolean) -> Unit) {
    val ordinal = if (depth == 0) documentLoops.indexOfFirst { it === operation } else -1
    if (depth == 0) {
      val usedByEarlierLoops = (0 until ordinal).sumOf { operationsUsedByLoop[it] }
      operationsLeft = MAX_OP_COUNT - usedByEarlierLoops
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
