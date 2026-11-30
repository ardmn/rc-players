package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * What finding a drawing's or a loop's paint position costs: no hashing of the document's
 * operations (data classes, hashed deeply), and no more than one scan of them per kind of lookup.
 */
class RcLoopBudgetCostTest {
  /** Paint words that count how often an operation holding them is hashed. */
  private val countedPaintWords = HashCountingList(elements = List(PAINT_WORDS) { it })

  @Test
  fun aDrawingPaintedAtAnOperationTheDocumentHoldsHashesNoOperation() {
    val paintOperations = List(DOCUMENT_OPERATIONS) { RcPaintData(words = countedPaintWords) }
    val loop = loopUntil(untilId = LOOP_BOUND_ID)
    val state = playerStateOf(operations = paintOperations + loop)

    state.drawLoopOnce(paintedAt = paintOperations.last(), loop = loop)

    assertEquals(expected = 0, actual = countedPaintWords.hashes)
  }

  @Test
  fun drawingsPaintedAtOperationsTheDocumentDoesNotHoldReadItOnceForAll() {
    val loop = loopUntil(untilId = LOOP_BOUND_ID)
    val operations = ReadCountingList(elements = distinctPaintOperations() + loop)
    val state = playerStateOf(operations = operations)
    val expandedOperations = distinctPaintOperations().take(EXPANDED_DRAWINGS)
    operations.reads = 0

    expandedOperations.forEach { state.drawLoopOnce(paintedAt = it, loop = loop) }

    // One search that misses, one map of that opcode's operations, then one read per drawing.
    val mostReads = 2 * operations.size + EXPANDED_DRAWINGS
    assertTrue(actual = operations.reads <= mostReads, message = "${operations.reads} reads")
  }

  @Test
  fun drawingsAtBothEndsReleasedAndDrawnAgainReadNoOperation() {
    val loop = loopUntil(untilId = LOOP_BOUND_ID)
    val paintOperations = distinctPaintOperations()
    val operations = ReadCountingList(elements = paintOperations + loop)
    val state = playerStateOf(operations = operations)
    val drawingsAtBothEnds = listOf(paintOperations.first(), paintOperations.last())
    val drawingKeys = drawingsAtBothEnds.map { Any() }
    state.drawAndRelease(drawingKeys = drawingKeys, paintedAt = drawingsAtBothEnds, loop = loop)
    operations.reads = 0

    state.drawAndRelease(drawingKeys = drawingKeys, paintedAt = drawingsAtBothEnds, loop = loop)

    assertEquals(expected = 0, actual = operations.reads)
  }

  @Test
  fun loopsRunOutsideAnyDrawingFrameAfterFrameReadNoOperation() {
    val loops = List(DOCUMENT_LOOPS) { loopUntil(untilId = LOOP_BOUND_ID) }
    val operations =
      ReadCountingList(elements = loops.flatMap { listOf(it) + distinctPaintOperations(count = 1) })
    val state = playerStateOf(operations = operations)
    state.runLoopsOutsideAnyDrawing(loops = loops)
    operations.reads = 0

    state.runLoopsOutsideAnyDrawing(loops = loops)

    assertEquals(expected = 0, actual = operations.reads)
  }

  private fun playerStateOf(operations: List<RcOperation>): RcPlayerState =
    RcPlayerState(testDocument().copy(operations = operations)).apply {
      setFloat(id = LOOP_BOUND_ID, value = LOOP_PASSES.toFloat())
    }

  /** One pass of a new drawing painted at [paintedAt] that runs [loop]. */
  private fun RcPlayerState.drawLoopOnce(paintedAt: RcOperation, loop: RcLoopOperation) {
    inDrawingPass(drawingKey = Any(), paintedAt = paintedAt, painted = true) {
      forEachLoopValue(operation = loop, bodyOperations = NO_BODY_OPERATIONS) {}
    }
  }

  /** A frame drawing each of [drawingKeys] at its [paintedAt] once, then releasing it. */
  private fun RcPlayerState.drawAndRelease(
    drawingKeys: List<Any>,
    paintedAt: List<RcOperation>,
    loop: RcLoopOperation,
  ) {
    drawingKeys.zip(paintedAt).forEach { (drawingKey, operation) ->
      inDrawingPass(drawingKey = drawingKey, paintedAt = operation, painted = true) {
        forEachLoopValue(operation = loop, bodyOperations = NO_BODY_OPERATIONS) {}
      }
      releaseDrawing(drawingKey = drawingKey)
    }
  }

  private fun RcPlayerState.runLoopsOutsideAnyDrawing(loops: List<RcLoopOperation>) {
    loops.forEach { forEachLoopValue(operation = it, bodyOperations = NO_BODY_OPERATIONS) {} }
  }

  /** [count] paint operations, none equal to another, each cheap to hash. */
  private fun distinctPaintOperations(count: Int = DOCUMENT_OPERATIONS): List<RcPaintData> =
    List(count) { RcPaintData(words = listOf(it)) }

  /** [elements], counting how often it is hashed. */
  private class HashCountingList(private val elements: List<Int>) : AbstractList<Int>() {
    var hashes = 0

    override val size: Int
      get() = elements.size

    override fun get(index: Int): Int = elements[index]

    override fun hashCode(): Int = super.hashCode().also { hashes++ }
  }

  /** [elements], counting how many of them are read. */
  private class ReadCountingList(private val elements: List<RcOperation>) :
    AbstractList<RcOperation>() {
    var reads = 0

    override val size: Int
      get() = elements.size

    override fun get(index: Int): RcOperation = elements[index].also { reads++ }
  }

  private companion object {
    /** Enough operations that a scan per drawing would show; the counts do not depend on it. */
    const val DOCUMENT_OPERATIONS = 1_000
    const val DOCUMENT_LOOPS = 100

    /** Drawings made by macro expansion: more than two, so a scan for each exceeds the bound. */
    const val EXPANDED_DRAWINGS = 10

    /** Words per paint operation: enough to make hashing one cost more than comparing it. */
    const val PAINT_WORDS = 64

    /** A few passes: the cost under test is finding the loop, not running it. */
    const val LOOP_PASSES = 3
    const val NO_BODY_OPERATIONS = 0
  }
}
