package ee.schimke.composeai.rcdata

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull

/**
 * The same data in one format: `name`, `items` of `id`, `count`, `ratio` and `done`, and extras.
 */
private class Sample(
  val format: RcDataFormat,
  val bytes: ByteArray,
  val name: String,
  val items: String,
  val id: String,
  val count: String,
  val ratio: String,
  val done: String,
)

private val samples =
  listOf(
    Sample(
      RcJson,
      """{"name":"Ada","items":[{"id":"a","count":-2,"ratio":1.5,"done":true},{"id":"b","count":7,"ratio":0.25,"done":false}],"extra":[null,{"x":1}]}"""
        .encodeToByteArray(),
      ".name",
      ".items",
      ".id",
      ".count",
      ".ratio",
      ".done",
    ),
    Sample(
      RcProtobuf,
      // 1: "Ada", 2: {1: "a", 2: sint32 -2, 3: 1.5 (double), 4: true}, 9: unknown fixed32,
      // 2: {1: "b", 2: 7, 3: 0.25, 4: false}, 10: unknown bytes.
      ("0a03416461" +
          "1210" +
          "0a0161" +
          "1003" +
          "19000000000000f83f" +
          "2001" +
          "4dffffffff" +
          "1210" +
          "0a0162" +
          "100e" +
          "19000000000000d03f" +
          "2000" +
          "520201ff")
        .hexToByteArray(),
      ".#1",
      ".#2",
      ".#1",
      ".#2z",
      ".#3d",
      ".#4",
    ),
    Sample(
      RcXml,
      """<list name="Ada"><item id="a" done="true"><count>-2</count><ratio>1.5</ratio></item><!-- c --><other/><item id="b" done="false"><count>7</count><ratio> 0.25 </ratio></item></list>"""
        .encodeToByteArray(),
      ".@name",
      ".item",
      ".@id",
      ".count",
      ".ratio",
      ".@done",
    ),
  )

private fun Sample.data() = format.parse(bytes)

/** The step to the item whose id is [id]. */
private fun Sample.key(id: String) = "[${this.id.drop(1)}=$id]"

val RcDataNodeTest by testSuite {
  for (sample in samples) {
    testSuite(sample.format.id) {
      test("reads scalars, counts and elements") {
        val data = sample.data()
        assertEquals(RcDataScalar.Text("Ada"), data.read(rcDataPath(sample.name), RcDataType.Text))
        val items = rcDataPath(sample.items)
        assertEquals(RcDataScalar.Integer(2), data.read(items, RcDataType.Count))
        val first = data.get(items)!!.elements[0]
        assertEquals(
          RcDataScalar.Integer(-2),
          first.read(rcDataPath(sample.count), RcDataType.Integer),
        )
        assertEquals(
          RcDataScalar.Float(1.5f),
          first.read(rcDataPath(sample.ratio), RcDataType.Float),
        )
        assertEquals(
          RcDataScalar.Boolean(true),
          first.read(rcDataPath(sample.done), RcDataType.Boolean),
        )
        val second = data.get(rcDataPath(sample.items + sample.key("b")))!!
        assertEquals(
          RcDataScalar.Integer(7),
          second.read(rcDataPath(sample.count), RcDataType.Integer),
        )
        assertEquals(
          RcDataScalar.Integer(0),
          data.read(rcDataPath(sample.items + sample.key("c")), RcDataType.Presence),
        )
      }

      val writes =
        listOf(
          sample.name to RcDataScalar.Text("Grace & <Co> \"é\""),
          sample.items + sample.key("b") + sample.count to RcDataScalar.Integer(-300),
          sample.items + "[0]" + sample.ratio to RcDataScalar.Float(2.75f),
          sample.items + sample.key("a") + sample.done to RcDataScalar.Boolean(false),
        )
      for ((path, value) in writes) {
        test("a write at $path is what is read, and nothing else moves") {
          val steps = rcDataPath(path)
          val type =
            when (value) {
              is RcDataScalar.Text -> RcDataType.Text
              is RcDataScalar.Integer -> RcDataType.Integer
              is RcDataScalar.Float -> RcDataType.Float
              is RcDataScalar.Boolean -> RcDataType.Boolean
            }
          val before = sample.data().read(steps, type)!!
          val written = sample.data().set(steps, value)!!
          assertEquals(value, written.read(steps, type))
          // What it wrote is what a reader of the bytes sees, and putting it back undoes it.
          val read = sample.format.parse(written.encode())
          assertEquals(value, read.read(steps, type))
          assertContentEquals(sample.data().encode(), read.set(steps, before)!!.encode())
        }
      }

      test("a write of what is there changes nothing") {
        val steps = rcDataPath(sample.items + sample.key("b") + sample.count)
        assertContentEquals(
          sample.data().encode(),
          sample.data().set(steps, RcDataScalar.Integer(7))!!.encode(),
        )
      }

      test("a write to an element that is gone is refused") {
        val steps = rcDataPath(sample.items + sample.key("gone") + sample.count)
        assertNull(sample.data().set(steps, RcDataScalar.Integer(7)))
      }

      test("a part is encoded by itself") {
        val item = sample.data().get(rcDataPath(sample.items + sample.key("b")))!!
        val alone = sample.format.parse(item.encode())
        assertEquals(RcDataScalar.Text("b"), alone.read(rcDataPath(sample.id), RcDataType.Text))
        assertEquals(
          RcDataScalar.Integer(7),
          alone.read(rcDataPath(sample.count), RcDataType.Integer),
        )
      }
    }
  }

  test("JSON adds the fields a write goes through") {
    val data = RcJson.parse("""{"a":1}""").set(rcDataPath(".b.c"), RcDataScalar.Boolean(true))!!
    assertEquals("""{"a":1,"b":{"c":true}}""", data.encode().decodeToString())
  }

  test("a write of protobuf's default number is still a write") {
    val data = RcProtobuf.parse(byteArrayOf()).set(rcDataPath(".#3.#1"), RcDataScalar.Integer(5))!!
    assertEquals("1a020805", data.encode().toHexString())
  }

  for ((path, bytes) in
    listOf(
      ".#1f" to "0dfeffffff",
      ".#1F" to "09feffffffffffffff",
      ".#1z" to "0803",
      ".#1" to "08feffffffffffffffff01",
    )) {
    test("protobuf reads the -2 it writes at $path") {
      val value = RcDataScalar.Integer(-2)
      val data = RcProtobuf.parse(byteArrayOf()).set(rcDataPath(path), value)!!
      assertEquals(bytes, data.encode().toHexString())
      assertEquals(value, data.read(rcDataPath(path), RcDataType.Integer))
      assertEquals(RcDataScalar.Text("-2"), data.read(rcDataPath(path), RcDataType.Text))
    }
  }

  test("a protobuf message in parts is their merge") {
    val data = RcProtobuf.parse("0a020801180112001a000a021002".hexToByteArray())
    assertEquals(RcDataScalar.Integer(1), data.read(rcDataPath(".#1.#1"), RcDataType.Integer))
    assertEquals(RcDataScalar.Integer(2), data.read(rcDataPath(".#1.#2"), RcDataType.Integer))
    assertNull(data.read(rcDataPath(".#1[1].#1"), RcDataType.Integer))
    val written = data.set(rcDataPath(".#1.#1"), RcDataScalar.Integer(3))!!
    assertEquals("0a0408031002180112001a00", written.encode().toHexString())
  }

  test("XML's written space is normalized, and its escaped space kept") {
    val data = RcXml.parse("<a b=\"1\t2\r\n3&#9;4&#10;5\">6\t7\r\n8\r9&#13;</a>")
    assertEquals(RcDataScalar.Text("1 2 3\t4\n5"), data.read(rcDataPath(".@b"), RcDataType.Text))
    assertEquals(RcDataScalar.Text("6\t7\n8\n9\r"), data.read(emptyList(), RcDataType.Text))
    assertEquals(
      "<a b=\"1 2 3&#9;4&#10;5\">6\t7\n8\n9&#13;</a>",
      data.encode().decodeToString(),
    )
  }

  test("JSON's big numbers are read as text, not rounded") {
    val data = RcJson.parse("""{"id":9007199254740993}""")
    assertEquals(
      RcDataScalar.Text("9007199254740993"),
      data.read(rcDataPath(".id"), RcDataType.Text),
    )
    assertNull(data.read(rcDataPath(".id"), RcDataType.Integer))
  }

  for ((name, text) in
    listOf(
      "a document type" to "<!DOCTYPE a [<!ENTITY b \"c\">]><a>&b;</a>",
      "an unknown entity" to "<a>&b;</a>",
      "mismatched tags" to "<a><b></a></b>",
      "two roots" to "<a/><b/>",
      "elements nested too deep" to "<a>".repeat(10_000),
    )) {
    test("XML with $name is refused") { assertFailsWith<RcDataException> { RcXml.parse(text) } }
  }

  for (hex in listOf("0a05", "08", "0b", "00", "0affffffff0f", "08ffffffffffffffffffff01")) {
    test("protobuf of $hex is refused") {
      assertFailsWith<RcDataException> { RcProtobuf.parse(hex.hexToByteArray()) }
    }
  }

  test("JSON that is cut off is refused") {
    assertFailsWith<RcDataException> { RcJson.parse("{\"a\":") }
  }
}
