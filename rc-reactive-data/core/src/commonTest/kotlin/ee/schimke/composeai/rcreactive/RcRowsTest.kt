package ee.schimke.composeai.rcreactive

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcdata.RcDataChange
import ee.schimke.composeai.rcdata.RcDataMessage
import ee.schimke.composeai.rcdata.RcDataRevision
import ee.schimke.composeai.rcdata.RcDataScalar
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.RcJson
import ee.schimke.composeai.rcdata.rcDataPath
import ee.schimke.composeai.rcdata.with
import kotlin.random.Random
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

private val LIST = rcDataPath(".rows")
private val ID = RcDataStep.Field("id")
private val N = RcDataStep.Field("n")

private fun row(key: String, n: Int, fields: Boolean = true) =
  RcRow(
    key,
    """{"id":"$key","n":$n}""".encodeToByteArray(),
    if (fields) mapOf(N to RcDataScalar.Integer(n)) else null,
  )

/** A row that says no more than its number as a field, though it has [inner] too. */
private fun nested(n: Int, inner: String) =
  RcRow(
    "a",
    """{"id":"a","n":$n,"more":{"x":"$inner"}}""".encodeToByteArray(),
    mapOf(N to RcDataScalar.Integer(n)),
  )

private fun rows(vararg rows: Pair<String, Int>) = rows.map { (key, n) -> row(key, n) }

private fun value(rows: List<RcRow>) =
  RcJson.parse("""{"rows":[${rows.joinToString(",") { it.bytes.decodeToString() }}]}""")

private fun at(key: String) = LIST + RcDataStep.Key(ID, key)

/** The changes from [before] to [after], once they are seen to lead there. */
private fun changes(before: List<RcRow>, after: List<RcRow>): List<RcDataChange> {
  val changes = rcRowChanges(LIST, ID, before, after, RcJson)
  assertEquals(
    value(after).encode().decodeToString(),
    value(before).with(changes, RcJson).encode().decodeToString(),
  )
  return changes
}

val RcRowsTest by testSuite {
  val abc = rows("a" to 1, "b" to 2, "c" to 3)
  for ((name, after, expected) in
    listOf(
      Triple("the same rows", rows("a" to 1, "b" to 2, "c" to 3), emptyList()),
      Triple(
        "one field",
        rows("a" to 1, "b" to 9, "c" to 3),
        listOf(RcDataChange.Set(at("b") + N, RcDataScalar.Integer(9))),
      ),
      Triple(
        "the first to the end",
        rows("b" to 2, "c" to 3, "a" to 1),
        listOf(RcDataChange.Move(at("a"))),
      ),
      Triple(
        "the last to the front",
        rows("c" to 3, "a" to 1, "b" to 2),
        listOf(RcDataChange.Move(at("c"), "a")),
      ),
      Triple("one gone", rows("a" to 1, "c" to 3), listOf(RcDataChange.Remove(at("b")))),
      Triple(
        "one new",
        rows("a" to 1, "x" to 5, "b" to 2, "c" to 3),
        listOf(RcDataChange.Put(at("x"), row("x", 5).bytes, "b")),
      ),
      Triple("none left", emptyList(), listOf("a", "b", "c").map { RcDataChange.Remove(at(it)) }),
    )) {
    test("$name: only what changed") { assertEquals(expected, changes(abc, after)) }
  }

  test("a row that says nothing of its fields is put again whole") {
    val after = listOf(row("a", 1), row("b", 9, fields = false), row("c", 3))
    assertEquals(listOf(RcDataChange.Put(at("b"), after[1].bytes)), changes(abc, after))
  }

  for ((name, n) in listOf("alone" to 1, "with a field" to 2)) {
    test("a change outside the fields, $name, puts the row again whole") {
      val after = listOf(nested(n, "new"))
      assertEquals(
        listOf<RcDataChange>(RcDataChange.Put(at("a"), after[0].bytes)),
        changes(listOf(nested(1, "old")), after),
      )
    }
  }

  for (seed in 0 until 20) {
    test("any rows become any others, with as few moves as can be: $seed") {
      val random = Random(seed)
      var rows = emptyList<RcRow>()
      repeat(60) {
        val kept = rows.filter { random.nextInt(8) > 0 }
        val changed = kept.map { if (random.nextInt(4) == 0) row(it.key, random.nextInt()) else it }
        val new = List(random.nextInt(3)) { row("${random.nextInt()}", 0, random.nextBoolean()) }
        val all = (changed + new).toMutableList()
        repeat(random.nextInt(4)) {
          if (all.isNotEmpty())
            all.add(random.nextInt(all.size), all.removeAt(random.nextInt(all.size)))
        }
        val moves = changes(rows, all).count { it is RcDataChange.Move }
        val order =
          rows.map { it.key }.let { keys -> all.map { keys.indexOf(it.key) } }.filter { it >= 0 }
        assertEquals(order.size - longestRun(order), moves)
        rows = all
      }
    }
  }

  test("two rows with one key are refused") {
    assertFailsWith<IllegalArgumentException> { rcRowChanges(LIST, ID, abc, abc + abc[0], RcJson) }
    assertFailsWith<IllegalArgumentException> { rcRowChanges(LIST, ID, abc + abc[0], abc, RcJson) }
  }

  val said = RcDataMessage.Action("vote", "rows", at("a"))
  for (request in listOf(RcReactiveRequest.Hello(-7), RcReactiveRequest.Mutate(5, 3, said))) {
    test("$request reads back, and nothing else does") {
      assertEquals(request, RcReactiveRequest.decode(request.encode()))
      assertFailsWith<IllegalArgumentException> { RcReactiveRequest.decode(request.encode() + 0) }
    }
  }

  for (reply in
    listOf(
      RcReactiveReply.Status(true),
      RcReactiveReply.Taken(5, null),
      RcReactiveReply.Taken(6, RcDataRevision(-1, 7)),
      RcReactiveReply.Answer(5, "Closed", null),
      RcReactiveReply.Answer(6, null, RcDataRevision(-1, 8)),
    )) {
    test("$reply reads back, and nothing else does") {
      assertEquals(reply, RcReactiveReply.decode(reply.encode()))
      assertFailsWith<IllegalArgumentException> { RcReactiveReply.decode(reply.encode() + 0) }
    }
  }
}

/** The length of the longest run of [order] that only goes up, the slow way. */
private fun longestRun(order: List<Int>): Int {
  val lengths = IntArray(order.size)
  for (i in order.indices) {
    lengths[i] = 1 + ((0 until i).filter { order[it] < order[i] }.maxOfOrNull { lengths[it] } ?: 0)
  }
  return lengths.maxOrNull() ?: 0
}
