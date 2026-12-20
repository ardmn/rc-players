package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcDebugMessage
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmap
import ee.schimke.composeai.rcplayer.protocol.RcDrawToBitmap
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatFunctionCall
import ee.schimke.composeai.rcplayer.protocol.RcFloatFunctionDefine
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcTransform2
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertSame
import org.jetbrains.skia.Bitmap

class RcDrawOperationBudgetTest {
  @Test
  fun independentSiblingCanvasesEachGetAnOperationBudget() {
    val document =
      document(
        listOf(
          RcRowLayout(
            componentId = 3,
            animationId = -1,
            horizontalPositioning = 1,
            verticalPositioning = 1,
            spacedBy = word(0f),
          ),
          RcLayoutContent(4),
        ) +
          canvas(5, work(SHARED_DRAW_ITERATIONS) + fill(RED)) +
          canvas(6, work(SHARED_DRAW_ITERATIONS) + fill(BLUE)) +
          listOf(end, end),
      )
    ImageComposeScene(WIDTH, HEIGHT, Density(1f)) { RcComposePlayer(document) }
      .withScene { scene ->
        listOf(0L, NEXT_FRAME).forEach { time ->
          scene.pixels(time).use { pixels ->
            assertEquals(RED, pixels.getColor(CENTER, CENTER))
            assertEquals(BLUE, pixels.getColor(CANVAS_PIXELS + CENTER, CENTER))
          }
        }
      }
  }

  @Test
  fun aHostThatThrowsTheFailuresCauseFailsTheFrameWithIt() {
    // Two loops past the budget in one canvas, and a host that would rather fail fast.
    val document =
      document(canvas(3, work(SHARED_DRAW_ITERATIONS) + work(SHARED_DRAW_ITERATIONS) + fill(RED)))
    val thrown =
      assertFailsWith<RcDrawOperationLimitExceeded> {
        ImageComposeScene(WIDTH, HEIGHT, Density(1f)) {
            RcComposePlayer(
              document,
              onEvent = { if (it is RcPlayerEvent.PlaybackFailure) throw checkNotNull(it.cause) },
            )
          }
          .withScene { scene -> scene.pixels(0L).close() }
      }
    assertEquals(LIMIT_ERROR, thrown.message)
  }

  @Test
  fun drawContentChildSpendsTheParentBudgetOnlyWhileItIsDrawing() {
    val document =
      document(
        listOf(
          RcBoxLayout(3, animationId = -1, horizontalPositioning = 1, verticalPositioning = 1),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          RcConditionalOperations(RcConditionalOperations.EQUAL, bound, word(1f)),
        ) +
          work(SHARED_DRAW_ITERATIONS) +
          listOf(
            end,
            RcNoArg(RcOpcodes.DRAW_CONTENT),
            end,
            RcLayoutContent(4),
          ) +
          canvas(5, work(SHARED_DRAW_ITERATIONS) + fill(BLUE)) +
          listOf(end, end),
        setup = namedBound(1f),
      )
    val failures = mutableListOf<String>()
    val namedValues = mutableStateMapOf<String, RcNamedValue>()
    ImageComposeScene(WIDTH, HEIGHT, Density(1f)) {
        RcComposePlayer(
          document,
          namedValues = namedValues,
          onEvent = failures.failureRecorder(),
        )
      }
      .withScene { scene ->
        scene.pixels(0L).close()
        assertEquals(LIMIT_ERROR, failures.single())

        namedValues[BOUND_NAME] = RcNamedValue.FloatValue(0f)
        scene.pixels(NEXT_FRAME).use { assertEquals(BLUE, it.getColor(CENTER, CENTER)) }
        assertEquals(1, failures.size)
      }
  }

  @Test
  fun nestedLoopAndFunctionWorkStopsAtTheOperationLimitAndTheSamePlayerDrawsAgain() =
    assertBitmapDrawRecovers(
      before = RcNoArg(RcOpcodes.MATRIX_SAVE),
      after = RcNoArg(RcOpcodes.MATRIX_RESTORE),
    )

  @Test
  fun aReusedBitmapDropsAnInterruptedUnscopedTranslation() =
    assertBitmapDrawRecovers(
      before = RcPaintData(listOf(4, BLUE)),
      after = RcTransform2(RcOpcodes.MATRIX_TRANSLATE, word(-CANVAS_PIXELS.toFloat()), word(0f)),
    )

  private fun assertBitmapDrawRecovers(before: RcOperation, after: RcOperation) {
    val function = listOf(RcFloatFunctionDefine(FUNCTION_ID, emptyList())) + work(1f) + end
    val bitmap =
      RcBitmapData(
        BITMAP_ID,
        CANVAS_PIXELS,
        CANVAS_PIXELS,
        RcBitmapData.TYPE_RAW8888,
        RcBitmapData.ENCODING_EMPTY,
        ByteArray(0),
      )
    val document =
      document(
        canvas(
          3,
          listOf(
            RcDrawToBitmap(BITMAP_ID, 0, RED),
            before,
            RcTransform2(RcOpcodes.MATRIX_TRANSLATE, canvasSize, word(0f)),
            loop(bound),
            RcFloatFunctionCall(FUNCTION_ID, emptyList()),
            end,
            after,
          ) +
            fill(BLUE) +
            listOf(
              RcDrawToBitmap(0, 0, 0),
              RcPaintData(listOf(4, BLUE)),
              RcDrawBitmap(BITMAP_ID, word(0f), word(0f), canvasSize, canvasSize, 0),
            ),
        ),
        setup = namedBound(OVER_CAP_ITERATIONS.toFloat()) + function + bitmap,
      )
    val failures = mutableListOf<String>()
    val namedValues = mutableStateMapOf<String, RcNamedValue>()
    var diagnosticCount = 0
    var playerState: RcPlayerState? = null
    val prepared = RcPreparedDocument(document)
    ImageComposeScene(WIDTH, HEIGHT, Density(1f)) {
        RcComposePlayerResolved(
          prepared,
          theme = RcPlayerTheme.Light.resolve(),
          typefaces = RcTypefaceLoader.Default,
          systemColors = { null },
          customComponents = RcCustomComponentRegistry.Empty,
          modifier = Modifier,
          namedValues = namedValues,
          onStateChanged = { playerState = it },
          onEvent = {
            if (it is RcPlayerEvent.DebugMessage) diagnosticCount++
            failures.failureRecorder()(it)
          },
        )
      }
      .withScene { scene ->
        scene.pixels(0L).use { pixels ->
          assertEquals(
            0,
            pixels.getColor(CENTER, CENTER),
            "the frame stops at the budget: nothing reaches the main canvas",
          )
          assertEquals(0, pixels.getColor(CANVAS_PIXELS + CENTER, CENTER))
        }
        assertEquals(LIMIT_ERROR, failures.single())
        // 4 initial operations and 5 visits per iteration; the 4,000th function is never called.
        assertEquals(ADMITTED_ITERATIONS, diagnosticCount)
        val originalState = checkNotNull(playerState)

        diagnosticCount = 0
        // This complete draw visits exactly 20,000 operations, including loop iterations.
        namedValues[BOUND_NAME] = RcNamedValue.FloatValue(AT_CAP_ITERATIONS.toFloat())
        scene.pixels(NEXT_FRAME).use {
          assertEquals(
            BLUE,
            it.getColor(CENTER, CENTER),
            "the reused bitmap has its original transform",
          )
        }
        assertEquals(AT_CAP_ITERATIONS, diagnosticCount)
        assertEquals(1, failures.size)
        assertSame(originalState, playerState)
      }
  }

  /**
   * Records the player's [RcPlayerEvent.PlaybackFailure]s: a frame past its budget stops, undrawn.
   */
  private fun MutableList<String>.failureRecorder(): (RcPlayerEvent) -> Unit = {
    if (it is RcPlayerEvent.PlaybackFailure) add(it.reason)
  }

  private inline fun ImageComposeScene.withScene(block: (ImageComposeScene) -> Unit) {
    try {
      block(this)
    } finally {
      close()
    }
  }

  private fun ImageComposeScene.pixels(nanos: Long): Bitmap =
    Bitmap().apply {
      allocN32Pixels(WIDTH, HEIGHT)
      check(render(nanos).readPixels(this))
    }

  private fun document(body: List<RcOperation>, setup: List<RcOperation> = emptyList()) =
    RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = WIDTH, legacyHeight = HEIGHT, modern = false),
      setup + listOf(RcRootLayout(1), RcLayoutContent(2)) + body + listOf(end, end),
    )

  private fun canvas(id: Int, body: List<RcOperation>): List<RcOperation> =
    listOf(
      RcCanvasLayout(id, animationId = -1),
      RcWidthModifier(RcDimensionType.EXACT, canvasSize),
      RcHeightModifier(RcDimensionType.EXACT, canvasSize),
      RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
    ) + body + listOf(end, end)

  private fun fill(color: Int) =
    listOf(
      RcPaintData(listOf(4, color)),
      RcDraw4(RcOpcodes.DRAW_RECT, word(0f), word(0f), canvasSize, canvasSize),
    )

  private fun work(iterations: Float) =
    listOf(loop(word(iterations)), RcDebugMessage(0, word(0f), 0), end)

  private fun loop(until: RcFloatWord) = RcLoopOperation(0, word(0f), word(1f), until)

  private fun namedBound(value: Float) =
    listOf(
      RcFloatConstant(BOUND_ID, word(value)),
      RcNamedVariable(BOUND_ID, RcNamedVariable.FLOAT_TYPE, BOUND_NAME),
    )

  private companion object {
    const val CANVAS_PIXELS = 10
    const val CENTER = CANVAS_PIXELS / 2
    const val WIDTH = 2 * CANVAS_PIXELS
    const val HEIGHT = CANVAS_PIXELS

    // Each iteration visits two operations. One loop fits, two in the same draw do not.
    const val SHARED_DRAW_ITERATIONS = 6_000f
    const val DRAW_LIMIT = 20_000
    const val INITIAL_VISITS = 4
    const val FINAL_VISITS = 6
    const val VISITS_PER_NESTED_ITERATION = 5
    const val AT_CAP_ITERATIONS =
      (DRAW_LIMIT - INITIAL_VISITS - FINAL_VISITS) / VISITS_PER_NESTED_ITERATION
    const val OVER_CAP_ITERATIONS = AT_CAP_ITERATIONS + 2
    const val ADMITTED_ITERATIONS = (DRAW_LIMIT - INITIAL_VISITS) / VISITS_PER_NESTED_ITERATION

    const val NEXT_FRAME = 16_000_000L
    const val BOUND_ID = 20
    const val FUNCTION_ID = 30
    const val BITMAP_ID = 40
    const val BOUND_NAME = "USER:bound"
    const val LIMIT_ERROR = "Too many operations executed"
    const val RED = 0xffff0000.toInt()
    const val BLUE = 0xff0000ff.toInt()
    const val NAN_REFERENCE = 0x7fc00000
    val bound = RcFloatWord(NAN_REFERENCE or BOUND_ID)
    val canvasSize = word(CANVAS_PIXELS.toFloat())
    val end = RcNoArg(RcOpcodes.CONTAINER_END)

    fun word(value: Float) = RcFloatWord.literal(value)
  }
}
