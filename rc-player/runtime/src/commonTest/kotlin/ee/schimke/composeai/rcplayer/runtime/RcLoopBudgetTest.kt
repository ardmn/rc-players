package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

/**
 * The loop budget across drawings: each counts from zero after what the others used in their last
 * pass. Every loop costs two a pass, the pass and one body operation (LoopOperation.java:126-140).
 */
class RcLoopBudgetTest {
  private val state =
    RcPlayerState(
      RcDocument(RcHeader(RcVersion(major = 1, minor = 0, patch = 0)), operations = emptyList()),
    )
  private var repaints = 0

  init {
    state.onRepaint = { repaints++ }
  }

  private val first = Any()
  private val second = Any()

  /**
   * Ported from AndroidX RcPlayerOpCountTest.singleFrameExceedingMaxOpCount_...: past the cap
   * AndroidX throws and this player stops the loop; either way the next pass counts from zero.
   */
  @Test
  fun aDrawingCountsItsLoopsFromZeroInEveryPass() {
    state.drawPass(first, ENDLESS)

    assertEquals(listOf(PASSES_IN_BUDGET), state.drawPass(first, ENDLESS))
  }

  /**
   * Ported from AndroidX RcPlayerOpCountTest.multiFrameCanvasExecution_resetsOpCountPerFrame_...: a
   * drawing redrawn frame after frame runs its whole loop each time, never what earlier frames
   * spent.
   */
  @Test
  fun aDrawingRedrawnFrameAfterFrameNeverAccumulatesItsCount() {
    val frames = List(REDRAWN_FRAMES) { state.drawPass(first, PASSES_IN_BUDGET.toFloat()) }

    assertEquals(List(REDRAWN_FRAMES) { listOf(PASSES_IN_BUDGET) }, frames)
  }

  @Test
  fun aDrawingHasWhatTheOtherDrawingsLastPassLeft() {
    state.drawPass(first, FEW_PASSES)

    assertEquals(listOf(PASSES_IN_BUDGET - FEW_PASSES.toInt()), state.drawPass(second, ENDLESS))
  }

  @Test
  fun aDrawingThatStopsItsLoopLeavesTheBudgetAndAsksARepaint() {
    state.drawPass(first, ENDLESS)
    assertEquals(listOf(0), state.drawPass(second, ENDLESS), "cut short")

    state.drawPass(first, NO_PASSES)

    assertEquals(1, repaints)
    assertEquals(listOf(PASSES_IN_BUDGET), state.drawPass(second, ENDLESS))
  }

  /** A function called with two loop sizes: its drawing's total is the same every pass. */
  @Test
  fun aStaticDrawingRunningOneLoopAtTwoSizesAsksNoRepaint() {
    val frames =
      List(STATIC_FRAMES) {
        state.drawPass(first, FEW_PASSES, FEWER_PASSES).also { state.drawPass(second, ENDLESS) }
      }

    assertEquals(0, repaints)
    assertEquals(List(STATIC_FRAMES) { listOf(FEW_PASSES.toInt(), FEWER_PASSES.toInt()) }, frames)
  }

  /**
   * A child drawn inside its parent (`DrawContent`) sees what it sees when redrawn alone: the
   * parent in progress holds its last pass, the loop it has yet to run included.
   */
  @Test
  fun aChildDrawnInsideItsParentHasWhatItHasDrawnAlone() {
    val parent = first
    val child = second
    fun drawParent(childPasses: Float): Int {
      var passesOfChild = 0
      state.inDrawingPass(parent, painted = true) {
        state.runLoop(FEW_PASSES)
        passesOfChild = state.drawPass(child, childPasses).single()
        state.runLoop(FEWER_PASSES)
      }
      return passesOfChild
    }
    drawParent(FEW_PASSES)

    val inside = drawParent(ENDLESS)
    val alone = state.drawPass(child, ENDLESS).single()

    assertEquals(inside, alone)
    assertEquals(inside, drawParent(ENDLESS), "drawn inside again")
  }

  /**
   * A parent that shrinks while the child drawn inside it grows: the child is cut short by the
   * parent's last pass, so the repaint is asked once both passes have ended.
   */
  @Test
  fun aParentThatFreesBudgetItsChildWasCutShortOfAsksARepaint() {
    val parent = first
    val child = second
    fun drawFrame(parentPasses: Float, childPasses: Float) =
      state.inDrawingPass(parent, painted = true) {
        state.runLoop(parentPasses)
        state.drawPass(child, childPasses).single()
      }
    drawFrame(parentPasses = ENDLESS, childPasses = NO_PASSES)

    val childPasses = drawFrame(parentPasses = FEW_PASSES, childPasses = ENDLESS)

    assertEquals(0, childPasses, "cut short by the parent's last pass")
    assertEquals(1, repaints)
    assertEquals(
      PASSES_IN_BUDGET - FEW_PASSES.toInt(),
      drawFrame(parentPasses = FEW_PASSES, childPasses = ENDLESS),
    )
  }

  /** AndroidX does not paint an INVISIBLE component: its loops run no pass and record nothing. */
  @Test
  fun anUnpaintedDrawingLeavesTheBudgetAndRunsNoLoop() {
    state.drawPass(first, ENDLESS)
    state.drawPass(second, ENDLESS)

    val unpainted = state.drawPass(first, ENDLESS, painted = false)

    assertEquals(listOf(0), unpainted)
    assertEquals(1, repaints)
    assertEquals(listOf(PASSES_IN_BUDGET), state.drawPass(second, ENDLESS))
    state.drawPass(first, ENDLESS, painted = false)
    assertEquals(listOf(PASSES_IN_BUDGET), state.drawPass(second, ENDLESS))
  }

  @Test
  fun aReleasedDrawingLeavesTheBudgetAndAsksARepaint() {
    state.drawPass(first, ENDLESS)
    state.drawPass(second, ENDLESS)

    state.releaseDrawing(first)

    assertEquals(1, repaints)
    assertEquals(listOf(PASSES_IN_BUDGET), state.drawPass(second, ENDLESS))
  }

  @Test
  fun freeingBudgetNoDrawingWasCutShortOfAsksNoRepaint() {
    state.drawPass(first, FEW_PASSES)
    state.drawPass(second, FEW_PASSES)

    state.drawPass(first, NO_PASSES)
    state.releaseDrawing(second)

    assertEquals(0, repaints)
  }

  /**
   * A loop outside any drawing (a themed colour's replay, an action) is not painted: it has the
   * whole budget, whatever drawings hold, and records nothing.
   */
  @Test
  fun aLoopOutsideAnyDrawingHasTheWholeBudgetAndRecordsNothing() {
    state.drawPass(first, ENDLESS)

    assertEquals(PASSES_IN_BUDGET, state.runLoop(ENDLESS))
    assertEquals(PASSES_IN_BUDGET, state.runLoop(ENDLESS), "the next one too")
    assertEquals(listOf(0), state.drawPass(second, ENDLESS), "the drawing still holds it")
  }

  /**
   * A child drawn several times inside one pass of its parent (`DrawContent` in a loop) adds up to
   * one pass, which ends with its parent's: a static document asks no repaint.
   */
  @Test
  fun aChildDrawnSeveralTimesInsideItsParentCountsOnePass() {
    val parent = first
    val child = second
    val other = Any()
    fun drawFrame(): Int {
      var passesOfChild = 0
      state.inDrawingPass(parent, painted = true) {
        for (passes in listOf(FEW_PASSES, FEWER_PASSES, NO_PASSES)) {
          passesOfChild += state.drawPass(child, passes).single()
        }
      }
      return passesOfChild + state.drawPass(other, ENDLESS).single()
    }

    val frames = List(STATIC_FRAMES) { drawFrame() }

    assertEquals(0, repaints)
    assertEquals(
      List(STATIC_FRAMES) { PASSES_IN_BUDGET },
      frames,
      "child and other share one budget",
    )
  }

  /**
   * Drawn again inside its own pass, a drawing adds to that pass; released there, it goes after.
   */
  @Test
  fun aDrawingDrawnAgainOrReleasedDuringItsOwnPassStaysConsistent() {
    state.inDrawingPass(first, painted = true) {
      state.drawPass(first, FEW_PASSES)
      state.releaseDrawing(first)
    }

    assertEquals(listOf(PASSES_IN_BUDGET), state.drawPass(second, ENDLESS), "nothing leaked")
  }

  /** A loop outside any drawing that draws a drawing in each pass spends one budget in all. */
  @Test
  fun aLoopOutsideAnyDrawingBoundsTheDrawingsItDraws() {
    var drawingPasses = 0

    val loopPasses =
      state.runLoop(ENDLESS) { drawingPasses += state.drawPass(first, ENDLESS).single() }

    assertEquals(PASSES_IN_BUDGET, loopPasses + drawingPasses)
  }

  /** A pass that throws still ends: what it spent stands, and nothing more. */
  @Test
  fun aDrawingPassThatThrowsKeepsWhatItSpent() {
    assertFailsWith<IllegalStateException> {
      state.inDrawingPass(first, painted = true) {
        state.runLoop(FEW_PASSES)
        error("drawing failed")
      }
    }

    assertEquals(listOf(PASSES_IN_BUDGET - FEW_PASSES.toInt()), state.drawPass(second, ENDLESS))
  }

  /**
   * One pass of the drawing keyed [drawingKey], running [loop] once per entry of [loopPasses]; the
   * passes each ran.
   */
  private fun RcPlayerState.drawPass(
    drawingKey: Any,
    vararg loopPasses: Float,
    painted: Boolean = true,
  ): List<Int> = inDrawingPass(drawingKey, painted) { loopPasses.map { runLoop(it) } }

  /**
   * Runs [loop] up to [passes] passes, each with one body operation, [body] in each; the passes it
   * ran.
   */
  private fun RcPlayerState.runLoop(passes: Float, body: () -> Unit = {}): Int {
    setFloat(UNTIL_ID, passes)
    var ran = 0
    forEachLoopValue(loop, bodyOperations = 1) {
      ran++
      body()
    }
    return ran
  }

  /** One loop operation for every call, as a function's body is: `for (i = 0; i < until; i++)`. */
  private val loop =
    RcLoopOperation(
      indexVariableId = NO_INDEX_VARIABLE,
      from = RcFloatWord.literal(0f),
      step = RcFloatWord.literal(1f),
      until = variableReference(UNTIL_ID),
    )

  private companion object {
    /** Two operations a pass. */
    const val PASSES_IN_BUDGET = ANDROIDX_MAX_OP_COUNT / 2
    const val ENDLESS = Float.POSITIVE_INFINITY
    const val NO_PASSES = 0f
    const val FEW_PASSES = 100f
    const val FEWER_PASSES = 50f

    /** Frames of an unchanging document: enough to see a repaint asked every frame. */
    const val STATIC_FRAMES = 5

    /** A float id above RcSystemVariables' ids (0..35). */
    const val UNTIL_ID = 100

    /** A loop with no index variable: id 0 (LoopOperation.java:123). */
    const val NO_INDEX_VARIABLE = 0

    /** AndroidX RcPlayerOpCountTest redraws ten frames to show the count does not accumulate. */
    const val REDRAWN_FRAMES = 10
  }
}
