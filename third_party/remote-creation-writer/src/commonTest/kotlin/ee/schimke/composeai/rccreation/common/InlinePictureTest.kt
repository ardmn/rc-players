package ee.schimke.composeai.rccreation.common

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals

private const val DOCUMENT_WIDTH = 400
private const val DOCUMENT_HEIGHT = 800
private const val PICTURE_SIZE = 8
private const val SIMILAR_PICTURE_BYTES = 10_000
private const val SIMILAR_PICTURE_COUNT = 100

/** The factor of `contentHashCode`: one more in a byte is this much more in the next. */
private const val HASH_FACTOR: Byte = 31

/** Which pictures share an id. On every target, as each has its own hash map. */
val InlinePictureTest by testSuite {
  test("different pictures with one hash are different bitmaps") {
    val picture = byteArrayOf(0, HASH_FACTOR)
    val other = byteArrayOf(1, 0)
    val writer = RemoteDocumentWriter(DOCUMENT_WIDTH, DOCUMENT_HEIGHT)
    assertEquals(picture.contentHashCode(), other.contentHashCode())

    val pictureId = writer.addBitmapPng(picture, PICTURE_SIZE, PICTURE_SIZE)
    val otherId = writer.addBitmapPng(other, PICTURE_SIZE, PICTURE_SIZE)

    assertNotEquals(pictureId, otherId)
  }

  test("an array refilled with $SIMILAR_PICTURE_COUNT similar pictures gives as many bitmaps") {
    val png = ByteArray(SIMILAR_PICTURE_BYTES)
    val writer = RemoteDocumentWriter(DOCUMENT_WIDTH, DOCUMENT_HEIGHT)

    // One byte is set, near the middle: at the start and at the end all the pictures are equal.
    val pictureIds =
      List(SIMILAR_PICTURE_COUNT) { at ->
        png.fill(0)
        png[SIMILAR_PICTURE_BYTES / 2 + at] = 1
        writer.addBitmapPng(png, PICTURE_SIZE, PICTURE_SIZE)
      }

    assertEquals(SIMILAR_PICTURE_COUNT, pictureIds.toSet().size)
  }
}
