package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** The player state's loops, merges, lists and float writes at the edge values a host may write. */
class RcPlayerStateEdgeValueTest {
  /**
   * Java's `for (float i = from; i < until; i += step)` (LoopOperation.java:125) never ends for
   * these bounds; the frame's operation budget stops it, a pass with no body costing one.
   */
  @Test
  fun aLoopThatNeverEndsInJavaStopsAtTheFrameBudget() {
    val state = emptyState()
    val neverEnding =
      listOf(
        LoopBounds(from = 0f, until = Float.POSITIVE_INFINITY, step = 1f),
        LoopBounds(from = 0f, until = 1f, step = 0f),
        LoopBounds(from = Float.NEGATIVE_INFINITY, until = 0f, step = 1f),
        LoopBounds(from = 0f, until = 1f, step = -1f),
        // 1e9 + 1 rounds back to 1e9 in float: the index never advances.
        LoopBounds(from = 1e9f, until = 2e9f, step = 1f),
      )

    for (bounds in neverEnding) {
      assertEquals(ANDROIDX_MAX_OP_COUNT, state.loopPasses(bounds).size, "$bounds")
    }
  }

  /** A finite loop longer than the budget (100,000 passes in Java) runs its first passes only. */
  @Test
  fun aLoopLongerThanTheBudgetRunsItsFirstPasses() {
    val passes = emptyState().loopPasses(LoopBounds(from = 0f, until = 1f, step = 0.00001f))

    assertEquals(ANDROIDX_MAX_OP_COUNT, passes.size)
    assertEquals(0f, passes.first())
  }

  /** A NaN bound fails `i < until` at once; a NaN step runs one pass, then the index is NaN. */
  @Test
  fun aNaNBoundRunsWhatJavasLoopRuns() {
    val state = emptyState()

    assertEquals(emptyList(), state.loopPasses(LoopBounds(from = Float.NaN, until = 1f, step = 1f)))
    assertEquals(emptyList(), state.loopPasses(LoopBounds(from = 0f, until = Float.NaN, step = 1f)))
    assertEquals(listOf(0f), state.loopPasses(LoopBounds(from = 0f, until = 1f, step = Float.NaN)))
    assertEquals(
      emptyList(),
      state.loopPasses(
        LoopBounds(from = Float.POSITIVE_INFINITY, until = Float.POSITIVE_INFINITY, step = 1f),
      ),
    )
  }

  @Test
  fun aLoopWhoseStartIsPastItsEndRunsNoPass() {
    val passes = emptyState().loopPasses(LoopBounds(from = 3f, until = 0f, step = -1f))

    assertEquals(emptyList(), passes)
  }

  /**
   * The budget holds for a whole loop nest: AndroidX counts the outer pass and the inner loop it
   * runs as two operations and each inner pass as one (LoopOperation.java:126-140).
   */
  @Test
  fun aLoopNestSpendsOneBudgetAsAndroidXCountsIt() {
    val state = emptyState()
    state.setFloat(UNTIL_ID, Float.POSITIVE_INFINITY)
    var outerPasses = 0
    var innerPasses = 0

    state.forEachLoopValue(loopUntil(UNTIL_ID), bodyOperations = 1) {
      outerPasses++
      state.forEachLoopValue(loopUntil(UNTIL_ID), bodyOperations = 0) { innerPasses++ }
    }

    assertEquals(1, outerPasses)
    assertEquals(ANDROIDX_MAX_OP_COUNT - OUTER_PASS_COST, innerPasses)
  }

  @Test
  fun aFiniteLoopNestRunsEveryPass() {
    val state = emptyState()
    state.setFloat(UNTIL_ID, NEST_SIZE.toFloat())
    var cells = 0

    state.forEachLoopValue(loopUntil(UNTIL_ID), bodyOperations = 1) {
      state.forEachLoopValue(loopUntil(UNTIL_ID), bodyOperations = 1) { cells++ }
    }

    assertEquals(NEST_SIZE * NEST_SIZE, cells)
  }

  /**
   * A document's loops share one frame's budget in document order, as AndroidX paints them, even
   * when Compose redraws one loop's component alone.
   */
  @Test
  fun aDocumentsLoopsShareOneBudgetInDocumentOrder() {
    val first = loopUntil(UNTIL_ID)
    val second = loopUntil(UNTIL_ID)
    val third = loopUntil(UNTIL_ID)
    val infiniteBound = RcFloatConstant(UNTIL_ID, RcFloatWord.literal(Float.POSITIVE_INFINITY))
    val state = RcPlayerState(document(infiniteBound, first, second, third))
    fun passes(loop: RcLoopOperation): Int {
      var count = 0
      state.forEachLoopValue(loop, bodyOperations = 1) { count++ }
      return count
    }
    // A pass and its one body operation: two of the budget.
    val passesInBudget = ANDROIDX_MAX_OP_COUNT / 2

    assertEquals(listOf(passesInBudget, 0, 0), listOf(first, second, third).map(::passes))
    // Redrawn alone, a loop still has only what the loops before it left.
    assertEquals(0, passes(third))
    assertEquals(0, passes(second))
    assertEquals(passesInBudget, passes(first))

    state.setFloat(UNTIL_ID, FIRST_LOOP_PASSES.toFloat())
    assertEquals(FIRST_LOOP_PASSES, passes(first))
    state.setFloat(UNTIL_ID, Float.POSITIVE_INFINITY)
    assertEquals(passesInBudget - FIRST_LOOP_PASSES, passes(second))
    assertEquals(0, passes(third))
  }

  /** v4.1.0 published `forEachLoopValue(operation, block)`; it still runs, a pass costing one. */
  @Suppress("DEPRECATION")
  @Test
  fun theV410LoopOverloadStillRuns() {
    val state = emptyState()
    state.setFloat(UNTIL_ID, Float.POSITIVE_INFINITY)
    var passes = 0

    state.forEachLoopValue(loopUntil(UNTIL_ID)) { passes++ }

    assertEquals(ANDROIDX_MAX_OP_COUNT, passes)
  }

  /** `for (i = from; i < until; i += step)`, each bound a variable as a host's would be. */
  private data class LoopBounds(val from: Float, val until: Float, val step: Float)

  /** The indices [forEachLoopValue] runs for [bounds], each pass with no body operation. */
  private fun RcPlayerState.loopPasses(bounds: LoopBounds): List<Float> {
    setFloat(FROM_ID, bounds.from)
    setFloat(STEP_ID, bounds.step)
    setFloat(UNTIL_ID, bounds.until)
    val indices = mutableListOf<Float>()
    val loop =
      RcLoopOperation(
        0,
        variableReference(FROM_ID),
        variableReference(STEP_ID),
        variableReference(UNTIL_ID),
      )
    forEachLoopValue(loop, bodyOperations = 0, indices::add)
    return indices
  }

  /** A loop from 0 in steps of 1 up to the float variable [untilId]. */
  private fun loopUntil(untilId: Int) =
    RcLoopOperation(0, RcFloatWord.literal(0f), RcFloatWord.literal(1f), variableReference(untilId))

  private fun emptyState() = RcPlayerState(document())

  private fun document(vararg operations: RcOperation) =
    RcDocument(RcHeader(RcVersion(1, 0, 0)), operations.toList())

  /** AndroidX throws past `TextMerge.MAX_TEXT_LENGTH` (TextMerge.java:139); the text stays. */
  @Test
  fun aMergeLongerThanAndroidXsLimitLeavesTheTextUnchanged() {
    val state = emptyState()
    state.setText(FIRST_TEXT_ID, "a".repeat(ANDROIDX_MAX_MERGE_LENGTH - 1))
    state.setText(SECOND_TEXT_ID, "b")
    state.setText(MERGED_TEXT_ID, "before")

    state.applyTextOperation(RcTextMerge(MERGED_TEXT_ID, FIRST_TEXT_ID, SECOND_TEXT_ID))

    assertEquals(ANDROIDX_MAX_MERGE_LENGTH, state.text(MERGED_TEXT_ID)?.length)

    state.setText(SECOND_TEXT_ID, "bb")
    state.applyTextOperation(RcTextMerge(MERGED_TEXT_ID, FIRST_TEXT_ID, SECOND_TEXT_ID))

    assertEquals(ANDROIDX_MAX_MERGE_LENGTH, state.text(MERGED_TEXT_ID)?.length, "unchanged")
    assertEquals('b', state.text(MERGED_TEXT_ID)?.last())
  }

  /** AndroidX throws on a length outside 0..2000 (DataDynamicListFloat.java:74); here no list. */
  @Test
  fun aDynamicListLengthOutsideAndroidXsRangeHoldsNoList() {
    val state = emptyState()
    fun declareList(length: Float) {
      state.setFloat(LENGTH_ID, length)
      state.applyDataOperation(RcDynamicFloatList(LIST_ID, variableReference(LENGTH_ID)))
    }
    val outOfRange = listOf(ANDROIDX_MAX_LIST_LENGTH + 1f, -1f, Float.POSITIVE_INFINITY)

    declareList(ANDROIDX_MAX_LIST_LENGTH.toFloat())
    assertEquals(ANDROIDX_MAX_LIST_LENGTH, state.floatValues(LIST_ID)?.size)

    for (length in outOfRange) {
      declareList(SMALL_LIST_LENGTH.toFloat())
      assertEquals(SMALL_LIST_LENGTH, state.floatValues(LIST_ID)?.size)

      declareList(length)
      assertNull(state.floatValues(LIST_ID), "$length")
    }
  }

  /** NaN truncates to 0, as Java's `(int)` does: an empty list. */
  @Test
  fun aDynamicListOfNaNLengthIsEmpty() {
    val state = emptyState()
    state.setFloat(LENGTH_ID, Float.NaN)

    state.applyDataOperation(RcDynamicFloatList(LIST_ID, variableReference(LENGTH_ID)))

    assertEquals(0, state.floatValues(LIST_ID)?.size)
  }

  /**
   * AndroidX writes a float only when `previous != value` (RemoteComposeState.java:300; an unset id
   * holds 0), so a zero over a zero keeps its sign, and a NaN is always written.
   */
  @Test
  fun aZeroWrittenOverAZeroKeepsTheSignAlreadyThere() {
    val state = emptyState()

    state.setFloat(UNSET_ID, -0f)
    state.setFloat(SIGNED_ID, 1f)
    state.setFloat(SIGNED_ID, -0f)
    state.setFloat(SIGNED_ID, 0f)

    assertEquals(0f.toRawBits(), state.float(UNSET_ID)?.toRawBits(), "-0 over unset 0")
    assertEquals((-0f).toRawBits(), state.float(SIGNED_ID)?.toRawBits(), "0 over -0")

    state.setFloat(SIGNED_ID, Float.NaN)

    assertEquals(true, state.float(SIGNED_ID)?.isNaN())
  }
}

/** AndroidX `Limits.MAX_OP_COUNT` (Limits.java:24): the loop operations a frame may run. */
private const val ANDROIDX_MAX_OP_COUNT = 20_000

/** An outer pass and the inner loop it runs: two operations (LoopOperation.java:126-140). */
private const val OUTER_PASS_COST = 2

/** AndroidX `TextMerge.MAX_TEXT_LENGTH` (TextMerge.java:41). */
private const val ANDROIDX_MAX_MERGE_LENGTH = 16 * 1024

/** AndroidX's float-list cap (DataDynamicListFloat.java:74). */
private const val ANDROIDX_MAX_LIST_LENGTH = 2000

// Ids the loop, merge and list tests use: distinct, and above RcSystemVariables' ids (0..35).
private const val FROM_ID = 100
private const val STEP_ID = 101
private const val UNTIL_ID = 102
private const val LENGTH_ID = 103
private const val UNSET_ID = 104
private const val SIGNED_ID = 105
private const val LIST_ID = 60
private const val FIRST_TEXT_ID = 106
private const val SECOND_TEXT_ID = 107
private const val MERGED_TEXT_ID = 108

/** A nest small enough to finish: 3 x 3 cells. */
private const val NEST_SIZE = 3
/** A list length inside the cap, to show the next declaration replaces it. */
private const val SMALL_LIST_LENGTH = 3
/** A pass count far inside the budget. */
private const val FIRST_LOOP_PASSES = 100
