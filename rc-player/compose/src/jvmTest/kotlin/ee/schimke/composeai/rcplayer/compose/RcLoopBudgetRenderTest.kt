package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalContext
import androidx.compose.runtime.currentCompositionLocalContext
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcCollapsibleRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.inDrawingPass
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import org.jetbrains.skia.Bitmap

/**
 * Only loops that paint spend the budget, in paint order (CoreDocument.java:2357,
 * Component.java:1760). A column of two canvases: the first spends the whole budget, the second
 * draws a square in a one-pass loop.
 */
class RcLoopBudgetRenderTest {
  @Test
  fun aLoopUnderAConditionalThatTurnedFalseLeavesTheBudgetToALaterLoop() {
    val player =
      TwoCanvasPlayer(
        firstChild = canvas(id = FIRST_CANVAS_ID, draws = drawnWhileHostValueIs(VISIBLE)),
      )

    player.use {
      assertEquals(expected = 0, actual = it.redPixels(), message = "the first loop spends it")

      it.setHostValue(GONE)
      assertEquals(
        expected = SQUARE_PIXELS,
        actual = it.redPixels(),
        message = "the second loop draws once the first stops",
      )

      it.setHostValue(VISIBLE)
      assertEquals(
        expected = 0,
        actual = it.redPixels(),
        message = "the first loop, painted first, takes it back",
      )
    }
  }

  @Test
  fun aLoopWhoseComponentWentGoneLeavesTheBudgetToALaterLoop() {
    val player =
      TwoCanvasPlayer(
        firstChild =
          canvas(
            id = FIRST_CANVAS_ID,
            draws = endlessLoop(),
            visibility = RcVisibilityModifier(visibilityId = HOST_VALUE_ID),
          ),
      )

    player.use {
      assertEquals(expected = 0, actual = it.redPixels(), message = "the first loop spends it")

      it.setHostValue(GONE)
      assertEquals(
        expected = SQUARE_PIXELS,
        actual = it.redPixels(),
        message = "the second loop draws once the first is gone",
      )

      it.setHostValue(VISIBLE)
      assertEquals(
        expected = 0,
        actual = it.redPixels(),
        message = "the first loop, painted first, takes it back",
      )
    }
  }

  @Test
  fun aLoopWhoseComponentTurnedInvisibleLeavesTheBudgetToALaterLoop() {
    val player =
      TwoCanvasPlayer(
        firstChild =
          canvas(
            id = FIRST_CANVAS_ID,
            draws = endlessLoop(),
            visibility = RcVisibilityModifier(visibilityId = HOST_VALUE_ID),
          ),
      )

    player.use {
      val beforeInvisible = it.redPixels()
      it.setHostValue(INVISIBLE)
      val whileInvisible = it.redPixels()

      assertEquals(expected = 0, actual = beforeInvisible, message = "the first loop spends it")
      assertEquals(expected = SQUARE_PIXELS, actual = whileInvisible)
    }
  }

  @Test
  fun aLoopOfAComponentInvisibleFromTheStartSpendsNothing() {
    val invisibleFromTheStart =
      RcFloatConstant(id = CONSTANT_VISIBILITY_ID, value = literal(INVISIBLE))
    val player =
      TwoCanvasPlayer(
        firstChild =
          canvas(
            id = FIRST_CANVAS_ID,
            draws = endlessLoop(),
            visibility = RcVisibilityModifier(visibilityId = CONSTANT_VISIBILITY_ID),
          ),
        constants = listOf(invisibleFromTheStart),
      )

    player.use { assertEquals(expected = SQUARE_PIXELS, actual = it.redPixels()) }
  }

  /** The canvases redraw together, so the second counts what the first used in this very pass. */
  @Test
  fun aLaterLoopDrawsOnTheFrameTheFirstLoopStops() {
    val player =
      TwoCanvasPlayer(
        firstChild = canvas(id = FIRST_CANVAS_ID, draws = drawnWhileHostValueIs(VISIBLE)),
      )

    player.use {
      it.redPixels()
      it.setHostValue(GONE)

      assertEquals(expected = SQUARE_PIXELS, actual = it.redPixels(frames = 1))
    }
  }

  @Test
  fun aLoopACollapsibleRowNeverDrawsSpendsNothing() {
    val player =
      TwoCanvasPlayer(firstChild = collapsibleRow(width = NARROW_ROW, child = narrowSpender()))

    player.use { assertEquals(expected = SQUARE_PIXELS, actual = it.redPixels()) }
  }

  /**
   * Known limitation, pinned: a child a collapsible row drops for want of room is composed but not
   * drawn, so the total its last drawing recorded stands and the later loop stays blank, where
   * AndroidX, which does not paint it, draws that loop.
   */
  @Test
  fun aLoopWhoseComponentACollapsibleRowDropsStillHoldsTheBudget() {
    val player =
      TwoCanvasPlayer(
        firstChild = collapsibleRow(width = HOST_REFERENCE, child = narrowSpender()),
        hostValue = WIDE_ROW,
      )

    player.use {
      val beforeDrop = it.redPixels()
      it.setHostValue(NARROW_ROW)
      val afterDrop = it.redPixels()

      assertEquals(expected = 0, actual = beforeDrop, message = "the first loop spends it")
      assertEquals(expected = 0, actual = afterDrop, message = "the dropped child still holds it")
    }
  }

  /**
   * A component that cannot turn INVISIBLE (no visibility modifier) adds no provider: its content
   * sees the composition locals around it, an INVISIBLE ancestor's included.
   */
  @Test
  fun aComponentThatCannotTurnInvisibleProvidesNothing() {
    var outside: CompositionLocalContext? = null
    var inside: CompositionLocalContext? = null
    var paintedInside: Boolean? = null
    val scene =
      ImageComposeScene(
        width = SCENE_WIDTH_PX,
        height = SCENE_HEIGHT_PX,
        density = Density(density = 1f),
      ) {
        RcUnpaintedWhenInvisible(invisible = true) {
          outside = currentCompositionLocalContext
          RcUnpaintedWhenInvisible(invisible = false, canTurnInvisible = false) {
            inside = currentCompositionLocalContext
            paintedInside = LocalRcPainted.current
          }
        }
      }

    try {
      scene.render()
    } finally {
      scene.close()
    }

    assertEquals(expected = outside, actual = inside)
    assertEquals(expected = false, actual = paintedInside)
  }

  /** Turning INVISIBLE and back keeps the subtree: its remembered state survives. */
  @Test
  fun anInvisibleSubtreeKeepsItsRememberedState() {
    var invisible by mutableStateOf(false)
    val remembered = mutableListOf<Any>()
    val painted = mutableListOf<Boolean>()
    val scene =
      ImageComposeScene(
        width = SCENE_WIDTH_PX,
        height = SCENE_HEIGHT_PX,
        density = Density(density = 1f),
      ) {
        RcUnpaintedWhenInvisible(invisible = invisible) {
          remembered += remember { Any() }
          painted += LocalRcPainted.current
        }
      }

    try {
      scene.render()
      Snapshot.withMutableSnapshot { invisible = true }
      scene.render()
      Snapshot.withMutableSnapshot { invisible = false }
      scene.render()
    } finally {
      scene.close()
    }

    assertEquals(expected = listOf(true, false, true), actual = painted)
    assertEquals(
      expected = 1,
      actual = remembered.distinct().size,
      message = "the subtree was composed anew",
    )
  }

  /**
   * A drawing under a component that turns INVISIBLE releases its budget at once: an INVISIBLE
   * parent drawing it in a loop (`Loop { DrawContent }`) runs no pass, so it may never draw again.
   */
  @Test
  fun aDrawingThatTurnsUnpaintedReleasesItsBudgetWithoutDrawing() {
    val endless = endlessLoop().first() as RcLoopOperation
    val state = RcPlayerState(twoCanvasDocument(firstChild = endlessLoop(), hostValue = VISIBLE))
    var invisible by mutableStateOf(false)
    var drawing: RcLoopBudgetDrawing? = null
    val scene =
      ImageComposeScene(
        width = SCENE_WIDTH_PX,
        height = SCENE_HEIGHT_PX,
        density = Density(density = 1f),
      ) {
        RcUnpaintedWhenInvisible(invisible = invisible) {
          drawing = state.rememberLoopBudgetDrawing(paintedAt = null)
        }
      }
    fun passesOf(loopBudgetDrawing: RcLoopBudgetDrawing?): Int {
      var passes = 0
      state.inLoopBudgetPass(drawing = loopBudgetDrawing) {
        state.forEachLoopValue(operation = endless, bodyOperations = 0) { passes++ }
      }
      return passes
    }

    val otherPasses =
      try {
        scene.render()
        passesOf(drawing)
        Snapshot.withMutableSnapshot { invisible = true }
        scene.render()
        passesOf(
          RcLoopBudgetDrawing(
            drawingKey = RcLoopBudgetDrawingKey(),
            paintedAt = null,
            painted = true,
          ),
        )
      } finally {
        scene.close()
      }

    assertEquals(expected = ANDROIDX_MAX_OP_COUNT, actual = otherPasses)
  }

  /** A document without loops spends no loop budget, so its drawings skip it. */
  @Test
  fun aDrawingOfADocumentWithoutLoopsSkipsTheLoopBudget() {
    val loopFreeState =
      RcPlayerState(RcDocument(header = DOCUMENT_HEADER, operations = listOf(END)))
    val loopingState =
      RcPlayerState(twoCanvasDocument(firstChild = endlessLoop(), hostValue = VISIBLE))
    var loopFreeDrawing: RcLoopBudgetDrawing? = null
    var loopingDrawing: RcLoopBudgetDrawing? = null
    val scene =
      ImageComposeScene(
        width = SCENE_WIDTH_PX,
        height = SCENE_HEIGHT_PX,
        density = Density(density = 1f),
      ) {
        loopFreeDrawing = loopFreeState.rememberLoopBudgetDrawing(paintedAt = null)
        loopingDrawing = loopingState.rememberLoopBudgetDrawing(paintedAt = null)
      }

    try {
      scene.render()
    } finally {
      scene.close()
    }

    assertNull(actual = loopFreeDrawing)
    assertNotNull(actual = loopingDrawing)
  }

  /** A loop budget repaint of a drawing the player does not own repaints through onRepaint. */
  @Test
  fun aLoopBudgetRepaintOfADrawingThePlayerDoesNotOwnUsesOnRepaint() {
    val document = twoCanvasDocument(firstChild = endlessLoop(), hostValue = VISIBLE)
    val (endless, laterLoop) = document.operations.filterIsInstance<RcLoopOperation>()
    val state = RcPlayerState(document)
    var documentRepaints = 0
    state.onRepaint = { documentRepaints++ }
    state.redrawLoopBudgetDrawingsAlone()
    val playerDrawing =
      RcLoopBudgetDrawing(
        drawingKey = RcLoopBudgetDrawingKey(),
        paintedAt = endless,
        painted = true,
      )
    state.inLoopBudgetPass(drawing = playerDrawing) {
      state.forEachLoopValue(operation = endless, bodyOperations = 0) {}
    }
    state.inDrawingPass(drawingKey = Any(), paintedAt = laterLoop, painted = true) {
      state.forEachLoopValue(operation = endless, bodyOperations = 0) {}
    }

    state.inLoopBudgetPass(drawing = playerDrawing) {}

    assertEquals(expected = 1, actual = documentRepaints)
    assertEquals(expected = 0, actual = playerDrawing.drawingKey.redraws.intValue)
  }

  /**
   * A player of a column holding [firstChild], then the second canvas, the host value [hostValue].
   */
  private class TwoCanvasPlayer(
    firstChild: List<RcOperation>,
    hostValue: Float = VISIBLE,
    constants: List<RcOperation> = emptyList(),
  ) : AutoCloseable {
    private val namedValues =
      mutableStateMapOf<String, RcNamedValue>(HOST_NAME to RcNamedValue.FloatValue(hostValue))
    private val scene =
      ImageComposeScene(
        width = SCENE_WIDTH_PX,
        height = SCENE_HEIGHT_PX,
        density = Density(density = 1f),
      ) {
        RcComposePlayer(
          document =
            twoCanvasDocument(
              firstChild = firstChild,
              hostValue = hostValue,
              constants = constants,
            ),
          namedValues = namedValues,
        )
      }
    private var frameTimeNanos = 0L

    fun setHostValue(hostValue: Float) {
      Snapshot.withMutableSnapshot { namedValues[HOST_NAME] = RcNamedValue.FloatValue(hostValue) }
    }

    /**
     * The scene's red pixels after [frames] frames: only the second canvas's square can show, as
     * the first canvas's rects are empty.
     */
    fun redPixels(frames: Int = SETTLE_FRAMES): Int {
      val bitmap =
        Bitmap().apply { allocN32Pixels(width = SCENE_WIDTH_PX, height = SCENE_HEIGHT_PX) }
      repeat(frames - 1) { renderFrame() }
      check(renderFrame().readPixels(bitmap))
      return (0 until SCENE_WIDTH_PX * SCENE_HEIGHT_PX).count { pixel ->
        bitmap.getColor(x = pixel % SCENE_WIDTH_PX, y = pixel / SCENE_WIDTH_PX) == OPAQUE_RED
      }
    }

    private fun renderFrame() =
      scene.render(nanoTime = frameTimeNanos).also { frameTimeNanos += FRAME_NANOS }

    override fun close() = scene.close()
  }

  private companion object {
    /** A canvas's height; the scene stacks two. */
    const val CANVAS_HEIGHT = 20f
    const val SCENE_WIDTH_PX = 40
    const val SCENE_HEIGHT_PX = 2 * CANVAS_HEIGHT.toInt()

    /** Any square inside the second canvas. */
    const val SQUARE_SIZE = 10f
    const val SQUARE_PIXELS = (SQUARE_SIZE * SQUARE_SIZE).toInt()

    /** AndroidX `Limits.MAX_OP_COUNT` (Limits.java:24): a pass of a bodiless loop costs one. */
    const val ANDROIDX_MAX_OP_COUNT = 20_000

    /** About one 60 Hz frame. */
    const val FRAME_NANOS = 16_000_000L

    /** AndroidX `AnimationSpec.mVisibilityDuration` (AnimationSpec.java:45): 300 ms. */
    const val ANDROIDX_VISIBILITY_NANOS = 300_000_000L

    /** Frames before a readback: twice the default visibility animation, so it has ended. */
    const val SETTLE_FRAMES = (2 * ANDROIDX_VISIBILITY_NANOS / FRAME_NANOS).toInt()

    // Component ids, distinct.
    const val ROOT_ID = 1
    const val ROOT_CONTENT_ID = 2
    const val COLUMN_ID = 3
    const val COLUMN_CONTENT_ID = 4
    const val ROW_ID = 5
    const val ROW_CONTENT_ID = 6
    const val FIRST_CANVAS_ID = 10
    const val SECOND_CANVAS_ID = 20

    // Float ids, above RcSystemVariables' ids (0..35).
    const val HOST_VALUE_ID = 100
    const val ENDLESS_ID = 101
    const val CONSTANT_VISIBILITY_ID = 102

    /** The containers the document closes after its children: root, its content, column, its. */
    const val ROOT_AND_COLUMN_CONTAINERS = 4

    /** AndroidX `Component.mAnimationId`'s default (Component.java:73): no layout animation. */
    const val NO_ANIMATION = -1

    /** The host value that drives the first canvas: a visibility, a condition or a row width. */
    val HOST_NAME = RcHostNames.userName("host")

    /** AndroidX `Component.Visibility.VISIBLE`, `GONE`, `INVISIBLE` (Component.java:548-550). */
    const val VISIBLE = 1f
    const val GONE = 0f
    const val INVISIBLE = 2f

    /** The spender is narrower than the scene; a row a third of its width has no room for it. */
    const val SPENDER_WIDTH = 30f
    const val WIDE_ROW = SCENE_WIDTH_PX.toFloat()
    const val NARROW_ROW = SPENDER_WIDTH / 3

    /** A legacy 1.0.0 header the size of the scene. */
    val DOCUMENT_HEADER =
      RcHeader(
        version = RcVersion(major = 1, minor = 0, patch = 0),
        legacyWidth = SCENE_WIDTH_PX,
        legacyHeight = SCENE_HEIGHT_PX,
        modern = false,
      )

    val END = RcFlatLayoutFixture.end
    val HOST_REFERENCE = rcFloatReference(HOST_VALUE_ID)
    val ENDLESS_REFERENCE = rcFloatReference(ENDLESS_ID)

    fun literal(value: Float) = RcFloatWord.literal(value)

    /** A root column holding [firstChild] and then the second canvas, after [constants]. */
    fun twoCanvasDocument(
      firstChild: List<RcOperation>,
      hostValue: Float,
      constants: List<RcOperation> = emptyList(),
    ): RcDocument {
      val oneSquare =
        listOf(
          RcLoopOperation(
            indexVariableId = LOOP_NO_INDEX_VARIABLE,
            from = literal(0f),
            step = literal(1f),
            until = literal(1f),
          ),
          RcDraw4(
            opcode = RcOpcodes.DRAW_RECT,
            first = literal(0f),
            second = literal(0f),
            third = literal(SQUARE_SIZE),
            fourth = literal(SQUARE_SIZE),
          ),
          END,
        )
      return RcDocument(
        header = DOCUMENT_HEADER,
        operations =
          listOf(
            RcFloatConstant(id = HOST_VALUE_ID, value = literal(hostValue)),
            RcNamedVariable(
              id = HOST_VALUE_ID,
              type = RcNamedVariable.FLOAT_TYPE,
              name = HOST_NAME,
            ),
            RcFloatConstant(id = ENDLESS_ID, value = literal(Float.POSITIVE_INFINITY)),
          ) +
            constants +
            listOf(
              RcRootLayout(componentId = ROOT_ID),
              RcLayoutContent(componentId = ROOT_CONTENT_ID),
              RcColumnLayout(
                componentId = COLUMN_ID,
                animationId = NO_ANIMATION,
                horizontalPositioning = LAYOUT_START,
                verticalPositioning = LAYOUT_START,
                spacedBy = literal(0f),
              ),
              RcLayoutContent(componentId = COLUMN_CONTENT_ID),
            ) +
            firstChild +
            canvas(id = SECOND_CANVAS_ID, draws = oneSquare) +
            List(ROOT_AND_COLUMN_CONTAINERS) { END },
      )
    }

    /**
     * A canvas [width] by [CANVAS_HEIGHT] drawing [draws] in red, then the ends of its operations
     * and of the canvas.
     */
    fun canvas(
      id: Int,
      draws: List<RcOperation>,
      visibility: RcOperation? = null,
      width: Float = SCENE_WIDTH_PX.toFloat(),
    ): List<RcOperation> =
      listOfNotNull(
        RcCanvasLayout(componentId = id, animationId = NO_ANIMATION),
        RcWidthModifier(type = RcDimensionType.EXACT, value = literal(width)),
        RcHeightModifier(type = RcDimensionType.EXACT, value = literal(CANVAS_HEIGHT)),
        visibility,
        RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
        RcPaintData(listOf(RcPaintBundleTags.COLOR, OPAQUE_RED)),
      ) + draws + listOf(END, END)

    /** [endlessLoop], drawn only while the host value equals [hostValue]. */
    fun drawnWhileHostValueIs(hostValue: Float): List<RcOperation> =
      listOf(
        RcConditionalOperations(
          type = RcConditionalOperations.EQUAL,
          left = HOST_REFERENCE,
          right = literal(hostValue),
        ),
      ) + endlessLoop() + END

    /** A canvas [SPENDER_WIDTH] wide whose loop spends the budget. */
    fun narrowSpender() = canvas(id = FIRST_CANVAS_ID, draws = endlessLoop(), width = SPENDER_WIDTH)

    /** A collapsible row [width] wide holding [child], then the ends of its content and itself. */
    fun collapsibleRow(width: RcFloatWord, child: List<RcOperation>): List<RcOperation> =
      listOf(
        RcCollapsibleRowLayout(
          componentId = ROW_ID,
          animationId = NO_ANIMATION,
          horizontalPositioning = LAYOUT_START,
          verticalPositioning = LAYOUT_START,
          spacedBy = literal(0f),
        ),
        RcWidthModifier(type = RcDimensionType.EXACT, value = width),
        RcHeightModifier(type = RcDimensionType.EXACT, value = literal(CANVAS_HEIGHT)),
        RcLayoutContent(componentId = ROW_CONTENT_ID),
      ) + child + listOf(END, END)

    fun collapsibleRow(width: Float, child: List<RcOperation>) =
      collapsibleRow(width = literal(width), child = child)

    /** A loop the document never ends, an empty rect each pass: it spends the whole budget. */
    fun endlessLoop(): List<RcOperation> =
      listOf(
        RcLoopOperation(
          indexVariableId = LOOP_NO_INDEX_VARIABLE,
          from = literal(0f),
          step = literal(1f),
          until = ENDLESS_REFERENCE,
        ),
        RcDraw4(
          opcode = RcOpcodes.DRAW_RECT,
          first = literal(0f),
          second = literal(0f),
          third = literal(0f),
          fourth = literal(0f),
        ),
        END,
      )
  }
}
