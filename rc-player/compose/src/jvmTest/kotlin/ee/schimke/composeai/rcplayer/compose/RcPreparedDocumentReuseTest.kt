package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.toPixelMap
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.*
import java.awt.image.BufferedImage
import java.io.ByteArrayOutputStream
import javax.imageio.ImageIO
import kotlin.test.assertEquals

/** [RcPreparedDocument] taking over the images of the document before it. */
val RcPreparedDocumentReuseTest by testSuite {
  /**
   * Of two inline bitmaps under one id, the last decoded is that id's image. When the next document
   * keeps only the first, its own bytes are drawn, not the image the second one produced.
   */
  test("an image is reused only for the declaration that produced it") {
    val red = inline(0xffff0000.toInt())
    val blue = inline(0xff0000ff.toInt())
    val previous = RcPreparedDocument(document(listOf(red, blue)))
    assertEquals(0xff0000ff.toInt(), pixel(previous))

    val next = RcPreparedDocument(document(listOf(red)), previous)
    assertEquals(0xffff0000.toInt(), pixel(next))
    assertEquals(pixel(RcPreparedDocument(document(listOf(red)))), pixel(next))
  }

  /** Reused or decoded, the last declaration of an id is still the one that wins. */
  test("the last declaration wins when only the first is reused") {
    val red = inline(0xffff0000.toInt())
    val blue = inline(0xff0000ff.toInt())
    val previous = RcPreparedDocument(document(listOf(red)))
    val next = RcPreparedDocument(document(listOf(red, blue)), previous)
    assertEquals(0xff0000ff.toInt(), pixel(next))
  }
}

private fun pixel(prepared: RcPreparedDocument): Int =
  prepared.inlineImagesForPlayer().getValue(5).toPixelMap()[0, 0].toArgb()

private fun inline(argb: Int): RcBitmapData {
  val image = BufferedImage(1, 1, BufferedImage.TYPE_INT_ARGB).apply { setRGB(0, 0, argb) }
  val png = ByteArrayOutputStream().also { ImageIO.write(image, "png", it) }.toByteArray()
  return RcBitmapData(5, 1, 1, RcBitmapData.TYPE_PNG, RcBitmapData.ENCODING_INLINE, png)
}

private fun document(operations: List<RcOperation>) =
  RcDocument(
    RcHeader(RcVersion(1, 0, 0), legacyWidth = 8, legacyHeight = 8, modern = false),
    operations,
  )
