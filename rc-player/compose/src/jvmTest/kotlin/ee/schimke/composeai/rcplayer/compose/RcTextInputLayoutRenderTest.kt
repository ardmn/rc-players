package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderProperty
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.protocol.RcWireProfiles
import java.io.File
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue
import org.jetbrains.skia.Bitmap
import org.jetbrains.skia.Canvas
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.Image
import org.jetbrains.skia.Paint
import org.jetbrains.skia.Rect

class RcTextInputLayoutRenderTest {
  @Test
  fun plainSingleLineTextInputDrawsIdenticallyToStartTopBox() {
    val inputBytes = RcDocumentCodec.encode(document(RcTextInputLayout(10, -1, 58, inputFlags = 1)))
    val boxBytes =
      RcDocumentCodec.encode(
        document(
          RcBoxLayout(
            10,
            -1,
            RcTextInputLayout.HORIZONTAL_POSITIONING,
            RcTextInputLayout.VERTICAL_POSITIONING,
          ),
        ),
      )

    RcDocumentCodec.decode(inputBytes).composeSupportReport().requireRenderable(lenient = false)
    val inputImage = render(inputBytes)
    val boxImage = render(boxBytes)

    assertContentEquals(boxImage.pixels, inputImage.pixels)

    System.getenv("RC_LAYOUT_EVIDENCE_DIR")?.let(::File)?.let { outDir ->
      outDir.mkdirs()
      File(outDir, "plain-vs-box.png").writeBytes(sideBySidePng(inputImage.image, boxImage.image))
    }
  }

  @Test
  fun hintBearingTextInputIsRefusedWhenStrictAndPlayedAsBoxWhenLenient() {
    val hintBytes =
      RcDocumentCodec.encode(
        document(RcTextInputLayout(10, -1, 58, inputFlags = 1, hintId = 59)),
      )
    val boxBytes =
      RcDocumentCodec.encode(
        document(
          RcBoxLayout(
            10,
            -1,
            RcTextInputLayout.HORIZONTAL_POSITIONING,
            RcTextInputLayout.VERTICAL_POSITIONING,
          ),
        ),
      )

    val report = RcDocumentCodec.decode(hintBytes).composeSupportReport()
    val error =
      assertFailsWith<IllegalArgumentException> { report.requireRenderable(lenient = false) }
    assertTrue(error.message?.contains("TextInputLayout") == true, "unexpected error: $error")
    report.requireRenderable(lenient = true)

    val lenientImage = render(hintBytes)
    val boxImage = render(boxBytes)
    assertContentEquals(boxImage.pixels, lenientImage.pixels)
  }

  private fun document(container: RcOperation): RcDocument =
    RcDocument(
      RcHeader(
        RcVersion(1, 1, 0),
        legacyWidth = WIDTH,
        legacyHeight = HEIGHT,
        properties =
          listOf(
            RcHeaderProperty(
              RcHeader.DOC_PROFILES,
              RcHeaderValue.IntValue(RcWireProfiles.ANDROIDX_EXPERIMENTAL),
            ),
          ),
      ),
      listOf(
        RcRootLayout(1),
        RcLayoutContent(2),
        RcTextData(58, "hello"),
        RcTextData(59, "hint"),
        container,
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(WIDTH.toFloat())),
        RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(HEIGHT.toFloat())),
        RcBackgroundModifier(
          flags = 0,
          colorId = 0,
          reserved1 = 0,
          reserved2 = 0,
          red = RcFloatWord.literal(0x22 / 255f),
          green = RcFloatWord.literal(0x33 / 255f),
          blue = RcFloatWord.literal(0x44 / 255f),
          alpha = RcFloatWord.literal(1f),
          shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
        ),
        RcPaddingModifier(
          RcFloatWord.literal(12f),
          RcFloatWord.literal(12f),
          RcFloatWord.literal(12f),
          RcFloatWord.literal(12f),
        ),
        RcLayoutContent(11),
        RcTextLayout(
          componentId = 12,
          animationId = -1,
          textId = 58,
          color = 0xffffffff.toInt(),
          fontSize = RcFloatWord.literal(20f),
          fontStyle = 0,
          fontWeight = RcFloatWord.literal(400f),
          fontFamilyId = -1,
          textAlignAndFlags = RcTextLayout.ALIGN_LEFT,
          overflow = RcTextLayout.OVERFLOW_CLIP,
          maxLines = 1,
        ),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
      ),
    )

  private class Rendered(val image: Image, val pixels: IntArray)

  private fun render(bytes: ByteArray): Rendered {
    val scene =
      ImageComposeScene(WIDTH, HEIGHT, Density(1f)) {
        RcComposePlayer(bytes = bytes, modifier = Modifier.fillMaxSize())
      }
    return try {
      val image = scene.render(0L)
      val bitmap = Bitmap().apply { allocN32Pixels(WIDTH, HEIGHT) }
      check(image.readPixels(bitmap))
      val pixels = IntArray(WIDTH * HEIGHT)
      for (y in 0 until HEIGHT) {
        for (x in 0 until WIDTH) {
          pixels[y * WIDTH + x] = bitmap.getColor(x, y)
        }
      }
      Rendered(image, pixels)
    } finally {
      scene.close()
    }
  }

  private fun sideBySidePng(left: Image, right: Image): ByteArray {
    val gap = 8
    val out = Bitmap().apply { allocN32Pixels(left.width * 2 + gap, left.height) }
    val canvas = Canvas(out)
    canvas.drawRect(
      Rect.makeWH(out.width.toFloat(), out.height.toFloat()),
      Paint().apply { color = 0xff111111.toInt() },
    )
    canvas.drawImage(left, 0f, 0f)
    canvas.drawImage(right, (left.width + gap).toFloat(), 0f)
    return Image.makeFromBitmap(out).encodeToData(EncodedImageFormat.PNG)!!.bytes
  }

  private companion object {
    const val WIDTH = 240
    const val HEIGHT = 60
  }
}
