package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import kotlin.test.Test
import kotlin.test.assertTrue
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.measureTime

/**
 * What finding a drawing's or a loop's paint position costs in a large document: no more than a
 * scan of its operations, however costly they are to hash or compare.
 */
class RcLoopBudgetCostTest {
  /** The paint data every operation shares: as many words as the wire allows, costly to hash. */
  private val largestPaintWords = List(RcWireLimits().maxPaintWords) { it }

  /** Equal paint operations, each a distinct instance, with one loop at the end. */
  private val paintOperations =
    List(LARGE_DOCUMENT_OPERATIONS) { RcPaintData(words = largestPaintWords) }
  private val lastLoop = loopUntil(untilId = LOOP_BOUND_ID)
  private val state = RcPlayerState(testDocument(*(paintOperations + lastLoop).toTypedArray()))

  init {
    state.setFloat(id = LOOP_BOUND_ID, value = LOOP_PASSES.toFloat())
  }

  @Test
  fun aFirstDrawingPaintedAtTheLastOfManyEqualOperationsIsRankedWithinBudget() {
    val firstPass = measureTime { state.drawLastLoopOnce(paintedAt = paintOperations.last()) }

    assertWithinBudget(elapsed = firstPass)
  }

  @Test
  fun aFirstDrawingPaintedAtTheLastLoopIsRankedWithinBudget() {
    val firstPass = measureTime { state.drawLastLoopOnce(paintedAt = lastLoop) }

    assertWithinBudget(elapsed = firstPass)
  }

  @Test
  fun aFirstLoopRunOutsideAnyDrawingIsRankedWithinBudget() {
    val firstLoop = measureTime { state.runLastLoop() }

    assertWithinBudget(elapsed = firstLoop)
  }

  /** One pass of a new drawing painted at [paintedAt] that runs the last loop. */
  private fun RcPlayerState.drawLastLoopOnce(paintedAt: RcOperation) {
    inDrawingPass(drawingKey = Any(), paintedAt = paintedAt, painted = true) { runLastLoop() }
  }

  private fun RcPlayerState.runLastLoop() {
    forEachLoopValue(operation = lastLoop, bodyOperations = NO_BODY_OPERATIONS) {}
  }

  private fun assertWithinBudget(elapsed: Duration) {
    assertTrue(actual = elapsed < FIRST_PASS_BUDGET, message = "took $elapsed")
  }

  private companion object {
    /** The document size the first-draw cost was reviewed at: five times RcWireLimits' default. */
    const val LARGE_DOCUMENT_OPERATIONS = 500_000

    /**
     * A scan of [LARGE_DOCUMENT_OPERATIONS] takes about 1 ms on the JVM; hashing them all took
     * seconds. The margin absorbs a loaded host and a cold JIT.
     */
    val FIRST_PASS_BUDGET = 200.milliseconds

    /** The loop's bound variable: an id above RcSystemVariables' (0..35). */
    const val LOOP_BOUND_ID = 100

    /** A few passes: the cost under test is finding the loop, not running it. */
    const val LOOP_PASSES = 3
    const val NO_BODY_OPERATIONS = 0
  }
}
