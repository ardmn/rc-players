package ee.schimke.composeai.rcplayer.runtime

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

/**
 * The loop budget across drawings, counted in AndroidX's paint order (RemoteContext.java:1144).
 * Ports cite RcPlayerOpCountTest (compose/remote/remote-player-compose/src/test/java/androidx/
 * compose/remote/player/compose/embedded/); its setup-traversal test is n/a: setup spends none.
 */
class RcLoopBudgetTest {
  private val state =
    RcPlayerState(
      testDocument(
        loopUntil(FUNCTION_LOOP_BOUND_ID),
        loopUntil(EARLIER_LOOP_BOUND_ID),
        loopUntil(LATER_LOOP_BOUND_ID),
      ),
    )
  private var repaints = 0

  init {
    state.onRepaint = { repaints++ }
  }

  private val earlierDrawingKey = Any()
  private val laterDrawingKey = Any()

  /**
   * Port of singleFrameExceedingMaxOpCount_throwsTooManyOperationsExecuted_andResetsCountInFinally:
   * past the cap AndroidX throws and this player stops the loop; either way the next pass counts
   * from zero.
   */
  @Test
  fun aDrawingCountsItsLoopsFromZeroInEveryPass() {
    state.drawPass(drawingKey = earlierDrawingKey, ENDLESS)

    val nextPass = state.drawPass(drawingKey = earlierDrawingKey, ENDLESS)

    assertEquals(expected = listOf(PASSES_IN_BUDGET), actual = nextPass)
  }

  /**
   * Port of multiFrameCanvasExecution_resetsOpCountPerFrame_andDoesNotAccumulateBeyondMaxOpCount: a
   * drawing redrawn frame after frame runs its whole loop each time.
   */
  @Test
  fun aDrawingRedrawnFrameAfterFrameNeverAccumulatesItsCount() {
    val frames =
      List(REDRAWN_FRAMES) { state.drawPass(drawingKey = earlierDrawingKey, PASSES_IN_BUDGET) }

    assertEquals(expected = List(REDRAWN_FRAMES) { listOf(PASSES_IN_BUDGET) }, actual = frames)
  }

  /** Port of initializePlayerRemoteContext_resetsOpCountAfterSetup: setup spends none of it. */
  @Test
  fun aNewStatesFirstDrawingHasTheWholeBudget() {
    val firstPass = state.drawPass(drawingKey = earlierDrawingKey, ENDLESS)

    assertEquals(expected = listOf(PASSES_IN_BUDGET), actual = firstPass)
  }

  @Test
  fun aDrawingHasWhatTheDrawingsPaintedBeforeItLeft() {
    state.drawPass(drawingKey = earlierDrawingKey, FEW_PASSES, loop = EARLIER_LOOP_BOUND_ID)

    val laterPass =
      state.drawPass(drawingKey = laterDrawingKey, ENDLESS, loop = LATER_LOOP_BOUND_ID)

    assertEquals(expected = listOf(PASSES_IN_BUDGET - FEW_PASSES), actual = laterPass)
  }

  /** Work moving from a later drawing to an earlier one runs whole on the frame it moves. */
  @Test
  fun aDrawingIsNotChargedForWhatTheDrawingsPaintedAfterItHold() {
    state.drawPass(drawingKey = earlierDrawingKey, FEW_PASSES, loop = EARLIER_LOOP_BOUND_ID)
    state.drawPass(drawingKey = laterDrawingKey, MOST_PASSES, loop = LATER_LOOP_BOUND_ID)

    val earlierPass =
      state.drawPass(drawingKey = earlierDrawingKey, MOST_PASSES, loop = EARLIER_LOOP_BOUND_ID)

    assertEquals(expected = listOf(MOST_PASSES), actual = earlierPass)
  }

  /**
   * An earlier drawing that grows back takes the budget from a later one, as AndroidX's paint order
   * gives it, and asks a repaint so the later one is cut.
   */
  @Test
  fun anEarlierDrawingThatGrowsTakesTheBudgetFromALaterOne() {
    state.drawPass(drawingKey = earlierDrawingKey, FEW_PASSES, loop = EARLIER_LOOP_BOUND_ID)
    state.drawPass(drawingKey = laterDrawingKey, ENDLESS, loop = LATER_LOOP_BOUND_ID)

    val earlierPass =
      state.drawPass(drawingKey = earlierDrawingKey, ENDLESS, loop = EARLIER_LOOP_BOUND_ID)

    assertEquals(expected = listOf(PASSES_IN_BUDGET), actual = earlierPass)
    assertEquals(expected = 1, actual = repaints)
    assertEquals(
      expected = listOf(0),
      actual = state.drawPass(drawingKey = laterDrawingKey, ENDLESS, loop = LATER_LOOP_BOUND_ID),
      message = "the later drawing redrawn",
    )
  }

  /**
   * Drawings whose first loop is the same operation (a function's body) have no paint order between
   * them: each is charged what the other holds.
   */
  @Test
  fun drawingsThatStartWithOneFunctionsLoopEachHaveWhatTheOtherLeft() {
    state.drawPass(drawingKey = earlierDrawingKey, FEW_PASSES)
    state.drawPass(drawingKey = laterDrawingKey, ENDLESS)

    val firstAgain = state.drawPass(drawingKey = earlierDrawingKey, ENDLESS)

    assertEquals(expected = listOf(FEW_PASSES), actual = firstAgain)
  }

  @Test
  fun aDrawingThatStopsItsLoopLeavesTheBudgetToALaterOneAndAsksARepaint() {
    state.drawPass(drawingKey = earlierDrawingKey, ENDLESS, loop = EARLIER_LOOP_BOUND_ID)
    val cutShort = state.drawPass(drawingKey = laterDrawingKey, ENDLESS, loop = LATER_LOOP_BOUND_ID)

    state.drawPass(drawingKey = earlierDrawingKey, NO_PASSES, loop = EARLIER_LOOP_BOUND_ID)

    assertEquals(expected = listOf(0), actual = cutShort)
    assertEquals(expected = 1, actual = repaints)
    assertEquals(
      expected = listOf(PASSES_IN_BUDGET),
      actual = state.drawPass(drawingKey = laterDrawingKey, ENDLESS, loop = LATER_LOOP_BOUND_ID),
    )
  }

  /** A drawing whose loop no longer runs at all (a conditional turned false) holds nothing. */
  @Test
  fun aDrawingThatNoLongerRunsItsLoopLeavesTheBudget() {
    state.drawPass(drawingKey = earlierDrawingKey, ENDLESS, loop = EARLIER_LOOP_BOUND_ID)

    state.drawPass(drawingKey = earlierDrawingKey)
    val laterPass =
      state.drawPass(drawingKey = laterDrawingKey, ENDLESS, loop = LATER_LOOP_BOUND_ID)

    assertEquals(expected = listOf(PASSES_IN_BUDGET), actual = laterPass)
  }

  /** The repaint goes to the drawing that can use the budget, not to every drawing. */
  @Test
  fun aRepaintRedrawsOnlyTheDrawingsCutShortAfterTheOneThatFell() {
    val redrawnDrawingKeys = mutableListOf<Any>()
    state.onLoopBudgetRepaint = { redrawnDrawingKeys += it }
    state.drawPass(drawingKey = Any(), FEW_PASSES)
    state.drawPass(drawingKey = earlierDrawingKey, ENDLESS, loop = EARLIER_LOOP_BOUND_ID)
    state.drawPass(drawingKey = laterDrawingKey, ENDLESS, loop = LATER_LOOP_BOUND_ID)

    state.drawPass(drawingKey = earlierDrawingKey, NO_PASSES, loop = EARLIER_LOOP_BOUND_ID)

    assertEquals(expected = listOf(laterDrawingKey), actual = redrawnDrawingKeys)
    assertEquals(expected = 0, actual = repaints, message = "no whole-document repaint")
  }

  /** A drawing painted before the one that fell was not charged for it: it is not redrawn. */
  @Test
  fun aRepaintSkipsADrawingCutShortBeforeTheOneThatFell() {
    val redrawnDrawingKeys = mutableListOf<Any>()
    state.onLoopBudgetRepaint = { redrawnDrawingKeys += it }
    state.runLoop(passes = ENDLESS) { passIndex ->
      if (passIndex == PASSES_IN_BUDGET) {
        state.drawPass(drawingKey = earlierDrawingKey, ENDLESS, loop = EARLIER_LOOP_BOUND_ID)
      }
    }
    state.drawPass(drawingKey = laterDrawingKey, FEW_PASSES, loop = LATER_LOOP_BOUND_ID)

    state.drawPass(drawingKey = laterDrawingKey, NO_PASSES, loop = LATER_LOOP_BOUND_ID)

    assertEquals(expected = emptyList(), actual = redrawnDrawingKeys)
  }

  /** A function called with two loop sizes: its drawing's total is the same every pass. */
  @Test
  fun aStaticDrawingRunningOneLoopAtTwoSizesAsksNoRepaint() {
    val frames =
      List(STATIC_FRAMES) {
        val twoSizes = state.drawPass(drawingKey = earlierDrawingKey, FEW_PASSES, FEWER_PASSES)
        state.drawPass(drawingKey = laterDrawingKey, ENDLESS)
        twoSizes
      }

    assertEquals(expected = 0, actual = repaints)
    assertEquals(
      expected = List(STATIC_FRAMES) { listOf(FEW_PASSES, FEWER_PASSES) },
      actual = frames,
    )
  }

  /**
   * A child drawn inside its parent (`DrawContent`) has what it has when redrawn alone: the parent
   * in progress holds its last pass, the loop it has yet to run included.
   */
  @Test
  fun aChildDrawnInsideItsParentHasWhatItHasDrawnAlone() {
    val parentDrawingKey = earlierDrawingKey
    val childDrawingKey = laterDrawingKey
    fun drawParent(childPasses: Int): Int =
      state.inDrawingPass(drawingKey = parentDrawingKey, painted = true) {
        state.runLoop(passes = FEW_PASSES, loop = EARLIER_LOOP_BOUND_ID)
        val passesOfChild =
          state.drawPass(drawingKey = childDrawingKey, childPasses, loop = LATER_LOOP_BOUND_ID)
        state.runLoop(passes = FEWER_PASSES, loop = EARLIER_LOOP_BOUND_ID)
        passesOfChild.single()
      }
    drawParent(childPasses = FEW_PASSES)
    val leftByParent = PASSES_IN_BUDGET - FEW_PASSES - FEWER_PASSES

    val inside = drawParent(childPasses = ENDLESS)
    val alone = state.drawPass(drawingKey = childDrawingKey, ENDLESS, loop = LATER_LOOP_BOUND_ID)
    val insideAgain = drawParent(childPasses = ENDLESS)

    assertEquals(expected = leftByParent, actual = inside)
    assertEquals(expected = listOf(leftByParent), actual = alone)
    assertEquals(expected = leftByParent, actual = insideAgain)
  }

  /**
   * A parent that shrinks while the child drawn inside it grows: the child is cut short by the
   * parent's last pass, so the repaint is asked once both passes have ended.
   */
  @Test
  fun aParentThatFreesBudgetItsChildWasCutShortOfAsksARepaint() {
    fun drawFrame(parentPasses: Int, childPasses: Int): Int =
      state.inDrawingPass(drawingKey = earlierDrawingKey, painted = true) {
        state.runLoop(passes = parentPasses, loop = EARLIER_LOOP_BOUND_ID)
        state
          .drawPass(drawingKey = laterDrawingKey, childPasses, loop = LATER_LOOP_BOUND_ID)
          .single()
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
      expected = PASSES_IN_BUDGET - FEW_PASSES,
      actual = drawFrame(parentPasses = FEW_PASSES, childPasses = ENDLESS),
    )
  }

  /** AndroidX does not paint an INVISIBLE component: its loops run no pass and record nothing. */
  @Test
  fun anUnpaintedDrawingLeavesTheBudgetAndRunsNoLoop() {
    state.drawPass(drawingKey = earlierDrawingKey, ENDLESS)
    state.drawPass(drawingKey = laterDrawingKey, ENDLESS)

    val unpainted = state.drawPass(drawingKey = earlierDrawingKey, ENDLESS, painted = false)

    assertEquals(expected = listOf(0), actual = unpainted)
    assertEquals(expected = 1, actual = repaints)
    assertEquals(
      expected = listOf(PASSES_IN_BUDGET),
      actual = state.drawPass(drawingKey = laterDrawingKey, ENDLESS),
    )
  }

  @Test
  fun aReleasedDrawingLeavesTheBudgetAndAsksARepaint() {
    state.drawPass(drawingKey = earlierDrawingKey, ENDLESS)
    state.drawPass(drawingKey = laterDrawingKey, ENDLESS)

    state.releaseDrawing(drawingKey = earlierDrawingKey)

    assertEquals(expected = 1, actual = repaints)
    assertEquals(
      expected = listOf(PASSES_IN_BUDGET),
      actual = state.drawPass(drawingKey = laterDrawingKey, ENDLESS),
    )
  }

  @Test
  fun freeingBudgetNoDrawingWasCutShortOfAsksNoRepaint() {
    state.drawPass(drawingKey = earlierDrawingKey, FEW_PASSES)
    state.drawPass(drawingKey = laterDrawingKey, FEW_PASSES)

    state.drawPass(drawingKey = earlierDrawingKey, NO_PASSES)
    state.releaseDrawing(drawingKey = laterDrawingKey)

    assertEquals(expected = 0, actual = repaints)
  }

  /** A drawing cut short by its own nest gains nothing from what it freed itself. */
  @Test
  fun aDrawingThatFallsBecauseItWasCutShortAsksNoRepaint() {
    state.drawPass(drawingKey = earlierDrawingKey, ENDLESS)

    state.runLoop(passes = ENDLESS) { passIndex ->
      if (passIndex == PASSES_IN_BUDGET) state.drawPass(drawingKey = earlierDrawingKey, ENDLESS)
    }

    assertEquals(expected = 0, actual = repaints)
  }

  /** Two drawings that fall in one nest free budget a third, cut short, can use. */
  @Test
  fun twoDrawingsThatFallTogetherAskARepaintForAThirdCutShort() {
    val thirdDrawingKey = Any()
    state.drawPass(drawingKey = earlierDrawingKey, FEW_PASSES)
    state.drawPass(drawingKey = laterDrawingKey, FEW_PASSES)
    state.drawPass(drawingKey = thirdDrawingKey, ENDLESS)

    state.inDrawingPass(drawingKey = Any(), painted = true) {
      state.drawPass(drawingKey = earlierDrawingKey, NO_PASSES)
      state.drawPass(drawingKey = laterDrawingKey, NO_PASSES)
    }

    assertEquals(expected = 1, actual = repaints)
  }

  /**
   * Released during its own pass, a drawing goes once the pass ends; what it freed still reaches a
   * drawing it cut short, even when it was cut short itself.
   */
  @Test
  fun aDrawingReleasedDuringItsOwnPassAsksARepaintForAnotherCutShort() {
    state.drawPass(drawingKey = earlierDrawingKey, ENDLESS)
    state.drawPass(drawingKey = laterDrawingKey, ENDLESS)

    state.runLoop(passes = ENDLESS) { passIndex ->
      if (passIndex == PASSES_IN_BUDGET) {
        state.inDrawingPass(drawingKey = earlierDrawingKey, painted = true) {
          state.releaseDrawing(drawingKey = earlierDrawingKey)
          state.runLoop(passes = ENDLESS)
        }
      }
    }

    assertEquals(expected = 1, actual = repaints)
    assertEquals(
      expected = listOf(PASSES_IN_BUDGET),
      actual = state.drawPass(drawingKey = laterDrawingKey, ENDLESS),
    )
  }

  /** Drawn again inside its own pass, a drawing adds to that pass. */
  @Test
  fun aDrawingDrawnAgainDuringItsOwnPassAddsToThatPass() {
    state.inDrawingPass(drawingKey = earlierDrawingKey, painted = true) {
      state.runLoop(passes = FEW_PASSES)
      state.drawPass(drawingKey = earlierDrawingKey, FEWER_PASSES)
    }

    val laterPass = state.drawPass(drawingKey = laterDrawingKey, ENDLESS)

    assertEquals(
      expected = listOf(PASSES_IN_BUDGET - FEW_PASSES - FEWER_PASSES),
      actual = laterPass,
    )
  }

  /**
   * A loop outside any drawing (a themed colour's replay) is not painted: it has the whole budget,
   * whatever drawings hold, and records nothing.
   */
  @Test
  fun aLoopOutsideAnyDrawingHasTheWholeBudgetAndRecordsNothing() {
    state.drawPass(drawingKey = earlierDrawingKey, ENDLESS)

    val outside = state.runLoop(passes = ENDLESS)
    val laterPass = state.drawPass(drawingKey = laterDrawingKey, ENDLESS)

    assertEquals(expected = PASSES_IN_BUDGET, actual = outside)
    assertEquals(expected = listOf(0), actual = laterPass, message = "the drawing still holds it")
  }

  /** The loops of one replay outside drawing (every themed colour's) share one budget. */
  @Test
  fun loopsInOneBudgetOutsideDrawingShareIt() {
    val passes = state.inOneLoopBudget {
      state.runLoop(passes = ENDLESS) + state.runLoop(passes = ENDLESS)
    }

    assertEquals(expected = PASSES_IN_BUDGET, actual = passes)
  }

  /**
   * A child drawn several times inside one pass of its parent (`DrawContent` in a loop) adds up to
   * one pass, which ends with its parent's: a static document asks no repaint.
   */
  @Test
  fun aChildDrawnSeveralTimesInsideItsParentCountsOnePass() {
    val parentDrawingKey = Any()
    fun drawFrame(): Int {
      val passesOfChild =
        state.inDrawingPass(drawingKey = parentDrawingKey, painted = true) {
          listOf(FEW_PASSES, FEWER_PASSES, NO_PASSES).sumOf { passes ->
            state.drawPass(drawingKey = earlierDrawingKey, passes).single()
          }
        }
      return passesOfChild + state.drawPass(drawingKey = laterDrawingKey, ENDLESS).single()
    }

    val frames = List(STATIC_FRAMES) { drawFrame() }

    assertEquals(expected = 0, actual = repaints)
    assertEquals(
      expected = List(STATIC_FRAMES) { PASSES_IN_BUDGET },
      actual = frames,
      message = "the child and the later drawing share one budget",
    )
  }

  /** A loop outside any drawing that draws a drawing in each pass spends one budget in all. */
  @Test
  fun aLoopOutsideAnyDrawingBoundsTheDrawingsItDraws() {
    var drawingPasses = 0

    val loopPasses =
      state.runLoop(passes = ENDLESS) {
        drawingPasses += state.drawPass(drawingKey = earlierDrawingKey, ENDLESS).single()
      }

    assertEquals(expected = PASSES_IN_BUDGET, actual = loopPasses + drawingPasses)
  }

  /** A pass that throws still ends: what it spent stands, and nothing more. */
  @Test
  fun aDrawingPassThatThrowsKeepsWhatItSpent() {
    assertFailsWith<IllegalStateException> {
      state.inDrawingPass(drawingKey = earlierDrawingKey, painted = true) {
        state.runLoop(passes = FEW_PASSES)
        error("drawing failed")
      }
    }

    val laterPass = state.drawPass(drawingKey = laterDrawingKey, ENDLESS)

    assertEquals(expected = listOf(PASSES_IN_BUDGET - FEW_PASSES), actual = laterPass)
  }

  /**
   * A repaint callback that throws leaves every pass ended once: the released drawing, drawn again,
   * and the nested one each hold one pass.
   */
  @Test
  fun aRepaintThatThrowsLeavesEveryPassEnded() {
    val nestedDrawingKey = Any()
    state.drawPass(drawingKey = earlierDrawingKey, ENDLESS)
    state.drawPass(drawingKey = laterDrawingKey, ENDLESS)
    state.onRepaint = { error("repaint failed") }

    assertFailsWith<IllegalStateException> {
      state.inDrawingPass(drawingKey = earlierDrawingKey, painted = true) {
        state.releaseDrawing(drawingKey = earlierDrawingKey)
        state.runLoop(passes = FEW_PASSES)
        state.drawPass(drawingKey = nestedDrawingKey, FEW_PASSES)
      }
    }
    state.onRepaint = null
    state.drawPass(drawingKey = earlierDrawingKey, FEW_PASSES)
    state.releaseDrawing(drawingKey = laterDrawingKey)
    repeat(times = 2) { state.drawPass(drawingKey = nestedDrawingKey, FEW_PASSES) }
    val freshPass = state.drawPass(drawingKey = Any(), ENDLESS)

    assertEquals(expected = listOf(PASSES_IN_BUDGET - 2 * FEW_PASSES), actual = freshPass)
  }

  /**
   * One pass of the drawing keyed [drawingKey], running the loop bounded by variable [loop] once
   * per entry of [loopPasses]; the passes each ran.
   */
  private fun RcPlayerState.drawPass(
    drawingKey: Any,
    vararg loopPasses: Int,
    loop: Int = FUNCTION_LOOP_BOUND_ID,
    painted: Boolean = true,
  ): List<Int> =
    inDrawingPass(drawingKey = drawingKey, painted = painted) {
      loopPasses.map { runLoop(passes = it, loop = loop) }
    }

  /**
   * Runs the loop bounded by variable [loop] up to [passes] passes, each with [BODY_OPERATIONS],
   * [body] in each with its 1-based pass index; the passes it ran.
   */
  private fun RcPlayerState.runLoop(
    passes: Int,
    loop: Int = FUNCTION_LOOP_BOUND_ID,
    body: (passIndex: Int) -> Unit = {},
  ): Int {
    setFloat(id = loop, value = passes.toFloat())
    var ran = 0
    forEachLoopValue(operation = loopUntil(loop), bodyOperations = BODY_OPERATIONS) {
      ran++
      body(ran)
    }
    return ran
  }

  private companion object {
    /** Every loop here runs one body operation a pass (a function call, say). */
    const val BODY_OPERATIONS = 1

    /** The pass and its body operations (LoopOperation.java:126-140). */
    const val PASS_COST = 1 + BODY_OPERATIONS
    const val PASSES_IN_BUDGET = ANDROIDX_MAX_OP_COUNT / PASS_COST

    /** Far past any budget. */
    const val ENDLESS = Int.MAX_VALUE
    const val NO_PASSES = 0

    /** Two pass counts far inside the budget and different, so a sum shows both. */
    const val FEW_PASSES = 100
    const val FEWER_PASSES = 50

    /** More than half the budget: two such loops do not fit together. */
    const val MOST_PASSES = PASSES_IN_BUDGET * 3 / 4

    /** Frames of an unchanging document: enough to see a repaint asked every frame. */
    const val STATIC_FRAMES = 5

    /** AndroidX RcPlayerOpCountTest redraws ten frames to show the count does not accumulate. */
    const val REDRAWN_FRAMES = 10

    // The bound variables of the document's three loops, in document order: a function's body,
    // then an earlier and a later component's. Ids above RcSystemVariables' (0..35).
    const val FUNCTION_LOOP_BOUND_ID = 100
    const val EARLIER_LOOP_BOUND_ID = 101
    const val LATER_LOOP_BOUND_ID = 102
  }
}
