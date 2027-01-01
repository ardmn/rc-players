package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.editstream.RcStreamRecorder
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import kotlin.test.assertEquals
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** A tool's surroundings in memory. */
internal class FakeIo(
  vararg files: Pair<String, ByteArray>,
  private var input: ByteArray? = null,
  override val terminal: Boolean = false,
) : Io {
  val files = files.toMap().toMutableMap()
  val errors = MutableStateFlow("")
  private val written = ArrayList<ByteArray>()

  val output: ByteArray
    get() = joined(written)

  override fun read(): ByteArray? = input.also { input = null }

  override fun write(bytes: ByteArray) {
    written += bytes
  }

  override fun error(text: String) = errors.update { it + text }

  override fun readFile(path: String): ByteArray? = files[path]

  override fun writeFile(path: String, bytes: ByteArray) {
    files[path] = bytes
  }

  override fun appendFile(path: String, bytes: ByteArray) {
    files[path] = (files[path] ?: ByteArray(0)) + bytes
  }

  /** What each run of a shell command prints, in turn. */
  var shells = ArrayDeque<String>()

  /** What each command was given to read. */
  val shellInputs = ArrayList<String>()

  /** The bytes come one at a time. */
  override fun start(command: String): Running {
    val bytes = shell(command).first.iterator()
    return object : Running {
      override fun read() = if (bytes.hasNext()) byteArrayOf(bytes.next()) else null

      override fun stop() = 0
    }
  }

  /** Prints when its input ends. */
  override fun feed(command: String) =
    object : Fed {
      private val given = StringBuilder()

      override fun write(bytes: ByteArray) {
        given.append(bytes.decodeToString())
        fed += bytes.decodeToString()
      }

      override fun stop(): Int {
        shellInputs += given.toString()
        this@FakeIo.write(shells.removeFirst().encodeToByteArray())
        return 0
      }
    }

  /** What commands were given to read, a part at a time. */
  val fed = ArrayList<String>()

  override fun shell(command: String): Pair<ByteArray, Int> {
    return shells.removeFirst().encodeToByteArray() to 0
  }

  override val environment = mapOf("HOME" to "/home/ada")
}

/** What a tool did. */
internal class Ran(val status: Int, val bytes: ByteArray, val error: String) {
  val text: String
    get() = bytes.decodeToString().trimEnd()

  val lines: List<String>
    get() = if (text.isEmpty()) emptyList() else text.lines()
}

/** Runs `tool args…`, with [input] on standard input and [files] to read. */
internal fun tool(
  vararg command: String,
  input: ByteArray? = null,
  files: Map<String, ByteArray> = emptyMap(),
): Ran {
  val io = FakeIo(*files.map { it.key to it.value }.toTypedArray(), input = input)
  val status = run("rctools", command.toList(), io)
  return Ran(status, io.output, io.errors.value)
}

/** The same, for a tool that has to succeed. */
internal fun ok(
  vararg command: String,
  input: ByteArray? = null,
  files: Map<String, ByteArray> = emptyMap(),
): Ran {
  val ran = tool(*command, input = input, files = files)
  assertEquals(0 to "", ran.status to ran.error, command.joinToString(" "))
  return ran
}

/** A document of these operations, given by their fields, after a header. */
internal fun document(vararg operations: String): ByteArray =
  encode(documentOf((listOf(HEADER) + operations).map(Json::parseToJsonElement)))

private const val HEADER =
  """{"op":"Header","version":"1.1.0","width":200,"height":100,"profiles":512}"""

/** A card with a name, a color, and a box with text in it. */
internal val CARD: ByteArray by lazy {
  document(
    """{"op":"NamedVariable","id":42,"type":0,"name":"USER:title"}""",
    """{"op":"TextData","id":42,"text":"Hello"}""",
    """{"op":"ColorConstant","id":43,"argb":"#ff102030"}""",
    """{"op":"RootLayout","componentId":-2}""",
    """{"op":"BoxLayout","componentId":-3,"animationId":-1,"horizontalPositioning":2,"verticalPositioning":2}""",
    """{"op":"PaddingModifier","left":1,"top":2,"right":3,"bottom":4}""",
    """{"op":"TextData","id":44,"text":"World, hello"}""",
    """{"op":"ContainerEnd"}""",
    """{"op":"ContainerEnd"}""",
  )
}

/** The card with another title. */
internal fun titled(title: String): ByteArray {
  val text = ok("rccat", "-qa", input = CARD).text.replace("\"Hello\"", quoted(title))
  return ok("rccat", "-r", input = text.encodeToByteArray()).bytes
}

internal val HI: ByteArray by lazy { titled("Hi") }
internal val BYE: ByteArray by lazy { titled("Bye") }

/** The card and those two as versions of it, a tenth of a second apart. */
internal val SESSION: ByteArray by lazy {
  val chunks = ArrayList<ByteArray>()
  val recorder = RcStreamRecorder(chunks::add)
  val track = recorder.track(0)
  listOf(CARD, HI, BYE).forEachIndexed { i, bytes -> track.version(i * 100_000L, bytes) }
  recorder.finish(200_000)
  joined(chunks)
}

/** The fields of a document's header and operations, which the tools show and edit. */
internal fun fieldsOf(document: RcDocument): List<JsonObject> = Listing(document).lines

internal fun documentOf(lines: List<JsonElement>): RcDocument =
  RcDocument(readHeader(lines.first().fields()), lines.drop(1).map(::operationOf))
