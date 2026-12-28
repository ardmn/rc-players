package ee.schimke.composeai.rccreation.bridge

import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

/** Fits where a picture's bytes are free, but not with an eighth of it to spare. */
private const val PART_THAT_FITS_BYTES = 900_000
private const val MANY_USES = 100

/** Counted in bytes allocated by this thread, so neither time nor garbage collection matters. */
val RemoteDocumentWriterMemoryTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("a writer copies a picture once, into the document") {
      val png = ByteArray(PICTURE_BYTES)
      val writer = newDocumentWriter()

      val allocated = allocatedBytes { writer.addBitmapPng(png, PICTURE_SIZE, PICTURE_SIZE) }

      assertTrue(allocated < 2 * PICTURE_BYTES, "$allocated bytes")
    }

    test("a writer does not copy a picture it has already written") {
      val png = ByteArray(PICTURE_BYTES)
      val writer = newDocumentWriter()
      writer.addBitmapPng(png, PICTURE_SIZE, PICTURE_SIZE)

      val allocated = allocatedBytes {
        repeat(MANY_USES) { writer.addBitmapPng(png, PICTURE_SIZE, PICTURE_SIZE) }
      }

      assertTrue(allocated < PICTURE_BYTES, "$allocated bytes")
    }

    test("a part that fits in the room there is takes no more") {
      val nothing = ByteArray(0)
      val partThatFits = ByteArray(PART_THAT_FITS_BYTES)
      val partSize =
        with(newDocumentWriter()) {
          val start = partMark
          writePart(partThatFits, nothing)
          partMark - start
        }
      val writer = newDocumentWriter()
      writer.writePart(ByteArray(PICTURE_BYTES), nothing)
      // The one byte that does not fit doubles the room: almost a picture's bytes are free now.
      writer.writePart(ByteArray(1), nothing)

      val allocated = allocatedBytes {
        writer.reservePart(partSize)
        writer.writePart(partThatFits, nothing)
      }

      assertTrue(allocated < PICTURE_BYTES, "$allocated bytes")
    }

    test("room for less than nothing is refused") {
      val writer = newDocumentWriter()

      assertFailsWith<IllegalArgumentException> { writer.reservePart(-1) }
    }
  }
