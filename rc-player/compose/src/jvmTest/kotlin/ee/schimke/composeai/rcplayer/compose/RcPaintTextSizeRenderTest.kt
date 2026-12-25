package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDrawText
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import org.jetbrains.skia.Bitmap

val RcPaintTextSizeRenderTest by testSuite {
  test("a paint keeps its previous text size when a negative one follows") {
    val kept = inkArea(textSizes = listOf(FINITE_SIZE, NEGATIVE_SIZE))
    val finiteOnly = inkArea(textSizes = listOf(FINITE_SIZE))
    val androidDefault = inkArea(textSizes = listOf(ANDROID_DEFAULT_TEXT_SIZE_PX))

    assertNotEquals(finiteOnly, androidDefault, "the two sizes must draw differently")
    assertEquals(finiteOnly, kept)
  }

  test("a paint keeps its previous text size when a NaN one follows") {
    val kept = inkArea(textSizes = listOf(FINITE_SIZE, Float.NaN))
    val finiteOnly = inkArea(textSizes = listOf(FINITE_SIZE))

    assertEquals(finiteOnly, kept)
  }
}

private const val WIDTH = 300

private const val HEIGHT = 80

private const val TEXT_ID = 42

private const val TEXT = "HHHHHHHH"

private const val BASELINE_Y = 60f

private const val INK = 0xff000000.toInt()

/** `PaintBundle.TEXT_SIZE` and `COLOR` (PaintBundle.java). */
private const val PAINT_TEXT_SIZE = 1

private const val PAINT_COLOR = 4

private const val FINITE_SIZE = 40f

private const val NEGATIVE_SIZE = -5f

/** Skia's `SkFont` default, which Android's `Paint.setTextSize` keeps after a bad size. */
private const val ANDROID_DEFAULT_TEXT_SIZE_PX = 12f

private fun inkArea(textSizes: List<Float>): Int {
  val bitmap = render(document(textSizes))
  return (0 until WIDTH).sumOf { x -> (0 until HEIGHT).count { y -> bitmap.getColor(x, y) != 0 } }
}

private fun document(textSizes: List<Float>): RcDocument =
  RcDocument(
    RcHeader(RcVersion(1, 0, 0), legacyWidth = WIDTH, legacyHeight = HEIGHT, modern = false),
    listOf(
      RcTextData(TEXT_ID, TEXT),
      RcPaintData(
        listOf(PAINT_COLOR, INK) +
          textSizes.flatMap { listOf(PAINT_TEXT_SIZE, RcFloatWord.literal(it).bits) },
      ),
      RcDrawText(
        textId = TEXT_ID,
        start = 0,
        end = TEXT.length,
        contextStart = 0,
        contextEnd = TEXT.length,
        x = RcFloatWord.literal(0f),
        y = RcFloatWord.literal(BASELINE_Y),
        rtl = false,
      ),
    ),
  )

private fun render(document: RcDocument): Bitmap {
  val scene =
    ImageComposeScene(width = WIDTH, height = HEIGHT, density = Density(1f)) {
      RcComposePlayer(document)
    }
  try {
    val bitmap = Bitmap().apply { allocN32Pixels(WIDTH, HEIGHT) }
    check(scene.render(0L).readPixels(bitmap))
    return bitmap
  } finally {
    scene.close()
  }
}
