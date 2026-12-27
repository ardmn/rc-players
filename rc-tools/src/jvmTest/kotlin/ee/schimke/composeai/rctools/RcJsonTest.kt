package ee.schimke.composeai.rctools

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonPrimitive

private val JSON_TOOLS = listOf(JSON2RC, RC2JSON)

private fun FakeIo.json(tool: String, vararg arguments: String): Int =
  run(tool, arguments.toList(), this, JSON_TOOLS)

/** The operations that AndroidX's parser makes of [json], as `rccat -q` prints them. */
private fun operations(json: String): List<String> {
  val io = FakeIo("card.json" to json.encodeToByteArray())
  assertEquals(0, io.json("json2rc", "card.json"), io.errors.value)
  return ok("rccat", "-q", input = io.output).lines.map(String::trim)
}

private fun problem(json: String): String {
  val io = FakeIo("card.json" to json.encodeToByteArray())
  assertEquals(2, io.json("json2rc", "card.json"))
  assertEquals(0, io.output.size)
  return io.errors.value
}

private fun JsonElement.everyObject(): List<JsonObject> =
  when (this) {
    is JsonObject -> listOf(this) + values.flatMap { it.everyObject() }
    is JsonArray -> flatMap { it.everyObject() }
    else -> emptyList()
  }

private fun JsonElement.ofType(type: String): List<JsonObject> =
  everyObject().filter { it["type"]?.jsonPrimitive?.content == type }

private fun json(document: ByteArray): JsonElement {
  val io = FakeIo("card.rc" to document)
  assertEquals(0, io.json("rc2json", "card.rc"), io.errors.value)
  return Json.parseToJsonElement(io.output.decodeToString())
}

val RcJsonTest by testSuite {
  test("json2rc makes the document that AndroidX's parser does") {
    val lines =
      operations(
        """
        { "header": { "width": 300, "height": 100 },
          "resources": { "colors": { "sky": "#4FC3F7" } },
          "root": { "box": { "modifiers": [ { "background": "@colors.sky" } ],
                             "children": [ { "text": { "value": "Hello", "fontSize": 40 } } ] } } }
        """,
      )
    assertContains(lines.first(), "width=300 height=100")
    assertEquals(1, lines.count { "text=\"Hello\"" in it })
    assertEquals(1, lines.count { it.startsWith("TextLayout") && "fontSize=40" in it })
    assertEquals(1, lines.count { it.startsWith("BackgroundModifier flags=2 colorId=42") })
  }

  test("a variable can use the ones written before it, whatever their names") {
    val names = listOf("zeta", "b", "omega", "a", "x9", "mid", "c")
    val variables =
      names.withIndex().joinToString { (i, name) ->
        "\"$name\": " + if (i == 0) "1" else "\"@${names[i - 1]} + $i\""
      }
    val lines = operations("""{"resources":{"variables":{$variables}},"root":{"box":{}}}""")
    assertEquals(names.size - 1, lines.count { it.startsWith("FloatExpression") })
  }

  test("a bitmap's file is found beside the JSON, and one that is missing is an error") {
    val png =
      "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
    val inline = """{"resources":{"bitmaps":{"dot":{"data":"$png"}}},"root":{"box":{}}}"""
    assertEquals(1, operations(inline).count { it.startsWith("BitmapData") })
    assertContains(
      problem(inline.replace(""""data":"$png"""", """"file":"none.png"""")),
      "none.png",
    )
  }

  test("a mistake is reported with where it is") {
    assertContains(
      problem("""{"root":{"column":{"children":[{"box":{}},{"bix":{}}]}}}"""),
      "card.json: Parsing error at ContextPath: root -> children[1]: " +
        "Reason: Unknown component type: bix",
    )
  }

  test("what is no JSON is reported as that") {
    assertContains(problem("""{"root":"""), "json2rc: card.json: ")
  }

  test("rc2json has the header's size, texts, and an expression's parts") {
    val io =
      FakeIo(
        "in.json" to
          """{"header":{"width":300,"height":100},"resources":{"variables":{"a":2,"b":"@a * 3"}},
             "root":{"text":{"value":"Hello"}}}"""
            .encodeToByteArray(),
      )
    assertEquals(0, io.json("json2rc", "in.json"), io.errors.value)
    val document = json(io.output) as JsonObject
    assertEquals("300", document["width"]?.jsonPrimitive?.content)
    assertEquals("Hello", document.ofType("TextData").single()["text"]?.jsonPrimitive?.content)
    assertEquals(
      """[{"type":"Variable","id":42},{"type":"Value","value":3.0},""" +
        """{"type":"Instruction","instruction":"*"}]""",
      document.ofType("FloatExpression").single()["srcValues"].toString(),
    )
  }

  test("rc2json has what a tap does, which AndroidX's own JSON leaves out") {
    val click =
      document(
        """{"op":"RootLayout","componentId":1}""",
        """{"op":"BoxLayout","componentId":2,"animationId":-1,""" +
          """"horizontalPositioning":1,"verticalPositioning":4}""",
        """{"op":"ClickModifier"}""",
        """{"op":"ValueIntegerChangeAction","targetValueId":50,"value":3}""",
        """{"op":"ContainerEnd"}""",
        """{"op":"ContainerEnd"}""",
        """{"op":"ContainerEnd"}""",
      )
    val tap = json(click).ofType("ClickModifierOperation").single()
    assertEquals(1, tap.ofType("ValueIntegerChangeActionOperation").size)
  }

  test("-c puts each document on a line of its own") {
    val io = FakeIo("a.rc" to CARD, "b.rc" to CARD)
    assertEquals(0, io.json("rc2json", "-c", "a.rc", "b.rc"), io.errors.value)
    assertEquals(2, io.output.decodeToString().trim().lines().size)
  }
}
