package ee.schimke.composeai.rcdata

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull

/** The same list in each format: rows with an id and votes, and one part no change touches. */
private class Votes(
  val format: RcDataFormat,
  val list: List<RcDataStep>,
  val id: RcDataStep,
  val votes: RcDataStep,
  val row: (id: String, votes: Int) -> ByteArray,
  val whole: (List<ByteArray>) -> ByteArray,
)

/** A row that says nothing of votes. */
private fun Votes.without(key: String) =
  when (format) {
    RcJson -> """{"id":"$key","votes":null}""".encodeToByteArray()
    RcXml -> """<row id="$key"></row>""".encodeToByteArray()
    else -> byteArrayOf(0x0a, key.length.toByte()) + key.encodeToByteArray()
  }

private fun Votes.at(key: String) = list + RcDataStep.Key(id, key)

private fun Votes.value(vararg rows: Pair<String, Int>) =
  format.parse(whole(rows.map { (id, votes) -> row(id, votes) }))

private fun Votes.read(node: RcDataNode): List<Pair<String, Int>> =
  node.get(list)?.elements.orEmpty().map {
    (it.read(listOf(id), RcDataType.Text) as RcDataScalar.Text).value to
      (it.read(listOf(votes), RcDataType.Integer) as RcDataScalar.Integer).value
  }

private val formats =
  listOf(
    Votes(
      RcJson,
      rcDataPath(".rows"),
      RcDataStep.Field("id"),
      RcDataStep.Field("votes"),
      { id, votes -> """{"id":"$id","votes":$votes}""".encodeToByteArray() },
      { rows ->
        """{"other":1,"rows":[${rows.joinToString(",") { it.decodeToString() }}]}"""
          .encodeToByteArray()
      },
    ),
    Votes(
      RcXml,
      rcDataPath(".row"),
      RcDataStep.Attribute("id"),
      RcDataStep.Field("votes"),
      { id, votes -> """<row id="$id"><votes>$votes</votes></row>""".encodeToByteArray() },
      { rows ->
        "<all><other/>${rows.joinToString("") { it.decodeToString() }}</all>".encodeToByteArray()
      },
    ),
    Votes(
      RcProtobuf,
      rcDataPath(".#2"),
      RcDataStep.Number(1),
      RcDataStep.Number(2),
      { id, votes ->
        byteArrayOf(0x0a, id.length.toByte()) +
          id.encodeToByteArray() +
          byteArrayOf(0x10, votes.toByte())
      },
      { rows ->
        rows.fold(byteArrayOf(0x08, 1)) { all, row ->
          all + byteArrayOf(0x12, row.size.toByte()) + row
        }
      },
    ),
  )

/** Three rows in the format of [case], with [changes] made to them. */
private fun changed(case: Votes, vararg changes: RcDataChange) =
  case.value("a" to 1, "b" to 2, "c" to 3).with(changes.toList(), case.format)

val RcDataUpdateTest by testSuite {
  for (case in formats) {
    testSuite(case.format.id) {
      test("a scalar is set in the row with the key") {
        val after =
          changed(case, RcDataChange.Set(case.at("b") + case.votes, RcDataScalar.Integer(9)))
        assertEquals(listOf("a" to 1, "b" to 9, "c" to 3), case.read(after))
        assertContentEquals(case.value("a" to 1, "b" to 9, "c" to 3).encode(), after.encode())
      }

      test("a row that is there is replaced, and another is put before one or at the end") {
        val after =
          changed(
            case,
            RcDataChange.Put(case.at("a"), case.row("a", 7)),
            RcDataChange.Put(case.at("d"), case.row("d", 4), before = "b"),
            RcDataChange.Put(case.at("e"), case.row("e", 5)),
          )
        assertEquals(listOf("a" to 7, "d" to 4, "b" to 2, "c" to 3, "e" to 5), case.read(after))
      }

      test("a row takes all that another has, and none is added where there is no row") {
        val value = case.value("a" to 1, "b" to 2)
        val a = value.get(case.list + RcDataStep.Index(0))!!.encode()
        assertEquals(
          listOf("a" to 1, "a" to 1),
          value.withPart(RcDataChange.Put(case.list + RcDataStep.Index(1), a))?.let(case::read),
        )
        assertNull(value.withPart(RcDataChange.Put(case.list + RcDataStep.Index(2), a)))
        assertNull(value.withPart(RcDataChange.Put(case.at("c"), case.row("c", 3))))
      }

      test("a field takes what another value has there, or nothing") {
        val value = case.value("a" to 1, "b" to 2)
        val votes = case.at("a") + case.votes
        val other = case.value("a" to 7, "b" to 8)
        assertEquals(listOf("a" to 7, "b" to 2), case.read(value.withPartOf(other, votes)))
        val without = case.format.parse(case.whole(listOf(case.without("a"))))
        assertNull(value.withPartOf(without, votes).read(votes, RcDataType.Integer))
        assertEquals(2, case.read(value.withPartOf(without, case.at("b") + case.votes))[1].second)
      }

      test("a row is moved before one, or to the end") {
        assertEquals(
          listOf("c" to 3, "b" to 2, "a" to 1),
          case.read(
            changed(case, RcDataChange.Move(case.at("c"), "a"), RcDataChange.Move(case.at("a"))),
          ),
        )
      }

      test("a row moved before itself stays where it is") {
        assertEquals(
          listOf("a" to 1, "b" to 2, "c" to 3),
          case.read(changed(case, RcDataChange.Move(case.at("b"), "b"))),
        )
      }

      test("a row is removed, and the last one too") {
        assertEquals(
          listOf("a" to 1, "c" to 3),
          case.read(changed(case, RcDataChange.Remove(case.at("b")))),
        )
        val none =
          changed(
            case,
            *listOf("a", "b", "c").map { RcDataChange.Remove(case.at(it)) }.toTypedArray(),
          )
        assertEquals(emptyList(), case.read(none))
        val again = none.with(listOf(RcDataChange.Put(case.at("z"), case.row("z", 1))), case.format)
        assertEquals(listOf("z" to 1), case.read(again))
      }

      for ((name, change) in
        listOf(
          "a move of a row that is not there" to RcDataChange.Move(case.at("x")),
          "a move before one that is not there" to RcDataChange.Move(case.at("a"), "x"),
          "a removal of one that is not there" to RcDataChange.Remove(case.at("x")),
          "a row under another's key" to RcDataChange.Put(case.at("a"), case.row("b", 1)),
          "a removal of the whole value" to RcDataChange.Remove(emptyList()),
        )) {
        test("$name is refused") { assertFailsWith<RcDataException> { changed(case, change) } }
      }

      test("a player that takes each update, or all it missed at once, has the feed's value") {
        var feed = RcDataFeed("votes", case.format, case.value("a" to 1, "b" to 2))
        val start = checkNotNull(feed.since(null))
        val updates =
          listOf(
              RcDataChange.Set(case.at("a") + case.votes, RcDataScalar.Integer(5)),
              RcDataChange.Move(case.at("b"), "a"),
              RcDataChange.Put(case.at("c"), case.row("c", 3), before = "a"),
            )
            .map { change ->
              val before = feed.revision
              feed = feed.changed(change)
              checkNotNull(feed.since(before))
            }
        val value = case.format.parse((start.changes.single() as RcDataChange.Put).bytes)
        val each = updates.fold(value) { node, it -> node.with(it.changes, case.format) }
        assertContentEquals(feed.value.encode(), each.encode())
        val missed = checkNotNull(feed.since(start.to))
        assertEquals(0, missed.from)
        assertContentEquals(feed.value.encode(), value.with(missed.changes, case.format).encode())
      }
    }
  }

  for (case in formats.filter { it.format != RcProtobuf }) {
    for (rows in listOf(emptyList(), listOf("z" to 1), listOf("y" to 8, "z" to 9))) {
      test("${case.format.id}: a list is replaced whole by its own bytes, with ${rows.size} rows") {
        val list = case.value(*rows.toTypedArray()).get(case.list)?.encode() ?: byteArrayOf()
        val after =
          case
            .value("a" to 1, "b" to 2)
            .with(listOf(RcDataChange.Put(case.list, list)), case.format)
        assertEquals(rows, case.read(after))
      }
    }
  }

  test("protobuf: a repeated field is not replaced whole, which its bytes can't say") {
    val case = formats.first { it.format == RcProtobuf }
    val list = checkNotNull(case.value("y" to 8, "z" to 9).get(case.list)).encode()
    assertFailsWith<RcDataException> {
      case.value("a" to 1, "b" to 2).with(listOf(RcDataChange.Put(case.list, list)), case.format)
    }
  }

  for ((name, attribute) in listOf("that is there" to "id", "that is new" to "note")) {
    test("xml: an attribute $name is replaced by another's own bytes") {
      val case = formats.first { it.format == RcXml }
      val from = RcXml.parse("""<row id="a &amp; &quot;b&quot; é"/>""".encodeToByteArray())
      val bytes = checkNotNull(from.get(rcDataPath(".@id"))).encode()
      val path = case.at("a") + RcDataStep.Attribute(attribute)
      val after =
        case.value("a" to 1, "b" to 2).with(listOf(RcDataChange.Put(path, bytes)), case.format)
      val row = case.list + RcDataStep.Index(0) + RcDataStep.Attribute(attribute)
      val read = RcXml.parse(after.encode()).read(row, RcDataType.Text)
      assertEquals(RcDataScalar.Text("a & \"b\" é"), read)
    }
  }

  test("xml: elements of another name are refused") {
    val case = formats.first { it.format == RcXml }
    val bytes = "<row/><other/>".encodeToByteArray()
    assertFailsWith<RcDataException> {
      case.value("a" to 1).with(listOf(RcDataChange.Put(case.list, bytes)), case.format)
    }
  }

  test("an update reads back as it was written") {
    val path = rcDataPath(".rows[id=a].votes")
    val update =
      RcDataUpdate(
        "votes",
        "json",
        RcDataRevision(-5, 12),
        11,
        listOf(
          RcDataChange.Set(path, RcDataScalar.Integer(-3)),
          RcDataChange.Set(path, RcDataScalar.Float(1.5f)),
          RcDataChange.Set(path, RcDataScalar.Text("é")),
          RcDataChange.Set(path, RcDataScalar.Boolean(true)),
          RcDataChange.Put(path, byteArrayOf(1, 2), "b"),
          RcDataChange.Put(emptyList(), byteArrayOf()),
          RcDataChange.Move(path, "b"),
          RcDataChange.Move(path),
          RcDataChange.Remove(path),
        ),
      )
    assertEquals(update, RcDataUpdate.decode(update.encode()))
    val whole = update.copy(from = null)
    assertEquals(whole, RcDataUpdate.decode(whole.encode()))
    assertFailsWith<IllegalArgumentException> {
      RcDataUpdate.decode(update.encode().dropLast(1).toByteArray())
    }
    assertFailsWith<IllegalArgumentException> { RcDataUpdate.decode(update.encode() + 0) }
  }

  val long = "é".repeat(5_000)
  for ((name, change) in
    listOf(
      "text" to RcDataChange.Set(rcDataPath(".note"), RcDataScalar.Text(long)),
      "a row's key" to RcDataChange.Remove(formats.first().at(long)),
      "the key of the row after" to RcDataChange.Move(formats.first().at("a"), long),
    )) {
    test("a change with $name longer than a document's texts reads back") {
      val update = RcDataUpdate("votes", "json", RcDataRevision(1, 2), 1, listOf(change))
      assertEquals(update, RcDataUpdate.decode(update.encode()))
    }
  }

  test("what a player does with an update follows from the revision it holds") {
    val step = RcDataUpdate("votes", "json", RcDataRevision(1, 5), 4, emptyList())
    assertEquals(RcDataUpdateResult.Applied, step.against(RcDataRevision(1, 4)))
    assertEquals(RcDataUpdateResult.AlreadyHeld, step.against(RcDataRevision(1, 5)))
    assertEquals(RcDataUpdateResult.AlreadyHeld, step.against(RcDataRevision(1, 6)))
    assertEquals(RcDataUpdateResult.Missing, step.against(RcDataRevision(1, 3)))
    assertEquals(RcDataUpdateResult.Missing, step.against(RcDataRevision(2, 4)))
    assertEquals(RcDataUpdateResult.Missing, step.against(null))
    val whole = step.copy(from = null)
    assertEquals(RcDataUpdateResult.Applied, whole.against(null))
    assertEquals(RcDataUpdateResult.Applied, whole.against(RcDataRevision(2, 9)))
    assertEquals(RcDataUpdateResult.AlreadyHeld, whole.against(RcDataRevision(1, 5)))
  }

  test("a feed sends the whole value to a player whose changes it no longer has") {
    val json = formats.first()
    var feed = RcDataFeed("votes", RcJson, json.value("a" to 1), keep = 2)
    val start = feed.revision
    repeat(3) {
      feed = feed.changed(RcDataChange.Set(json.at("a") + json.votes, RcDataScalar.Integer(it)))
    }
    assertNull(feed.since(start)?.from)
    assertEquals(1, feed.since(start.copy(revision = 1))?.from)
    assertNull(feed.since(feed.revision))
    assertNull(feed.since(RcDataRevision(start.feed + 1, 2))?.from)
  }

  test("a feed sends the whole value in place of more changes than a player reads at once") {
    val json = formats.first()
    val change = RcDataChange.Set(json.at("a") + json.votes, RcDataScalar.Integer(5))
    val start = RcDataFeed("votes", RcJson, json.value("a" to 1))
    val half = List(50_000) { change }
    val full = start.changed(half).changed(half)
    assertEquals(start.revision.revision, full.since(start.revision)?.from)
    val over = checkNotNull(full.changed(change).since(start.revision))
    assertNull(over.from)
    assertEquals(over, RcDataUpdate.decode(over.encode()))
  }

  for ((name, message) in
    listOf(
      "the revisions it holds" to
        RcDataMessage.Held(mapOf("a" to RcDataRevision(-1, 2), "b" to RcDataRevision(3, 4))),
      "that it holds nothing" to RcDataMessage.Held(emptyMap()),
      "a write" to
        RcDataMessage.Write("votes", rcDataPath(".rows[id=a].votes"), RcDataScalar.Boolean(true)),
      "an action" to RcDataMessage.Action("open", "votes", emptyList()),
    )) {
    test("what a player says reads back as it was written: $name") {
      assertEquals(message, RcDataMessage.decode(message.encode()))
      assertFailsWith<IllegalArgumentException> { RcDataMessage.decode(message.encode() + 0) }
    }
  }

  testSuite("an object or a list in place of another") {
    fun protobuf(vararg message: Int) = ByteArray(message.size) { message[it].toByte() }

    class Case(
      val name: String,
      val format: RcDataFormat,
      val value: ByteArray,
      val from: String,
      val to: String,
      val expected: ByteArray?,
    )
    for (case in
      listOf(
        Case(
          "a JSON object",
          RcJson,
          """{"a":{"n":1},"b":{"n":2,"m":3}}""".encodeToByteArray(),
          ".a",
          ".b",
          """{"a":{"n":1},"b":{"n":1}}""".encodeToByteArray(),
        ),
        Case(
          "a JSON object where there was none",
          RcJson,
          """{"a":{"n":1}}""".encodeToByteArray(),
          ".a",
          ".b",
          """{"a":{"n":1},"b":{"n":1}}""".encodeToByteArray(),
        ),
        Case(
          "a JSON list",
          RcJson,
          """{"a":[1,2],"b":[]}""".encodeToByteArray(),
          ".a",
          ".b",
          """{"a":[1,2],"b":[1,2]}""".encodeToByteArray(),
        ),
        Case(
          "a protobuf message",
          RcProtobuf,
          protobuf(0x0a, 2, 0x08, 1, 0x12, 2, 0x08, 2),
          ".#1",
          ".#2",
          protobuf(0x0a, 2, 0x08, 1, 0x12, 2, 0x08, 1),
        ),
        Case(
          "an XML element of the same name",
          RcXml,
          "<all><a><p>1</p></a><b><p>2</p></b></all>".encodeToByteArray(),
          ".a.p",
          ".b.p",
          "<all><a><p>1</p></a><b><p>1</p></b></all>".encodeToByteArray(),
        ),
        Case(
          "an XML element of another name, which is refused",
          RcXml,
          "<all><a>1</a><b>2</b></all>".encodeToByteArray(),
          ".a",
          ".b",
          null,
        ),
      )) {
      test(case.name) {
        val value = case.format.parse(case.value)
        val from = value.get(rcDataPath(case.from))!!.encode()
        val after = value.withPart(RcDataChange.Put(rcDataPath(case.to), from))
        assertEquals(
          case.expected?.let { case.format.parse(it).encode().toList() },
          after?.encode()?.toList(),
        )
      }
    }
  }
}
