package ee.schimke.composeai.rctools

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertContains
import kotlin.test.assertEquals

/** The status and what was printed, for two documents of a size of their own. */
private fun ask(vararg arguments: String): Pair<Int, String> {
  val io = files()
  val status = run("rcq", arguments.toList(), io, listOf(RCQ))
  return status to io.output.decodeToString() + io.errors.value
}

private fun files() =
  FakeIo("card.rc" to CARD, "size.jq" to "[.width, .height] # both\n".encodeToByteArray())

val RcQTest by testSuite {
  val texts = ".. | objects | select(.type == \"TextData\").text"
  for ((arguments, printed) in
    listOf(
      listOf("-r", texts) to "Hello\nWorld, hello\n",
      listOf("-c", "[$texts]") to "[\"Hello\",\"World, hello\"]\n",
      listOf("-j", texts) to "HelloWorld, hello",
      listOf(".nothing, {b: 1.0, a: []}") to "null\n{\n  \"b\": 1,\n  \"a\": []\n}\n",
      listOf("-cS", "{b: 1, a: 2}") to "{\"a\":2,\"b\":1}\n",
      listOf("-r", "input_filename") to "card.rc\n",
      listOf("-s", "length") to "1\n",
      listOf("-sr", "input_filename") to "card.rc\n",
      listOf("--arg", "x", "a b", "--argjson", "y", "[1]", "-c", "[\$x, \$y]") to "[\"a b\",[1]]\n",
      listOf("-c", "[1e300 * 10, 0.5, 1e20, 5, (7.9 | trunc)]") to "[1e+301,0.5,1e+20,5,7]\n",
      listOf("label \$out | (1, 2) | ., break \$out") to "1\n",
    )) {
    test("rcq ${arguments.joinToString(" ")}") {
      assertEquals(0 to printed, ask(*arguments.toTypedArray(), "card.rc"))
    }
  }

  test("the filter can be a file, with comments") {
    val (status, printed) = ask("-c", "-f", "size.jq", "card.rc", "card.rc")
    assertEquals(0 to 2, status to printed.lines().filter { it.startsWith("[") }.size)
  }

  for ((filter, expected) in listOf("null" to 1, "false" to 1, "0" to 0, "empty" to 4)) {
    test("-e says what came of $filter") {
      assertEquals(expected, ask("-e", filter, "card.rc").first)
      assertEquals(0, ask(filter, "card.rc").first)
    }
  }

  test("a mistake is told of, in the filter as it was written") {
    val (status, message) = ask(".a |", "card.rc")
    assertEquals(2, status)
    assertContains(message, ".a |")
    assertEquals(false, "def round" in message)
    assertEquals(5, ask(".width | keys", "card.rc").first)
    assertEquals(2, ask("--argjson", "x", "{", ".", "card.rc").first)
    assertEquals(2, ask("--arg", "x").first)
    assertEquals(2, ask().first)
  }
}
