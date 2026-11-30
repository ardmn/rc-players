package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatFunctionDefine
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcImageAttribute
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals

// AndroidX's loop and op-count tests on the player state's loop; each test names its source.
class RcPlayerStateLoopTest {
  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-view/src/androidTest/java/androidx/compose/remote/player/view/LoopOperationTest.java (testLoop).
  @Test
  fun aLoopFromZeroByOneUntilThreeRunsThreePasses() {
    val passes = emptyState().loopIndices(from = 0f, step = 1f, until = 3f)

    assertEquals(listOf(0f, 1f, 2f), passes)
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-view/src/androidTest/java/androidx/compose/remote/player/view/LoopOperationTest.java (testLoopFrom).
  @Test
  fun aLoopFromOneByOneUntilThreeRunsTwoPasses() {
    val passes = emptyState().loopIndices(from = 1f, step = 1f, until = 3f)

    assertEquals(listOf(1f, 2f), passes)
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-view/src/androidTest/java/androidx/compose/remote/player/view/LoopOperationTest.java (testLoopStep).
  @Test
  fun aLoopFromOneByTwoUntilThreeRunsOnePass() {
    val passes = emptyState().loopIndices(from = 1f, step = 2f, until = 3f)

    assertEquals(listOf(1f), passes)
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-view/src/androidTest/java/androidx/compose/remote/player/view/LoopOperationTest.java (testLoopIndex).
  @Test
  fun aLoopsIndexFeedsTheExpressionsItsBodyDraws() {
    val circleX =
      RcFloatExpression(CIRCLE_X_ID, expression = indexTimes(CIRCLE_X_PER_INDEX), animation = null)
    val circleY =
      RcFloatExpression(CIRCLE_Y_ID, expression = indexTimes(CIRCLE_Y_PER_INDEX), animation = null)
    val loop =
      RcLoopOperation(
        indexVariableId = INDEX_ID,
        from = RcFloatWord.literal(INDEX_LOOP_FROM),
        step = RcFloatWord.literal(INDEX_LOOP_STEP),
        until = RcFloatWord.literal(INDEX_LOOP_UNTIL),
      )
    val state = RcPlayerState(document(loop, circleX, circleY, END))
    val circles = mutableListOf<String>()

    state.forEachLoopValue(loop, bodyOperations = LOOP_INDEX_BODY_OPERATIONS) { index ->
      state.applyFloatExpression(circleX)
      state.applyFloatExpression(circleY)
      val x = state.float(CIRCLE_X_ID)
      val y = state.float(CIRCLE_Y_ID)
      circles += "drawCircle($x, $y, $index)"
    }

    assertEquals(ANDROIDX_INDEXED_CIRCLES, circles)
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerOpCountTest.kt (applyOperationsWithoutBitmaps_doesNotRecurseIntoFunctionDefineOrLoopOperation).
  // Its loop-body half does not apply: setup here applies a `FloatConstant` inside a loop.
  @Test
  fun setupRunsNoFunctionBody() {
    val state =
      RcPlayerState(
        document(
          RcFloatConstant(id = TOP_LEVEL_ID, value = RcFloatWord.literal(TOP_LEVEL_VALUE)),
          RcFloatFunctionDefine(id = FUNCTION_ID, parameterIds = listOf(FUNCTION_ARGUMENT_ID)),
          RcFloatExpression(
            id = FUNCTION_OUT_ID,
            expression = listOf(RcFloatWord.literal(FUNCTION_BODY_VALUE)),
            animation = null,
          ),
          onePixelBitmap(NESTED_BITMAP_ID),
          END,
        ),
      )

    state.applyImageAttribute(
      RcImageAttribute(
        outId = BITMAP_WIDTH_ID,
        imageId = NESTED_BITMAP_ID,
        type = RcImageAttribute.IMAGE_WIDTH,
        args = listOf(),
      ),
    )

    assertEquals(TOP_LEVEL_VALUE, state.float(TOP_LEVEL_ID))
    assertEquals(1f, state.float(BITMAP_WIDTH_ID), "the function's bitmap is registered")
    assertNotEquals(FUNCTION_BODY_VALUE, state.float(FUNCTION_OUT_ID))
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerOpCountTest.kt (initializePlayerRemoteContext_resetsOpCountAfterSetup).
  // A later loop gets what the earlier ones left, so counting the second one sees setup's spend.
  @Test
  fun theFirstFrameAfterSetupHasTheWholeBudget() {
    val firstLoop = loopUntil(Float.POSITIVE_INFINITY)
    val secondLoop = loopUntil(Float.POSITIVE_INFINITY)
    val state = RcPlayerState(document(firstLoop, END, secondLoop, END))

    val secondLoopPasses = state.countPasses(secondLoop, bodyOperations = 1)

    assertEquals(ANDROIDX_MAX_OP_COUNT / PASS_AND_ONE_DRAW, secondLoopPasses)
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerOpCountTest.kt (multiFrameCanvasExecution_resetsOpCountPerFrame_andDoesNotAccumulateBeyondMaxOpCount).
  @Test
  fun everyFrameHasTheWholeBudgetAgain() {
    val firstLoop = loopUntil(PASSES_FITTING_ONE_FRAME.toFloat())
    val secondLoop = loopUntil(PASSES_FITTING_ONE_FRAME.toFloat())
    val state = RcPlayerState(document(firstLoop, END, secondLoop, END))

    val secondLoopPassesPerFrame =
      List(FRAMES) {
        state.countPasses(firstLoop, bodyOperations = 1)
        state.countPasses(secondLoop, bodyOperations = 1)
      }

    assertEquals(List(FRAMES) { PASSES_FITTING_ONE_FRAME }, secondLoopPassesPerFrame)
  }

  // Ported in part from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerOpCountTest.kt (singleFrameExceedingMaxOpCount_throwsTooManyOperationsExecuted_andResetsCountInFinally):
  // AndroidX throws where the budget runs out; here the loop stops there.
  @Test
  fun aFrameOverTheBudgetLeavesTheNextFrameTheWholeBudget() {
    val loop = loopUntil(ANDROIDX_MAX_OP_COUNT.toFloat())
    val state = RcPlayerState(document(loop, END))

    val passesPerFrame = List(2) { state.countPasses(loop, bodyOperations = TWO_DRAWS) }

    val passesInBudget = ANDROIDX_MAX_OP_COUNT / (1 + TWO_DRAWS)
    assertEquals(listOf(passesInBudget, passesInBudget), passesPerFrame)
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerLoopTest.kt (setup_registersLoopResourcesWithoutIterating).
  @Test
  fun setupRegistersALoopsTextsWithoutRunningIt() {
    val documentLoop = loopUntil(LONG_LOOP_PASSES)
    val canvasLoop = loopUntil(LONG_LOOP_PASSES)
    val state =
      RcPlayerState(
        document(
          documentLoop,
          RcTextData(id = DOCUMENT_TEXT_ID, text = DOCUMENT_LOOP_TEXT),
          END,
          RcRootLayout(componentId = ROOT_ID),
          RcLayoutContent(componentId = CONTENT_ID),
          RcCanvasLayout(componentId = CANVAS_ID, animationId = NO_ANIMATION),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          canvasLoop,
          RcTextData(id = CANVAS_TEXT_ID, text = CANVAS_LOOP_TEXT),
          END,
          END,
          END,
          END,
          END,
        ),
      )

    val canvasLoopPasses = state.countPasses(canvasLoop, bodyOperations = 1)

    assertEquals(DOCUMENT_LOOP_TEXT, state.text(DOCUMENT_TEXT_ID))
    assertEquals(CANVAS_LOOP_TEXT, state.text(CANVAS_TEXT_ID))
    assertEquals(ANDROIDX_MAX_OP_COUNT / PASS_AND_ONE_DRAW, canvasLoopPasses)
  }

  /** The indices a loop of literal bounds runs, each pass with one body operation. */
  private fun RcPlayerState.loopIndices(from: Float, step: Float, until: Float): List<Float> {
    val loop =
      RcLoopOperation(
        indexVariableId = NO_INDEX_VARIABLE,
        from = RcFloatWord.literal(from),
        step = RcFloatWord.literal(step),
        until = RcFloatWord.literal(until),
      )
    val indices = mutableListOf<Float>()
    forEachLoopValue(loop, bodyOperations = 1, indices::add)
    return indices
  }

  /** The passes [loop] runs in one frame, each with [bodyOperations] body operations. */
  private fun RcPlayerState.countPasses(loop: RcLoopOperation, bodyOperations: Int): Int {
    var passes = 0
    forEachLoopValue(loop, bodyOperations) { passes++ }
    return passes
  }

  /** `index * factor` as a float expression's postfix words. */
  private fun indexTimes(factor: Float) =
    listOf(variableReference(INDEX_ID), RcFloatWord.literal(factor), EXPRESSION_MULTIPLY)

  /** A loop from 0 by 1 until [until], with no index. */
  private fun loopUntil(until: Float) =
    RcLoopOperation(
      indexVariableId = NO_INDEX_VARIABLE,
      from = RcFloatWord.literal(0f),
      step = RcFloatWord.literal(1f),
      until = RcFloatWord.literal(until),
    )

  private fun onePixelBitmap(imageId: Int) =
    RcBitmapData(
      imageId = imageId,
      width = 1,
      height = 1,
      type = RcBitmapData.TYPE_RAW8888,
      encoding = RcBitmapData.ENCODING_INLINE,
      data = ByteArray(BYTES_PER_RAW8888_PIXEL),
    )

  private fun emptyState() = RcPlayerState(document())

  private fun document(vararg operations: RcOperation) =
    RcDocument(RcHeader(RcVersion(1, 0, 0)), operations.toList())
}

/**
 * AndroidX `Limits.MAX_OP_COUNT` (Limits.java:24 at 66ea9cc4): the loop operations a frame may run.
 */
private const val ANDROIDX_MAX_OP_COUNT = 20_000

/** A pass and its one body operation (LoopOperation.java:126-140 at 66ea9cc4). */
private const val PASS_AND_ONE_DRAW = 2

/** A loop index id of 0 writes no index (LoopOperation.java:124 at 66ea9cc4). */
private const val NO_INDEX_VARIABLE = 0

/** `LoopOperationTest.testLoopIndex`'s body: two float expressions and a circle. */
private const val LOOP_INDEX_BODY_OPERATIONS = 3

/** `RcPlayerOpCountTest`'s over-budget loop draws two circles a pass. */
private const val TWO_DRAWS = 2

/** `RcPlayerOpCountTest` redraws its loop over ten frames. */
private const val FRAMES = 10

/** Two operations a pass: each of two loops spends 2/5 of a frame's budget, ten frames eight. */
private const val PASSES_FITTING_ONE_FRAME = ANDROIDX_MAX_OP_COUNT / 5

/** `LoopOperationTest.testLoopIndex`'s loop and the circle its body draws. */
private const val INDEX_LOOP_FROM = 10f
private const val INDEX_LOOP_STEP = 10f
private const val INDEX_LOOP_UNTIL = 100f
private const val CIRCLE_X_PER_INDEX = 2f
private const val CIRCLE_Y_PER_INDEX = 3f

/** The draws `LoopOperationTest.testLoopIndex` expects, word for word. */
private val ANDROIDX_INDEXED_CIRCLES =
  listOf(
    "drawCircle(20.0, 30.0, 10.0)",
    "drawCircle(40.0, 60.0, 20.0)",
    "drawCircle(60.0, 90.0, 30.0)",
    "drawCircle(80.0, 120.0, 40.0)",
    "drawCircle(100.0, 150.0, 50.0)",
    "drawCircle(120.0, 180.0, 60.0)",
    "drawCircle(140.0, 210.0, 70.0)",
    "drawCircle(160.0, 240.0, 80.0)",
    "drawCircle(180.0, 270.0, 90.0)",
  )

/** `RcPlayerOpCountTest`'s setup document: its values. */
private const val TOP_LEVEL_VALUE = 42f
private const val FUNCTION_BODY_VALUE = 999f

/** `RcPlayerLoopTest`'s long loops and the texts their bodies declare. */
private const val LONG_LOOP_PASSES = 100_000f
private const val DOCUMENT_LOOP_TEXT = "document loop text"
private const val CANVAS_LOOP_TEXT = "canvas loop text"

/** An RGBA pixel. */
private const val BYTES_PER_RAW8888_PIXEL = 4

// Value ids above RcSystemVariables' (0..35), which `RcPlayerOpCountTest`'s 10..40 overlap.
private const val FUNCTION_ID = 110
private const val FUNCTION_ARGUMENT_ID = 111
private const val FUNCTION_OUT_ID = 112
private const val INDEX_ID = 120
private const val TOP_LEVEL_ID = 130
private const val NESTED_BITMAP_ID = 140
private const val BITMAP_WIDTH_ID = 141
private const val CIRCLE_X_ID = 150
private const val CIRCLE_Y_ID = 151
private const val DOCUMENT_TEXT_ID = 160
private const val CANVAS_TEXT_ID = 161

// Component ids.
private const val ROOT_ID = 1
private const val CONTENT_ID = 2
private const val CANVAS_ID = 3
private const val NO_ANIMATION = -1

private val END = RcNoArg(RcOpcodes.CONTAINER_END)
