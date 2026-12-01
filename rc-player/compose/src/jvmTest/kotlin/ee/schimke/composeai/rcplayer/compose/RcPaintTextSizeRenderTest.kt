package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDrawText
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import org.jetbrains.skia.Bitmap

class RcPaintTextSizeRenderTest {
  @Test
  fun aPaintKeepsItsPreviousTextSizeWhenANegativeOneFollows() {
    val kept = inkArea(textSizes = listOf(FINITE_SIZE, NEGATIVE_SIZE))
    val finiteOnly = inkArea(textSizes = listOf(FINITE_SIZE))
    val androidDefault = inkArea(textSizes = listOf(ANDROID_DEFAULT_TEXT_SIZE_PX))

    assertNotEquals(finiteOnly, androidDefault, "the two sizes must draw differently")
    assertEquals(finiteOnly, kept)
  }

  @Test
  fun aPaintKeepsItsPreviousTextSizeWhenANaNOneFollows() {
    val kept = inkArea(textSizes = listOf(FINITE_SIZE, Float.NaN))
    val finiteOnly = inkArea(textSizes = listOf(FINITE_SIZE))

    assertEquals(finiteOnly, kept)
  }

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

  private companion object {
    const val WIDTH = 300
    const val HEIGHT = 80
    const val TEXT_ID = 42
    const val TEXT = "HHHHHHHH"
    const val BASELINE_Y = 60f
    const val INK = 0xff000000.toInt()

    /** `PaintBundle.TEXT_SIZE` and `COLOR` (PaintBundle.java). */
    const val PAINT_TEXT_SIZE = 1
    const val PAINT_COLOR = 4

    const val FINITE_SIZE = 40f
    const val NEGATIVE_SIZE = -5f

    /** Skia's `SkFont` default, which Android's `Paint.setTextSize` keeps after a bad size. */
    const val ANDROID_DEFAULT_TEXT_SIZE_PX = 12f
  }
}
