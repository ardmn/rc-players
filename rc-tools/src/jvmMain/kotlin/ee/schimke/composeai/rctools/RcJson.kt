package ee.schimke.composeai.rctools

import androidx.compose.remote.core.CoreDocument
import androidx.compose.remote.core.Operation
import androidx.compose.remote.core.RemoteComposeBuffer
import androidx.compose.remote.creation.json.RemoteComposeJsonParser
import java.io.ByteArrayInputStream
import java.io.File
import kotlin.system.exitProcess
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/*
 * AndroidX has two JSON formats, and these tools are its own code for each: the one a person
 * writes, which its `RemoteComposeJsonParser` makes a document of, and the one its operations say
 * themselves in (`Serializable`), which is for reading.
 */

internal val JSON2RC =
  Tool(
    "json2rc",
    "protoc --encode",
    "make a document of AndroidX's authoring JSON",
    """
    usage: json2rc [FILE] > DOCUMENT

    Reads the JSON that AndroidX's RemoteComposeJsonParser takes, with that parser:

      { "header": { "width": 400, "height": 200 },
        "resources": { "colors": { "sky": "#4FC3F7" } },
        "root": { "box": { "modifiers": [ { "fillMaxSize": 1 }, { "background": "@colors.sky" } ],
                           "children": [ { "text": { "value": "Hello", "fontSize": 40 } } ] } } }

      json2rc card.json | rcrender > card.png
      jq '.header.width = 600' card.json | json2rc | rcinfo

    The parser passes over a modifier or a canvas command it does not know, without a word: look
    at what came out with rccat. A bitmap's file is looked for beside FILE.
    """,
  ) { args ->
    val path = Options.parse("", args).operands.also { if (it.size > 1) fail("one file at a time") }
    val file = path.firstOrNull() ?: "-"
    val bytes = parseAuthoringJson(file, input(file).decodeToString())
    decode(file, bytes)
    writeBinary(bytes)
    0
  }

internal val RC2JSON =
  Tool(
    "rc2json",
    "protoc --decode",
    "print a document as the JSON AndroidX's operations write",
    """
    usage: rc2json [-c] [FILE…]

      -c  compact: each document on a line of its own

    A document as AndroidX's player reads it, each operation saying its own fields, with what a
    container holds inside it. For jq, or anything else that reads JSON:

      rc2json card.rc | jq -r '.. | objects | select(.type == "TextData").text'
      rc2json -c *.rc | jq -s 'map([.. | .type? // empty | strings] | length) | add'

    It is for reading. json2rc takes AndroidX's other JSON, the one to write by hand, which has no
    way to say much of what a document can hold. To change a document use rcsed or rcawk.
    AndroidX leaves some things out: the header but for its size, a bitmap's bytes, a name given
    inside a component. Whole operations it has no fields for, or does not keep, are named on
    standard error. rccat -qa prints everything.
    """,
  ) { args ->
    val options = Options.parse("c", args)
    val json = if ('c' in options) Json else PRETTY
    for (path in options.operands.ifEmpty { listOf("-") }) {
      println(json.encodeToString(JsonElement.serializer(), androidXJson(path)))
    }
    0
  }

/** The document at [path] as AndroidX's operations write it. What they leave out is reported. */
internal fun Io.androidXJson(path: String): JsonElement {
  val bytes = version(path)
  val header = decode(path, bytes).header
  val writer = AndroidXJson()
  val written =
    androidX(path) {
      val document = CoreDocument()
      document.initFromBuffer(buffer(bytes))
      // Its player takes these from the header when it starts.
      document.width = header.width
      document.height = header.height
      writer.of(document)
    }
  val silent = writer.silent - "Header"
  if (silent.isNotEmpty()) error("$path: AndroidX has no fields for ${silent.joinToString()}\n")
  val dropped = androidX(path) { dropped(bytes, writer.counts) }
  if (dropped.isNotEmpty()) error("$path: AndroidX does not keep ${dropped.joinToString()}\n")
  return written
}

@OptIn(ExperimentalSerializationApi::class)
private val PRETTY = Json {
  prettyPrint = true
  prettyPrintIndent = "  "
}

private fun parseAuthoringJson(name: String, text: String): ByteArray {
  val label = if (name == "-") "standard input" else name
  try {
    val json = inWrittenOrder(Json.parseToJsonElement(text)).toString()
    val directory = if (name == "-") null else File(name).absoluteFile.parentFile
    val buffer = RemoteComposeJsonParser.parse(json, null, directory)
    return ByteArray(buffer.remaining()).also(buffer::get)
  } catch (e: SerializationException) {
    fail("$label: ${e.message?.lineSequence()?.first()}")
  } catch (e: RuntimeException) {
    // The parser's own errors, and what it lets through: a number that is none, a missing index.
    fail("$label: ${(e.message ?: e.toString()).replace("\n", ": ")}")
  }
}

/**
 * [json] with each group of resources as a list of `{ name: value }`, which the parser takes as it
 * does an object. It reads an object's keys in the order they were written on Android only, where
 * `org.json` keeps it, and a variable can use one before it.
 */
private fun inWrittenOrder(json: JsonElement): JsonElement =
  when (json) {
    is JsonArray -> JsonArray(json.map(::inWrittenOrder))
    is JsonObject ->
      JsonObject(
        json.mapValues { (key, value) ->
          if (key == "resources" && value is JsonObject) JsonObject(value.mapValues(::listed))
          else inWrittenOrder(value)
        },
      )
    else -> json
  }

private fun listed(group: Map.Entry<String, JsonElement>): JsonElement {
  val entries = group.value as? JsonObject ?: return group.value
  return JsonArray(
    entries.map { (name, value) ->
      // An entry called "name" would be taken for the longer form.
      if (name == "name") return entries
      JsonObject(mapOf(name to value))
    },
  )
}

private fun buffer(bytes: ByteArray): RemoteComposeBuffer =
  RemoteComposeBuffer.fromInputStream(ByteArrayInputStream(bytes))

private inline fun <T> androidX(path: String, read: () -> T): T =
  try {
    read()
  } catch (e: RuntimeException) {
    fail("$path: AndroidX does not read it: ${e.message ?: e}")
  }

/** How many of which operations AndroidX leaves out when it puts a document together. */
private fun dropped(bytes: ByteArray, written: Map<String, Int>): List<String> {
  val operations = ArrayList<Operation>().also(buffer(bytes)::inflateFromBuffer)
  return operations
    .groupingBy { it.javaClass.simpleName }
    .eachCount()
    .filterKeys { it !in EXPECTED }
    .mapNotNull { (type, count) ->
      (count - (written[type] ?: 0)).takeIf { it > 0 }?.let { "$it $type" }
    }
}

/**
 * What says only where something begins or ends, which JSON says by its braces; and names, which
 * the usage tells of, since most catalogs' cards have some inside a component.
 */
private val EXPECTED = setOf("ContainerEnd", "LayoutComponentContent", "NamedVariable")

/** The JSON tools' own programs: AndroidX's code is for a JVM. */
internal object Json2Rc {
  @JvmStatic
  fun main(args: Array<String>): Unit =
    exitProcess(run("json2rc", args.toList(), SystemIo, listOf(JSON2RC)))
}

internal object Rc2Json {
  @JvmStatic
  fun main(args: Array<String>): Unit =
    exitProcess(run("rc2json", args.toList(), SystemIo, listOf(RC2JSON)))
}
