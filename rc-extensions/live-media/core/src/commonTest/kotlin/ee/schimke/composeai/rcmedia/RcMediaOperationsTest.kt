package ee.schimke.composeai.rcmedia

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import kotlin.test.assertEquals
import kotlin.test.assertFails

val RcMediaOperationsTest by testSuite {
  val wire = RcWireExtensions(RcLiveMedia)
  val source = RcMediaSource(mediaId = 50, sourceId = 51, playId = 52)
  val draws = RcMediaScale.entries.map { RcDrawMedia(50, it) }

  for (operation in listOf(source, RcMediaAge(53, 50)) + draws) {
    test("$operation is read back as it was written") {
      val document = RcDocument(header, listOf(operation))
      val read = RcDocumentCodec.decode(RcDocumentCodec.encode(document), wire)
      assertEquals(listOf(operation), read.operations)
    }
  }

  test("a scale there is none of is refused") {
    val document = RcDocument(header, listOf(RcDrawMedia(50, RcMediaScale.Crop)))
    val bytes = RcDocumentCodec.encode(document)
    bytes[bytes.lastIndex] = 99
    assertFails { RcDocumentCodec.decode(bytes, wire) }
  }
}

private val header = RcHeader(RcVersion(1, 2, 0), legacyWidth = 100, legacyHeight = 100)
