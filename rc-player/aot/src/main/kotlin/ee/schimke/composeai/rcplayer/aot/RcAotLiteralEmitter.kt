package ee.schimke.composeai.rcplayer.aot

import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import kotlin.reflect.KClass
import kotlin.reflect.full.memberProperties
import kotlin.reflect.full.primaryConstructor
import kotlin.reflect.jvm.isAccessible

/**
 * Writes a decoded protocol value as the Kotlin expression that constructs it again.
 *
 * It works from the classes themselves rather than from a table per operation: every protocol type
 * is a class whose primary constructor takes exactly the properties it holds (a data class, or a
 * class written like one for its `ByteArray`), so the constructor call is the value. A new
 * operation needs no change here, and one that breaks the rule fails the build loudly
 * ([RcAotUnsupportedValue]) rather than writing a document that differs from the one decoded. The
 * test that compiles the output checks every emitted document encodes to the original bytes.
 */
internal class RcAotLiteralEmitter(
  /** Package prefixes whose names are written relative to an import rather than in full. */
  private val importedPackages: List<String> = listOf(PROTOCOL_PACKAGE),
) {
  /** Kotlin source for [value]. */
  fun emit(value: Any?): String = StringBuilder().also { emit(value, it) }.toString()

  fun emit(value: Any?, out: StringBuilder) {
    when (value) {
      null -> out.append("null")
      is Int -> out.append(intLiteral(value))
      is Long -> out.append(longLiteral(value))
      is Float -> out.append(floatLiteral(value))
      is Double -> out.append(doubleLiteral(value))
      is Boolean -> out.append(value)
      is Short -> out.append(value).append(".toShort()")
      is Byte -> out.append(value).append(".toByte()")
      is Char -> out.append("'\\u").append(value.code.toString(16).padStart(4, '0')).append("'")
      is String -> out.append(stringLiteral(value))
      is RcFloatWord -> out.append("RcFloatWord(").append(intLiteral(value.bits)).append(")")
      is ByteArray -> out.append("rcAotBytes(").append(latin1Literal(value)).append(")")
      is IntArray -> list("intArrayOf", value.asList(), out)
      is FloatArray -> list("floatArrayOf", value.asList(), out)
      is LongArray -> list("longArrayOf", value.asList(), out)
      is List<*> -> if (value.isEmpty()) out.append("emptyList()") else list("listOf", value, out)
      is Set<*> ->
        if (value.isEmpty()) out.append("emptySet()") else list("setOf", value.toList(), out)
      is Map<*, *> ->
        if (value.isEmpty()) out.append("emptyMap()")
        else {
          out.append("mapOf(")
          value.entries.forEachIndexed { index, (k, v) ->
            if (index > 0) out.append(", ")
            emit(k, out)
            out.append(" to ")
            emit(v, out)
          }
          out.append(")")
        }
      is Enum<*> -> out.append(name(value::class)).append('.').append(value.name)
      else -> construct(value, out)
    }
  }

  private fun list(function: String, values: List<*>, out: StringBuilder) {
    out.append(function).append('(')
    values.forEachIndexed { index, item ->
      if (index > 0) out.append(", ")
      emit(item, out)
    }
    out.append(')')
  }

  private fun construct(value: Any, out: StringBuilder) {
    val type = value::class
    type.objectInstance?.let {
      out.append(name(type))
      return
    }
    val constructor =
      type.primaryConstructor
        ?: throw RcAotUnsupportedValue("${type.qualifiedName} has no primary constructor")
    val properties = type.memberProperties.associateBy { it.name }
    out.append(name(type)).append('(')
    constructor.parameters.forEachIndexed { index, parameter ->
      val property =
        properties[parameter.name]
          ?: throw RcAotUnsupportedValue(
            "${type.qualifiedName}(${parameter.name}) is not a property, so its value cannot be read back",
          )
      property.isAccessible = true
      if (index > 0) out.append(", ")
      emit(property.getter.call(value), out)
    }
    out.append(')')
  }

  private fun name(type: KClass<*>): String {
    val qualified = type.qualifiedName ?: throw RcAotUnsupportedValue("$type is anonymous")
    for (prefix in importedPackages) {
      if (qualified.startsWith("$prefix.")) return qualified.removePrefix("$prefix.")
    }
    return qualified
  }

  companion object {
    const val PROTOCOL_PACKAGE: String = "ee.schimke.composeai.rcplayer.protocol"

    /**
     * The longest string literal written in one piece: the class-file constant pool holds at most
     * 65535 bytes of modified UTF-8 per constant, and a char past `0x7f` (or a NUL) takes two.
     */
    private const val MAX_LITERAL_CHARS = 30_000

    fun intLiteral(value: Int): String = if (value == Int.MIN_VALUE) "Int.MIN_VALUE" else "$value"

    fun longLiteral(value: Long): String =
      if (value == Long.MIN_VALUE) "Long.MIN_VALUE" else "${value}L"

    fun floatLiteral(value: Float): String =
      if (value.isFinite() && "${value}".toFloat().toRawBits() == value.toRawBits()) "${value}f"
      else "Float.fromBits(${intLiteral(value.toRawBits())})"

    fun doubleLiteral(value: Double): String =
      if (value.isFinite() && "$value".toDouble().toRawBits() == value.toRawBits()) "$value"
      else "Double.fromBits(${longLiteral(value.toRawBits())})"

    fun stringLiteral(value: String): String {
      if (value.length <= MAX_LITERAL_CHARS) return quote(value)
      return value.chunked(MAX_LITERAL_CHARS).joinToString(" +\n  ", "(", ")") { quote(it) }
    }

    /**
     * Bytes as a string of chars `0..255`, one per byte. Denser in the class file than an array
     * initializer (which costs about seven bytes of bytecode per element) and decoded by one loop.
     */
    fun latin1Literal(bytes: ByteArray): String =
      stringLiteral(String(CharArray(bytes.size) { (bytes[it].toInt() and 0xff).toChar() }))

    private fun quote(value: String): String = buildString {
      append('"')
      for (c in value) {
        when {
          c == '"' -> append("\\\"")
          c == '\\' -> append("\\\\")
          c == '$' -> append("\\$")
          c == '\n' -> append("\\n")
          c == '\r' -> append("\\r")
          c == '\t' -> append("\\t")
          c.code < 0x20 || c.code in 0x7f..0x9f || c.isSurrogate() ->
            append("\\u").append(c.code.toString(16).padStart(4, '0'))
          else -> append(c)
        }
      }
      append('"')
    }
  }
}

/** A value the emitter cannot write back as a constructor call. */
public class RcAotUnsupportedValue(message: String) : IllegalArgumentException(message)
