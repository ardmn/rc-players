package ee.schimke.composeai.rcdata

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue

private fun path(path: String) = rcDataPath(path)

/** A greeting, then for each item its title after a shared text, a write and a host action. */
private val operations: List<RcOperation> =
  listOf(
    RcDataSource(50, "order", "json", """{"name":"nobody"}""".encodeToByteArray()),
    RcDataRef(51, 50, path(".name")),
    RcDataValue(42, 51, RcDataType.Text, "?"),
    RcTextData(43, "- "),
    RcDataRef(52, 50, path(".items")),
    RcDataForEach(53, 44, 52, path(".id")),
    RcDataRef(54, 53, path(".title")),
    RcDataValue(45, 54, RcDataType.Text, "untitled"),
    RcTextMerge(46, 43, 45),
    RcDataWrite(54, RcDataType.Text, 42),
    RcDataHostAction("open", 53),
    RcDataForEachEnd,
  )

private fun binder(operations: List<RcOperation>) = RcDataBinder(RcDocument(testHeader, operations))

private fun RcDataBinder.show(json: String): List<RcOperation> {
  update("order", json.encodeToByteArray())
  return bind().operations
}

private fun List<RcOperation>.merges() = filterIsInstance<RcTextMerge>()

private fun List<RcOperation>.text(id: Int) =
  filterIsInstance<RcTextData>().single { it.id == id }.text

private fun List<RcOperation>.titles() = merges().map { text(it.leftId) + text(it.rightId) }

private fun List<RcOperation>.actionNames() =
  filterIsInstance<RcHostNamedAction>().map { text(it.nameTextId) }

val RcDataBinderTest by testSuite {
  test("a document shows its initial value, then the host's") {
    val binder = binder(operations)
    assertEquals("nobody", binder.bind().operations.text(42))
    assertEquals("Ada", binder.show("""{"name":"Ada"}""").text(42))
    assertEquals("?", binder.show("{}").text(42))
  }

  test("a loop repeats its operations, with its own ids and the document's shared ones") {
    val bound = binder(operations).show("""{"items":[{"id":"a","title":"Apple"},{"id":"b"}]}""")
    assertEquals(listOf("- Apple", "- untitled"), bound.titles())
    assertEquals(listOf(43, 43), bound.merges().map { it.leftId })
    assertEquals(2, bound.merges().map { it.outId }.toSet().size)
    assertEquals(listOf(0, 1), bound.filterIsInstance<RcIntegerConstant>().map { it.value })
  }

  test("an element keeps its ids by its key") {
    val binder = binder(operations)
    val before = binder.show("""{"items":[{"id":"a","title":"A"},{"id":"b","title":"B"}]}""")
    val after =
      binder.show(
        """{"items":[{"id":"c","title":"C"},{"id":"b","title":"B"},{"id":"a","title":"A2"}]}""",
      )
    assertEquals(listOf("- C", "- B", "- A2"), after.titles())
    assertEquals(before.merges()[0], after.merges()[2])
    assertEquals(before.merges()[1], after.merges()[1])
    // The ids of an element that went are used again, once nothing shown still has them.
    val without = binder.show("""{"items":[{"id":"b","title":"B"}]}""")
    assertEquals(listOf(before.merges()[1]), without.merges())
    val again = binder.show("""{"items":[{"id":"b","title":"B"},{"id":"d","title":"D"}]}""")
    assertTrue(again.merges()[1].outId <= after.merges().maxOf { it.outId })
  }

  test("new values change constants alone") {
    val binder = binder(operations)
    val before = binder.show("""{"name":"x","items":[{"id":"a","title":"A"}]}""")
    val after = binder.show("""{"name":"y","items":[{"id":"a","title":"B"}]}""")
    val changed = before.zip(after).filter { (a, b) -> a != b }
    assertEquals(before.size, after.size)
    assertEquals(
      listOf("x" to "y", "A" to "B"),
      changed.map { (a, b) -> (a as RcTextData).text to (b as RcTextData).text },
    )
  }

  test("elements with one key are told apart by position") {
    val bound =
      binder(operations).show("""{"items":[{"id":"a","title":"A"},{"id":"a","title":"B"}]}""")
    assertEquals(listOf("- A", "- B"), bound.titles())
    assertEquals(2, bound.merges().map { it.outId }.toSet().size)
  }

  test("a write goes to its own element, wherever the element is now") {
    val binder = binder(operations)
    val bound = binder.show("""{"items":[{"id":"a","title":"A"},{"id":"b","title":"B"}]}""")
    val write = bound.actionNames()[2]
    // The host moves the element before the document's action arrives.
    binder.update(
      "order",
      """{"items":[{"id":"b","title":"B"},{"id":"a","title":"A"}],"n":1}""".encodeToByteArray(),
    )
    val event = binder.event(write, RcDataScalar.Text("Z")) as RcDataEvent.Write
    assertEquals(path(".items[id=b].title"), event.path)
    val expected = """{"items":[{"id":"b","title":"Z"},{"id":"a","title":"A"}],"n":1}"""
    assertEquals(expected, event.data.encode().decodeToString())
    assertEquals(expected, binder.data("order")!!.encode().decodeToString())
    assertEquals(listOf("- Z", "- A"), binder.bind().operations.titles())
  }

  test("a host action has the element's own data") {
    val binder = binder(operations)
    val bound = binder.show("""{"items":[{"id":"a"},{"id":"b","title":"B"}]}""")
    val event = binder.event(bound.actionNames()[3], null) as RcDataEvent.Action
    assertEquals("open", event.name)
    assertEquals(path(".items[id=b]"), event.path)
    assertEquals("""{"id":"b","title":"B"}""", event.data!!.encode().decodeToString())
    assertNull(binder.event("open", null))
  }

  test("a write says what kind of value it reads") {
    val writes =
      listOf(RcDataType.Text, RcDataType.Integer, RcDataType.Float, RcDataType.Boolean).map {
        RcDataWrite(51, it, 42)
      }
    val bound = binder(operations.take(2) + writes).bind().operations
    assertEquals(
      listOf(
        RcHostNamedActionValue.TextValue(42),
        RcHostNamedActionValue.IntegerValue(42),
        RcHostNamedActionValue.FloatValue(42),
        RcHostNamedActionValue.IntegerValue(42),
      ),
      bound.filterIsInstance<RcHostNamedAction>().map { it.value },
    )
  }

  test("a loop in a loop repeats for each element's own list") {
    val nested =
      listOf(
        RcDataSource(50, "order", "json", byteArrayOf()),
        RcTextData(43, ":"),
        RcDataForEach(53, RcDataForEach.NoIndex, 50, path(".id")),
        RcDataRef(54, 53, path(".tags")),
        RcDataRef(55, 53, path(".id")),
        RcDataValue(45, 55, RcDataType.Text, ""),
        RcDataForEach(56, 44, 54, emptyList()),
        RcDataValue(46, 56, RcDataType.Text, ""),
        RcTextMerge(47, 45, 46),
        RcDataForEachEnd,
        RcDataForEachEnd,
      )
    val binder = binder(nested)
    val bound = binder.show("""[{"id":"a","tags":["x","y"]},{"id":"b","tags":["z"]}]""")
    assertEquals(listOf("ax", "ay", "bz"), bound.titles())
    assertEquals(3, bound.merges().map { it.outId }.toSet().size)
    val next = binder.show("""[{"id":"b","tags":["z","w"]}]""")
    assertEquals(listOf("bz", "bw"), next.titles())
    assertEquals(bound.merges()[2], next.merges()[0])
  }

  test("what a loop declares is each element's own, whatever its id means elsewhere") {
    val binder = binder(operations + operations.subList(5, 12) + RcTextMerge(70, 43, 46))
    val bound = binder.show("""{"items":[{"id":"a","title":"A"},{"id":"b","title":"B"}]}""")
    val merges = bound.merges().dropLast(1)
    assertEquals(4, merges.map { it.outId }.toSet().size)
    assertEquals(listOf("- A", "- B", "- A", "- B"), bound.dropLast(1).titles())
  }

  for ((name, broken) in
    listOf(
      "a loop that does not end" to operations.dropLast(1),
      "an end without a loop" to listOf(RcDataForEachEnd),
      "an unknown format" to listOf(RcDataSource(50, "order", "yaml", byteArrayOf())),
      "a source declared twice" to
        listOf(
          RcDataSource(50, "order", "json", byteArrayOf()),
          RcDataSource(51, "order", "json", byteArrayOf()),
        ),
      "a part out of scope" to operations.take(12) + RcDataRef(60, 53, emptyList()),
    )) {
    test("$name is refused") {
      assertFailsWith<RcDataException> { binder(broken).show("""{"items":[{}]}""") }
    }
  }

  for ((name, held) in
    listOf(
      "a body" to operations,
      "only an index" to operations.take(6) + RcDataForEachEnd,
      "nothing at all" to
        operations.take(5) +
          RcDataForEach(53, RcDataForEach.NoIndex, 52, emptyList()) +
          RcDataForEachEnd,
    )) {
    test("data that repeats $name too many times is refused") {
      val limits = RcWireLimits(maxOperations = 100)
      val binder = RcDataBinder(RcDocument(testHeader, held), limits = limits)
      val items = List(1000) { """{"id":"$it"}""" }
      assertTrue(binder.show("""{"items":${items.take(10)}}""").size <= limits.maxOperations)
      assertFailsWith<RcDataException> { binder.show("""{"items":$items}""") }
    }
  }
}
