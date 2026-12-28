package ee.schimke.composeai.rccreation.bridge

import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.common.RcRenderJournal
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

private const val LONG_PICTURE_BYTES = 120

val RemoteDocumentWriterBitmapTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("pictures that differ in any one byte are different bitmaps") {
      val picture = ByteArray(LONG_PICTURE_BYTES) { it.toByte() }
      val variants = picture.indices.map { at -> picture.copyOf().also { it[at] = -1 } }
      val writer = newDocumentWriter()

      val idsOfVariants = variants.map { writer.addBitmapPng(it, photo.width, photo.height) }
      val idsOfCopies = variants.map { writer.addBitmapPng(it.copyOf(), photo.width, photo.height) }

      assertEquals(variants.size, idsOfVariants.toSet().size)
      assertEquals(idsOfVariants, idsOfCopies)
    }

    for (changedByte in 0 until LONG_PICTURE_BYTES) {
      test("an array refilled with a picture that differs in byte $changedByte is another bitmap") {
        val png = ByteArray(LONG_PICTURE_BYTES) { it.toByte() }
        val writer = newDocumentWriter()

        val firstId = writer.addBitmapPng(png, photo.width, photo.height)
        png[changedByte] = -1
        val secondId = writer.addBitmapPng(png, photo.width, photo.height)

        assertNotEquals(firstId, secondId)
      }
    }

    test("a copied part keeps its picture's id after the array was refilled") {
      val journal = RcRenderJournal()
      fun newRender() = newDocumentWriter().also { it.journal = journal }
      val png = photo.bytes.toByteArray()
      val firstRender = newRender()
      journal.open()
      val firstId = firstRender.addBitmapPng(png, photo.width, photo.height)
      val part = checkNotNull(journal.close())

      badge.bytes.toByteArray().copyInto(png)
      val secondRender = newRender()
      assertTrue(journal.replay(part))
      val secondId = secondRender.addBitmapPng(png, badge.width, badge.height)

      assertNotEquals(firstId, secondId)
    }
  }
