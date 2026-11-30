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
  private class DrawingPasses(val drawing: Any) {
    /** What its last complete pass ran. */
    var lastPass = 0

    /** What its pass in progress has run so far. */
    var currentPass = 0

    /** Whether a pass of it is in progress: from its start until the nest it started in ends. */
    var inProgress = false

    /** Whether its last complete pass stopped a loop for want of budget. */
    var lastPassCutShort = false

    /** Whether its pass in progress has stopped a loop for want of budget. */
    var currentPassCutShort = false

    /** Whether it was released while its pass was in progress: it goes when that pass ends. */
    var releaseWhenPassEnds = false

    /** What it holds of the budget: a pass in progress holds at least its last pass's total. */
    val held: Int
      get() = if (inProgress) max(lastPass, currentPass) else lastPass
  }

  /** Each live drawing's passes, by the key its host gave it. */
  private val drawings = HashMap<Any, DrawingPasses>()

  /** The sum of every live drawing's [DrawingPasses.held]. */
  private var heldByDrawings = 0

  /** Live drawings whose last pass was cut short: they draw more once budget frees. */
  private var cutShortDrawings = 0

  /**
   * The drawing passes in progress, innermost last; null for an unpainted one (an INVISIBLE
   * component), whose loops run no pass, as AndroidX does not paint it.
   */
  private val passes = ArrayList<DrawingPasses?>()

  /**
   * How many passes and loops outside any drawing are in progress. Together they are one nest:
   * whatever a nest runs (a drawing drawn again and again inside a loop included) stays within the
   * budget, and the drawings it started end their passes when it ends.
   */
  private var nestDepth = 0
  private var spentInNest = 0
  private val startedInNest = ArrayList<DrawingPasses>()

  /**
   * Runs [drawing]'s [block] as a pass of it. A painted pass records its total; an unpainted one
   * releases [drawing]'s and runs no loop. Drawn again inside the same nest (`DrawContent` in a
   * loop), it adds to one pass.
   */
  fun <T> inPass(drawing: Any, painted: Boolean, block: () -> T): T {
    val drawingPasses =
      if (painted) {
        drawings.getOrPut(drawing) { DrawingPasses(drawing) }
      } else {
        release(drawing)
        null
      }
    return inNest {
      if (drawingPasses != null && !drawingPasses.inProgress) {
        drawingPasses.inProgress = true
        drawingPasses.currentPass = 0
        drawingPasses.currentPassCutShort = false
        startedInNest += drawingPasses
      }
      passes += drawingPasses
      try {
        block()
      } finally {
        passes.removeAt(passes.lastIndex)
      }
    }
  }

  /**
   * Forgets [drawing]'s total, as for a component that left the composition, and asks for a repaint
   * when another drawing was cut short of what it held. During its own pass, it goes when that
   * ends.
   */
  fun release(drawing: Any) {
    val passes = drawings[drawing] ?: return
    if (passes.inProgress) {
      passes.releaseWhenPassEnds = true
      return
    }
    drawings.remove(drawing)
    heldByDrawings -= passes.held
    if (passes.lastPassCutShort) cutShortDrawings--
    if (passes.held > 0 && cutShortDrawings > 0) requestRepaint()
  }

  /**
   * Runs [loop], whose `takePass` spends [passCost] and says whether the pass fits whole. A loop
   * outside any drawing (a themed colour's replay, an action) is not painted: it does not count
   * what drawings hold, and records nothing.
   */
  fun run(passCost: Int, loop: (takePass: () -> Boolean) -> Unit) {
    val drawing = passes.lastOrNull()
    val unpainted = passes.isNotEmpty() && drawing == null
    inNest { loop { !unpainted && spend(drawing, passCost) } }
  }

  private inline fun <T> inNest(block: () -> T): T {
    if (nestDepth++ == 0) spentInNest = 0
    try {
      return block()
    } finally {
      if (--nestDepth == 0) endNest()
    }
  }

  /**
   * Spends [passCost] if the nest has it left and, in [drawing]'s pass, what the other drawings
   * hold and the pass so far leave it.
   */
  private fun spend(drawing: DrawingPasses?, passCost: Int): Boolean {
    val leftInNest = MAX_OP_COUNT - spentInNest
    val leftInDrawing =
      drawing?.let {
        MAX_OP_COUNT - (heldByDrawings - it.held) - it.currentPass
      } ?: leftInNest
    val fits = min(leftInNest, leftInDrawing) >= passCost
    if (!fits) {
      drawing?.currentPassCutShort = true
      return false
    }
    spentInNest += passCost
    drawing?.let {
      val heldBefore = it.held
      it.currentPass += passCost
      heldByDrawings += it.held - heldBefore
    }
    return true
  }

  /**
   * Ends the passes the nest started, then asks for a repaint when one fell while another drawing
   * was cut short: that drawing can now draw more. Passes the same size as the last ask none.
   */
  private fun endNest() {
    val started = startedInNest.toList()
    startedInNest.clear()
    val fell = started.filter(::endPass)
    val othersCutShort =
      when (fell.size) {
        0 -> false
        1 -> cutShortDrawings - (if (fell.single().lastPassCutShort) 1 else 0) > 0
        else -> cutShortDrawings > 0
      }
    if (othersCutShort) requestRepaint()
  }

  /** Stores [passes]' pass; whether it fell below the last. */
  private fun endPass(passes: DrawingPasses): Boolean {
    val fell = passes.currentPass < passes.lastPass
    heldByDrawings += passes.currentPass - passes.held
    passes.inProgress = false
    passes.lastPass = passes.currentPass
    if (passes.lastPassCutShort) cutShortDrawings--
    passes.lastPassCutShort = passes.currentPassCutShort
    if (passes.lastPassCutShort) cutShortDrawings++
    if (passes.releaseWhenPassEnds) release(passes.drawing)
    return fell
  }
}
