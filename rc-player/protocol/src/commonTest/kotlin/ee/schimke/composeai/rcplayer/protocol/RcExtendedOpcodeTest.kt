package ee.schimke.composeai.rcplayer.protocol

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

/** AndroidX's OEM opcodes: `0xFF`, then the vendor's 32-bit opcode, then the payload. */
@OptIn(ExperimentalRcWireExtension::class)
val RcExtendedOpcodeTest by testSuite {
  // `AcmePing` and `AcmePoint(7)` of vendor 0x1234, as AndroidX's OemExtensionCodegenTest schema
  // numbers them.
  val vendorBytes = byteArrayOf(-1, 0x12, 0x34, 0, 1, -1, 0x12, 0x34, 0, 2, 0, 0, 0, 7)

  test("a vendor's operations round-trip in AndroidX's format") {
    val text = RcTextData(42, "after")
    val document = RcDocument(header, listOf(AcmePing, AcmePoint(7), text))
    val bytes = RcDocumentCodec.encode(document, RcWireExtensions(Acme))
    val plain = RcDocumentCodec.encode(RcDocument(header, listOf(text)))
    val headerSize = RcDocumentCodec.encode(RcDocument(header, emptyList())).size
    assertContentEquals(
      plain.copyOfRange(0, headerSize) + vendorBytes + plain.copyOfRange(headerSize, plain.size),
      bytes,
    )
    assertEquals(
      document.operations,
      RcDocumentCodec.decode(bytes, RcWireExtensions(Acme)).operations,
    )
  }

  val vendorDocument = RcDocumentCodec.encode(RcDocument(header, emptyList())) + vendorBytes

  test("a player without the extension refuses the document") {
    val failure = assertFailsWith<RcWireException> { RcDocumentCodec.decode(vendorDocument) }
    assertEquals(RcExtendedOpcode.ESCAPE, failure.operationOpcode)
  }

  test("a vendor's operation the extension does not know is refused by name") {
    val bytes = vendorDocument + byteArrayOf(-1, 0x12, 0x35, 0, 1)
    val failure =
      assertFailsWith<RcWireException> { RcDocumentCodec.decode(bytes, RcWireExtensions(Acme)) }
    assertEquals(0x12350001, failure.operationOpcode)
  }

  for ((name, extensions, expected) in
    listOf(
      Triple("runs for a player with the vendor", RcWireExtensions(Acme), listOf(AcmePing)),
      Triple("is skipped by a player without it", RcWireExtensions.None, emptyList()),
    )) {
    test("a vendor's operation behind a profile guard $name") {
      val guard = RcSkip(RcSkip.IF_PROFILE_EXCLUDES, RcExtendedOpcode.PROFILE_OEM, skipLength = 5)
      val bytes =
        RcDocumentCodec.encode(RcDocument(header, listOf(guard, AcmePing)), RcWireExtensions(Acme))
      assertEquals(expected, RcDocumentCodec.decode(bytes, extensions).operations)
    }
  }

  // Vendor 0 (AndroidX's own), vendor 0x7FFF and local id 0 belong to no vendor's extension.
  for (opcode in listOf(0x00000100, 0x7FFF0001, 0x12340000, -1)) {
    test("the opcode 0x${opcode.toUInt().toString(16)} is refused") {
      val output = RcWireWriter()
      output.writeU8(RcExtendedOpcode.ESCAPE)
      output.writeInt(opcode)
      val failure =
        assertFailsWith<RcWireException> {
          RcDocumentCodec.decode(
            RcDocumentCodec.encode(RcDocument(header, emptyList())) + output.toByteArray(),
            RcWireExtensions(Acme),
          )
        }
      assertTrue("Invalid extended opcode" in failure.message.orEmpty(), failure.message)
      assertTrue(!RcExtendedOpcode.isExtended(opcode))
    }
  }

  test("the escape byte is not an extension's to claim") {
    val escape =
      object : RcWireExtension {
        override val id = "escape"
        override val codecs = listOf(PingCodec(RcExtendedOpcode.ESCAPE))
      }
    assertFailsWith<IllegalArgumentException> { RcWireExtensions(escape) }
  }
}

private val header =
  RcHeader(RcVersion(1, 0, 0), legacyWidth = 16, legacyHeight = 16, modern = false)

@OptIn(ExperimentalRcWireExtension::class)
private object Acme : RcWireExtension {
  override val id = "com.acme.remote"
  override val codecs = listOf(PingCodec(AcmePing.opcode), PointCodec)
}

private object AcmePing : RcExtensionOperation {
  override val opcode = 0x12340001
  override val extensionId = "com.acme.remote"
}

private data class AcmePoint(val x: Int) : RcExtensionOperation {
  override val opcode = 0x12340002
  override val extensionId = "com.acme.remote"
}

private class PingCodec(opcode: Int) : RcOperationCodec<AcmePing> {
  override val spec = RcOperationSpec(opcode, "AcmePing")

  override fun decode(input: RcWireReader) = AcmePing

  override fun encode(output: RcWireWriter, value: AcmePing) = Unit
}

private object PointCodec : RcOperationCodec<AcmePoint> {
  override val spec = RcOperationSpec(0x12340002, "AcmePoint")

  override fun decode(input: RcWireReader) = AcmePoint(input.readInt("x"))

  override fun encode(output: RcWireWriter, value: AcmePoint) = output.writeInt(value.x)
}
