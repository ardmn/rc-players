package ee.schimke.composeai.rcplayer.runtime

import kotlin.math.max
import kotlin.math.min

/**
 * The loop operations a paint may run in all: AndroidX `Limits.MAX_OP_COUNT` (Limits.java:24),
 * which AndroidX spends on every operation and throws past; here only loops spend it, and stop.
 * Swift twin: `NativeSwiftDocumentDecoder.maxOpCount`.
 */
private const val MAX_OP_COUNT = 20_000

/**
 * The loop budget, a pass and each body operation costing one (LoopOperation.java:126-140). Compose
 * redraws each top-level drawing alone, so each counts from zero per pass after what the others
 * used last; AndroidX counts from zero per paint (CoreDocument.java:2357).
 *
 * Confined to the thread that composes and draws, as the rest of [RcPlayerState] is.
 *
 * AndroidX counterpart: `RemoteContext.incrementOpCount`, remote-core
 * androidx/compose/remote/core/RemoteContext.java:1144.
 */
internal class RcLoopBudget(private val requestRepaint: () -> Unit) {
  /** A top-level drawing's passes: what they ran, and whether one is in progress. */
  private class DrawingPasses(val drawingKey: Any) {
    /** What its last complete pass ran. */
    var lastPassOperations = 0

    /** What its pass in progress has run so far. */
    var currentPassOperations = 0

    /** Whether a pass of it is in progress: from its start until the nest it started in ends. */
    var inProgress = false

    /** Whether its last complete pass stopped a loop for want of budget. */
    var lastPassCutShort = false

    /** Whether its pass in progress has stopped a loop for want of budget. */
    var currentPassCutShort = false

    /** Whether it was released while its pass was in progress: it goes when that pass ends. */
    var releaseWhenPassEnds = false

    /** What it holds of the budget: a pass in progress holds at least its last pass's total. */
    val heldOperations: Int
      get() = if (inProgress) max(lastPassOperations, currentPassOperations) else lastPassOperations
  }

  /** Each live drawing's passes, by the key its host gave it. */
  private val drawings = HashMap<Any, DrawingPasses>()

  /** The sum of every live drawing's [DrawingPasses.heldOperations]. */
  private var operationsHeldByDrawings = 0

  /** Live drawings whose last pass was cut short: they draw more once budget frees. */
  private var cutShortDrawingCount = 0

  /**
   * The drawing passes in progress, innermost last; null for an unpainted one (an INVISIBLE
   * component), whose loops run no pass, as AndroidX does not paint it.
   */
  private val passesInProgress = ArrayList<DrawingPasses?>()

  /**
   * How many passes and loops outside any drawing are in progress. Together they are one nest:
   * whatever a nest runs (a drawing drawn again and again inside a loop included) stays within the
   * budget, and the drawings it started end their passes when it ends.
   */
  private var nestDepth = 0
  private var operationsSpentInNest = 0
  private val passesStartedInNest = ArrayList<DrawingPasses>()

  /**
   * Runs [block] as a pass of the drawing keyed [drawingKey]. A painted pass records its total; an
   * unpainted one releases that drawing's total and runs no loop. Drawn again inside the same nest
   * (`DrawContent` in a loop), it adds to one pass.
   */
  fun <T> inPass(drawingKey: Any, painted: Boolean, block: () -> T): T {
    val drawingPasses =
      if (painted) {
        drawings.getOrPut(drawingKey) { DrawingPasses(drawingKey) }
      } else {
        release(drawingKey)
        null
      }
    return inNest {
      if (drawingPasses != null && !drawingPasses.inProgress) {
        drawingPasses.inProgress = true
        drawingPasses.currentPassOperations = 0
        drawingPasses.currentPassCutShort = false
        passesStartedInNest += drawingPasses
      }
      passesInProgress += drawingPasses
      try {
        block()
      } finally {
        passesInProgress.removeAt(passesInProgress.lastIndex)
      }
    }
  }

  /**
   * Forgets the total of the drawing keyed [drawingKey], as for a component that left the
   * composition, and asks for a repaint when another drawing was cut short of what it held. During
   * its own pass, it goes when that ends.
   */
  fun release(drawingKey: Any) {
    val drawingPasses = drawings[drawingKey] ?: return
    if (drawingPasses.inProgress) {
      drawingPasses.releaseWhenPassEnds = true
    } else {
      drawings.remove(drawingKey)
      operationsHeldByDrawings -= drawingPasses.heldOperations
      if (drawingPasses.lastPassCutShort) cutShortDrawingCount--
      if (drawingPasses.heldOperations > 0 && cutShortDrawingCount > 0) requestRepaint()
    }
  }

  /**
   * Runs [loop], whose `takePass` spends [passCost] and says whether the pass fits whole. A loop
   * outside any drawing (a themed colour's replay, an action) is not painted: it does not count
   * what drawings hold, and records nothing.
   */
  fun run(passCost: Int, loop: (takePass: () -> Boolean) -> Unit) {
    val drawingPasses = passesInProgress.lastOrNull()
    val unpainted = passesInProgress.isNotEmpty() && drawingPasses == null
    inNest { loop { !unpainted && spend(drawingPasses = drawingPasses, passCost = passCost) } }
  }

  private inline fun <T> inNest(block: () -> T): T {
    if (nestDepth++ == 0) operationsSpentInNest = 0
    return try {
      block()
    } finally {
      if (--nestDepth == 0) endNest()
    }
  }

  /**
   * Spends [passCost] if the nest has it left and, in [drawingPasses]' pass, what the other
   * drawings hold and the pass so far leave it.
   */
  private fun spend(drawingPasses: DrawingPasses?, passCost: Int): Boolean {
    val leftInNest = MAX_OP_COUNT - operationsSpentInNest
    val leftInDrawing =
      drawingPasses?.let {
        val heldByOtherDrawings = operationsHeldByDrawings - it.heldOperations
        MAX_OP_COUNT - heldByOtherDrawings - it.currentPassOperations
      } ?: leftInNest
    val fits = min(leftInNest, leftInDrawing) >= passCost
    if (fits) {
      operationsSpentInNest += passCost
      drawingPasses?.let {
        val heldBefore = it.heldOperations
        it.currentPassOperations += passCost
        operationsHeldByDrawings += it.heldOperations - heldBefore
      }
    } else {
      drawingPasses?.currentPassCutShort = true
    }
    return fits
  }

  /**
   * Ends the passes the nest started, then asks for a repaint when one fell while another drawing
   * was cut short: that drawing can now draw more. Passes the same size as the last ask none.
   */
  private fun endNest() {
    val started = passesStartedInNest.toList()
    passesStartedInNest.clear()
    val fallen = started.filter(::endPass)
    val othersCutShort =
      when (fallen.size) {
        0 -> false
        1 -> cutShortDrawingCount > fallen.count { it.lastPassCutShort }
        else -> cutShortDrawingCount > 0
      }
    if (othersCutShort) requestRepaint()
  }

  /** Stores [drawingPasses]' pass in progress as its last; whether it ran fewer than the last. */
  private fun endPass(drawingPasses: DrawingPasses): Boolean {
    val fell = drawingPasses.currentPassOperations < drawingPasses.lastPassOperations
    operationsHeldByDrawings += drawingPasses.currentPassOperations - drawingPasses.heldOperations
    drawingPasses.inProgress = false
    drawingPasses.lastPassOperations = drawingPasses.currentPassOperations
    if (drawingPasses.lastPassCutShort) cutShortDrawingCount--
    drawingPasses.lastPassCutShort = drawingPasses.currentPassCutShort
    if (drawingPasses.lastPassCutShort) cutShortDrawingCount++
    if (drawingPasses.releaseWhenPassEnds) release(drawingPasses.drawingKey)
    return fell
  }
}
