package ee.schimke.composeai.rcwidget

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

val RcBindingTypeTest by testSuite {
  testSuite("each wire name is a name of its host type") {
    for (type in RcBindingType.entries) {
      test(type.wireName) {
        assertTrue(type.hostType.hasName(type.wireName), type.wireName)
      }
    }
  }

  test("the contract spellings and wire types are unchanged") {
    val expected =
      listOf(
        Triple(RcBindingType.TEXT, "text", RcNamedVariable.STRING_TYPE),
        Triple(RcBindingType.FLOAT, "float", RcNamedVariable.FLOAT_TYPE),
        Triple(RcBindingType.COLOR, "color", RcNamedVariable.COLOR_TYPE),
        Triple(RcBindingType.IMAGE, "image", RcNamedVariable.IMAGE_TYPE),
        Triple(RcBindingType.INT, "int", RcNamedVariable.INT_TYPE),
        Triple(RcBindingType.LONG, "long", RcNamedVariable.LONG_TYPE),
        Triple(RcBindingType.FLOAT_ARRAY, "float[]", RcNamedVariable.FLOAT_ARRAY_TYPE),
      )
    assertEquals(expected.map { it.first }, RcBindingType.entries)
    for ((type, name, wire) in expected) {
      assertEquals(name, type.wireName)
      assertEquals(wire, type.wireType, name)
      assertEquals(type, RcBindingType.ofWireName(name))
      assertEquals(type, RcBindingType.ofWire(wire))
    }
  }

  testSuite("other hosts spellings are not part of the widget contract") {
    for (name in listOf("string", "bool", "dp", "float_array", "unknown")) {
      test(name) {
        assertNull(RcBindingType.ofWireName(name), name)
      }
    }
  }
}
