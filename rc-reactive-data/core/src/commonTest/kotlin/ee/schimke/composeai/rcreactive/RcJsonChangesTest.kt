package ee.schimke.composeai.rcreactive

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcdata.RcDataChange
import ee.schimke.composeai.rcdata.RcDataScalar
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.RcJson
import ee.schimke.composeai.rcdata.rcDataPath
import ee.schimke.composeai.rcdata.with
import kotlin.random.Random
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject

private val KEYS = mapOf(rcDataPath(".talks") to RcDataStep.Field("id"))

private const val BEFORE =
  """{"title":"Today","room":{"name":"A","size":10},"tags":["x","y"],"talks":[
    {"id":"a","n":1,"star":false,"by":{"name":"Ada"}},{"id":"b","n":2,"star":false,"by":null}]}"""

private fun put(path: String, json: String, before: String? = null) =
  RcDataChange.Put(rcDataPath(path), json.encodeToByteArray(), before)

/** As a document reads it, to which a null is a missing value. */
private fun JsonElement.read(): JsonElement =
  when (this) {
    is JsonObject -> JsonObject(filterValues { it !is JsonNull }.mapValues { it.value.read() })
    is JsonArray -> JsonArray(map { it.read() })
    else -> this
  }

/** The changes from [before] to [after], once they are seen to lead there. */
private fun changes(before: JsonElement, after: JsonElement): List<RcDataChange> {
  val changes = rcJsonChanges(before, after, KEYS)
  val made = RcJson.parse(before.toString()).with(changes, RcJson).encode().decodeToString()
  assertEquals(after.read(), Json.parseToJsonElement(made).read())
  return changes
}

val RcJsonChangesTest by testSuite {
  for ((name, edit, expected) in
    listOf(
      Triple("nothing", "" to "", emptyList()),
      Triple("a field", "Today" to "Now", listOf(put(".title", "\"Now\""))),
      Triple(
        "a field of an object",
        "\"size\":10" to "\"size\":20",
        listOf(put(".room.size", "20")),
      ),
      Triple("a field that is gone", "\"title\":\"Today\"," to "", listOf(put(".title", "null"))),
      Triple(
        "an object that is a scalar now",
        """{"name":"A","size":10}""" to "7",
        listOf(put(".room", "7")),
      ),
      Triple("a list without a key", "\"y\"" to "\"z\"", listOf(put(".tags", """["x","z"]"""))),
      Triple(
        "a scalar in a row",
        "\"n\":2" to "\"n\":3",
        listOf(RcDataChange.Set(rcDataPath(".talks[id=b].n"), RcDataScalar.Integer(3))),
      ),
      Triple(
        "an object in a row",
        "Ada" to "Bob",
        listOf(put(".talks[id=a]", """{"id":"a","n":1,"star":false,"by":{"name":"Bob"}}""")),
      ),
      Triple(
        "a number in a row that no scalar holds",
        "\"n\":2" to "\"n\":5000000000",
        listOf(put(".talks[id=b]", """{"id":"b","n":5000000000,"star":false,"by":null}""")),
      ),
      Triple(
        "a new row",
        "\"talks\":[" to """"talks":[{"id":"c"},""",
        listOf(put(".talks[id=c]", """{"id":"c"}""", before = "a")),
      ),
    )) {
    test("$name: only what changed") {
      val after = BEFORE.replace(edit.first.ifEmpty { "\u0000" }, edit.second)
      assertEquals(
        expected,
        changes(Json.parseToJsonElement(BEFORE), Json.parseToJsonElement(after)),
      )
    }
  }

  for ((name, row) in
    listOf(
      "with the key of another" to """{"id":"a"}""",
      "with no key" to """{"n":1}""",
      "that is no object" to "3",
    )) {
    val fine = """{"talks":[{"id":"a","n":1}]}"""
    val broken = """{"talks":[{"id":"a","n":2},$row]}"""
    for ((had, before, after) in
      listOf(Triple("gets", fine, broken), Triple("loses", broken, fine))) {
      test("a list that $had an element $name is put whole") {
        val changes = changes(Json.parseToJsonElement(before), Json.parseToJsonElement(after))
        val change = assertIs<RcDataChange.Put>(changes.single())
        assertEquals(rcDataPath(".talks"), change.path)
      }
    }
  }

  for (seed in 0 until 20) {
    test("any value becomes any other: $seed") {
      val random = Random(seed)
      fun value(): JsonElement {
        fun any() = listOf("null", "1", "2.5", "true", "\"s\"", "[1]", """{"x":1}""").random(random)
        val rows =
          ('a'..'h').shuffled(random).take(random.nextInt(8)).joinToString {
            """{"id":"$it","n":${any()},"m":${any()}}"""
          }
        val fields = listOf("p", "q", "r").filter { random.nextBoolean() }
        return Json.parseToJsonElement(
          "{${fields.joinToString("") { "\"$it\":${any()}," }}\"talks\":[$rows]}",
        )
      }
      var last = value()
      repeat(50) {
        val next = value()
        changes(last, next)
        last = next
      }
    }
  }
}
