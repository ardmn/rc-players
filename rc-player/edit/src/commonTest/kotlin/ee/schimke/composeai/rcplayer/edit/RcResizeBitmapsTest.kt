package ee.schimke.composeai.rcplayer.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmap
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapInt
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapScaled
import ee.schimke.composeai.rcplayer.protocol.RcDrawToBitmap
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcImageAttribute
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertSame

val RcResizeBitmapsTest by testSuite {
  test("a bitmap takes the picture it is given, and its draws the whole of it") {
    val source = document(bitmap, stretched, drawnInt(), drawn())
    val resized = source.resizeBitmaps { small }
    assertEquals(
      listOf(
        bitmap.copy(width = 20, height = 10, data = small.data),
        stretched,
        drawnInt(right = 20, bottom = 10),
        drawn(right = 20f, bottom = 10f),
      ),
      resized.operations,
    )
  }

  test("what has the bitmap's number without naming it changes nothing") {
    val number = RcFloatConstant(70, RcFloatWord.literal(ID.toFloat()))
    val paint = RcPaintData(listOf(5, ID))
    val resized = document(bitmap, number, paint, drawn()).resizeBitmaps { small }
    assertEquals(20, resized.operations.filterIsInstance<RcBitmapData>().single().width)
  }

  test("a bitmap without a picture stays, beside one with") {
    val other = bitmap.copy(imageId = ID + 1)
    val resized =
      document(bitmap, other, drawn()).resizeBitmaps { bitmap ->
        small.takeIf { bitmap.imageId == ID + 1 }
      }
    assertEquals(
      listOf(40, 20),
      resized.operations.filterIsInstance<RcBitmapData>().map { it.width },
    )
    assertEquals(drawn(), resized.operations.last())
  }

  val kept =
    mapOf(
      "is drawn in part" to drawn(right = 20f),
      "is drawn in part, in whole pixels" to drawnInt(right = 20),
      "is drawn from a source that is computed" to
        drawn().copy(srcRight = RcFloatWord(0x7f800000 or 70)),
      "is drawn at its own size" to drawn(scaleType = 0),
      "is drawn no larger than itself" to drawn(scaleType = 1),
      "is drawn at a multiple of its size" to drawn(scaleType = 7),
      "is in an image layout" to RcImageLayout(10, -1, ID, 4, RcFloatWord.literal(1f)),
      "is a texture" to RcPaintData(listOf(24, ID, 0, 0)),
      "has its width read" to RcImageAttribute(70, ID, RcImageAttribute.IMAGE_WIDTH, emptyList()),
      "is in a list" to RcIdList(70, listOf(ID)),
      "is drawn into" to RcDrawToBitmap(ID, 0, 0),
      "a host can replace" to RcNamedVariable(ID, 3, "USER:photo"),
      "a value may pick" to drawnInt().copy(imageId = 0x40000000 or 42),
      "a value may pick to draw into" to RcDrawToBitmap(0x40000000 or 42, 0, 0),
      "is there twice" to bitmap.copy(data = byteArrayOf(9)),
    )
  for ((name, reader) in kept) {
    test("a bitmap that $name stays") {
      val source = document(bitmap, drawn(), reader)
      assertSame(source, source.resizeBitmaps { small })
    }
  }

  for ((name, encoding) in
    listOf(
      "a URL's" to RcBitmapData.ENCODING_URL,
      "an empty" to RcBitmapData.ENCODING_EMPTY,
    )) {
    test("$name bitmap stays") {
      val source = document(bitmap.copy(encoding = encoding), drawn())
      assertSame(source, source.resizeBitmaps { small })
    }
  }

  test("a bitmap of bare pixels stays") {
    val source = document(bitmap.copy(type = RcBitmapData.TYPE_RAW8888), drawn())
    assertSame(source, source.resizeBitmaps { small })
  }

  for (side in listOf(0, 0x10000)) {
    test("a picture can't be $side wide") {
      assertFailsWith<IllegalArgumentException> { RcEncodedPicture(side, 1, byteArrayOf(1)) }
    }
  }
}

private const val ID = 57
private val zero = RcFloatWord.literal(0f)
private val far = RcFloatWord.literal(99f)
private val small = RcEncodedPicture(20, 10, byteArrayOf(4, 5))
private val bitmap = RcBitmapData(ID, 40, 20, RcBitmapData.TYPE_PNG_8888, 0, byteArrayOf(1, 2, 3))
private val stretched = RcDrawBitmap(ID, zero, zero, far, far, 0)

private fun drawnInt(right: Int = 40, bottom: Int = 20) =
  RcDrawBitmapInt(ID, 0, 0, right, bottom, 0, 0, 99, 99, 0)

private fun drawn(right: Float = 40f, bottom: Float = 20f, scaleType: Int = 4) =
  RcDrawBitmapScaled(
    imageId = ID,
    srcLeft = zero,
    srcTop = zero,
    srcRight = RcFloatWord.literal(right),
    srcBottom = RcFloatWord.literal(bottom),
    dstLeft = zero,
    dstTop = zero,
    dstRight = far,
    dstBottom = far,
    scaleType = scaleType,
    scaleFactor = RcFloatWord.literal(1f),
    contentDescriptionId = 0,
  )
