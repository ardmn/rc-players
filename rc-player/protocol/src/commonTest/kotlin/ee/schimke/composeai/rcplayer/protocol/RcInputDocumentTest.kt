package ee.schimke.composeai.rcplayer.protocol

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.*

val RcInputDocumentTest by testSuite {
  test("form uses typed channels and survives wire round trip") {
    val document =
      rcInputDocument(
        listOf(
          RcInputField("room", "Contact / Room", "Kitchen", listOf("Kitchen", "Living room")),
          RcInputField(
            "message",
            "Message",
            "Hello 🏡\nRoom",
            multiline = true,
            submit = "configured-action",
            chrome = RcInputChrome.NONE,
          ),
        ),
      )
    assertEquals(document, RcDocumentCodec.decode(RcDocumentCodec.encode(document)))
    assertEquals(RcVersion(1, 2, 0), document.header.version)
    assertEquals(
      RcHeaderValue.IntValue(RcWireProfiles.ANDROIDX_EXPERIMENTAL),
      document.header.properties.single { it.key == RcHeader.DOC_PROFILES }.value,
    )
    val components = document.operations.filterIsInstance<RcCustomLayout>()
    assertEquals(2, components.size)
    assertEquals(
      listOf(0, 1),
      components.map { it.properties.single { p -> p.type == RcInput.CHROME }.intValue },
    )
    components.forEach { component ->
      val read = component.properties.single { it.type == RcInput.VALUE }
      val write = component.properties.single { it.type == RcInput.VALUE_RETURN }
      assertEquals(RcCustomProperty.STRING_PROP, read.dataType)
      assertEquals(RcCustomProperty.TEXT_RETURN, write.dataType)
      assertEquals(read.intValue, write.intValue)
    }
  }

  test("field heights are in dp") {
    val document =
      rcInputDocument(
        listOf(
          RcInputField("room", "Room"),
          RcInputField("message", "Message", multiline = true, submit = "send"),
        ),
      )
    assertEquals(
      listOf(80f, 136f).map { RcHeightModifier(RcDimensionType.EXACT_DP, RcFloatWord.literal(it)) },
      document.operations.filterIsInstance<RcHeightModifier>().drop(1),
    )
  }

  test("duplicate keys and embedded choice newlines are rejected") {
    assertFailsWith<IllegalArgumentException> {
      rcInputDocument(listOf(RcInputField("same", "A"), RcInputField("same", "B")))
    }
    assertFailsWith<IllegalArgumentException> {
      rcInputDocument(listOf(RcInputField("room", "Room", options = listOf("not\na choice"))))
    }
  }
}
