package ee.schimke.composeai.rcreactive

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcdata.RcDataType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWireException
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

val RcOptimisticUpdateTest by testSuite {
  val update =
    RcOptimisticUpdate(
      "vote",
      43,
      listOf(
        RcOptimisticUpdate.Change(44, RcDataType.Integer, 45),
        RcOptimisticUpdate.Change(46, RcDataType.Boolean, 47),
        RcOptimisticUpdate.Change(48, null, 49),
      ),
      unwind =
        listOf(
          RcOptimisticUpdate.Change(50, RcDataType.Text, null),
          RcOptimisticUpdate.Change(51, RcDataType.Boolean, 52),
        ),
    )
  val golden =
    "ff59530010" +
      "00000004766f7465" +
      "0000002b" +
      "0003" +
      "0000002c010000002d" +
      "0000002e030000002f" +
      "00000030ff00000031" +
      "0002" +
      "00000032fe00000000" +
      "000000330300000034"

  test("it is the bytes its schema says, and is read back") {
    val bytes = RcDocumentCodec.encode(RcDocument(testHeader, listOf(update)))
    assertEquals(golden, bytes.drop(headerSize()).toByteArray().toHexString())
    assertEquals(
      listOf(update),
      RcDocumentCodec.decode(bytes, RcWireExtensions(RcReactiveData)).operations,
    )
  }

  test("one that shows a reason before there is an answer is refused") {
    val bytes = RcDocumentCodec.encode(RcDocument(testHeader, listOf(update)))
    // The last change's type.
    bytes[headerSize() + golden.indexOf("ff00000031") / 2] = 254.toByte()
    assertFailsWith<RcWireException> {
      RcDocumentCodec.decode(bytes, RcWireExtensions(RcReactiveData))
    }
  }

  test("one that writes a type nothing can write is refused") {
    val bytes = RcDocumentCodec.encode(RcDocument(testHeader, listOf(update)))
    // The first change's type.
    bytes[headerSize() + golden.indexOf("010000002d") / 2] = RcDataType.Count.wire.toByte()
    assertFailsWith<RcWireException> {
      RcDocumentCodec.decode(bytes, RcWireExtensions(RcReactiveData))
    }
  }
}

private val testHeader = RcHeader(RcVersion(1, 2, 0), legacyWidth = 100, legacyHeight = 100)

private fun headerSize() = RcDocumentCodec.encode(RcDocument(testHeader, emptyList())).size
