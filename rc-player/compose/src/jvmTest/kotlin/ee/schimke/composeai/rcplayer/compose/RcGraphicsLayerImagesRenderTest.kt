package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.edit.RcComponentSize
import ee.schimke.composeai.rcplayer.edit.RcLayerImage
import ee.schimke.composeai.rcplayer.edit.RcLayerPicture
import ee.schimke.composeai.rcplayer.edit.RcLayerRasterizer
import ee.schimke.composeai.rcplayer.edit.graphicsLayersAsImages
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerAttribute
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import java.io.File
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.jetbrains.skia.Bitmap
import org.jetbrains.skia.Color
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.FilterMipmap
import org.jetbrains.skia.FilterMode
import org.jetbrains.skia.Image
import org.jetbrains.skia.Matrix33
import org.jetbrains.skia.MipmapMode
import org.jetbrains.skia.Paint
import org.jetbrains.skia.Rect
import org.jetbrains.skia.Surface

/**
 * `graphicsLayersAsImages` held to what the player draws for the layer itself: each turn, scale and
 * opacity, as a layer and as the image made of it. Writes the pairs to
 * `build/graphics-layer-images/` (`renders/rc-edit-graphics-layer-images/`).
 */
class RcGraphicsLayerImagesRenderTest {
  private val layers =
    mapOf(
      "tilted" to
        mapOf(
          RcGraphicsLayerModifier.ROTATION_X to 50f,
          RcGraphicsLayerModifier.TRANSFORM_ORIGIN_X to 0.5f,
        ),
      "turned" to mapOf(RcGraphicsLayerModifier.ROTATION_Y to 50f),
      "every-way" to
        mapOf(
          RcGraphicsLayerModifier.ROTATION_X to -30f,
          RcGraphicsLayerModifier.ROTATION_Y to 25f,
          RcGraphicsLayerModifier.ROTATION_Z to 12f,
          RcGraphicsLayerModifier.SCALE_X to 0.9f,
          RcGraphicsLayerModifier.TRANSLATION_Y to 10f,
          RcGraphicsLayerModifier.TRANSFORM_ORIGIN_X to 0.5f,
          RcGraphicsLayerModifier.TRANSFORM_ORIGIN_Y to 0.5f,
          RcGraphicsLayerModifier.ALPHA to 0.6f,
        ),
    )

  @Test
  fun anImageLooksAsItsLayerDid() {
    val sheet = Surface.makeRasterN32Premul(WIDTH * layers.size, HEIGHT * 3)
    layers.entries.forEachIndexed { column, (name, attributes) ->
      val source = scene(layer(attributes))
      val captured =
        source.graphicsLayersAsImages(rasterizer) { id ->
          RcComponentSize(PANEL_WIDTH, PANEL_HEIGHT).takeIf { id == PANEL }
        }
      assertEquals(listOf(PANEL), captured.images, name)
      val document = RcDocumentCodec.decode(RcDocumentCodec.encode(captured.document))

      val expected = render(source)
      val actual = render(document)
      // Edges are smoothed once more in the image: a few pixels along them differ, none by much.
      val difference = difference(expected, actual)
      assertTrue(difference < 1.5, "$name: mean difference $difference of 255")
      val without = render(scene(panel = null))
      assertTrue(difference(expected, without) > 10, "$name: the layer is hardly drawn")

      listOf(without, expected, actual).forEachIndexed { row, image ->
        sheet.canvas.drawImage(image, (WIDTH * column).toFloat(), (HEIGHT * row).toFloat())
      }
    }
    val file = File("build/graphics-layer-images/sheet.png").also { it.parentFile.mkdirs() }
    file.writeBytes(png(sheet.makeImageSnapshot()))
  }

  /** The host's part: the layer's content by this player, drawn through its matrix by Skia. */
  private val rasterizer = RcLayerRasterizer { picture: RcLayerPicture ->
    val surface = Surface.makeRasterN32Premul(picture.imageWidth, picture.imageHeight)
    val content = render(picture.document, picture.width, picture.height, background = false)
    val m = picture.matrix
    surface.canvas.concat(Matrix33(m[0], m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8]))
    surface.canvas.drawImageRect(
      content,
      Rect.makeWH(content.width.toFloat(), content.height.toFloat()),
      Rect.makeWH(content.width.toFloat(), content.height.toFloat()),
      FilterMipmap(FilterMode.LINEAR, MipmapMode.NONE),
      Paint().apply {
        isAntiAlias = true
        alpha = (picture.alpha * 255).roundToInt()
      },
      true,
    )
    RcLayerImage(png(surface.makeImageSnapshot()), picture.imageWidth, picture.imageHeight)
  }

  private fun layer(attributes: Map<Int, Float>) =
    RcGraphicsLayerModifier(
      attributes.map { (index, value) ->
        RcGraphicsLayerAttribute.FloatValue(index, RcFloatWord.literal(value))
      },
    )

  /** A doorway, and over it a striped panel with [panel]'s layer, or no panel. */
  private fun scene(panel: RcGraphicsLayerModifier?): RcDocument {
    val operations = buildList {
      add(RcRootLayout(-2))
      add(RcLayoutContent(-3))
      add(RcBoxLayout(1, -1, CENTER, CENTER))
      addAll(size(RcDimensionType.FILL, 1f, 1f))
      add(RcLayoutContent(-4))
      addAll(
        canvas(2) { addAll(rect(0xff22303c.toInt(), 0f, 0f, WIDTH.toFloat(), HEIGHT.toFloat())) },
      )
      if (panel != null) {
        add(RcBoxLayout(PANEL, -1, START, TOP))
        addAll(size(RcDimensionType.EXACT, PANEL_WIDTH, PANEL_HEIGHT))
        add(panel)
        add(RcLayoutContent(-5))
        addAll(
          canvas(4) {
            for (i in 0 until STRIPES) {
              val color = if (i % 2 == 0) 0xffe8b04b.toInt() else 0xff3f7fb5.toInt()
              val wide = PANEL_WIDTH / STRIPES
              addAll(rect(color, i * wide, 0f, (i + 1) * wide, PANEL_HEIGHT))
            }
            addAll(rect(0xffffffff.toInt(), 20f, PANEL_HEIGHT - 30f, 80f, PANEL_HEIGHT - 15f))
          },
        )
        add(END)
        add(END)
      }
      add(END)
      add(END)
      add(END)
      add(END)
    }
    return RcDocument(
      RcHeader(RcVersion(1, 1, 0), legacyWidth = WIDTH, legacyHeight = HEIGHT),
      operations,
    )
  }

  private fun canvas(id: Int, draw: MutableList<RcOperation>.() -> Unit): List<RcOperation> =
    buildList {
      add(RcCanvasLayout(id, -1))
      addAll(size(RcDimensionType.FILL, 1f, 1f))
      add(RcLayoutContent(-10 - id))
      draw()
      add(END)
      add(END)
    }

  private fun size(type: Int, width: Float, height: Float): List<RcOperation> =
    listOf(
      RcWidthModifier(type, RcFloatWord.literal(width)),
      RcHeightModifier(type, RcFloatWord.literal(height)),
    )

  private fun rect(color: Int, left: Float, top: Float, right: Float, bottom: Float) =
    listOf(
      RcPaintData(listOf(PAINT_COLOR, color)),
      RcDraw4(
        RcOpcodes.DRAW_RECT,
        RcFloatWord.literal(left),
        RcFloatWord.literal(top),
        RcFloatWord.literal(right),
        RcFloatWord.literal(bottom),
      ),
    )

  private fun render(
    document: RcDocument,
    width: Int = WIDTH,
    height: Int = HEIGHT,
    background: Boolean = true,
  ): Image {
    val scene =
      ImageComposeScene(width = width, height = height, density = Density(1f)) {
        RcComposePlayer(document)
      }
    return try {
      scene.render(0L)
      val frame = scene.render(16_666_667L)
      val surface = Surface.makeRasterN32Premul(width, height)
      if (background) surface.canvas.clear(Color.WHITE)
      surface.canvas.drawImage(frame, 0f, 0f)
      surface.makeImageSnapshot()
    } finally {
      scene.close()
    }
  }

  private fun png(image: Image): ByteArray =
    requireNotNull(image.encodeToData(EncodedImageFormat.PNG)).bytes

  private fun difference(a: Image, b: Image): Double {
    val first = pixels(a)
    val second = pixels(b)
    var total = 0L
    for (i in first.indices) {
      for (shift in listOf(0, 8, 16)) {
        total += abs((first[i] shr shift and 0xff) - (second[i] shr shift and 0xff))
      }
    }
    return total / (first.size * 3.0)
  }

  private fun pixels(image: Image): IntArray {
    val bitmap = Bitmap().apply { allocN32Pixels(image.width, image.height) }
    assertTrue(image.readPixels(bitmap))
    return IntArray(image.width * image.height) {
      bitmap.getColor(it % image.width, it / image.width)
    }
  }

  private companion object {
    const val WIDTH = 400
    const val HEIGHT = 300
    const val PANEL = 3
    const val PANEL_WIDTH = 280f
    const val PANEL_HEIGHT = 200f
    const val STRIPES = 8
    const val START = 1
    const val TOP = 4
    const val CENTER = 2
    const val PAINT_COLOR = 4
    val END = RcNoArg(RcOpcodes.CONTAINER_END)
  }
}
