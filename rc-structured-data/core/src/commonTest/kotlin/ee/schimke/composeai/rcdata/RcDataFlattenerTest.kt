package ee.schimke.composeai.rcdata

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.test.assertEquals
import kotlin.test.assertSame
import kotlin.test.assertTrue

private val End = RcNoArg(RcOpcodes.CONTAINER_END)

/** For each item, its title after a shared text, an action on it, and a write of its count. */
private fun operations(first: Int = 43): List<RcOperation> =
  listOf(
    RcTextData(first, "- "),
    RcDataSource(50, "order", "json", byteArrayOf()),
    RcDataRef(52, 50, rcDataPath(".items")),
    RcDataForEach(53, 44, 52, rcDataPath(".id")),
    RcDataRef(54, 53, rcDataPath(".title")),
    RcDataRef(55, 53, rcDataPath(".n")),
    RcDataValue(45, 54, RcDataType.Text, "untitled"),
    RcTextMerge(46, first, 45),
    RcDataHostAction("open", 53),
    RcDataWrite(55, RcDataType.Integer, 44),
    End,
  )

private class Flat {
  private var data: RcDataNode? = null
  val flattener = RcDataFlattener { data }
  private var document = RcDocument(testHeader, operations())

  fun show(json: String): List<RcOperation> {
    data = RcJson.parse(json.encodeToByteArray())
    return flattener.flatten(document).operations
  }

  fun design(operations: List<RcOperation>, moved: (Int) -> Int): List<RcOperation> {
    document = RcDocument(testHeader, operations)
    return flattener.flatten(document, moved).operations
  }
}

private fun List<RcOperation>.texts() =
  filterIsInstance<RcTextData>().associate { it.id to it.text }

private fun List<RcOperation>.titles() =
  filterIsInstance<RcTextMerge>().map { texts()[it.leftId] + texts()[it.rightId] }

private fun List<RcOperation>.actions() =
  filterIsInstance<RcHostNamedAction>().map { action ->
    texts()[action.nameTextId] to
      (action.value as? RcHostNamedActionValue.TextValue)?.let {
        texts()[it.valueId]
      }
  }

/** [texts], and those that are put together from others. */
private fun List<RcOperation>.joinedTexts(): Map<Int, String> {
  val texts = texts().toMutableMap()
  for (merge in filterIsInstance<RcTextMerge>()) {
    texts[merge.outId] = texts.getValue(merge.leftId) + texts.getValue(merge.rightId)
  }
  return texts
}

/** [titles] where a text may be put together from others. */
private fun List<RcOperation>.joinedTitles(): List<String> {
  val texts = joinedTexts()
  return filterIsInstance<RcTextMerge>()
    .map { texts.getValue(it.outId) }
    .filter { it.startsWith("- ") }
}

/** The first row's title in a player of these. */
private fun List<RcOperation>.playedTitle(): String? {
  val player = RcPlayerState(RcDocument(testHeader, this))
  // The design puts this one after another text.
  val title = first { it is RcTextMerge && texts()[it.leftId] == "- " } as RcTextMerge
  return player.currentText(title.rightId)
}

private fun titled(text: String, first: String = "a", second: String = "b") =
  """{"items":[{"id":"$first","title":"$text","n":1},{"id":"$second","title":"$text","n":1}]}"""

private const val TWO = """{"items":[{"id":"a","title":"A","n":1},{"id":"b","n":2}]}"""
private const val MOVED = """{"items":[{"id":"b","n":2},{"id":"a","title":"A","n":1}]}"""

val RcDataFlattenerTest by testSuite {
  test("a flattened document has its rows, its values and its actions, and no extension") {
    val made = Flat().show(TWO)
    assertTrue(made.none { it is RcExtensionOperation })
    assertEquals(listOf("- A", "- untitled"), made.titles())
    assertEquals(listOf(0, 1), made.filterIsInstance<RcIntegerConstant>().map { it.value })
    assertEquals(
      listOf(
        "do open" to "order.items[id=a]",
        "set order.items[id=a].n" to null,
        "do open" to "order.items[id=b]",
        "set order.items[id=b].n" to null,
      ),
      made.actions(),
    )
  }

  test("a row that moves keeps its ids, and its operations are the same instances") {
    val flat = Flat()
    val before = flat.show(TWO)
    val after = flat.show(MOVED)
    val (first, second) = before.filterIsInstance<RcTextMerge>()
    assertEquals(listOf(second, first), after.filterIsInstance<RcTextMerge>())
    assertEquals(before.texts(), after.texts())
    for (operation in before.filterIsInstance<RcTextData>()) {
      assertSame(operation, after.single { it is RcTextData && it.id == operation.id })
    }
    assertTrue(flat.flattener.movedIds.isEmpty())
  }

  test("a new document that renumbers one id moves that one alone") {
    val flat = Flat()
    val before = flat.show(TWO).filterIsInstance<RcTextMerge>()
    val after = flat.design(operations(first = 600)) { if (it == 43) 600 else it }
    assertEquals(mapOf(43 to 600), flat.flattener.movedIds)
    assertEquals(
      before.map { it.copy(leftId = 600) },
      after.filterIsInstance<RcTextMerge>(),
    )
  }

  test("an id of a new document is not one the flattener gave a name") {
    val flat = Flat()
    val taken = flat.show(TWO).filterIsInstance<RcHostNamedAction>().first().nameTextId
    val made = flat.design(operations() + RcTextData(taken, "mine")) { it }
    assertEquals(1, made.count { it is RcTextData && it.id == taken })
    assertEquals("order.items[id=a]", made.actions().first().second)
  }

  for ((name, text) in
    listOf(
      "just short enough" to "x".repeat(4_000),
      "a byte too long" to "x".repeat(4_001),
      "of several parts" to (0 until 3_000).joinToString(" "),
      "with characters of two, three and four bytes" to "aé€😀".repeat(1_500),
    )) {
    test("a text $name is in a document that can be read") {
      val flat = Flat()
      val first = flat.show(titled(text))
      val read = RcDocumentCodec.decode(RcDocumentCodec.encode(RcDocument(testHeader, first)))
      assertEquals(listOf("- $text", "- $text"), read.operations.joinedTitles())
      // Its parts stay as they are when the rows move.
      val moved = flat.show(titled(text, first = "b", second = "a"))
      assertEquals(listOf("- $text", "- $text"), moved.joinedTitles())
      assertEquals(first.texts(), moved.texts())
      assertEquals(
        first.filterIsInstance<RcTextMerge>().toSet(),
        moved.filterIsInstance<RcTextMerge>().toSet(),
      )
    }
  }

  for ((name, text, shown) in
    listOf(
      Triple("of as many characters as a player puts together", 16_384, 16_384),
      Triple("a character longer than that", 16_385, 16_384),
      Triple("much longer than that", 50_000, 16_384),
    )) {
    test("a text $name is one a player shows") {
      val title = "x".repeat(text)
      assertEquals(title.take(shown), Flat().show(titled(title)).playedTitle())
    }
  }

  test("a text too long for a player is not cut within a character") {
    val title = "x".repeat(16_383) + "😀"
    assertEquals("x".repeat(16_383), Flat().show(titled(title)).playedTitle())
  }

  test("an action whose place is longer than a player puts together is left out") {
    val made = Flat().show(titled("A", first = "k".repeat(16_384)))
    assertEquals(
      listOf("do open" to "order.items[id=b]", "set order.items[id=b].n" to null),
      made.actions(),
    )
  }

  test("a row with a key longer than one text is in a document that can be read") {
    val key = "k".repeat(4_001)
    val made = Flat().show(titled("A", first = key))
    val read = RcDocumentCodec.decode(RcDocumentCodec.encode(RcDocument(testHeader, made)))
    val texts = read.operations.joinedTexts()
    val opened = read.operations.filterIsInstance<RcHostNamedAction>().first()
    val place = (opened.value as RcHostNamedActionValue.TextValue).valueId
    assertEquals("order.items[id=$key]", texts[place])
  }

  val sources = listOf("order", "order.old")
  for ((action, message) in
    listOf(
      ("do open" to RcDataScalar.Text("order.items[id=a]")) to
        RcDataMessage.Action("open", "order", rcDataPath(".items[id=a]")),
      ("do open" to RcDataScalar.Text("order")) to
        RcDataMessage.Action("open", "order", emptyList()),
      ("set order.old.n" to RcDataScalar.Integer(3)) to
        RcDataMessage.Write("order", rcDataPath(".old.n"), RcDataScalar.Integer(3)),
      ("set [\"order.old\"].n" to RcDataScalar.Integer(3)) to
        RcDataMessage.Write("order.old", rcDataPath(".n"), RcDataScalar.Integer(3)),
      ("setb order.done" to RcDataScalar.Integer(1)) to
        RcDataMessage.Write("order", rcDataPath(".done"), RcDataScalar.Boolean(true)),
      ("setb order.done" to RcDataScalar.Text("1")) to null,
      ("open" to RcDataScalar.Text("order")) to null,
      ("do open" to RcDataScalar.Text("orders.n")) to null,
      ("do open" to RcDataScalar.Text("order.items[")) to null,
      ("do open" to RcDataScalar.Integer(1)) to null,
    )) {
    test("the action $action is read as $message") {
      assertEquals(message, rcDataMessage(action.first, action.second, sources))
    }
  }

  for (name in listOf("open", "set shipping", "set order", "do", "do it", "do set order.n")) {
    test("the action \"$name\" keeps its name through a flattened document") {
      val flat = Flat()
      flat.show(TWO)
      val document =
        operations().map { if (it is RcDataHostAction) RcDataHostAction(name, it.refId) else it }
      val (written, place) = flat.design(document) { it }.actions().first()
      assertEquals(
        RcDataMessage.Action(name, "order", rcDataPath(".items[id=a]")),
        rcDataMessage(checkNotNull(written), RcDataScalar.Text(checkNotNull(place)), sources),
      )
    }
  }

  for (path in
    listOf(
      ".",
      ".a.b",
      ".items[3].x",
      ".items[id=a b]",
      """[id="x]y"]""",
      """["odd.name"].@id""",
      ".#3z[#1=7].#2",
      ".row[@id=1]",
    )) {
    test("the path $path is written as it is read") {
      assertEquals(rcDataPath(path), rcDataPath(rcDataPath(path).asText()))
    }
  }

  val odd = listOf("id", "@id", "#1", "3", "a.b", "a]b", "a\"b", "a\\b", "\\", "\"", "a=b", "é ")
  for (name in odd) {
    for (step in listOf(RcDataStep.Field(name), RcDataStep.Attribute(name))) {
      for (path in
        listOf(
          listOf(step),
          listOf(RcDataStep.Field("rows"), RcDataStep.Key(step, name), step),
        )) {
        test("the steps $path are written as they are read") {
          assertEquals(path, rcDataPath(path.asText()))
        }
      }
    }
  }
}
