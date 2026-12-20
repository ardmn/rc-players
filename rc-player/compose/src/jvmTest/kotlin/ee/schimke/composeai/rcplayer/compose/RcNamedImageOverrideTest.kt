package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmap
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapScaled
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcImageAttribute
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcRootContentBehavior
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import kotlin.test.Test
import kotlin.test.assertEquals
import org.jetbrains.skia.Bitmap
import org.jetbrains.skia.Color
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.Image

/**
 * A host sets a named bitmap (`IMAGE_TYPE`) as encoded bytes, [RcNamedValue.Image], and the player
 * draws it wherever the document draws that bitmap: a watch face's photo or a hand the wearer
 * picks, swapped without capturing the document again. Clearing it brings the document's back.
 */
class RcNamedImageOverrideTest {
  private fun png(color: Int, size: Int = 4): ByteArray {
    val bitmap =
      Bitmap().apply {
        allocN32Pixels(size, size)
        erase(color)
      }
    return Image.makeFromBitmap(bitmap).encodeToData(EncodedImageFormat.PNG)!!.bytes
  }

  private val document =
    RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = SIZE, legacyHeight = SIZE, modern = false),
      listOf(
        RcBitmapData(
          IMAGE_ID,
          4,
          4,
          RcBitmapData.TYPE_PNG,
          RcBitmapData.ENCODING_INLINE,
          png(Color.RED),
        ),
        RcNamedVariable(IMAGE_ID, RcNamedVariable.IMAGE_TYPE, "USER:photo"),
        RcDrawBitmap(
          IMAGE_ID,
          RcFloatWord.literal(0f),
          RcFloatWord.literal(0f),
          RcFloatWord.literal(SIZE.toFloat()),
          RcFloatWord.literal(SIZE.toFloat()),
          0,
        ),
      ),
    )

  @Test
  fun aHostImageDrawsInPlaceOfTheDocumentsAndClearingRestoresIt() {
    val namedValues = mutableStateMapOf<String, RcNamedValue>()
    val scene =
      ImageComposeScene(SIZE, SIZE, Density(1f)) {
        RcComposePlayer(document, Modifier.fillMaxSize(), namedValues = namedValues)
      }
    try {
      assertEquals(Color.RED, scene.centre(0L), "the document's own bitmap")
      namedValues["USER:photo"] = RcNamedValue.Image(png(Color.BLUE))
      assertEquals(Color.BLUE, scene.centre(FRAME), "the host's bitmap, set by name")
      namedValues.remove("USER:photo")
      assertEquals(Color.RED, scene.centre(2 * FRAME), "the document's again, once cleared")
    } finally {
      scene.close()
    }
  }

  /**
   * A layout document redraws per value: only what read a value draws again when it moves. The
   * canvas drawing the bitmap reads the image id, so setting and clearing the image redraws it.
   */
  @Test
  fun aLayoutDocumentRedrawsTheCanvasThatDrawsTheNamedImage() {
    val size = RcFloatWord.literal(SIZE.toFloat())
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val layout =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = SIZE, legacyHeight = SIZE, modern = false),
        document.operations.take(2) +
          listOf(
            RcRootLayout(1),
            RcLayoutContent(2),
            RcCanvasLayout(3, animationId = -1),
            RcWidthModifier(RcDimensionType.EXACT, size),
            RcHeightModifier(RcDimensionType.EXACT, size),
            RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
            document.operations[2],
            end,
            end,
            end,
            end,
          ),
      )
    val namedValues = mutableStateMapOf<String, RcNamedValue>()
    val scene =
      ImageComposeScene(SIZE, SIZE, Density(1f)) {
        RcComposePlayer(layout, Modifier.fillMaxSize(), namedValues = namedValues)
      }
    try {
      assertEquals(Color.RED, scene.centre(0L), "the document's own bitmap")
      namedValues["USER:photo"] = RcNamedValue.Image(png(Color.BLUE))
      assertEquals(Color.BLUE, scene.centre(FRAME), "the host's bitmap, set by name")
      namedValues.remove("USER:photo")
      assertEquals(Color.RED, scene.centre(2 * FRAME), "the document's again, once cleared")
    } finally {
      scene.close()
    }
  }

  /**
   * A document that draws its bitmap by its own size, `ImageAttribute` width and height as the
   * source rectangle, draws a host image of another size whole: the attributes report the host
   * image's size, as AndroidX resizes the `BitmapData` it overrides. Reporting the declared size
   * asked for a source rectangle past the host image's edge, and drew nothing.
   */
  @Test
  fun aHostImageOfAnotherSizeDrawsWholeWhereTheDocumentDrawsItByItsSize() {
    val drawnBySize =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = SIZE, legacyHeight = SIZE, modern = false),
        listOf(
          RcBitmapData(
            IMAGE_ID,
            SIZE,
            SIZE,
            RcBitmapData.TYPE_PNG,
            RcBitmapData.ENCODING_INLINE,
            png(Color.RED, SIZE),
          ),
          RcNamedVariable(IMAGE_ID, RcNamedVariable.IMAGE_TYPE, "USER:photo"),
          RcImageAttribute(WIDTH_ID, IMAGE_ID, RcImageAttribute.IMAGE_WIDTH, emptyList()),
          RcImageAttribute(HEIGHT_ID, IMAGE_ID, RcImageAttribute.IMAGE_HEIGHT, emptyList()),
          RcDrawBitmapScaled(
            IMAGE_ID,
            RcFloatWord.literal(0f),
            RcFloatWord.literal(0f),
            reference(WIDTH_ID),
            reference(HEIGHT_ID),
            RcFloatWord.literal(0f),
            RcFloatWord.literal(0f),
            RcFloatWord.literal(SIZE.toFloat()),
            RcFloatWord.literal(SIZE.toFloat()),
            scaleType = RcRootContentBehavior.SCALE_FILL_BOUNDS,
            scaleFactor = RcFloatWord.literal(1f),
            contentDescriptionId = 0,
          ),
        ),
      )
    val namedValues =
      mutableStateMapOf<String, RcNamedValue>("USER:photo" to RcNamedValue.Image(png(Color.BLUE)))
    val scene =
      ImageComposeScene(SIZE, SIZE, Density(1f)) {
        RcComposePlayer(drawnBySize, Modifier.fillMaxSize(), namedValues = namedValues)
      }
    try {
      assertEquals(
        Color.BLUE,
        scene.centre(0L),
        "the host's 4 x 4 bitmap, set before the first frame",
      )
      namedValues.remove("USER:photo")
      assertEquals(Color.RED, scene.centre(FRAME), "the document's own bitmap, once cleared")
      namedValues["USER:photo"] = RcNamedValue.Image(png(Color.BLUE))
      assertEquals(Color.BLUE, scene.centre(2 * FRAME), "the host's bitmap, set while it plays")
    } finally {
      scene.close()
    }
  }

  @Test
  fun bytesThatDoNotDecodeLeaveTheDocumentsBitmap() {
    val namedValues =
      mutableStateMapOf<String, RcNamedValue>(
        "USER:photo" to RcNamedValue.Image(byteArrayOf(1, 2, 3)),
      )
    val scene =
      ImageComposeScene(SIZE, SIZE, Density(1f)) {
        RcComposePlayer(document, Modifier.fillMaxSize(), namedValues = namedValues)
      }
    try {
      assertEquals(Color.RED, scene.centre(0L))
    } finally {
      scene.close()
    }
  }

  private fun ImageComposeScene.centre(nanos: Long): Int {
    val pixels = Bitmap().apply { allocN32Pixels(SIZE, SIZE) }
    check(render(nanos).readPixels(pixels))
    return pixels.getColor(SIZE / 2, SIZE / 2)
  }

  private fun reference(id: Int) = RcFloatWord(0x7fc00000 or id)

  private companion object {
    const val SIZE = 20
    const val IMAGE_ID = 42
    const val WIDTH_ID = 43
    const val HEIGHT_ID = 44
    const val FRAME = 16_000_000L
  }
}
