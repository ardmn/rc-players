package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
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
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.jetbrains.skia.Bitmap

/**
 * `PATH_EFFECT`, as AndroidX's `RemotePaint.setPathEffect` writes it: a dash draws its gaps, a null
 * effect makes strokes solid again, and an effect the player does not draw leaves them solid rather
 * than taking the composition down.
 */
val RcPaintPathEffectRenderTest by testSuite {
  test("a dash leaves gaps until a null effect clears it") {
    val bytes =
      encode(
        emptyList(),
        stroke,
        drawLine(0),
        dash(RcFloatWord.literal(ON), RcFloatWord.literal(OFF)),
        drawLine(1),
        noEffect,
        drawLine(2),
      )

    assertEquals(listOf(SOLID_LINE, DASHED, SOLID_LINE), render(bytes, lines = 3))
  }

  test("a dash applies to draw line too") {
    // DRAW_LINE draws with Compose's drawLine rather than the paint's Stroke style.
    val bytes =
      encode(
        emptyList(),
        stroke,
        straightLine(0),
        dash(RcFloatWord.literal(ON), RcFloatWord.literal(OFF)),
        straightLine(1),
        noEffect,
        straightLine(2),
      )

    assertEquals(listOf(SOLID_LINE, DASHED, SOLID_LINE), render(bytes, lines = 3))
  }

  test("resolves dash float references") {
    val bytes =
      encode(
        listOf(RcFloatConstant(OFF_VALUE_ID, RcFloatWord.literal(OFF))),
        stroke,
        dash(RcFloatWord.literal(ON), RcFloatWord(QUIET_NAN_TAG or OFF_VALUE_ID)),
        drawLine(0),
      )

    assertEquals(listOf(DASHED), render(bytes, lines = 1))
  }

  test("an effect the player does not draw strokes solid") {
    // PaintPathEffects.discrete(segmentLength, deviation): type 2, then its two floats.
    val discrete = RcPaintData(listOf(PATH_EFFECT or (3 shl 16), 2, 4f.toBits(), 2f.toBits()))
    val bytes = encode(emptyList(), stroke, discrete, drawLine(0))

    val report = RcDocumentCodec.decode(bytes).composeSupportReport()
    assertTrue(report.playable, "${report.issues}")
    assertEquals("path effect type 2 is not implemented", report.issues.single().detail)
    assertEquals(listOf(SOLID_LINE), render(bytes, lines = 1, requireRenderable = false))
  }
}

private const val WIDTH = 120

private const val HEIGHT = 80

private const val FIRST_PATH_ID = 20

private const val LINE_COUNT = 3

private const val FIRST_ROW = 15

private const val ROW_PITCH = 25

private const val LINE_START = 10

private const val LINE_END = 110

private const val ON = 10f

private const val OFF = 10f

private const val OFF_VALUE_ID = 42

private const val PAINTED = 128

private const val SOLID_LINE = "solid"

private const val DASHED = "dashed"

private const val QUIET_NAN_TAG = 0x7fc00000

private const val PATH_EFFECT = 25

private const val ARGB_ALPHA_SHIFT = 24

private val stroke = RcPaintData(listOf(4, 0xffff0000.toInt(), 5, 4f.toBits(), 8 or (1 shl 16)))

private val noEffect = RcPaintData(listOf(PATH_EFFECT))

private val end = RcNoArg(RcOpcodes.CONTAINER_END)

private fun render(
  bytes: ByteArray,
  lines: Int,
  requireRenderable: Boolean = true,
): List<String> {
  val document = RcDocumentCodec.decode(bytes)
  if (requireRenderable) {
    assertTrue(
      document.composeSupportReport().fullyRenderable,
      "${document.composeSupportReport()}",
    )
  }
  val scene =
    ImageComposeScene(width = WIDTH, height = HEIGHT, density = Density(1f)) {
      RcComposePlayer(document)
    }
  try {
    Bitmap().use { bitmap ->
      bitmap.allocN32Pixels(WIDTH, HEIGHT)
      scene.render(0L).use { image -> check(image.readPixels(bitmap)) }
      return List(lines) { line ->
        val y = row(line)
        // The first dash runs from LINE_START for ON px; the gap after it for OFF px.
        val inDash = bitmap.getColor(LINE_START + ON.toInt() / 2, y) ushr ARGB_ALPHA_SHIFT
        val inGap =
          bitmap.getColor(LINE_START + ON.toInt() + OFF.toInt() / 2, y) ushr ARGB_ALPHA_SHIFT
        check(inDash > PAINTED) { "line $line is not drawn: $inDash" }
        if (inGap > PAINTED) SOLID_LINE else DASHED
      }
    }
  } finally {
    scene.close()
  }
}

private fun encode(data: List<RcOperation>, vararg draw: RcOperation): ByteArray =
  RcDocumentCodec.encode(
    RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = WIDTH, legacyHeight = HEIGHT, modern = false),
      data +
        List(LINE_COUNT, ::line) +
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, -1),
          RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(WIDTH.toFloat())),
          RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(HEIGHT.toFloat())),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
        ) +
        draw +
        listOf(end, end, end, end),
    ),
  )

/** A horizontal line across the canvas at [row]. */
private fun line(index: Int): RcPathData {
  val y = RcFloatWord.literal(row(index).toFloat())
  return RcPathData(
    FIRST_PATH_ID + index,
    listOf(
      pathCommand(RcPathCommands.MOVE),
      RcFloatWord.literal(LINE_START.toFloat()),
      y,
      pathCommand(RcPathCommands.LINE),
      RcFloatWord.literal(LINE_START.toFloat()),
      y,
      RcFloatWord.literal(LINE_END.toFloat()),
      y,
      pathCommand(RcPathCommands.DONE),
    ),
  )
}

private fun drawLine(index: Int) = RcIdOperation(RcOpcodes.DRAW_PATH, FIRST_PATH_ID + index)

/** The same line as [line], as a `DRAW_LINE` operation instead of a path. */
private fun straightLine(index: Int): RcDraw4 {
  val y = RcFloatWord.literal(row(index).toFloat())
  return RcDraw4(
    RcOpcodes.DRAW_LINE,
    RcFloatWord.literal(LINE_START.toFloat()),
    y,
    RcFloatWord.literal(LINE_END.toFloat()),
    y,
  )
}

private fun row(index: Int) = FIRST_ROW + index * ROW_PITCH

/** `PaintPathEffects.dash(0f, on, off)`: type, phase, interval count, intervals. */
private fun dash(on: RcFloatWord, off: RcFloatWord) =
  RcPaintData(listOf(PATH_EFFECT or (5 shl 16), 1, 0f.toBits(), 2, on.bits, off.bits))

private fun pathCommand(command: Int) = RcFloatWord(QUIET_NAN_TAG or command)
