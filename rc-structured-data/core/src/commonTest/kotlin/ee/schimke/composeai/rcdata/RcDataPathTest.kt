package ee.schimke.composeai.rcdata

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcdata.RcDataStep.Attribute
import ee.schimke.composeai.rcdata.RcDataStep.Field
import ee.schimke.composeai.rcdata.RcDataStep.Index
import ee.schimke.composeai.rcdata.RcDataStep.Key
import ee.schimke.composeai.rcdata.RcDataStep.Number
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

val RcDataPathTest by testSuite {
  for ((path, steps) in
    listOf(
      "." to emptyList(),
      ".order.items[0].title" to listOf(Field("order"), Field("items"), Index(0), Field("title")),
      ".items[id=42]" to listOf(Field("items"), Key(Field("id"), "42")),
      ".[\"odd.name\"][@sku=\"a]b\"]" to listOf(Field("odd.name"), Key(Attribute("sku"), "a]b")),
      ".#3z.#12" to listOf(Number(3, RcDataNumberEncoding.ZigZag), Number(12)),
      ".#3d[#1=x]" to listOf(Number(3, RcDataNumberEncoding.Double), Key(Number(1), "x")),
      ".item.@id" to listOf(Field("item"), Attribute("id")),
    )) {
    test("$path is a path") { assertEquals(steps, rcDataPath(path)) }
  }

  for (path in
    listOf("", "items", ".items[", ".items[-1]", ".#0", ".#x", ".@", ".a..b", ".[\"a]")) {
    test("\"$path\" is not a path") {
      if (path.isEmpty()) assertEquals(emptyList(), rcDataPath(path))
      else assertFailsWith<IllegalArgumentException> { rcDataPath(path) }
    }
  }
}
