package ee.schimke.composeai.rcplayer.protocol

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

val RcTextInputLayoutCodecTest by testSuite {
  test("reads the bytes AndroidX writes") {
    // TextInputLayout.apply(buffer, 10, -1, 58, KEYBOARD_NUMBER, IME_ACTION_SEARCH,
    //   FLAG_SINGLE_LINE, maxLength = 0, FILTER_NONE, hintId = 59, CONTENT_TYPE_NONE):
    // three ints, a short count, then (byte id, int value) for each non-default attribute.
    val operation =
      byteArrayOf(60) +
        int(10) +
        int(-1) +
        int(58) +
        byteArrayOf(0, 4) +
        attribute(1, 3) +
        attribute(2, 3) +
        attribute(3, 1) +
        attribute(6, 59)

    val decoded =
      RcDocumentCodec.decode(
        headerBytes + operation + byteArrayOf(RcOpcodes.CONTAINER_END.toByte()),
      )

    assertEquals(
      RcTextInputLayout(
        componentId = 10,
        animationId = -1,
        textId = 58,
        keyboardType = 3,
        imeAction = 3,
        inputFlags = 1,
        hintId = 59,
      ),
      decoded.operations.first(),
    )
  }

  test("round trips writing only non default attributes") {
    val defaults = RcTextInputLayout(componentId = 10, animationId = -1, textId = 58)
    val all = RcTextInputLayout(11, -1, 60, 7, 7, 3, 4, 1, 61, 9)
    val document =
      RcDocument(
        header,
        listOf(defaults, RcNoArg(RcOpcodes.CONTAINER_END), all, RcNoArg(RcOpcodes.CONTAINER_END)),
      )

    val bytes = RcDocumentCodec.encode(document)

    assertEquals(document, RcDocumentCodec.decode(bytes))
    // Opcode, three ints and a zero count: no attribute bytes for the defaults.
    assertEquals(
      0,
      bytes[headerBytes.size + 1 + 12].toInt() or bytes[headerBytes.size + 1 + 13].toInt(),
    )
  }

  test("repeated attributes keep the last value") {
    val operation =
      byteArrayOf(60) +
        int(10) +
        int(-1) +
        int(58) +
        byteArrayOf(0, 2) +
        attribute(1, 3) +
        attribute(1, 6)

    val decoded =
      RcDocumentCodec.decode(
        headerBytes + operation + byteArrayOf(RcOpcodes.CONTAINER_END.toByte()),
      )

    assertEquals(RcTextInputLayout(10, -1, 58, keyboardType = 6), decoded.operations.first())
  }

  test("rejects an attribute AndroidX does not define") {
    val operation =
      byteArrayOf(60) + int(10) + int(-1) + int(58) + byteArrayOf(0, 1) + attribute(8, 1)

    assertFailsWith<RcWireException> { RcDocumentCodec.decode(headerBytes + operation) }
  }
}

private val header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 100, legacyHeight = 100)

private val headerBytes = RcDocumentCodec.encode(RcDocument(header, emptyList()))

private fun attribute(id: Int, value: Int): ByteArray = byteArrayOf(id.toByte()) + int(value)

private fun int(value: Int): ByteArray =
  byteArrayOf(
    (value shr 24).toByte(),
    (value shr 16).toByte(),
    (value shr 8).toByte(),
    value.toByte(),
  )
