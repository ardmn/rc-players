package ee.schimke.composeai.rcplayer.protocol

import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse

class RcTextInputLayoutCodecTest {
  @Test
  fun sparseAttributesRoundTripInWireOrder() {
    val field =
      RcTextInputLayout(
        componentId = FIELD_ID,
        animationId = ANIMATION_ID,
        textId = BOUND_TEXT_ID,
        attributes =
          listOf(
            RcTextInputLayout.Attribute(RcTextInputLayout.HINT_ID, HINT_TEXT_ID),
            RcTextInputLayout.Attribute(RcTextInputLayout.MAX_LENGTH, EARLIER_MAX_LENGTH),
            RcTextInputLayout.Attribute(RcTextInputLayout.KEYBOARD_TYPE, 0),
            RcTextInputLayout.Attribute(RcTextInputLayout.MAX_LENGTH, EFFECTIVE_MAX_LENGTH),
          ),
      )
    val wire = RcWireWriter().also { RcDocumentCodec.encodeOperation(it, field) }.toByteArray()
    val decoded = RcDocumentCodec.decodeOperations(wire).single() as RcTextInputLayout

    assertEquals(field, decoded)
    assertEquals(EFFECTIVE_MAX_LENGTH, decoded.attribute(RcTextInputLayout.MAX_LENGTH))
    assertEquals(0, decoded.attribute(RcTextInputLayout.IME_ACTION))
    assertContentEquals(
      wire,
      RcWireWriter().also { RcDocumentCodec.encodeOperation(it, decoded) }.toByteArray(),
    )
    assertFalse(RcOperationProfiles.ANDROIDX_EMBEDDED_EXPERIMENTAL_ALPHA18.supports(field.opcode))
  }

  /** AndroidX builds the field's box with START and TOP (TextInputLayout.java:191). */
  @Test
  fun contentSitsAtTheTopStart() {
    val field = RcTextInputLayout(FIELD_ID, ANIMATION_ID, BOUND_TEXT_ID, emptyList())

    assertEquals(RcBoxLayout.START, field.horizontalPositioning)
    assertEquals(RcBoxLayout.TOP, field.verticalPositioning)
  }

  @Test
  fun rejectsUnknownAttributeAtItsTag() {
    val wire =
      RcWireWriter()
        .apply {
          writeU8(RcOpcodes.LAYOUT_TEXT_INPUT)
          writeInt(FIELD_ID)
          writeInt(NO_ANIMATION_ID)
          writeInt(BOUND_TEXT_ID)
          writeU16(1)
          writeU8(RcTextInputLayout.CONTENT_TYPE + 1)
          writeInt(0)
          writeU8(RcOpcodes.CONTAINER_END)
        }
        .toByteArray()

    val failure = assertFailsWith<RcWireException> { RcDocumentCodec.decodeOperations(wire) }
    assertEquals("attributes[0].parameterId", failure.fieldName)
  }

  @Test
  fun sparseAttributesAreBoundedByDecodeLimits() {
    val field =
      RcTextInputLayout(
        FIELD_ID,
        NO_ANIMATION_ID,
        BOUND_TEXT_ID,
        listOf(RcTextInputLayout.Attribute(RcTextInputLayout.KEYBOARD_TYPE, 1)),
      )
    val bytes = RcWireWriter().also { RcDocumentCodec.encodeOperation(it, field) }.toByteArray()

    val failure =
      assertFailsWith<RcWireException> {
        RcDocumentCodec.decodeOperations(bytes, RcWireLimits(maxCollectionEntries = 0))
      }
    assertEquals("attributes.count", failure.fieldName)
  }

  private companion object {
    const val FIELD_ID = 3
    const val NO_ANIMATION_ID = -1
    const val ANIMATION_ID = 23
    const val BOUND_TEXT_ID = 42
    const val HINT_TEXT_ID = 43
    const val EARLIER_MAX_LENGTH = 10
    const val EFFECTIVE_MAX_LENGTH = 20
  }
}
