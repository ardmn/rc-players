@file:OptIn(ExperimentalRcStructuredData::class, ExperimentalRcWireExtension::class)

package ee.schimke.composeai.rctools

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcdata.ExperimentalRcStructuredData
import ee.schimke.composeai.rcdata.RcDataForEach
import ee.schimke.composeai.rcdata.RcDataHostAction
import ee.schimke.composeai.rcdata.RcDataRef
import ee.schimke.composeai.rcdata.RcDataSource
import ee.schimke.composeai.rcdata.RcDataType
import ee.schimke.composeai.rcdata.RcDataValue
import ee.schimke.composeai.rcdata.RcDataWrite
import ee.schimke.composeai.rcdata.RcStructuredData
import ee.schimke.composeai.rcdata.rcDataPath
import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import kotlin.test.assertContains
import kotlin.test.assertEquals

/** How many items an order has, and for each its title, a tap that opens it and one that adds. */
private fun order(initial: String = "", source: String = "order"): ByteArray {
  val operations =
    listOf(
      RcDataSource(50, source, "json", initial.encodeToByteArray()),
      RcDataRef(51, 50, rcDataPath(".items")),
      RcDataValue(42, 51, RcDataType.Count, ""),
      RcDataForEach(53, RcDataForEach.NoIndex, 51, rcDataPath(".id")),
      RcDataRef(54, 53, rcDataPath(".title")),
      RcDataValue(45, 54, RcDataType.Text, "untitled"),
      RcDataHostAction("open", 53),
      RcDataRef(55, 53, rcDataPath(".price")),
      RcDataValue(46, 55, RcDataType.Float, "0"),
      RcDataWrite(55, RcDataType.Float, 46),
      RcDataRef(56, 53, rcDataPath(".packed")),
      RcDataWrite(56, RcDataType.Boolean, 42),
      RcNoArg(RcOpcodes.CONTAINER_END),
    )
  val header = decode("", document()).header
  val extensions = RcWireExtensions(RcStructuredData)
  return RcDocumentCodec.encode(
    RcDocument(header, operations),
    extensions,
  )
}

private const val TWO = """{"items":[{"id":"a","title":"Apple","price":1.5},{"id":"b c"}]}"""

val FlattenTest by testSuite {
  test("the loops and values of structured data become ordinary operations") {
    val io = FakeIo("order.rc" to order(), "order.json" to TWO.encodeToByteArray())
    val status = run("rcedit", listOf("-s", "order=order.json", "data", "order.rc"), io)
    assertEquals(0, status, io.errors.value)
    // Read by the decoder that knows no vendor's operations.
    val lines = shown(io.output)
    assertEquals(
      listOf(
        "Apple",
        "do open",
        "order.items[id=a]",
        "set order.items[id=a].price",
        "setb order.items[id=a].packed",
      ) +
        listOf(
          "untitled",
          "do open",
          "order.items[id=b c]",
          "set order.items[id=b c].price",
          "setb order.items[id=b c].packed",
        ),
      texts(io.output),
    )
    assertEquals(1, lines.count { it.startsWith("IntegerConstant") && "value=2" in it }, "$lines")
    assertEquals(
      listOf("1.5", "0"),
      ok("rcawk", "op == \"FloatConstant\" { print value + 0 }", input = io.output).lines,
    )
    assertEquals(6, lines.count { it.startsWith("HostNamedAction") }, "$lines")
    assertContains(io.errors.value, "4 actions that changed the data only tell the app now")
  }

  test("a source that is not given has the value the document came with") {
    val ran = tool("rcedit", "data", input = order(TWO))
    assertEquals(0, ran.status, ran.error)
    assertEquals(
      listOf("Apple", "untitled"),
      texts(ran.bytes).filter { it.length > 4 && ' ' !in it && '.' !in it },
    )
  }

  test("without any data the document is empty, and says so once") {
    val ran = tool("rcedit", "data", input = order())
    assertEquals(0, ran.status, ran.error)
    assertEquals(1, ran.error.lines().count { "there is no data for order" in it }, ran.error)
    assertEquals(listOf("IntegerConstant id=42 value=0"), shown(ran.bytes).drop(1))
  }

  test("a source the document does not have is a mistake") {
    val io = FakeIo("order.rc" to order(), "a.json" to TWO.encodeToByteArray())
    assertEquals(2, run("rcedit", listOf("-s", "cart=a.json", "data", "order.rc"), io))
    assertContains(io.errors.value, "the document has no source cart")
  }

  test("data that is damaged is a mistake") {
    val io = FakeIo("order.rc" to order(), "a.json" to "{".encodeToByteArray())
    assertEquals(2, run("rcedit", listOf("-s", "order=a.json", "data", "order.rc"), io))
    assertContains(io.errors.value, "order is not json")
  }

  test("a source with a dot in its name is quoted in a place") {
    val ran = tool("rcedit", "data", input = order(TWO, source = "order.old"))
    assertEquals(0, ran.status, ran.error)
    assertContains(texts(ran.bytes), "[\"order.old\"].items[id=a]")
  }

  test("a value longer than a document's text may be is a mistake") {
    val ran = tool("rcedit", "data", input = order(TWO.replace("Apple", "x".repeat(4_001))))
    assertEquals(2, ran.status)
    assertContains(ran.error, "order.items[id=a].title is a text of 4001 bytes")
  }

  test("a document without structured data stays as it is") {
    assertEquals(CARD.toList(), ok("rcedit", "data", input = CARD).bytes.toList())
  }

  for (path in
    listOf(
      ".a.b",
      ".items[3].title",
      ".items[id=a b].x",
      ".items[id=\"a]b\"]",
      "[\"odd.name\"].a",
      ".#3z.#4",
      ".item[@id=7].@name",
    )) {
    test("the path $path is written as it is read") {
      assertEquals(path, rcDataPath(path).asText())
    }
  }
}
