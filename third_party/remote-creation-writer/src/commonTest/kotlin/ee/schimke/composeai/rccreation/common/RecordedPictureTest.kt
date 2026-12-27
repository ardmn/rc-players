package ee.schimke.composeai.rccreation.common

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotSame
import kotlin.test.assertSame
import kotlin.test.assertTrue

/**
 * A session's parts are recorded in different renders, each with a writer of its own, and a record
 * lives as long as its part. All of them share one copy of a picture's bytes.
 */
class RecordedPictureTest {
  private val journal = RcRenderJournal()

  @Test
  fun partsOfDifferentRendersShareOneCopy() {
    val first = newRender().recordPicture()

    val secondRender = newRender()
    assertTrue(journal.replay(first))
    val second = secondRender.recordPicture()

    val thirdRender = newRender()
    assertTrue(journal.replay(first))
    assertTrue(journal.replay(second))
    val third = thirdRender.recordPicture()

    assertSame(first.pictureKey, second.pictureKey)
    assertSame(first.pictureKey, third.pictureKey)
  }

  @Test
  fun aRenderThatOnlyReplaysHandsTheCopyOn() {
    val first = newRender().recordPicture()

    newRender()
    assertTrue(journal.replay(first))
    val later = newRender().recordPicture()

    assertSame(first.pictureKey, later.pictureKey)
  }

  @Test
  fun aPictureThatWasNotInTheRenderBeforeIsNotKept() {
    val first = newRender().recordPicture()

    newRender()
    val returned = newRender().recordPicture()

    assertEquals(first.pictureKey, returned.pictureKey)
    assertNotSame(first.pictureKey, returned.pictureKey)
  }

  @Test
  fun similarPicturesOfOneSizeHaveDifferentHashes() {
    // As PNG files end: the checksum of the picture's data, then the IEND chunk.
    val iendChunkBytes = 12
    val files =
      List(PICTURE_COUNT) { index ->
        ByteArray(PICTURE_BYTES).also { it[it.size - iendChunkBytes - 1] = index.toByte() }
      }

    val hashes = files.map { PngBytes(it).hashCode() }.toSet()

    assertEquals(files.size, hashes.size)
  }

  private fun newRender() =
    RemoteDocumentWriter(DOCUMENT_WIDTH, DOCUMENT_HEIGHT).also { it.journal = journal }

  /** Records a part that shows the picture, from an array of its own. */
  private fun RemoteDocumentWriter.recordPicture(): RcRenderJournal.Recorded {
    val journal = this@RecordedPictureTest.journal
    journal.open()
    addBitmapPng(byteArrayOf(1, 2, 3, 4), width = 8, height = 6)
    return checkNotNull(journal.close())
  }

  /** The one key by which this part looked its picture up. */
  private val RcRenderJournal.Recorded.pictureKey: Any?
    get() {
      val entries = log.toList().chunked(ENTRY_SLOTS)
      val pictureEntries = entries.filter { (_, table) ->
        table == RcRenderJournal.WRITER_INLINE_BITMAP_IDS
      }
      val key = pictureEntries.first()[KEY_SLOT]
      pictureEntries.forEach { assertSame(key, it[KEY_SLOT]) }
      return key
    }

  private companion object {
    const val DOCUMENT_WIDTH = 400
    const val DOCUMENT_HEIGHT = 800
    const val PICTURE_COUNT = 100

    // Far more than a hash reads.
    const val PICTURE_BYTES = 10_000

    // RcRenderJournal's log: a kind, a table, a key and a value for each entry.
    const val ENTRY_SLOTS = 4
    const val KEY_SLOT = 2
  }
}
