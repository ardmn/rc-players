package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderProperty
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationInventory
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.enums.enumEntries
import kotlin.io.encoding.Base64
import kotlin.math.truncate
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

// How a document's values are written as JSON, shared by every tool that shows or edits one. Each
// form reads back to exactly the bits it was written from:
//
//   a number          16, 0.5
//   a reference       "@42", the float word that names the value 42
//   an operator       ":add", the float word an expression evaluates as one
//   any other NaN     "#7fc00000", its bits
//   an ARGB color     "#ff4fc3f7"
//   bytes             base64

private const val NAN_PREFIX: Int = 0xFF800000.toInt()
private const val PAYLOAD: Int = 0x7fffff

/** The ids operators have in an expression, which no value has. */
internal val OPERATOR_IDS: IntRange = 0x310000..0x32ffff

/** Operators by the id they have, named as AndroidX's `RcProtocol` names them. */
private val OPERATORS: Map<Int, String> = buildMap {
  val float =
    "add sub mul div mod min max pow sqrt abs sign copy_sign exp floor log ln round sin cos tan " +
      "asin acos atan atan2 mad ifelse clamp cbrt deg_to_rad rad_to_deg ceil a_deref a_max a_min " +
      "a_sum a_avg a_len a_spline rand rand_seed noise_from rand_in_range square_sum step square " +
      "dup hypot swap lerp smooth_step log2 inv fract pingpong nop store_r0 store_r1 store_r2 " +
      "store_r3 load_r0 load_r1 load_r2 load_r3 cmd1 cmd2 cmd3 cmd4 - - var1 var2 var3 " +
      "change_sign cubic a_spline_loop a_sum_till a_sum_xy a_sum_sqr a_lerp"
  val matrix =
    "identity rot_x rot_y rot_z translate_x translate_y translate_z translate2 translate3 " +
      "scale_x scale_y scale_z scale2 scale3 mul rot_pz rot_axis projection"
  float.split(' ').forEachIndexed { i, name -> if (name != "-") put(0x310001 + i, name) }
  matrix.split(' ').forEachIndexed { i, name -> put(0x320001 + i, "m_$name") }
}

private val OPERATOR_NAMES: Map<String, Int> =
  OPERATORS.entries.associate { (id, name) -> name to id }

internal fun operatorWord(name: String): RcFloatWord =
  RcFloatWord(NAN_PREFIX or OPERATOR_NAMES.getValue(name))

internal fun wordJson(word: RcFloatWord): JsonPrimitive {
  if (!word.isNaNEncoded) return floatJson(word.value)
  val payload = word.bits and PAYLOAD
  if (word.bits != (payload or NAN_PREFIX) || payload and 0x400000 != 0) return bitsJson(word.bits)
  if (payload in OPERATOR_IDS)
    return OPERATORS[payload]?.let { JsonPrimitive(":$it") } ?: bitsJson(word.bits)
  return JsonPrimitive("@$payload")
}

/** A number as it would be typed: `16`, not `16.0`, the same text on every target. */
internal fun floatJson(value: Float): JsonPrimitive =
  when {
    value.isNaN() || value.isInfinite() -> bitsJson(value.toRawBits())
    value == truncate(value) && value > -1e7f && value < 1e7f && !(value == 0f && 1 / value < 0) ->
      JsonPrimitive(value.toLong())
    else -> JsonPrimitive(value)
  }

internal fun colorJson(argb: Int): JsonPrimitive = bitsJson(argb)

private fun bitsJson(bits: Int): JsonPrimitive =
  JsonPrimitive("#" + bits.toUInt().toString(16).padStart(8, '0'))

internal fun bytesJson(bytes: ByteArray): JsonPrimitive = JsonPrimitive(Base64.encode(bytes))

internal inline fun <T> listJson(items: List<T>, item: (T) -> JsonElement): JsonArray =
  JsonArray(items.map(item))

internal inline fun <K, V> mapJson(items: Map<K, V>, item: (V) -> JsonElement): JsonObject =
  JsonObject(items.entries.associate { (key, value) -> key.toString() to item(value) })

internal fun jsonOf(vararg fields: Pair<String, JsonElement>): JsonObject =
  JsonObject(linkedMapOf(*fields))

internal fun JsonElement?.orNull(): JsonElement? =
  if (this == null || this is JsonNull) null else this

private fun JsonElement?.primitive(what: String): JsonPrimitive =
  this.orNull() as? JsonPrimitive ?: fail("Expected $what, not ${this ?: "nothing"}")

internal fun JsonElement?.string(): String = primitive("text").content

internal fun JsonElement?.boolean(): Boolean =
  when (val text = primitive("true or false").content) {
    "true",
    "1" -> true
    "false",
    "0" -> false
    else -> fail("Expected true or false, not $text")
  }

internal fun JsonElement?.long(): Long {
  val text = primitive("a number").content
  if (text.startsWith("#")) return hexBits(text).toLong()
  // awk and jq may hand a whole number back as 42.0 or 4.2e1.
  return text.toLongOrNull()
    ?: text.toDoubleOrNull()?.takeIf { it == truncate(it) }?.toLong()
    ?: fail("Expected a whole number, not $text")
}

internal fun JsonElement?.int(): Int {
  val value = long()
  if (value !in Int.MIN_VALUE..Int.MAX_VALUE) fail("$value does not fit 32 bits")
  return value.toInt()
}

internal fun JsonElement?.float(): Float = word().value

internal fun JsonElement?.word(): RcFloatWord {
  val text = primitive("a number or a reference").content
  return when {
    text.startsWith("@") -> {
      val id = text.drop(1).toIntOrNull() ?: fail("$text is not a reference such as @42")
      if (id !in 1..0x3fffff) fail("$text is not an id a float can name")
      RcFloatWord(id or NAN_PREFIX)
    }
    text.startsWith(":") -> {
      val operator =
        OPERATOR_NAMES[text.drop(1)]
          ?: fail("$text is not an operator: ${OPERATOR_NAMES.keys.joinToString(" ") { ":$it" }}")
      RcFloatWord(operator or NAN_PREFIX)
    }
    text.startsWith("#") -> RcFloatWord(hexBits(text))
    else -> RcFloatWord.literal(text.toFloatOrNull() ?: fail("Expected a number, not $text"))
  }
}

private fun hexBits(text: String): Int =
  text.drop(1).takeIf { it.length == 8 }?.toUIntOrNull(16)?.toInt()
    ?: fail("$text is not eight hex digits after #")

internal fun JsonElement?.bytes(): ByteArray =
  try {
    Base64.decode(string())
  } catch (e: IllegalArgumentException) {
    fail("Not base64: ${e.message}")
  }

internal fun JsonElement?.fields(): JsonObject =
  this as? JsonObject ?: fail("Expected an object, not $this")

internal inline fun <T> JsonElement?.list(item: (JsonElement) -> T): List<T> =
  (this as? JsonArray ?: fail("Expected an array, not $this")).map(item)

internal inline fun <K, V> JsonElement?.map(
  key: (String) -> K,
  item: (JsonElement) -> V,
): Map<K, V> = fields().entries.associate { (k, v) -> key(k) to item(v) }

internal inline fun <reified T : Enum<T>> enumOf(name: String): T =
  enumEntries<T>().firstOrNull { it.name == name }
    ?: fail("$name is not one of ${enumEntries<T>().joinToString { it.name }}")

/** Opcodes by name for the operations whose class serves several, such as `DrawRect`. */
internal val sharedOpcodes: Map<String, Int> =
  RcOperationInventory.entries.associate { it.stableName to it.opcode }

internal fun sharedName(opcode: Int): String =
  RcOperationInventory.byOpcode[opcode]?.stableName ?: fail("Opcode $opcode has no name")

/** An operation's name, as every tool prints and matches it. */
internal val JsonObject.op: String
  get() = this["op"].string()

internal val RcOperation.json: JsonObject
  get() = writeOperation(this)

internal fun operationOf(json: JsonElement): RcOperation {
  val fields = json.fields()
  val name = fields["op"].orNull()?.string() ?: fail("An operation needs an \"op\": $json")
  try {
    return readOperation(name, fields) ?: fail("No operation is called $name")
  } catch (e: ToolFailure) {
    fail("$name: ${e.message}")
  } catch (e: IllegalArgumentException) {
    fail("$name: ${e.message}")
  }
}

private val HEADER_KEYS: Map<Int, String> =
  mapOf(
    RcHeader.DOC_WIDTH to "width",
    RcHeader.DOC_HEIGHT to "height",
    RcHeader.DOC_DENSITY_AT_GENERATION to "density",
    RcHeader.DOC_DESIRED_FPS to "fps",
    RcHeader.DOC_CONTENT_DESCRIPTION to "contentDescription",
    RcHeader.DOC_SOURCE to "source",
    RcHeader.DOC_DATA_UPDATE to "dataUpdate",
    RcHeader.HOST_EXCEPTION_HANDLER to "hostExceptionHandler",
    RcHeader.DOC_PROFILES to "profiles",
    RcHeader.FEATURE_PAINT_MEASURE to "paintMeasure",
    RcHeader.DEBUG to "debug",
    RcHeader.FEATURE_MEASURE_VERSION to "measureVersion",
    RcHeader.FEATURE_TOUCH_VERSION to "touchVersion",
    RcHeader.FEATURE_CLICK_VERSION to "clickVersion",
    RcHeader.DOC_DENSITY_BEHAVIOR to "densityBehavior",
    RcHeader.DOC_SCROLL to "scroll",
  )

private val FLOAT_KEYS = setOf(RcHeader.DOC_DENSITY_AT_GENERATION, RcHeader.DOC_DESIRED_FPS)

internal fun writeHeader(header: RcHeader): JsonObject {
  val v = header.version
  val fields = linkedMapOf<String, JsonElement>()
  fields["op"] = JsonPrimitive("Header")
  fields["version"] = JsonPrimitive("${v.major}.${v.minor}.${v.patch}")
  if (!header.modern) {
    fields["legacy"] = JsonPrimitive(true)
    fields["width"] = JsonPrimitive(header.legacyWidth)
    fields["height"] = JsonPrimitive(header.legacyHeight)
    fields["capabilities"] = JsonPrimitive(header.legacyCapabilities)
    return JsonObject(fields)
  }
  for ((key, value) in header.properties) {
    val name = HEADER_KEYS[key] ?: key.toString()
    if (name in fields) fail("The header sets $name twice")
    fields[name] =
      when (value) {
        // A key's usual type is written plainly; any other says which it is.
        is RcHeaderValue.FloatValue ->
          if (key in FLOAT_KEYS) wordJson(value.value) else jsonOf("float" to wordJson(value.value))
        is RcHeaderValue.IntValue ->
          JsonPrimitive(value.value).let { if (key in FLOAT_KEYS) jsonOf("int" to it) else it }
        is RcHeaderValue.LongValue -> jsonOf("long" to JsonPrimitive(value.value))
        is RcHeaderValue.StringValue -> jsonOf("text" to JsonPrimitive(value.value))
      }
  }
  return JsonObject(fields)
}

internal fun readHeader(json: JsonObject): RcHeader {
  val numbers =
    json["version"].string().split('.').map { it.toIntOrNull() ?: fail("Not a version") }
  if (numbers.size != 3) fail("A header's version has three parts, such as 1.1.0")
  val version = RcVersion(numbers[0], numbers[1], numbers[2])
  if (json["legacy"].orNull()?.boolean() == true) {
    return RcHeader(
      version,
      legacyWidth = json["width"].int(),
      legacyHeight = json["height"].int(),
      legacyCapabilities = json["capabilities"].long(),
      modern = false,
    )
  }
  val keys = HEADER_KEYS.entries.associate { (key, name) -> name to key }
  val properties =
    json.entries
      .filter { it.key != "op" && it.key != "version" && it.key != "legacy" }
      .map { (name, value) ->
        val key = keys[name] ?: name.toIntOrNull() ?: fail("No header property is called $name")
        val typed = (value as? JsonObject)?.entries?.singleOrNull()
        RcHeaderProperty(
          key,
          when {
            typed == null && key in FLOAT_KEYS -> RcHeaderValue.FloatValue(value.word())
            typed == null -> RcHeaderValue.IntValue(value.int())
            typed.key == "float" -> RcHeaderValue.FloatValue(typed.value.word())
            typed.key == "int" -> RcHeaderValue.IntValue(typed.value.int())
            typed.key == "long" -> RcHeaderValue.LongValue(typed.value.long())
            typed.key == "text" -> RcHeaderValue.StringValue(typed.value.string())
            else -> fail("Header property $name is neither float, int, long nor text")
          },
        )
      }
  return RcHeader(version, properties, modern = true)
}
