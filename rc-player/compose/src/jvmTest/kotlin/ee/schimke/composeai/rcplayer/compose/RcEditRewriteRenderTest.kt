package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.edit.RcEncodedPicture
import ee.schimke.composeai.rcplayer.edit.colorThemesAsFallbacks
import ee.schimke.composeai.rcplayer.edit.resizeBitmaps
import ee.schimke.composeai.rcplayer.edit.unwrapSingleChildBoxes
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcColorTheme
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapScaled
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.jetbrains.skia.Bitmap
import org.jetbrains.skia.Color
import org.jetbrains.skia.Paint
import org.jetbrains.skia.Rect
import org.jetbrains.skia.Surface

/**
 * `rc-player-edit`'s ColorTheme fallback held to what a palette-less host drew: every catalog
 * document it touches, rendered before and after.
 */
val RcEditRewriteRenderTest by testSuite {
  /** On a host with no system palette, a `ColorTheme` already draws its fallbacks: so must they. */
  test("color theme fallbacks draw what a palette less host drew") {
    val documents = corpus.map(::decode).filter { doc -> doc.operations.any { it is RcColorTheme } }
    assertTrue(documents.isNotEmpty(), "no corpus document uses ColorTheme")
    documents.forEach { original ->
      val fallback = original.colorThemesAsFallbacks()
      assertTrue(fallback.operations.none { it is RcColorTheme })
      for (theme in listOf(RcPlayerTheme.Light, RcPlayerTheme.Dark)) {
        assertTrue(
          render(original, theme).contentEquals(render(fallback, theme)),
          "$theme rendering changed",
        )
      }
    }
  }

  test("the fallback swatches follow the theme") {
    val swatches =
      corpus
        .map(::decode)
        .first { doc -> doc.operations.any { it is RcColorTheme } }
        .colorThemesAsFallbacks()
    val light = render(swatches, RcPlayerTheme.Light)
    val dark = render(swatches, RcPlayerTheme.Dark)
    assertEquals(light.size, dark.size)
    assertTrue(!light.contentEquals(dark), "the fallback did not follow the theme")
  }

  testSuite("a document without its needless boxes draws the same") {
    for (file in corpus) {
      val unwrapped = decode(file).unwrapSingleChildBoxes()
      if (unwrapped == decode(file)) continue
      test(file.name) {
        assertTrue(
          render(decode(file), RcPlayerTheme.Light)
            .contentEquals(render(unwrapped, RcPlayerTheme.Light)),
        )
      }
    }
  }

  // Fill width, fill height, fit, crop and fill bounds.
  for (scaleType in 2..6) {
    test("a picture of half the size is drawn in the same place, by scale type $scaleType") {
      val original = photo(scaleType)
      val resized = original.resizeBitmaps { RcEncodedPicture(40, 20, stripes(40, 20)) }
      assertEquals(40, resized.operations.filterIsInstance<RcBitmapData>().single().width)
      val before = render(original, RcPlayerTheme.Light)
      val after = render(resized, RcPlayerTheme.Light)
      assertTrue(before.any { it == Color.RED } && before.any { it == Color.BLUE })
      // Only where the two colours meet may scaling show.
      val different = before.indices.count { before[it] != after[it] }
      assertTrue(different <= 2 * 100, "$different pixels")
    }
  }
}

private val corpus =
  File("../../scripts/rc-catalog-corpus/corpus")
    .listFiles { file -> file.extension == "rc" }!!
    .sortedBy { it.name }

private fun decode(file: File): RcDocument = RcDocumentCodec.decode(file.readBytes())

private fun render(document: RcDocument, theme: RcPlayerTheme): IntArray {
  val width = document.header.width
  val height = document.header.height
  val scene =
    ImageComposeScene(width = width, height = height, density = Density(2f)) {
      RcComposePlayer(document, theme = theme, systemColors = { null })
    }
  return try {
    val bitmap = Bitmap().apply { allocN32Pixels(width, height) }
    assertTrue(scene.render(0L).readPixels(bitmap))
    IntArray(width * height) { bitmap.getColor(it % width, it / width) }
  } finally {
    scene.close()
  }
}

/** Red at the left and blue at the right. */
private fun stripes(width: Int, height: Int): ByteArray {
  val surface = Surface.makeRasterN32Premul(width, height)
  surface.canvas.clear(Color.RED)
  val right = Rect.makeXYWH(width / 2f, 0f, width / 2f, height.toFloat())
  surface.canvas.drawRect(right, Paint().apply { color = Color.BLUE })
  return surface.makeImageSnapshot().encodeToData()!!.bytes
}

private fun photo(scaleType: Int): RcDocument {
  fun word(value: Int) = RcFloatWord.literal(value.toFloat())
  return RcDocument(
    RcHeader(RcVersion(1, 1, 0), legacyWidth = 100, legacyHeight = 100),
    listOf(
      RcBitmapData(57, 80, 40, RcBitmapData.TYPE_PNG_8888, 0, stripes(80, 40)),
      RcDrawBitmapScaled(
        imageId = 57,
        srcLeft = word(0),
        srcTop = word(0),
        srcRight = word(80),
        srcBottom = word(40),
        dstLeft = word(10),
        dstTop = word(10),
        dstRight = word(90),
        dstBottom = word(70),
        scaleType = scaleType,
        scaleFactor = word(1),
        contentDescriptionId = 0,
      ),
    ),
  )
}
