package ee.schimke.composeai.rctools

import com.fasterxml.jackson.databind.JsonNode
import com.fasterxml.jackson.databind.ObjectMapper
import com.fasterxml.jackson.databind.node.ArrayNode
import com.fasterxml.jackson.databind.node.NullNode
import com.fasterxml.jackson.databind.node.ObjectNode
import com.fasterxml.jackson.databind.node.TextNode
import kotlin.math.absoluteValue
import kotlin.math.truncate
import kotlin.system.exitProcess
import net.thisptr.jackson.jq.BuiltinFunctionLoader
import net.thisptr.jackson.jq.Function
import net.thisptr.jackson.jq.JsonQuery
import net.thisptr.jackson.jq.Output
import net.thisptr.jackson.jq.Scope
import net.thisptr.jackson.jq.Versions
import net.thisptr.jackson.jq.exception.JsonQueryException

/*
 * A document as `rc2json` prints it, and jackson-jq, which is jq 1.7 for a JVM, to ask of it. So
 * neither the JSON nor the language is one of ours.
 */

internal val RCQ =
  Tool(
    "rcq",
    "jq",
    "ask a document what jq can ask of JSON",
    """
    usage: rcq [-cejrsS] [--arg NAME VALUE]… [--argjson NAME JSON]… FILTER [FILE…]
           rcq [-cejrsS] [--arg NAME VALUE]… [--argjson NAME JSON]… -f PROGRAM [FILE…]

      -r  write a text as it is, without quotes     -c  compact: each result on a line
      -j  as -r, with nothing between them          -S  the keys of each object in order
      -s  all the documents as one array            -f  read the filter from the file PROGRAM
      -e  the status is 1 when the last result is false or null, and 4 when there is none

    The filter is jq's, on the JSON that rc2json prints: AndroidX's own of each operation, with
    what a container holds in its list. input_filename is the document's.

      rcq -r '.. | objects | select(.type == "TextData").text' card.rc
      rcq -r '[input_filename, .width, .height] | @tsv' *.rc

    It is for reading: to change a document use rcsed or rcawk. What it says on standard error is
    what rc2json --help tells of. Of jq's language it has no dates, input, halt, ${'$'}ENV or
    destructuring with ?//; for those, or many questions of one document: rc2json card.rc | jq.
    """,
  ) { args ->
    val variables = LinkedHashMap<String, JsonNode>()
    val options = Options.parse("cejrsSf:", withoutVariables(args, variables))
    val source = options['f']?.let { input(it).decodeToString() }
    val filter = source ?: options.operands.firstOrNull() ?: fail("what is the question? A filter")
    val paths = options.operands.drop(if (source == null) 1 else 0).ifEmpty { listOf("-") }
    val query =
      try {
        // On its own first, so that a mistake is shown in it and not in what is put before it.
        JsonQuery.compile(filter, Versions.JQ_1_7)
        JsonQuery.compile("$PRELUDE($filter\n)", Versions.JQ_1_7)
      } catch (e: JsonQueryException) {
        fail("not a filter: ${e.message?.trim()?.replace(Regex("\\s*\\n\\s*"), " ")}")
      }

    val raw = 'r' in options || 'j' in options
    var last: JsonNode? = null
    var failed = false
    fun ask(name: String, document: JsonNode) {
      val scope = Scope.newChildScope(BUILTINS)
      variables.forEach(scope::setValue)
      scope.addFunction(
        "input_filename",
        0,
        Function { _, _, _, _, output, _ ->
          output.emit(if (name == "-") NullNode.instance else TextNode(name), null)
        },
      )
      try {
        query.apply(
          scope,
          document,
          Output { result ->
            last = result
            print(
              if (raw && result.isTextual) result.textValue()
              else written(result, 'c' in options, 'S' in options),
            )
            if ('j' !in options) print("\n")
          },
        )
      } catch (e: JsonQueryException) {
        failed = true
        error("$name: ${e.message}\n")
      }
    }

    fun document(path: String) = MAPPER.readTree(androidXJson(path).toString())
    if ('s' in options) {
      // As in jq, whose input_filename is then the last that was read.
      ask(
        paths.last(),
        MAPPER.createArrayNode().also { all -> paths.forEach { all.add(document(it)) } },
      )
    } else {
      for (path in paths) ask(path, document(path))
    }
    when {
      failed -> 5
      'e' !in options -> 0
      last == null -> 4
      last.isNull || last.isBoolean && !last.booleanValue() -> 1
      else -> 0
    }
  }

private val MAPPER = ObjectMapper()

/** What jq has and jackson-jq does not, in jq, or does otherwise: a large number's rounding. */
private val PRELUDE =
  """
  def round: if type == "number" and (. > 1e15 or . < -1e15) then . else round end;
  def trunc: if . < 0 then ceil else floor end;
  def fabs: if . < 0 then -. else . end;
  def abs: if type == "number" and . < 0 then -. else . end;
  def isempty(f): first((f | false), true);
  def IN(s): any(s == .; .);
  def IN(source; s): any(source == s; .);
  def INDEX(source; f): reduce source as ${'$'}row ({}; .[${'$'}row | f | tostring] |= ${'$'}row);
  def INDEX(f): INDEX(.[]; f);
  def tostream:
    path(def r: (.[]? | r), .; r) as ${'$'}p | getpath(${'$'}p)
    | reduce path(.[]?) as ${'$'}q ([${'$'}p, .]; [${'$'}p + ${'$'}q]);
  """
    .trimIndent() + "\n"

private val BUILTINS by lazy {
  Scope.newEmptyScope().also {
    BuiltinFunctionLoader.getInstance().loadFunctions(Versions.JQ_1_7, it)
  }
}

/** [args] without `--arg` and `--argjson`, which go into [variables]: jq has no short names. */
private fun withoutVariables(
  args: List<String>,
  variables: MutableMap<String, JsonNode>,
): List<String> {
  val others = ArrayList<String>()
  var i = 0
  while (i < args.size) {
    val option = args[i++]
    if (option == "--") return others + args.drop(i - 1)
    if (option != "--arg" && option != "--argjson") {
      others += option
      continue
    }
    val name = args.getOrNull(i++)
    val value = args.getOrNull(i++)
    if (name == null || value == null) fail("$option takes a name and a value")
    variables[name] =
      if (option == "--arg") TextNode(value)
      else
        try {
          MAPPER.readTree(value).takeUnless { it.isMissingNode }
        } catch (_: com.fasterxml.jackson.core.JacksonException) {
          null
        } ?: fail("--argjson $name takes JSON, not $value")
  }
  return others
}

/** [node] as jq prints it. */
private fun written(node: JsonNode, compact: Boolean, sorted: Boolean): String = buildString {
  fun line(depth: Int) {
    if (!compact) append('\n').append("  ".repeat(depth))
  }
  fun write(value: JsonNode, depth: Int) {
    when {
      value is ObjectNode && !value.isEmpty -> {
        append('{')
        val names = value.fieldNames().asSequence().toList()
        (if (sorted) names.sorted() else names).forEachIndexed { i, name ->
          if (i > 0) append(',')
          line(depth + 1)
          append(quoted(name)).append(if (compact) ":" else ": ")
          write(value.get(name), depth + 1)
        }
        line(depth)
        append('}')
      }
      value is ArrayNode && !value.isEmpty -> {
        append('[')
        value.forEachIndexed { i, element ->
          if (i > 0) append(',')
          line(depth + 1)
          write(element, depth + 1)
        }
        line(depth)
        append(']')
      }
      value.isTextual -> append(quoted(value.textValue()))
      value.isFloatingPointNumber -> append(written(value.doubleValue()))
      else -> append(value.toString())
    }
  }
  write(node, 0)
}

/** A number that need not be whole, with as many digits as tell it from any other. */
private fun written(number: Double): String =
  when {
    // JSON has no word for what is no number, or no end.
    number.isNaN() -> "null"
    number.isInfinite() -> written(if (number > 0) Double.MAX_VALUE else -Double.MAX_VALUE)
    number == truncate(number) && number.absoluteValue < 1e17 -> number.toLong().toString()
    else -> number.toString().replace("E-", "e-").replace("E", "e+").replace(".0e", "e")
  }

internal object RcQ {
  @JvmStatic
  fun main(args: Array<String>): Unit =
    exitProcess(run("rcq", args.toList(), SystemIo, listOf(RCQ)))
}
