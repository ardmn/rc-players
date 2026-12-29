package ee.schimke.composeai.rcdata

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcexpansion.RcDocumentExpander
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import ee.schimke.composeai.rcplayer.runtime.RcLinkException
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

private fun path(path: String) = rcDataPath(path)

private val End = RcNoArg(RcOpcodes.CONTAINER_END)

/** For each item, its title after a shared text, and a host action. */
private val operations: List<RcOperation> =
  listOf(
    RcDataSource(50, "order", "json", byteArrayOf()),
    RcTextData(43, "- "),
    RcDataRef(52, 50, path(".items")),
    RcDataForEach(53, 44, 52, path(".id")),
    RcDataRef(54, 53, path(".title")),
    RcDataValue(45, 54, RcDataType.Text, "untitled"),
    RcTextMerge(46, 43, 45),
    RcDataHostAction("open", 53),
    End,
  )

/** The document of [operations], and the data it is expanded over. */
private class Shown(operations: List<RcOperation>, limits: RcWireLimits = RcWireLimits()) {
  private val expander = RcDocumentExpander(RcDocument(testHeader, operations), limits)
  private var data: RcDataNode? = null
  lateinit var operations: List<RcOperation>

  fun show(json: String): List<RcOperation> {
    data = RcJson.parse(json.encodeToByteArray())
    operations = expander.expand(mapOf(RcStructuredData.id to RcDataExpansion { data })).operations
    return operations
  }

  private val parts
    get() = RcDataParts().also { operations.forEach(it::add) }

  /** What each text made of two others reads. */
  fun titles(): List<String> {
    val parts = parts
    val texts =
      operations.filterIsInstance<RcTextData>().associate { it.id to it.text } +
        operations.filterIsInstance<RcDataValue>().associate {
          val value = parts[it.refId]?.node(data).readOr(it.fallback, it.type)
          it.id to (value as RcDataScalar.Text).value
        }
    return operations.merges().map { texts[it.leftId] + texts[it.rightId] }
  }

  fun actionPaths(): List<List<RcDataStep>> =
    operations.filterIsInstance<RcDataHostAction>().map { parts[it.refId]!!.path }
}

private fun List<RcOperation>.merges() = filterIsInstance<RcTextMerge>()

val RcDataExpansionTest by testSuite {
  test("a loop repeats its operations, with its own ids and the document's shared ones") {
    val shown = Shown(operations)
    val made = shown.show("""{"items":[{"id":"a","title":"Apple"},{"id":"b"}]}""")
    assertEquals(listOf("- Apple", "- untitled"), shown.titles())
    assertEquals(listOf(43, 43), made.merges().map { it.leftId })
    assertEquals(2, made.merges().map { it.outId }.toSet().size)
    assertEquals(listOf(0, 1), made.filterIsInstance<RcIntegerConstant>().map { it.value })
    assertEquals(listOf(path(".items[id=a]"), path(".items[id=b]")), shown.actionPaths())
  }

  test("an element keeps its ids by its key") {
    val shown = Shown(operations)
    val before = shown.show("""{"items":[{"id":"a","title":"A"},{"id":"b","title":"B"}]}""")
    val after =
      shown.show(
        """{"items":[{"id":"c","title":"C"},{"id":"b","title":"B"},{"id":"a","title":"A2"}]}""",
      )
    assertEquals(listOf("- C", "- B", "- A2"), shown.titles())
    assertEquals(before.merges()[0], after.merges()[2])
    assertEquals(before.merges()[1], after.merges()[1])
    // The ids of an element that went are used again, once nothing shown still has them.
    val without = shown.show("""{"items":[{"id":"b","title":"B"}]}""")
    assertEquals(listOf(before.merges()[1]), without.merges())
    val again = shown.show("""{"items":[{"id":"b","title":"B"},{"id":"d","title":"D"}]}""")
    assertTrue(again.merges()[1].outId <= after.merges().maxOf { it.outId })
  }

  test("new values alone leave the document as it was") {
    val shown = Shown(operations)
    val before = shown.show("""{"items":[{"id":"a","title":"A"}]}""")
    val after = shown.show("""{"items":[{"id":"a","title":"B"}]}""")
    assertEquals(listOf("- B"), shown.titles())
    assertEquals(before, after)
  }

  test("elements with one key are told apart by position") {
    val shown = Shown(operations)
    val made = shown.show("""{"items":[{"id":"a","title":"A"},{"id":"a","title":"B"}]}""")
    assertEquals(listOf("- A", "- B"), shown.titles())
    assertEquals(2, made.merges().map { it.outId }.toSet().size)
  }

  test("a loop in a loop repeats for each element's own list") {
    val nested =
      listOf(
        RcDataSource(50, "order", "json", byteArrayOf()),
        RcDataForEach(53, RcDataForEach.NoIndex, 50, path(".id")),
        RcDataRef(54, 53, path(".tags")),
        RcDataRef(55, 53, path(".id")),
        RcDataValue(45, 55, RcDataType.Text, ""),
        RcDataForEach(56, 44, 54, emptyList()),
        RcDataValue(46, 56, RcDataType.Text, ""),
        RcTextMerge(47, 45, 46),
        End,
        End,
      )
    val shown = Shown(nested)
    val made = shown.show("""[{"id":"a","tags":["x","y"]},{"id":"b","tags":["z"]}]""")
    assertEquals(listOf("ax", "ay", "bz"), shown.titles())
    assertEquals(3, made.merges().map { it.outId }.toSet().size)
    val next = shown.show("""[{"id":"b","tags":["z","w"]}]""")
    assertEquals(listOf("bz", "bw"), shown.titles())
    assertEquals(made.merges()[2], next.merges()[0])
  }

  test("a loop over what nothing declares has no elements") {
    val shown = Shown(operations.drop(1))
    assertEquals(emptyList(), shown.show("""{"items":[{"id":"a"}]}""").merges())
  }

  for ((name, body) in
    listOf(
      "a body" to operations,
      "only an index" to operations.take(4) + End,
      "nothing at all" to
        operations.take(3) + RcDataForEach(53, RcDataForEach.NoIndex, 52, emptyList()) + End,
    )) {
    test("data that repeats $name too many times is refused") {
      val limits = RcWireLimits(maxOperations = 100)
      val shown = Shown(body, limits)
      val items = List(1000) { """{"id":"$it"}""" }
      assertTrue(shown.show("""{"items":${items.take(10)}}""").size <= limits.maxOperations)
      assertFailsWith<RcLinkException> { shown.show("""{"items":$items}""") }
    }
  }
}
