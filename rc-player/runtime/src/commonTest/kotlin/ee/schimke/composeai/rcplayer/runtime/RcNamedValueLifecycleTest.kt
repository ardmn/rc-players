package ee.schimke.composeai.rcplayer.runtime

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcImageAttribute
import ee.schimke.composeai.rcplayer.protocol.RcLongConstant
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull

/**
 * `setNamedValue` had no inverse, which is why a host holding named values in a map had no way to
 * express "stop overriding this". These pin the pair that fixes it — and pin that "the document's
 * recorded value" means the value the *document* carried, captured before any override, not
 * whatever happens to be there when the removal arrives.
 */
val RcNamedValueLifecycleTest by testSuite {
  test("clearing restores what the document recorded") {
    val state = RcPlayerState(document())
    state.setNamedValue("USER:temperature", RcNamedValue.FloatValue(-4f))
    assertEquals(RcNamedValue.FloatValue(-4f), state.namedValue("USER:temperature"))

    state.clearNamedValue("USER:temperature")

    assertEquals(RcNamedValue.FloatValue(21.5f), state.namedValue("USER:temperature"))
  }

  test(
    "clearing restores the documents value even when the host seeded a different one at construction",
  ) {
    // The seeded value is the *host's*, not the document's — so removing it has to fall back past
    // it. Capturing the recorded values after seeding would make this return the seed forever.
    val state =
      RcPlayerState(document(), mapOf("USER:temperature" to RcNamedValue.FloatValue(100f)))
    assertEquals(RcNamedValue.FloatValue(100f), state.namedValue("USER:temperature"))

    state.clearNamedValue("USER:temperature")

    assertEquals(RcNamedValue.FloatValue(21.5f), state.namedValue("USER:temperature"))
  }

  test("clearing a text removes the override rather than writing the old string back") {
    val state = RcPlayerState(document())
    state.setNamedValue("USER:day", RcNamedValue.Text("Wednesday"))
    state.beginFrame()
    assertEquals("Wednesday", state.text(10))

    state.clearNamedValue("USER:day")
    // The next frame is where it would come back: `beginFrame` rebuilds `texts` from the document
    // and re-applies every override on top, so an override written back as a "restore" would
    // reinstate itself here and the document could never change the string again.
    state.beginFrame()

    assertEquals("Tuesday", state.text(10))
  }

  test("clearing a colour restores the recorded argb") {
    val state = RcPlayerState(document())
    state.setNamedValue("USER:accent", RcNamedValue.Color(0xFF00FF00.toInt()))
    assertEquals(0xFF00FF00.toInt(), state.color(11))

    state.clearNamedValue("USER:accent")

    assertEquals(0xFF102040.toInt(), state.color(11))
  }

  test("clearing is idempotent and undeclared names are ignored") {
    val state = RcPlayerState(document())
    state.clearNamedValue("USER:temperature")
    state.clearNamedValue("USER:temperature")
    assertEquals(RcNamedValue.FloatValue(21.5f), state.namedValue("USER:temperature"))

    // Writing or clearing a name the document does not declare is a no-op, as in AndroidX.
    state.setNamedValue("USER:nothing", RcNamedValue.FloatValue(1f))
    state.clearNamedValue("USER:nothing")
    assertEquals(RcNamedValue.FloatValue(21.5f), state.namedValue("USER:temperature"))
    // Reading one still fails: there is no value to return.
    assertFailsWith<IllegalArgumentException> { state.namedValue("USER:nothing") }
  }

  /**
   * A long declared by name with no `LongConstant` behind it holds no value: a time attribute
   * reading it falls back to the clock, as AndroidX `TimeAttribute.paint` does when its id holds no
   * `LongConstant`. Clearing a host long there hands it back to the clock — the document recorded
   * no instant — rather than writing epoch 0. With a constant, the constant comes back.
   */
  test("clearing a long restores the documents constant or none") {
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(0, 1, 0)),
          listOf(
            RcNamedVariable(13, RcNamedVariable.LONG_TYPE, "USER:when"),
            RcLongConstant(14, 1_700_000_000_000L),
            RcNamedVariable(14, RcNamedVariable.LONG_TYPE, "USER:since"),
          ),
        ),
      )
    assertNull(state.long(13))

    state.setNamedValue("when", RcNamedValue.LongValue(946_684_800_000L))
    state.setNamedValue("since", RcNamedValue.LongValue(5L))
    assertEquals(946_684_800_000L, state.long(13))
    state.clearNamedValue("when")
    state.clearNamedValue("since")

    assertNull(state.long(13), "the clock should be back, not epoch 0")
    assertEquals(1_700_000_000_000L, state.long(14))
  }

  test("constructing with an undeclared name ignores it") {
    val state =
      RcPlayerState(
        document(),
        namedValues =
          mapOf(
            "USER:nothing" to RcNamedValue.FloatValue(1f),
            "USER:temperature" to RcNamedValue.FloatValue(-4f),
          ),
      )

    assertEquals(RcNamedValue.FloatValue(-4f), state.namedValue("USER:temperature"))
  }

  /**
   * `RcNamedVariable` defines `IMAGE_TYPE` and `FLOAT_ARRAY_TYPE` as valid types that no
   * `RcNamedValue` case models. Capturing the document's recorded value for *every* declared
   * variable therefore threw during construction, so a document that merely *declared* one — with
   * no host override anywhere in sight — stopped rendering entirely. It used to load fine.
   */
  test("a document declaring a type with no host value still constructs") {
    val document =
      RcDocument(
        RcHeader(RcVersion(0, 1, 0)),
        listOf(
          RcFloatConstant(9, RcFloatWord.literal(21.5f)),
          RcNamedVariable(9, RcNamedVariable.FLOAT_TYPE, "USER:temperature"),
          RcNamedVariable(12, RcNamedVariable.IMAGE_TYPE, "USER:avatar"),
          RcNamedVariable(13, RcNamedVariable.FLOAT_ARRAY_TYPE, "USER:series"),
        ),
      )

    val state = RcPlayerState(document)

    // The representable variable beside them is unaffected, including its clear-to-document path.
    state.setNamedValue("USER:temperature", RcNamedValue.FloatValue(-4f))
    state.clearNamedValue("USER:temperature")
    assertEquals(RcNamedValue.FloatValue(21.5f), state.namedValue("USER:temperature"))

    // Reading or overriding one of the unrepresentable variables is still a loud error — the host
    // API genuinely cannot speak about them. Only *loading* the document had to stop failing.
    assertFailsWith<IllegalArgumentException> { state.namedValue("USER:avatar") }
    assertFailsWith<IllegalArgumentException> {
      state.setNamedValue("USER:series", RcNamedValue.FloatValue(1f))
    }
    // Clearing is a no-op rather than a throw: nothing was ever captured to restore.
    state.clearNamedValue("USER:avatar")
  }

  /**
   * A named image is set as encoded bytes, read back as them, and cleared back to the document's
   * own; the bytes a host hands over are copied, so changing its array afterwards changes nothing.
   */
  test("a named image is set as encoded bytes and cleared back to the documents") {
    val documentPng = byteArrayOf(9, 8, 7)
    val document =
      RcDocument(
        RcHeader(RcVersion(0, 1, 0)),
        listOf(
          RcBitmapData(12, 1, 1, RcBitmapData.TYPE_PNG, RcBitmapData.ENCODING_INLINE, documentPng),
          RcNamedVariable(12, RcNamedVariable.IMAGE_TYPE, "USER:avatar"),
        ),
      )
    val state = RcPlayerState(document)
    assertEquals(RcNamedValue.Image(documentPng), state.namedValue("USER:avatar"))
    assertEquals(null, state.imageOverride(12))

    val hostPng = byteArrayOf(1, 2, 3)
    state.setNamedValue("USER:avatar", RcNamedValue.Image(hostPng))
    hostPng[0] = 0
    assertEquals(RcNamedValue.Image(byteArrayOf(1, 2, 3)), state.namedValue("USER:avatar"))
    assertEquals(listOf<Byte>(1, 2, 3), state.imageOverride(12)?.toList())

    state.clearNamedValue("USER:avatar")
    assertEquals(null, state.imageOverride(12))
    assertEquals(RcNamedValue.Image(documentPng), state.namedValue("USER:avatar"))
    // An image is not a float: the wire type still decides.
    assertFailsWith<IllegalArgumentException> {
      state.setNamedValue("USER:avatar", RcNamedValue.FloatValue(1f))
    }
  }

  /** A host override supplied at construction for an unrepresentable type is still rejected. */
  test("seeding an unrepresentable type at construction fails loudly") {
    val document =
      RcDocument(
        RcHeader(RcVersion(0, 1, 0)),
        listOf(RcNamedVariable(12, RcNamedVariable.IMAGE_TYPE, "USER:avatar")),
      )

    assertFailsWith<IllegalArgumentException> {
      RcPlayerState(document, mapOf("USER:avatar" to RcNamedValue.Integer(1)))
    }
  }

  test("clearing an image restores the placeholder or the loaded document size") {
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(0, 1, 0)),
          listOf(
            RcBitmapData(
              12,
              1,
              1,
              RcBitmapData.TYPE_PNG,
              RcBitmapData.ENCODING_URL,
              "photo.png".encodeToByteArray(),
            ),
            RcNamedVariable(12, RcNamedVariable.IMAGE_TYPE, "USER:avatar"),
          ),
        ),
      )
    fun width(): Float {
      state.applyImageAttribute(RcImageAttribute(20, 12, RcImageAttribute.IMAGE_WIDTH, emptyList()))
      return state.resolve(RcFloatWord(0x7fc00014))
    }
    for (expected in listOf(1f, 320f)) {
      if (expected == 320f) state.setLoadedImageSize(12, 320, 240)
      state.setNamedValue("USER:avatar", RcNamedValue.Image(byteArrayOf(1)))
      state.setLoadedImageSize(12, 640, 480)
      assertEquals(640f, width())
      state.setNamedValue("USER:avatar", RcNamedValue.Image(byteArrayOf(2)))
      assertEquals(1f, width())
      state.setLoadedImageSize(12, 800, 600)
      state.clearNamedValue("USER:avatar")
      assertEquals(expected, width())
    }
  }
}

private fun document() =
  RcDocument(
    RcHeader(RcVersion(0, 1, 0)),
    listOf(
      RcFloatConstant(9, RcFloatWord.literal(21.5f)),
      RcNamedVariable(9, RcNamedVariable.FLOAT_TYPE, "USER:temperature"),
      RcTextData(10, "Tuesday"),
      RcNamedVariable(10, RcNamedVariable.STRING_TYPE, "USER:day"),
      RcColorConstant(11, 0xFF102040.toInt()),
      RcNamedVariable(11, RcNamedVariable.COLOR_TYPE, "USER:accent"),
    ),
  )
