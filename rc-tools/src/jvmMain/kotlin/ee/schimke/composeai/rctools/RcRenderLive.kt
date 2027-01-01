package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.desktop.RcLivePicture
import ee.schimke.composeai.rcplayer.desktop.RcLivePicture.MouseAction
import ee.schimke.composeai.rcplayer.runtime.RcHostActionValue
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.concurrent.thread
import kotlin.coroutines.ContinuationInterceptor
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.floatOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull

/**
 * Plays [document] until standard input ends, for a program that shows its pictures.
 *
 * Messages are JSON lines both ways, as `rcli stream` has them. The difference is the picture: a
 * PNG that replaces the file [picture], and a `frame` line once it is there. One is drawn for each
 * `request_frame`, when there is something new to show, so the other program sets the pace.
 */
internal fun Io.renderLive(
  document: ByteArray,
  picture: String,
  size: Pair<Int, Int>?,
  dark: Boolean,
  network: Boolean,
): Int = runBlocking {
  val lines = Channel<String>(Channel.UNLIMITED)
  thread(isDaemon = true, name = "messages") {
    readLines { lines.trySend(it) }
    lines.close()
  }
  val live =
    try {
      // Only the dispatcher: the scene's own job must not keep this one from ending.
      RcLivePicture.of(
        document,
        requireNotNull(coroutineContext[ContinuationInterceptor]),
        network,
        dark,
        ::tell,
      )
    } catch (e: IllegalArgumentException) {
      fail(e.message ?: "the player cannot draw it")
    }
  live.use {
    size?.let { (width, height) -> live.resize(width, height) }
    for (problem in live.problems) error("$problem\n")
    val session = LiveSession(live)
    var wanted = true
    while (true) {
      if (wanted && live.changed) {
        val png = live.png()
        writeFile(picture, png)
        tell("type" to JsonPrimitive("frame"), "bytes" to JsonPrimitive(png.size))
        wanted = false
      }
      // What the document does by itself, such as a clock's tick, is noticed at the next look.
      val next =
        if (wanted) withTimeoutOrNull(LOOK_MILLIS) { lines.receiveCatching() } ?: continue
        else lines.receiveCatching()
      val line = next.getOrNull() ?: break
      try {
        when (session.take(Json.parseToJsonElement(line).jsonObject)) {
          Took.Request -> wanted = true
          Took.Shutdown -> break
          Took.Input -> {}
        }
      } catch (e: CancellationException) {
        throw e
      } catch (e: IllegalArgumentException) {
        tell("type" to JsonPrimitive("error"), "message" to JsonPrimitive(e.message ?: "invalid"))
      }
    }
  }
  0
}

private const val LOOK_MILLIS = 15L

private enum class Took {
  Input,
  Request,
  Shutdown,
}

private class LiveSession(private val live: RcLivePicture) {
  private var cellWidth = 10f
  private var cellHeight = 20f
  private var pressed = false

  fun take(message: JsonObject): Took {
    when (val type = message.text("type")) {
      "request_frame" -> return Took.Request
      "shutdown" -> return Took.Shutdown
      "resize" -> {
        cellWidth = message.float("cellPixelWidth") ?: cellWidth
        cellHeight = message.float("cellPixelHeight") ?: cellHeight
        live.resize(
          (message.needed("columns") * cellWidth).toInt(),
          (message.needed("rows") * cellHeight).toInt(),
        )
      }
      "set_theme" -> live.setTheme(dark = message.text("theme") == "dark")
      "set_variable" ->
        live.setValue(requireNotNull(message.text("name")) { "a name is needed" }, value(message))
      "mouse_event" -> mouse(message)
      "key_event" -> key(message)
      else -> throw IllegalArgumentException("no message has the type $type")
    }
    return Took.Input
  }

  private fun value(message: JsonObject): RcNamedValue? =
    message.text("stringValue")?.let(RcNamedValue::Text)
      ?: message.float("floatValue")?.let(RcNamedValue::FloatValue)
      ?: message.primitive("intValue")?.intOrNull?.let(RcNamedValue::Integer)
      ?: message.primitive("booleanValue")?.booleanOrNull?.let(RcNamedValue::BooleanValue)
      ?: message.primitive("colorValue")?.longOrNull?.let { RcNamedValue.Color(it.toInt()) }
      ?: null.also { require(message.flag("clear")) { "a value, or clear, is needed" } }

  private fun mouse(message: JsonObject) {
    val x = message.float("pixelX") ?: ((message.needed("col") + 0.5f) * cellWidth)
    val y = message.float("pixelY") ?: ((message.needed("row") + 0.5f) * cellHeight)
    val action =
      when (val kind = message.text("kind")) {
        "down",
        "press" -> MouseAction.Press
        "up",
        "release",
        "cancel" -> MouseAction.Release
        "move",
        "drag" -> if (pressed) MouseAction.Drag else MouseAction.Move
        "scroll",
        "wheel" -> MouseAction.Scroll
        else -> throw IllegalArgumentException("no mouse event has the kind $kind")
      }
    // A document has one button.
    if (message.text("button") in setOf("middle", "right")) return
    if (action == MouseAction.Press) pressed = true
    if (action == MouseAction.Release) pressed = false
    live.mouse(x, y, action, message.float("scrollDeltaY") ?: 0f)
  }

  private fun key(message: JsonObject) {
    val name = requireNotNull(message.text("key")) { "a key is needed" }
    val typed = message.text("char")?.takeIf { name == "char" } ?: " ".takeIf { name == "space" }
    require(name != "char" || !typed.isNullOrEmpty()) { "a char is needed" }
    val modifiers =
      message["modifiers"]?.jsonArray?.map { it.jsonPrimitive.content }.orEmpty().toSet()
    live.key(
      name.takeIf { it != "char" },
      typed?.codePointAt(0) ?: 0,
      shift = "shift" in modifiers,
      alt = "alt" in modifiers,
      ctrl = "ctrl" in modifiers || "control" in modifiers,
      meta = modifiers.any { it in setOf("meta", "super", "cmd") },
    )
  }
}

private fun JsonObject.primitive(name: String): JsonPrimitive? = get(name)?.jsonPrimitive

private fun JsonObject.text(name: String): String? = primitive(name)?.contentOrNull

private fun JsonObject.float(name: String): Float? =
  primitive(name)?.floatOrNull?.takeIf { it.isFinite() }

private fun JsonObject.needed(name: String): Float =
  requireNotNull(float(name)) { "$name is needed, as a number" }

private fun JsonObject.flag(name: String): Boolean = primitive(name)?.booleanOrNull == true

/** Calls [take] with each line of standard input. */
private fun Io.readLines(take: (String) -> Unit) {
  var rest = ByteArray(0)
  while (true) {
    rest += read() ?: break
    while (true) {
      val end = rest.indexOf('\n'.code.toByte())
      if (end < 0) break
      val line = rest.decodeToString(0, end).trim()
      if (line.isNotEmpty()) take(line)
      rest = rest.copyOfRange(end + 1, rest.size)
    }
  }
  rest.decodeToString().trim().takeIf { it.isNotEmpty() }?.let(take)
}

private fun Io.tell(vararg fields: Pair<String, JsonElement>) =
  write("${JsonObject(fields.toMap())}\n".encodeToByteArray())

private fun Io.tell(event: RcPlayerEvent) {
  val action = "type" to JsonPrimitive("host_action")
  when (event) {
    is RcPlayerEvent.HostAction -> tell(action, "actionId" to JsonPrimitive(event.actionId))
    is RcPlayerEvent.HostActionMetadata ->
      tell(
        action,
        "actionId" to JsonPrimitive(event.actionId),
        "metadata" to JsonPrimitive(event.metadata),
      )
    is RcPlayerEvent.HostNamedAction -> {
      val value =
        when (val value = event.value) {
          RcHostActionValue.None -> ""
          is RcHostActionValue.FloatValue -> value.value.toString()
          is RcHostActionValue.IntegerValue -> value.value.toString()
          is RcHostActionValue.TextValue -> value.value
          is RcHostActionValue.FloatListValue -> value.value.joinToString(",")
        }
      tell(action, "name" to JsonPrimitive(event.name), "value" to JsonPrimitive(value))
    }
    is RcPlayerEvent.PlaybackFailure -> error("${event.reason}\n")
    is RcPlayerEvent.DebugMessage -> {}
  }
}
