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
      RcDocument(
        header = RcHeader(RcVersion(major = 1, minor = 0, patch = 0)),
        operations = emptyList(),
      ),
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
    state.drawPass(drawingKey = first, ENDLESS)

    assertEquals(
      expected = listOf(PASSES_IN_BUDGET),
      actual = state.drawPass(drawingKey = first, ENDLESS),
    )
  }

  /**
   * Ported from AndroidX RcPlayerOpCountTest.multiFrameCanvasExecution_resetsOpCountPerFrame_...: a
   * drawing redrawn frame after frame runs its whole loop each time, never what earlier frames
   * spent.
   */
  @Test
  fun aDrawingRedrawnFrameAfterFrameNeverAccumulatesItsCount() {
    val frames =
      List(REDRAWN_FRAMES) { state.drawPass(drawingKey = first, PASSES_IN_BUDGET.toFloat()) }

    assertEquals(expected = List(REDRAWN_FRAMES) { listOf(PASSES_IN_BUDGET) }, actual = frames)
  }

  @Test
  fun aDrawingHasWhatTheOtherDrawingsLastPassLeft() {
    state.drawPass(drawingKey = first, FEW_PASSES)

    assertEquals(
      expected = listOf(PASSES_IN_BUDGET - FEW_PASSES.toInt()),
      actual = state.drawPass(drawingKey = second, ENDLESS),
    )
  }

  @Test
  fun aDrawingThatStopsItsLoopLeavesTheBudgetAndAsksARepaint() {
    state.drawPass(drawingKey = first, ENDLESS)
    assertEquals(
      expected = listOf(0),
      actual = state.drawPass(drawingKey = second, ENDLESS),
      message = "cut short",
    )

    state.drawPass(drawingKey = first, NO_PASSES)

    assertEquals(expected = 1, actual = repaints)
    assertEquals(
      expected = listOf(PASSES_IN_BUDGET),
      actual = state.drawPass(drawingKey = second, ENDLESS),
    )
  }

  /** A function called with two loop sizes: its drawing's total is the same every pass. */
  @Test
  fun aStaticDrawingRunningOneLoopAtTwoSizesAsksNoRepaint() {
    val frames =
      List(STATIC_FRAMES) {
        state.drawPass(drawingKey = first, FEW_PASSES, FEWER_PASSES).also {
          state.drawPass(drawingKey = second, ENDLESS)
        }
      }

    assertEquals(expected = 0, actual = repaints)
    assertEquals(
      expected = List(STATIC_FRAMES) { listOf(FEW_PASSES.toInt(), FEWER_PASSES.toInt()) },
      actual = frames,
    )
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
      state.inDrawingPass(drawingKey = parent, painted = true) {
        state.runLoop(FEW_PASSES)
        passesOfChild = state.drawPass(drawingKey = child, childPasses).single()
        state.runLoop(FEWER_PASSES)
      }
      return passesOfChild
    }
    drawParent(FEW_PASSES)

    val inside = drawParent(ENDLESS)
    val alone = state.drawPass(drawingKey = child, ENDLESS).single()

    assertEquals(expected = inside, actual = alone)
    assertEquals(expected = inside, actual = drawParent(ENDLESS), message = "drawn inside again")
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
      state.inDrawingPass(drawingKey = parent, painted = true) {
        state.runLoop(parentPasses)
        state.drawPass(drawingKey = child, childPasses).single()
      }
    drawFrame(parentPasses = ENDLESS, childPasses = NO_PASSES)

    val childPasses = drawFrame(parentPasses = FEW_PASSES, childPasses = ENDLESS)

    assertEquals(
      expected = 0,
      actual = childPasses,
      message = "cut short by the parent's last pass",
    )
    assertEquals(expected = 1, actual = repaints)
    assertEquals(
      expected = PASSES_IN_BUDGET - FEW_PASSES.toInt(),
      actual = drawFrame(parentPasses = FEW_PASSES, childPasses = ENDLESS),
    )
  }

  /** AndroidX does not paint an INVISIBLE component: its loops run no pass and record nothing. */
  @Test
  fun anUnpaintedDrawingLeavesTheBudgetAndRunsNoLoop() {
    state.drawPass(drawingKey = first, ENDLESS)
    state.drawPass(drawingKey = second, ENDLESS)

    val unpainted = state.drawPass(drawingKey = first, ENDLESS, painted = false)

    assertEquals(expected = listOf(0), actual = unpainted)
    assertEquals(expected = 1, actual = repaints)
    assertEquals(
      expected = listOf(PASSES_IN_BUDGET),
      actual = state.drawPass(drawingKey = second, ENDLESS),
    )
    state.drawPass(drawingKey = first, ENDLESS, painted = false)
    assertEquals(
      expected = listOf(PASSES_IN_BUDGET),
      actual = state.drawPass(drawingKey = second, ENDLESS),
    )
  }

  @Test
  fun aReleasedDrawingLeavesTheBudgetAndAsksARepaint() {
    state.drawPass(drawingKey = first, ENDLESS)
    state.drawPass(drawingKey = second, ENDLESS)

    state.releaseDrawing(first)

    assertEquals(expected = 1, actual = repaints)
    assertEquals(
      expected = listOf(PASSES_IN_BUDGET),
      actual = state.drawPass(drawingKey = second, ENDLESS),
    )
  }

  @Test
  fun freeingBudgetNoDrawingWasCutShortOfAsksNoRepaint() {
    state.drawPass(drawingKey = first, FEW_PASSES)
    state.drawPass(drawingKey = second, FEW_PASSES)

    state.drawPass(drawingKey = first, NO_PASSES)
    state.releaseDrawing(second)

    assertEquals(expected = 0, actual = repaints)
  }

  /**
   * A loop outside any drawing (a themed colour's replay, an action) is not painted: it has the
   * whole budget, whatever drawings hold, and records nothing.
   */
  @Test
  fun aLoopOutsideAnyDrawingHasTheWholeBudgetAndRecordsNothing() {
    state.drawPass(drawingKey = first, ENDLESS)

    assertEquals(expected = PASSES_IN_BUDGET, actual = state.runLoop(ENDLESS))
    assertEquals(
      expected = PASSES_IN_BUDGET,
      actual = state.runLoop(ENDLESS),
      message = "the next one too",
    )
    assertEquals(
      expected = listOf(0),
      actual = state.drawPass(drawingKey = second, ENDLESS),
      message = "the drawing still holds it",
    )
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
      state.inDrawingPass(drawingKey = parent, painted = true) {
        for (passes in listOf(FEW_PASSES, FEWER_PASSES, NO_PASSES)) {
          passesOfChild += state.drawPass(drawingKey = child, passes).single()
        }
      }
      return passesOfChild + state.drawPass(drawingKey = other, ENDLESS).single()
    }

    val frames = List(STATIC_FRAMES) { drawFrame() }

    assertEquals(expected = 0, actual = repaints)
    assertEquals(
      expected = List(STATIC_FRAMES) { PASSES_IN_BUDGET },
      actual = frames,
      message = "child and other share one budget",
    )
  }

  /**
   * Drawn again inside its own pass, a drawing adds to that pass; released there, it goes after.
   */
  @Test
  fun aDrawingDrawnAgainOrReleasedDuringItsOwnPassStaysConsistent() {
    state.inDrawingPass(drawingKey = first, painted = true) {
      state.drawPass(drawingKey = first, FEW_PASSES)
      state.releaseDrawing(first)
    }

    assertEquals(
      expected = listOf(PASSES_IN_BUDGET),
      actual = state.drawPass(drawingKey = second, ENDLESS),
      message = "nothing leaked",
    )
  }

  /** A loop outside any drawing that draws a drawing in each pass spends one budget in all. */
  @Test
  fun aLoopOutsideAnyDrawingBoundsTheDrawingsItDraws() {
    var drawingPasses = 0

    val loopPasses =
      state.runLoop(ENDLESS) {
        drawingPasses += state.drawPass(drawingKey = first, ENDLESS).single()
      }

    assertEquals(expected = PASSES_IN_BUDGET, actual = loopPasses + drawingPasses)
  }

  /** A pass that throws still ends: what it spent stands, and nothing more. */
  @Test
  fun aDrawingPassThatThrowsKeepsWhatItSpent() {
    assertFailsWith<IllegalStateException> {
      state.inDrawingPass(drawingKey = first, painted = true) {
        state.runLoop(FEW_PASSES)
        error("drawing failed")
      }
    }

    assertEquals(
      expected = listOf(PASSES_IN_BUDGET - FEW_PASSES.toInt()),
      actual = state.drawPass(drawingKey = second, ENDLESS),
    )
  }

  /**
   * One pass of the drawing keyed [drawingKey], running [loop] once per entry of [loopPasses]; the
   * passes each ran.
   */
  private fun RcPlayerState.drawPass(
    drawingKey: Any,
    vararg loopPasses: Float,
    painted: Boolean = true,
  ): List<Int> =
    inDrawingPass(drawingKey = drawingKey, painted = painted) { loopPasses.map { runLoop(it) } }

  /**
   * Runs [loop] up to [passes] passes, each with one body operation, [body] in each; the passes it
   * ran.
   */
  private fun RcPlayerState.runLoop(passes: Float, body: () -> Unit = {}): Int {
    setFloat(id = UNTIL_ID, value = passes)
    var ran = 0
    forEachLoopValue(operation = loop, bodyOperations = 1) {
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
