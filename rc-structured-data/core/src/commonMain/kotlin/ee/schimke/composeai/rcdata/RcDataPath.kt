package ee.schimke.composeai.rcdata

/** One step from a structured value to a part of it. */
@ExperimentalRcStructuredData
public sealed interface RcDataStep {
  /** A JSON field, or the XML child elements of that name. */
  public data class Field(val name: String) : RcDataStep

  /** A protobuf field, by number: a document carries no descriptors. */
  public data class Number(
    val number: Int,
    val encoding: RcDataNumberEncoding = RcDataNumberEncoding.AsFound,
  ) : RcDataStep

  /** An XML attribute. */
  public data class Attribute(val name: String) : RcDataStep

  /** The element at a position in a list. */
  public data class Index(val index: Int) : RcDataStep

  /**
   * The element of a list whose part at [by] (a [Field], [Number] or [Attribute]) reads as [value].
   * Unlike an [Index], it still means the same element after the host inserts one before it.
   */
  public data class Key(val by: RcDataStep, val value: String) : RcDataStep {
    init {
      require(by is Field || by is Number || by is Attribute) { "An element's key is a field" }
    }
  }
}

/**
 * How a protobuf field encodes its number. The bytes alone say most of it; this says what they do
 * not (zigzag, and whether a fixed number is a float), and what to write for a field that is not
 * there. Fixed numbers are signed.
 */
@ExperimentalRcStructuredData
public enum class RcDataNumberEncoding(internal val wire: Int) {
  AsFound(0),
  ZigZag(1),
  Fixed32(2),
  Fixed64(3),
  Double(4),
}

/** What a document reads a part as. */
@ExperimentalRcStructuredData
public enum class RcDataType(internal val wire: Int) {
  Text(0),
  Integer(1),
  Float(2),
  /** 1 or 0, as Remote Compose holds a boolean. */
  Boolean(3),
  /** How many elements a list has; 0 when it is missing. */
  Count(4),
  /** 1 when the part is there, 0 when it is missing. */
  Presence(5),
}

/** A value a document reads from a part, or writes to one. */
@ExperimentalRcStructuredData
public sealed interface RcDataScalar {
  public data class Text(val value: String) : RcDataScalar

  public data class Integer(val value: Int) : RcDataScalar

  public data class Float(val value: kotlin.Float) : RcDataScalar

  public data class Boolean(val value: kotlin.Boolean) : RcDataScalar
}

/**
 * Parses a jq-like path: `.order.items[0].title`, `.items[id=42]`, `.["odd name"]`, `.#3` (protobuf
 * field 3), `.#3z` (zigzag; `f` fixed32, `F` fixed64, `d` double), `.item.@id` (an XML attribute).
 * `.` alone is the whole value.
 *
 * A path only navigates. jq's filters and CEL's operators have no form here: a document computes
 * with the expressions Remote Compose already has.
 */
@ExperimentalRcStructuredData
public fun rcDataPath(path: String): List<RcDataStep> {
  if (path == ".") return emptyList()
  val steps = ArrayList<RcDataStep>()
  var at = 0
  fun fail(message: String): Nothing =
    throw IllegalArgumentException("$message at $at in the path \"$path\"")

  fun word(stop: String): String {
    val start = at
    while (at < path.length && path[at] !in stop) at++
    if (at == start) fail("Expected a name")
    return path.substring(start, at)
  }
  fun quoted(): String {
    val end = path.indexOf('"', at + 1)
    if (end < 0) fail("Unclosed quote")
    return path.substring(at + 1, end).also { at = end + 1 }
  }
  fun closeBracket() {
    if (path.getOrNull(at) != ']') fail("Expected ]")
    at++
  }
  while (at < path.length) {
    when (path[at]) {
      '.' -> {
        at++
        if (path.getOrNull(at) != '[') steps += named(word(".[]=\"")) ?: fail("Not a field")
      }
      '[' -> {
        at++
        if (path.getOrNull(at) == '"') {
          steps += RcDataStep.Field(quoted())
        } else {
          val name = word("]=")
          if (path.getOrNull(at) == '=') {
            at++
            val value = if (path.getOrNull(at) == '"') quoted() else word("]")
            steps += RcDataStep.Key(named(name) ?: fail("Not a field"), value)
          } else {
            val index = name.toIntOrNull()?.takeIf { it >= 0 } ?: fail("Expected a position")
            steps += RcDataStep.Index(index)
          }
        }
        closeBracket()
      }
      else -> fail("Expected . or [")
    }
  }
  return steps
}

private fun named(word: String): RcDataStep? =
  when (word[0]) {
    '@' -> if (word.length > 1) RcDataStep.Attribute(word.drop(1)) else null
    '#' -> {
      val encoding =
        when (word.last()) {
          'z' -> RcDataNumberEncoding.ZigZag
          'f' -> RcDataNumberEncoding.Fixed32
          'F' -> RcDataNumberEncoding.Fixed64
          'd' -> RcDataNumberEncoding.Double
          else -> RcDataNumberEncoding.AsFound
        }
      val digits = word.drop(1).let { if (word.last().isLetter()) it.dropLast(1) else it }
      digits.toIntOrNull()?.takeIf { it > 0 }?.let { RcDataStep.Number(it, encoding) }
    }
    else -> RcDataStep.Field(word)
  }
