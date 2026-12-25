package ee.schimke.composeai.rcplayer.protocol

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

val RcPropertyBundleCodecTest by testSuite {
  test("property bundle modifier and lookup round trip") {
    val modifier =
      RcPropertyBundleModifier(
        bundleId = 7,
        parentBundleId = 3,
        properties =
          linkedMapOf(
            RcPropertyKeys.FOCUSED to 1,
            RcPropertyKeys.PROPERTY_PRESSED to 0,
            RcPropertyKeys.CAN_FOCUS to 1,
            RcPropertyKeys.FOCUS_NEXT_ID to 42,
          ),
      )
    val explicitLookup =
      RcPropertyBundleLookup(
        valueId = 50,
        componentId = 10,
        propertyId = RcPropertyKeys.FOCUSED,
        defaultValue = -1,
      )
    val selfLookup =
      RcPropertyBundleLookup(
        valueId = 51,
        componentId = RcPropertyBundleLookup.SELF_COMPONENT_ID,
        propertyId = RcPropertyKeys.PROPERTY_PRESSED,
        defaultValue = 0,
      )

    val document =
      RcDocument(
        header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 100, legacyHeight = 100),
        operations =
          listOf(
            RcBoxLayout(10, -1, 0, 0),
            modifier,
            selfLookup,
            RcNoArg(RcOpcodes.CONTAINER_END),
            explicitLookup,
          ),
      )

    val bytes = RcDocumentCodec.encode(document)
    val decoded = RcDocumentCodec.decode(bytes)
    assertEquals(document, decoded)
  }

  test("property bundle rejects unsupported version and excess entries") {
    val headerBytes =
      RcDocumentCodec.encode(
        RcDocument(
          header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 100, legacyHeight = 100),
          operations = emptyList(),
        ),
      )

    val badVersion =
      RcWireWriter().apply {
        writeU8(RcOpcodes.MODIFIER_PROPERTY_BUNDLE)
        writeInt(1) // unsupported version
        writeInt(0)
        writeInt(-1)
        writeInt(0)
      }
    assertFailsWith<IllegalArgumentException> {
      RcDocumentCodec.decode(headerBytes + badVersion.toByteArray())
    }

    val badCount =
      RcWireWriter().apply {
        writeU8(RcOpcodes.MODIFIER_PROPERTY_BUNDLE)
        writeInt(0)
        writeInt(0)
        writeInt(-1)
        writeInt(RcPropertyBundleModifier.MAX_ENTRIES + 1)
      }
    assertFailsWith<IllegalArgumentException> {
      RcDocumentCodec.decode(headerBytes + badCount.toByteArray())
    }

    val badLookupVersion =
      RcWireWriter().apply {
        writeU8(RcOpcodes.PROPERTY_BUNDLE_LOOKUP)
        writeInt(2)
        writeInt(50)
        writeInt(10)
        writeInt(1)
        writeInt(0)
      }
    assertFailsWith<IllegalArgumentException> {
      RcDocumentCodec.decode(headerBytes + badLookupVersion.toByteArray())
    }
  }

  test("opcodes registered in experimental profile only") {
    assertTrue(
      RcOpcodes.MODIFIER_PROPERTY_BUNDLE in
        RcOperationProfiles.ANDROIDX_EMBEDDED_EXPERIMENTAL_ALPHA18.opcodes,
    )
    assertTrue(
      RcOpcodes.PROPERTY_BUNDLE_LOOKUP in
        RcOperationProfiles.ANDROIDX_EMBEDDED_EXPERIMENTAL_ALPHA18.opcodes,
    )
    assertFalse(
      RcOpcodes.MODIFIER_PROPERTY_BUNDLE in RcOperationProfiles.ANDROIDX_JAVA_ALPHA18.opcodes,
    )
    assertFalse(
      RcOpcodes.PROPERTY_BUNDLE_LOOKUP in RcOperationProfiles.ANDROIDX_JAVA_ALPHA18.opcodes,
    )
  }
}
