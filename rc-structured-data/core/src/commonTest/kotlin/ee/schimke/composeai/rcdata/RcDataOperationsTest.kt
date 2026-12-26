package ee.schimke.composeai.rcdata

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWireException
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

val RcDataOperationsTest by testSuite {
  // Written by the Kotlin that AndroidX's `remote-generator` (androidx-main, December 2026) makes
  // from `structured-data.json`.
  test("operations are the bytes AndroidX's generated writer makes") {
    val document =
      RcDocument(
        testHeader,
        listOf(
          RcDataSource(42, "order", "json", byteArrayOf(1, 2, 3)),
          RcDataRef(
            43,
            42,
            listOf(
              RcDataStep.Field("items"),
              RcDataStep.Key(RcDataStep.Number(7, RcDataNumberEncoding.ZigZag), "42"),
            ),
          ),
          RcDataValue(44, 43, RcDataType.Presence, "none"),
          RcDataForEach(45, 46, 43, listOf(RcDataStep.Field("items"))),
          RcDataForEachEnd,
          RcDataWrite(43, RcDataType.Boolean, 47),
          RcDataHostAction("open", 45),
        ),
      )
    val bytes = RcDataBinder.encode(document)
    val header = RcDataBinder.encode(RcDocument(testHeader, emptyList())).size
    val golden =
      "ff524300010000002a000000056f72646572000000046a736f6e00000003010203" +
        "ff524300020000002b0000002a0002000000000000000000056974656d7300000000030100000007" +
        "00000000000000023432" +
        "ff524300030000002c0000002b05000000046e6f6e65" +
        "ff524300040000002d0000002e0000002b0001000000000000000000056974656d7300000000" +
        "ff52430005" +
        "ff524300060000002b030000002f" +
        "ff52430007000000046f70656e0000002d"
    assertEquals(golden, bytes.copyOfRange(header, bytes.size).toHexString())
    assertEquals(document.operations, RcDataBinder.decode(bytes).operations)
  }

  for (step in
    listOf(
      RcDataStep.Field("@id"),
      RcDataStep.Number(3, RcDataNumberEncoding.Double),
      RcDataStep.Attribute("id"),
      RcDataStep.Index(2),
      RcDataStep.Key(RcDataStep.Field("@id"), "a"),
      RcDataStep.Key(RcDataStep.Attribute("id"), "a"),
      RcDataStep.Key(RcDataStep.Number(3, RcDataNumberEncoding.ZigZag), "a"),
    )) {
    test("$step is the same step after decoding") {
      val operations = listOf(RcDataRef(43, 42, listOf(step)))
      val bytes = RcDataBinder.encode(RcDocument(testHeader, operations))
      assertEquals(operations, RcDataBinder.decode(bytes).operations)
    }
  }

  test("a player that does not opt in refuses the document") {
    val bytes =
      RcDataBinder.encode(
        RcDocument(testHeader, listOf(RcDataSource(42, "order", "json", byteArrayOf()))),
      )
    val failure = assertFailsWith<RcWireException> { RcDocumentCodec.decode(bytes) }
    assertEquals(RcExtendedOpcode.ESCAPE, failure.operationOpcode)
  }
}

internal val testHeader = RcHeader(RcVersion(1, 2, 0), legacyWidth = 100, legacyHeight = 100)
