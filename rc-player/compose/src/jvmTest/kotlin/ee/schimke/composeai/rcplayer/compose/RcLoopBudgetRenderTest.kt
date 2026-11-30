package ee.schimke.composeai.rcplayer.compose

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
import kotlin.test.Test
import kotlin.test.assertEquals
import org.jetbrains.skia.Bitmap

/**
 * Only loops that paint spend the budget (CoreDocument.java:2357, Component.java:1760). A column of
 * two canvases: the first spends the whole budget, the second draws a square in a one-pass loop.
 */
class RcLoopBudgetRenderTest {
  @Test
  fun aLoopUnderAConditionalThatTurnedFalseLeavesTheBudgetToALaterLoop() {
    val spender =
      listOf(
        RcConditionalOperations(
          type = RcConditionalOperations.EQUAL,
          left = HOST_REFERENCE,
          right = literal(VISIBLE),
        ),
      ) + endlessLoop() + END
    val player = TwoCanvasPlayer(first = canvas(id = FIRST_CANVAS_ID, draws = spender))

    player.use {
      assertEquals(
        expected = 0,
        actual = it.squarePixels(),
        message = "the first loop spends the budget",
      )
      it.setHost(GONE)
      assertEquals(
        expected = SQUARE_PIXELS,
        actual = it.squarePixels(),
        message = "the second loop draws once the first stops",
      )
      it.setHost(VISIBLE)
      assertEquals(
        expected = SQUARE_PIXELS,
        actual = it.squarePixels(),
        message = "the holder keeps its share; AndroidX throws past the cap",
      )
    }
  }

  @Test
  fun aLoopWhoseComponentWentGoneLeavesTheBudgetToALaterLoop() {
    val player =
      TwoCanvasPlayer(
        first =
          canvas(
            id = FIRST_CANVAS_ID,
            draws = endlessLoop(),
            visibility = RcVisibilityModifier(HOST_VALUE_ID),
          ),
      )

    player.use {
      assertEquals(
        expected = 0,
        actual = it.squarePixels(),
        message = "the first loop spends the budget",
      )
      it.setHost(GONE)
      assertEquals(
        expected = SQUARE_PIXELS,
        actual = it.squarePixels(),
        message = "the second loop draws once the first is gone",
      )
      it.setHost(VISIBLE)
      assertEquals(
        expected = SQUARE_PIXELS,
        actual = it.squarePixels(),
        message = "the holder keeps its share; AndroidX throws past the cap",
      )
    }
  }

  @Test
  fun aLoopWhoseComponentTurnedInvisibleLeavesTheBudgetToALaterLoop() {
    val player =
      TwoCanvasPlayer(
        first =
          canvas(
            id = FIRST_CANVAS_ID,
            draws = endlessLoop(),
            visibility = RcVisibilityModifier(HOST_VALUE_ID),
          ),
      )

    player.use {
      assertEquals(
        expected = 0,
        actual = it.squarePixels(),
        message = "the first loop spends the budget",
      )
      it.setHost(INVISIBLE)
      assertEquals(
        expected = SQUARE_PIXELS,
        actual = it.squarePixels(),
        message = "an INVISIBLE component paints no loop",
      )
    }
  }

  /** A component INVISIBLE from the start never spends the budget. */
  @Test
  fun aLoopOfAComponentInvisibleFromTheStartSpendsNothing() {
    val invisibleFromTheStart =
      RcFloatConstant(id = CONSTANT_VISIBILITY_ID, value = literal(INVISIBLE))
    val player =
      TwoCanvasPlayer(
        first =
          canvas(
            id = FIRST_CANVAS_ID,
            draws = endlessLoop(),
            visibility = RcVisibilityModifier(CONSTANT_VISIBILITY_ID),
          ),
        constants = listOf(invisibleFromTheStart),
      )

    player.use { assertEquals(expected = SQUARE_PIXELS, actual = it.squarePixels()) }
  }

  /** The canvases redraw together, so the second counts what the first used in this very pass. */
  @Test
  fun aLaterLoopDrawsOnTheFrameTheFirstLoopStops() {
    val spender =
      listOf(
        RcConditionalOperations(
          type = RcConditionalOperations.EQUAL,
          left = HOST_REFERENCE,
          right = literal(VISIBLE),
        ),
      ) + endlessLoop() + END
    val player = TwoCanvasPlayer(first = canvas(id = FIRST_CANVAS_ID, draws = spender))

    player.use {
      assertEquals(expected = 0, actual = it.squarePixels())
      it.setHost(GONE)
      assertEquals(
        expected = SQUARE_PIXELS,
        actual = it.squarePixels(frames = 1),
        message = "drawn on the first frame",
      )
    }
  }

  /** A collapsible row that never has room for its child never draws that child's loop. */
  @Test
  fun aLoopACollapsibleRowNeverDrawsSpendsNothing() {
    val player = TwoCanvasPlayer(collapsibleRow(width = NARROW_ROW, child = narrowSpender()))

    player.use { assertEquals(expected = SQUARE_PIXELS, actual = it.squarePixels()) }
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
        first = collapsibleRow(width = HOST_REFERENCE, child = narrowSpender()),
        host = WIDE_ROW,
      )

    player.use {
      assertEquals(
        expected = 0,
        actual = it.squarePixels(),
        message = "the first loop spends the budget",
      )
      it.setHost(NARROW_ROW)
      assertEquals(
        expected = 0,
        actual = it.squarePixels(),
        message = "the dropped child still holds the budget",
      )
    }
  }

  /** Turning INVISIBLE and back keeps the subtree: its remembered state survives (R12). */
  @Test
  fun anInvisibleSubtreeKeepsItsRememberedState() {
    var invisible by mutableStateOf(false)
    val remembered = mutableListOf<Any>()
    val painted = mutableListOf<Boolean>()
    val scene =
      ImageComposeScene(width = WIDTH, height = HEIGHT, density = Density(density = 1f)) {
        RcPaintedUnless(invisible = invisible) {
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

  /** A player of a column holding [first], then the second canvas, with the host value [host]. */
  private class TwoCanvasPlayer(
    first: List<RcOperation>,
    host: Float = VISIBLE,
    constants: List<RcOperation> = emptyList(),
  ) : AutoCloseable {
    private val values =
      mutableStateMapOf<String, RcNamedValue>(HOST_NAME to RcNamedValue.FloatValue(host))
    private val scene =
      ImageComposeScene(width = WIDTH, height = HEIGHT, density = Density(density = 1f)) {
        RcComposePlayer(
          document = twoCanvasDocument(first = first, host = host, constants = constants),
          namedValues = values,
        )
      }
    private var time = 0L

    fun setHost(value: Float) {
      Snapshot.withMutableSnapshot { values[HOST_NAME] = RcNamedValue.FloatValue(value) }
    }

    /** The second canvas's red pixels after [frames] frames. */
    fun squarePixels(frames: Int = SETTLE_FRAMES): Int {
      val bitmap = Bitmap().apply { allocN32Pixels(width = WIDTH, height = HEIGHT) }
      repeat(frames - 1) {
        scene.render(time)
        time += FRAME_NANOS
      }
      check(scene.render(time).readPixels(bitmap))
      time += FRAME_NANOS
      return (0 until WIDTH * HEIGHT).count {
        bitmap.getColor(x = it % WIDTH, y = it / WIDTH) == RED
      }
    }

    override fun close() = scene.close()
  }

  private companion object {
    const val WIDTH = 40
    const val HEIGHT = 40
    const val CANVAS_HEIGHT = 20f
    const val SQUARE_SIZE = 10f
    const val SQUARE_PIXELS = (SQUARE_SIZE * SQUARE_SIZE).toInt()

    /**
     * Frames before a readback: past AndroidX's 300 ms default exit animation (`Component.layout`).
     */
    const val SETTLE_FRAMES = 30
    const val FRAME_NANOS = 16_000_000L
    const val FIRST_CANVAS_ID = 10
    const val SECOND_CANVAS_ID = 20
    const val ROOT_ID = 1
    const val ROOT_CONTENT_ID = 2
    const val COLUMN_ID = 3
    const val COLUMN_CONTENT_ID = 4

    /** The root, its content, the column and its content: the containers the document closes. */
    const val ROOT_AND_COLUMN_CONTAINERS = 4
    const val ROW_ID = 5
    const val ROW_CONTENT_ID = 6
    const val HOST_VALUE_ID = 100

    /** No layout animation id. */
    const val NO_ANIMATION = -1
    const val ENDLESS_ID = 101

    /** A loop with no index variable: id 0 (LoopOperation.java:123). */
    const val NO_INDEX_VARIABLE = 0
    const val CONSTANT_VISIBILITY_ID = 102
    /** The host value that drives the first canvas: a visibility, a condition or a row width. */
    val HOST_NAME = rcUserName("host")

    /** AndroidX `Component.Visibility.VISIBLE`, `GONE`, `INVISIBLE` (Component.java:548-550). */
    const val VISIBLE = 1f
    const val GONE = 0f
    const val INVISIBLE = 2f

    /** A row as wide as the player has room for the spender; a narrower one drops it. */
    const val WIDE_ROW = WIDTH.toFloat()
    const val NARROW_ROW = 10f
    const val SPENDER_WIDTH = 30f

    /** AndroidX `PaintBundle.COLOR` (PaintBundle.java:810): the colour that follows. */
    const val PAINT_COLOR = 4
    const val RED = 0xffff0000.toInt()

    val END = RcNoArg(RcOpcodes.CONTAINER_END)
    val HOST_REFERENCE = rcFloatReference(HOST_VALUE_ID)
    val ENDLESS_REFERENCE = rcFloatReference(ENDLESS_ID)

    fun literal(value: Float) = RcFloatWord.literal(value)

    /** A root column holding [first] and then the second canvas, after [constants]. */
    fun twoCanvasDocument(
      first: List<RcOperation>,
      host: Float,
      constants: List<RcOperation>,
    ): RcDocument {
      val oneSquare =
        listOf(
          RcLoopOperation(
            indexVariableId = NO_INDEX_VARIABLE,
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
        header =
          RcHeader(
            version = RcVersion(major = 1, minor = 0, patch = 0),
            legacyWidth = WIDTH,
            legacyHeight = HEIGHT,
            modern = false,
          ),
        operations =
          listOf(
            RcFloatConstant(id = HOST_VALUE_ID, value = literal(host)),
            RcNamedVariable(
              id = HOST_VALUE_ID,
              type = RcNamedVariable.FLOAT_TYPE,
              name = HOST_NAME,
            ),
            RcFloatConstant(id = ENDLESS_ID, value = literal(Float.POSITIVE_INFINITY)),
          ) +
            constants +
            listOf(
              RcRootLayout(ROOT_ID),
              RcLayoutContent(ROOT_CONTENT_ID),
              RcColumnLayout(
                componentId = COLUMN_ID,
                animationId = NO_ANIMATION,
                horizontalPositioning = LAYOUT_START,
                verticalPositioning = LAYOUT_START,
                spacedBy = literal(0f),
              ),
              RcLayoutContent(COLUMN_CONTENT_ID),
            ) +
            first +
            canvas(id = SECOND_CANVAS_ID, draws = oneSquare) +
            List(ROOT_AND_COLUMN_CONTAINERS) { END },
      )
    }

    /** A canvas [width] by [CANVAS_HEIGHT] drawing [draws] in red. */
    fun canvas(
      id: Int,
      draws: List<RcOperation>,
      visibility: RcOperation? = null,
      width: Float = WIDTH.toFloat(),
    ): List<RcOperation> =
      listOfNotNull(
        RcCanvasLayout(componentId = id, animationId = NO_ANIMATION),
        RcWidthModifier(type = RcDimensionType.EXACT, value = literal(width)),
        RcHeightModifier(type = RcDimensionType.EXACT, value = literal(CANVAS_HEIGHT)),
        visibility,
        RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
        RcPaintData(listOf(PAINT_COLOR, RED)),
      ) + draws + listOf(END, END)

    /** A canvas [SPENDER_WIDTH] wide whose loop spends the budget. */
    fun narrowSpender() = canvas(id = FIRST_CANVAS_ID, draws = endlessLoop(), width = SPENDER_WIDTH)

    /** A collapsible row [width] wide holding [child]. */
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
        RcLayoutContent(ROW_CONTENT_ID),
      ) + child + listOf(END, END)

    fun collapsibleRow(width: Float, child: List<RcOperation>) =
      collapsibleRow(width = literal(width), child = child)

    /** A loop the document never ends, an empty rect each pass: it spends the whole budget. */
    fun endlessLoop(): List<RcOperation> =
      listOf(
        RcLoopOperation(
          indexVariableId = NO_INDEX_VARIABLE,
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
