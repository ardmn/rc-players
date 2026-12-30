package ee.schimke.composeai.rclocalised

/**
 * The digits of a number, and what is written right around them. The separators, the digits
 * themselves and the sign are the language's.
 */
@ExperimentalRcLocalisedText
public data class RcNumberFormat(
  /** Filled up with noughts: 2 is `07`. */
  val minimumInteger: Int = 1,
  val minimumFraction: Int = 0,
  val maximumFraction: Int = 2,
  val grouping: RcGrouping = RcGrouping.Auto,
  val prefix: String = "",
  val suffix: String = "",
) {
  init {
    require(minimumInteger in 1..MAX_INTEGER) { "Not a number of digits: $minimumInteger" }
    require(minimumFraction in 0..maximumFraction && maximumFraction <= MAX_FRACTION) {
      "Not a range of decimals: $minimumFraction to $maximumFraction"
    }
    require(prefix.length <= MAX_AFFIX && suffix.length <= MAX_AFFIX) { "Too much text" }
  }

  public companion object {
    internal const val MAX_INTEGER = 15
    internal const val MAX_FRACTION = 6
    internal const val MAX_AFFIX = 64
  }
}

/** When the digits of a number are in groups, `12,345`: ICU4X's `GroupingStrategy`. */
@ExperimentalRcLocalisedText
public enum class RcGrouping {
  /** As the language does, which may leave a number of four digits alone. */
  Auto,
  Never,
  /** Only from `10,000` on. */
  Min2;

  /** Whether [value] is to be grouped, if the language does. */
  public fun appliesTo(value: Double): Boolean =
    when (this) {
      Auto -> true
      Never -> false
      Min2 -> value <= -10_000 || value >= 10_000
    }
}

/**
 * A number laid out as [pattern] says, in the syntax of Unicode's UTS 35: `#,##0.00`, `0.0%` or
 * `#,##0 'talks'`. As with ICU4X's formatter, a `,` says that digits are grouped, and the language
 * where.
 *
 * It has no currency, exponent, significant digits, padding or form of its own for negative
 * numbers.
 */
@ExperimentalRcLocalisedText
public data class RcNumberPattern(val pattern: String) {
  public val format: RcNumberFormat

  /** Whether the number is written out of 100, so that 0.25 is `25%`. */
  public val isPercent: Boolean

  init {
    val start = StringBuilder()
    var at = readAffix(0, start)
    val digits = pattern.drop(at).takeWhile { it in "#0,." }
    val match = requireNotNull(DIGITS.matchEntire(digits)) { "No number in '$pattern'" }
    at += digits.length
    val end = StringBuilder()
    at = readAffix(at, end)
    val percent = pattern.getOrNull(at) == '%'
    if (percent) at++
    require(at == pattern.length) {
      "'${pattern.drop(at)}' in '$pattern' isn't known here. Text goes in quotes."
    }
    // The language has its own place for the sign, and its own space.
    require(!percent || end.isBlank()) { "Text between the number and % in '$pattern'" }
    isPercent = percent
    val (integer, required, optional) = match.destructured
    format =
      RcNumberFormat(
        minimumInteger = integer.count { it == '0' }.coerceAtLeast(1),
        minimumFraction = required.length,
        maximumFraction = required.length + optional.length,
        grouping = if (',' in integer) RcGrouping.Auto else RcGrouping.Never,
        prefix = start.toString(),
        suffix = if (percent) "" else end.toString(),
      )
  }

  private fun readAffix(start: Int, into: StringBuilder): Int {
    var at = start
    while (at < pattern.length && pattern[at] !in SPECIAL) at = readLiteral(pattern, at, into)
    return at
  }

  private companion object {
    /** What means something in a pattern, here or in the whole of UTS 35. */
    const val SPECIAL = "#0123456789,.%\u2030\u00A4;@E*+-"

    val DIGITS = Regex("(#*(?:,#+)*,?[#0]*0(?:,0+)*|#+(?:,#+)*)(?:\\.(0*)(#*))?")
  }
}
