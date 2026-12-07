package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcIdOperation
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcPathCommands
import ee.schimke.composeai.rcplayer.protocol.RcPathData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.jetbrains.skia.Bitmap

class RcPaintStrokeMiterRenderTest {
  @Test
  fun keepsTheDefaultJoinWhenNoMiterWasWritten() {
    val bytes = encode(emptyList(), canvas(FIRST_CANVAS_ID, stroke, drawPath(0)))
    val alpha = renderTipSamples(bytes, 0)

    assertEquals(0, alpha.single())
  }

  @Test
  fun appliesTheMiterUntilAnotherCommandOrDrawingScopeChangesIt() {
    val bytes =
      encode(
        emptyList(),
        canvas(
          FIRST_CANVAS_ID,
          stroke,
          drawPath(0),
          RcNoArg(RcOpcodes.MATRIX_SAVE),
          miter(RcFloatWord.literal(EXTENDED_MITER)),
          drawPath(1),
          RcPaintData(listOf(PAINT_COLOR, 0xff0000ff.toInt())),
          drawPath(2),
          RcNoArg(RcOpcodes.MATRIX_RESTORE),
          drawPath(3),
          miter(RcFloatWord.literal(DEFAULT_MITER)),
          drawPath(4),
          // Leave a nondefault miter behind when the next Canvas starts.
          miter(RcFloatWord.literal(EXTENDED_MITER)),
        ) + canvas(SECOND_CANVAS_ID, stroke, drawPath(5)),
      )
    val alpha = renderTipSamples(bytes, 0, 1, 2, 3, 4, 5)

    assertEquals(0, alpha[0])
    assertTrue(
      alpha[1] > TIP_ALPHA_THRESHOLD &&
        alpha[2] > TIP_ALPHA_THRESHOLD &&
        alpha[3] > TIP_ALPHA_THRESHOLD,
      "sharp tips: $alpha",
    )
    assertEquals(0, alpha[4])
    assertEquals(0, alpha[5])
  }

  @Test
  fun resolvesMiterFloatReferences() {
    val bytes =
      encode(
        listOf(RcFloatConstant(MITER_VALUE_ID, RcFloatWord.literal(EXTENDED_MITER))),
        canvas(FIRST_CANVAS_ID, stroke, miter(nanTaggedWord(MITER_VALUE_ID)), drawPath(0)),
      )
    val alpha = renderTipSamples(bytes, 0)

    assertTrue(
      alpha.single() > TIP_ALPHA_THRESHOLD,
      "referenced miter should keep the sharp tip: $alpha",
    )
  }

  private fun renderTipSamples(bytes: ByteArray, vararg paths: Int): List<Int> {
    val document = RcDocumentCodec.decode(bytes)
    assertTrue(document.composeSupportReport().fullyRenderable)
    val scene =
      ImageComposeScene(width = WIDTH, height = HEIGHT, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      Bitmap().use { bitmap ->
        bitmap.allocN32Pixels(WIDTH, HEIGHT)
        scene.render(0L).use { image -> check(image.readPixels(bitmap)) }
        // A 4 px stroke reaches y=8 with a miter limit of 10. The default bevel starts at y=19.
        return paths.map { bitmap.getColor(tip(it), TIP_SAMPLE_ROW) ushr ARGB_ALPHA_SHIFT }
      }
    } finally {
      scene.close()
    }
  }

  private fun encode(data: List<RcOperation>, drawing: List<RcOperation>): ByteArray =
    RcDocumentCodec.encode(
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = WIDTH, legacyHeight = HEIGHT, modern = false),
        data +
          List(PATH_COUNT, ::path) +
          listOf(RcRootLayout(1), RcLayoutContent(2)) +
          drawing +
          listOf(end, end),
      ),
    )

  private fun path(index: Int): RcPathData {
    val x = tip(index).toFloat()
    val left = RcFloatWord.literal(x - STROKE_HALF_SPAN)
    val right = RcFloatWord.literal(x + STROKE_HALF_SPAN)
    val center = RcFloatWord.literal(x)
    val top = RcFloatWord.literal(PATH_HIGH_Y)
    val bottom = RcFloatWord.literal(PATH_LOW_Y)
    return RcPathData(
      pathID(index),
      listOf(
        pathCommand(RcPathCommands.MOVE),
        left,
        bottom,
        pathCommand(RcPathCommands.LINE),
        left,
        bottom,
        center,
        top,
        pathCommand(RcPathCommands.LINE),
        center,
        top,
        right,
        bottom,
        pathCommand(RcPathCommands.DONE),
      ),
    )
  }

  private fun canvas(id: Int, vararg draw: RcOperation): List<RcOperation> =
    listOf(
      RcCanvasLayout(id, -1),
      RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(WIDTH.toFloat())),
      RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(HEIGHT.toFloat())),
      RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
    ) + draw + listOf(end, end)

  private fun pathID(index: Int) = FIRST_PATH_ID + index

  private fun drawPath(index: Int) = RcIdOperation(RcOpcodes.DRAW_PATH, pathID(index))

  private fun miter(value: RcFloatWord) = RcPaintData(listOf(PAINT_STROKE_MITER, value.bits))

  private fun tip(index: Int) = FIRST_TIP_X + index * PATH_PITCH

  private fun pathCommand(command: Int) = nanTaggedWord(command)

  private fun nanTaggedWord(id: Int) = RcFloatWord(QUIET_NAN_TAG or id)

  private companion object {
    const val WIDTH = 200
    const val HEIGHT = 80
    const val FIRST_CANVAS_ID = 3
    const val SECOND_CANVAS_ID = 4
    const val FIRST_PATH_ID = 20
    const val PATH_COUNT = 6
    const val PATH_PITCH = 32
    const val MITER_VALUE_ID = 42
    const val FIRST_TIP_X = 18
    const val TIP_SAMPLE_ROW = 13
    const val TIP_ALPHA_THRESHOLD = 128
    const val STROKE_HALF_SPAN = 7f
    const val PATH_HIGH_Y = 20f
    const val PATH_LOW_Y = 70f
    const val DEFAULT_MITER = 4f
    const val EXTENDED_MITER = 10f
    const val QUIET_NAN_TAG = 0x7fc00000
    const val PAINT_COLOR = 4
    const val PAINT_STROKE_WIDTH = 5
    const val PAINT_STROKE_MITER = 6
    const val ARGB_ALPHA_SHIFT = 24
    const val PAINT_VALUE_SHIFT = 16
    const val PAINT_STROKE_STYLE = 8 or (1 shl PAINT_VALUE_SHIFT)
    val stroke =
      RcPaintData(
        listOf(
          PAINT_COLOR,
          0xffff0000.toInt(),
          PAINT_STROKE_WIDTH,
          4f.toBits(),
          PAINT_STROKE_STYLE,
        ),
      )
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
  }
}
