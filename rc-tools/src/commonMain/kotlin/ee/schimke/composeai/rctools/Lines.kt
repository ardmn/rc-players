package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import kotlin.io.encoding.Base64
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

// An operation as a line of text, `TextLayout componentId=3 fontSize=16`, and back. rccat prints
// it, and rcsed and rcawk edit it as sed and awk edit any line.

private const val BYTES = "base64:"

/** [json] on a line, with its bytes in full when [whole] and only their count otherwise. */
internal fun describe(json: JsonObject, whole: Boolean = false): String = buildString {
  val op = json.op
  append(op)
  for ((name, value) in json) {
    if (name == "op") continue
    append(' ').append(name).append('=')
    append(
      if (name in byteFields[op].orEmpty()) describeBytes(value.string(), whole)
      else describe(value),
    )
  }
}

private fun describe(value: JsonElement): String =
  when {
    value is JsonPrimitive && value.isString ->
      // References, operators and colors are written as text only because JSON has no word for
      // them.
      if (value.content.matches(BARE)) value.content else quoted(value.content)
    else -> value.toString()
  }

private val BARE = Regex("""@\d+|:[a-z0-9_]+|#[0-9a-f]{8}""")

internal val ADDRESS = Regex("""[a-z]+://\S+""")

private fun describeBytes(base64: String, whole: Boolean): String {
  val bytes = Base64.decode(base64)
  // An image by URL keeps its address where another keeps its pixels.
  val text = bytes.decodeToString()
  return when {
    ADDRESS.matches(text) && text.encodeToByteArray().contentEquals(bytes) -> quoted(text)
    whole -> BYTES + base64
    else -> "<${bytes.size} bytes>"
  }
}

internal fun quoted(text: String): String = JsonPrimitive(text).toString()

private val LONG_BYTES = Regex("""\bbase64:([A-Za-z0-9+/]+=*)""")

/** [line] with the count of its bytes in their place, for a person to read. */
internal fun shortened(line: String): String =
  if (BYTES !in line) line
  else LONG_BYTES.replace(line) { "<${it.groupValues[1].trimEnd('=').length * 3 / 4} bytes>" }

/**
 * The fields of the operation that [line] says, or a failure. Bytes that are only counted in it are
 * those of [original]. What `rccat` adds after ` ; ` is left out.
 */
internal fun fieldsIn(line: String, original: JsonObject? = null): JsonObject {
  val reader = LineReader(line)
  val op = reader.word { it.isLetterOrDigit() }
  if (op.isEmpty()) reader.fail("an operation's name")
  val fields = LinkedHashMap<String, JsonElement>()
  fields["op"] = JsonPrimitive(op)
  while (true) {
    reader.blanks()
    if (reader.ended || reader.sees(';')) break
    val name = reader.word { it.isLetterOrDigit() || it == '_' }
    if (name.isEmpty() || !reader.take('=')) reader.fail("NAME=VALUE")
    fields[name] =
      if (name in byteFields[op].orEmpty()) reader.bytes(original?.get(name)) else reader.value()
  }
  return JsonObject(fields)
}

private class LineReader(private val line: String) {
  private var at = line.indexOfFirst { !it.isWhitespace() }.let { if (it < 0) line.length else it }

  val ended: Boolean
    get() = at >= line.length

  fun blanks() {
    while (!ended && line[at].isWhitespace()) at++
  }

  fun sees(c: Char): Boolean = line.getOrNull(at) == c

  fun take(c: Char): Boolean = sees(c).also { if (it) at++ }

  inline fun word(accept: (Char) -> Boolean): String {
    val from = at
    while (!ended && accept(line[at])) at++
    return line.substring(from, at)
  }

  fun fail(expected: String): Nothing =
    ee.schimke.composeai.rctools.fail(
      "not an operation, $expected expected at character ${at + 1}: ${shortened(line).take(160)}",
    )

  fun value(): JsonElement {
    val from = at
    when (line.getOrNull(at)) {
      '"' -> string()
      '[',
      '{' -> nested()
      else -> {
        val word = word { !it.isWhitespace() }
        return when {
          word == "null" -> JsonNull
          word == "true" || word == "false" -> JsonPrimitive(word == "true")
          NUMBER.matches(word) -> json(word)
          word.isEmpty() -> fail("a value")
          else -> JsonPrimitive(word)
        }
      }
    }
    return json(line.substring(from, at))
  }

  fun bytes(original: JsonElement?): JsonElement {
    if (sees('"')) return JsonPrimitive(Base64.encode(value().string().encodeToByteArray()))
    if (sees('<')) {
      val from = at
      word { it != '>' }
      at++
      val count = line.substring(from, at.coerceAtMost(line.length))
      if (original != null && describeBytes(original.string(), whole = false) == count) {
        return original
      }
      fail("$count is only how many there are: rccat -a prints them")
    }
    val word = word { !it.isWhitespace() }
    if (!word.startsWith(BYTES)) fail("bytes, as $BYTES…")
    return JsonPrimitive(word.removePrefix(BYTES))
  }

  private fun json(text: String): JsonElement =
    try {
      Json.parseToJsonElement(text)
    } catch (_: SerializationException) {
      fail("a value, not ${text.take(80)},")
    }

  private fun string() {
    at++
    while (true) {
      val c = line.getOrNull(at++) ?: fail("a closing \"")
      if (c == '\\') at++ else if (c == '"') return
    }
  }

  private fun nested() {
    var depth = 0
    do {
      when (line.getOrNull(at)) {
        null -> fail("a closing bracket")
        '"' -> {
          string()
          continue
        }
        '[',
        '{' -> depth++
        ']',
        '}' -> depth--
        else -> {}
      }
      at++
    } while (depth > 0)
  }

  private companion object {
    val NUMBER = Regex("""-?\d+(\.\d+)?([eE][-+]?\d+)?""")
  }
}

/** Whether what follows this operation is inside it, up to a `ContainerEnd`. */
internal val RcOperation.opens: Boolean
  get() = opcode in RcOpcodes.CONTAINER_STARTS || (this is RcMacroDefine && body.isEmpty())

internal val RcOperation.closes: Boolean
  get() = opcode == RcOpcodes.CONTAINER_END

/** How many containers [operations] leave open, or, below zero, end without having opened. */
internal fun balance(operations: Iterable<RcOperation>): Int = operations.sumOf {
  (if (it.opens) 1 else 0) - (if (it.closes) 1 else 0).toInt()
}

/** Whether each container in [operations] ends, and nothing ends that has not begun. */
internal fun isNested(operations: Iterable<RcOperation>): Boolean {
  var depth = 0
  for (operation in operations) {
    if (operation.opens) depth++
    if (operation.closes && --depth < 0) return false
  }
  return depth == 0
}

/**
 * The document that [lines] say, the first of them its header. A line of [known] is that operation,
 * which need not be read again.
 */
internal fun documentIn(
  lines: List<String>,
  known: Map<String, RcOperation> = emptyMap(),
): RcDocument {
  val said = lines.withIndex().filter { it.value.isNotBlank() }
  val header = said.firstOrNull()?.let { fieldsIn(it.value) }
  if (header == null || header.op != "Header") {
    fail("a document starts with its header, and this with ${header?.op ?: "nothing"}")
  }
  val operations =
    said.drop(1).map { (at, line) ->
      known[line]
        ?: try {
          operationOf(fieldsIn(line))
        } catch (e: ToolFailure) {
          fail("line ${at + 1} of the result: ${e.message}")
        }
    }
  return RcDocument(readHeader(header), operations)
}
