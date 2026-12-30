package ee.schimke.composeai.rclocalised

/** How a date and a time are written: [RcTimeFields] or, for a layout of one's own, a pattern. */
@ExperimentalRcLocalisedText public sealed interface RcTimeFormat

/**
 * Which fields of a date and a time are shown. Their order, separators and names are the
 * language's, so this is the one to use for more than one language. [of] makes them from ICU4X's
 * field sets.
 *
 * [skeleton] is a Unicode skeleton, the largest field first, with `j` for the reader's own hour.
 * `m?` is a minute that is left out when it is nought.
 */
@ExperimentalRcLocalisedText
public data class RcTimeFields(val skeleton: String) : RcTimeFormat {
  init {
    require(isValid(skeleton)) { "Not fields of a date or a time, largest first: '$skeleton'" }
  }

  /**
   * These fields and [other]'s: `Weekday + Time` is `Mon 14:05`. [other]'s way of a field both
   * have.
   */
  public operator fun plus(other: RcTimeFields): RcTimeFields {
    // A time has one zone, however it is written.
    val fields =
      (split(skeleton) + split(other.skeleton)).associateBy { if (it[0] in "Ov") 'z' else it[0] }
    val written =
      fields.entries
        .sortedBy { ORDER.indexOf(it.key) }
        .joinToString("") { (symbol, field) ->
          // A minute before seconds can't be left out.
          if (symbol == 'm' && 's' in fields) "m" else field
        }
    return RcTimeFields(written)
  }

  public companion object {
    private const val ORDER = "GyMEdjmsSz"

    /** The skeletons every platform's formatter can be asked for. */
    private val SKELETON =
      Regex("(Gyy?|yy?)?M{0,4}(EEEE?)?d{0,2}(jj?(m\\?|m(sS{0,3})?)?)?(z|zzzz|O|OOOO|v|vvvv)?")

    /** `14:05` or `2:05 PM`, as the reader has it. */
    public val Time: RcTimeFields = RcTimeFields("jm")

    /** `20/04/2026`. */
    public val NumericDate: RcTimeFields = RcTimeFields("yMd")

    /** `20 Apr 2026`. */
    public val Date: RcTimeFields = RcTimeFields("yMMMd")

    /** `20 April 2026`. */
    public val LongDate: RcTimeFields = RcTimeFields("yMMMMd")

    /** `20 Apr`. */
    public val MonthDay: RcTimeFields = RcTimeFields("MMMd")

    /** `Mon`. */
    public val Weekday: RcTimeFields = RcTimeFields("EEE")

    /** `Monday`. */
    public val LongWeekday: RcTimeFields = RcTimeFields("EEEE")

    /**
     * ICU4X's field set of the same options, its semantic skeleton: which fields of a date, how
     * precise a time and which zone, how [length]y, [aligned] in a column or not, and the year as
     * [yearStyle]. As there, a month or a year with no day can't have a time.
     */
    public fun of(
      date: RcDateFields? = null,
      time: RcTimePrecision? = null,
      zone: RcZoneStyle? = null,
      length: RcDateLength = RcDateLength.Medium,
      aligned: Boolean = false,
      yearStyle: RcYearStyle = RcYearStyle.Auto,
    ): RcTimeFields {
      require(date != null || time != null || zone != null) { "No fields" }
      require(date == null || date.isDay || (time == null && zone == null)) {
        "$date has no day, so it can't have a time"
      }
      val year =
        when (yearStyle) {
          RcYearStyle.Auto -> if (length == RcDateLength.Short) "yy" else "y"
          RcYearStyle.Full -> "y"
          RcYearStyle.WithEra -> "Gy"
        }
      val month =
        when (length) {
          RcDateLength.Long -> "MMMM"
          RcDateLength.Medium -> "MMM"
          RcDateLength.Short -> if (aligned) "MM" else "M"
        }
      val skeleton = buildString {
        for (field in date?.fields.orEmpty()) {
          when (field) {
            'y' -> append(year)
            'M' -> append(month)
            'E' -> append(if (length == RcDateLength.Long) "EEEE" else "EEE")
            'd' -> append(if (aligned) "dd" else "d")
          }
        }
        if (time != null) append(if (aligned) "jj" else "j").append(time.afterHour)
        append(zone?.symbols.orEmpty())
      }
      return RcTimeFields(skeleton)
    }

    internal fun isValid(skeleton: String): Boolean =
      skeleton.isNotEmpty() && SKELETON.matches(skeleton)

    /** The runs of one letter in [skeleton]: `yMMMd` is `y`, `MMM` and `d`. */
    public fun split(skeleton: String): List<String> =
      Regex("([A-Za-z])\\1*\\??").findAll(skeleton).map { it.value }.toList()
  }
}

/** The fields of a date in a field set, ICU4X's `dateFields`: `YMD`, `MDE` and so on. */
@ExperimentalRcLocalisedText
public enum class RcDateFields(internal val fields: String) {
  Day("d"),
  MonthDay("Md"),
  YearMonthDay("yMd"),
  DayWeekday("Ed"),
  MonthDayWeekday("MEd"),
  YearMonthDayWeekday("yMEd"),
  Weekday("E"),
  Month("M"),
  YearMonth("yM"),
  Year("y");

  internal val isDay: Boolean
    get() = 'd' in fields || 'E' in fields
}

/** How much of a time is shown, ICU4X's `timePrecision`. */
@ExperimentalRcLocalisedText
public enum class RcTimePrecision(internal val afterHour: String) {
  Hour(""),
  Minute("m"),
  /** `2 PM`, and `2:05 PM`. */
  MinuteOptional("m?"),
  Second("ms"),
  Subsecond1("msS"),
  Subsecond2("msSS"),
  Subsecond3("msSSS"),
}

/** ICU4X's `zoneStyle`, but for those that name a place, which browsers have no names for. */
@ExperimentalRcLocalisedText
public enum class RcZoneStyle(internal val symbols: String) {
  /** `CEST`. */
  SpecificShort("z"),
  /** `Central European Summer Time`. */
  SpecificLong("zzzz"),
  /** `GMT+2`. */
  LocalizedOffsetShort("O"),
  /** `GMT+02:00`. */
  LocalizedOffsetLong("OOOO"),
  /** `CET`, or a place where the zone has no short name. */
  GenericShort("v"),
  /** `Central European Time`. */
  GenericLong("vvvv"),
}

/** ICU4X's `length`: `April 20, 2026`, `Apr 20, 2026` or `4/20/26`. */
@ExperimentalRcLocalisedText
public enum class RcDateLength {
  Long,
  Medium,
  Short,
}

/** ICU4X's `yearStyle`. */
@ExperimentalRcLocalisedText
public enum class RcYearStyle {
  /** Two digits in a short date. */
  Auto,
  Full,
  /** `2026 AD`. */
  WithEra,
}

/**
 * A date and a time laid out as [pattern] says, in the syntax of Unicode's UTS 35 as ICU4X's
 * `DateTimePattern` has it: `EEE d MMM, HH:mm`. The names of months and days are the language's,
 * and so are the digits, but the order and the clock are the pattern's: see [RcTimeFields] for text
 * that is right in every language.
 *
 * Letters are fields, and text goes in quotes: `d 'de' MMMM`. The fields are those that every
 * platform can write, which [parts] has.
 */
@ExperimentalRcLocalisedText
public data class RcTimePattern(val pattern: String) : RcTimeFormat {
  /** [pattern] taken apart, for a formatter whose platform doesn't read patterns. */
  public val parts: List<Part> = parse(pattern)

  public sealed interface Part {
    /** Text written as it is. */
    public data class Literal(val text: String) : Part

    /** The field [symbol], written [length] times. */
    public data class Field(val symbol: Char, val length: Int) : Part
  }

  public companion object {
    internal const val MAX_LENGTH = 256

    private val LENGTHS: Map<Char, Collection<Int>> =
      mapOf(
          'G' to 1..5,
          'y' to 1..4,
          'M' to 1..5,
          'L' to 1..5,
          'd' to 1..2,
          'D' to 1..3,
          // Six would be the shortest name, which browsers don't have.
          'E' to 1..5,
          // One or two would be the weekday's number, which browsers don't tell.
          'c' to 3..5,
          'a' to 1..3,
          'h' to 1..2,
          'H' to 1..2,
          'K' to 1..2,
          'm' to 1..2,
          's' to 1..2,
          'S' to 1..3,
          'z' to 1..4,
          'O' to listOf(1, 4),
          'v' to listOf(1, 4),
          'x' to 1..5,
          'X' to 1..5,
        )
        .mapValues { (_, lengths) -> lengths.toList() }

    private fun parse(pattern: String): List<Part> {
      require(pattern.isNotEmpty() && pattern.length <= MAX_LENGTH) {
        "A pattern has 1 to $MAX_LENGTH characters"
      }
      val parts = mutableListOf<Part>()
      val literal = StringBuilder()
      var at = 0
      while (at < pattern.length) {
        val symbol = pattern[at]
        if (symbol !in 'a'..'z' && symbol !in 'A'..'Z') {
          at = readLiteral(pattern, at, literal)
          continue
        }
        if (literal.isNotEmpty()) parts += Part.Literal(literal.toString())
        literal.clear()
        var end = at
        while (end < pattern.length && pattern[end] == symbol) end++
        require(end - at in LENGTHS[symbol].orEmpty()) {
          "'${pattern.substring(at, end)}' in '$pattern' is no field that every platform can " +
            "write. Text goes in quotes."
        }
        parts += Part.Field(symbol, end - at)
        at = end
      }
      if (literal.isNotEmpty()) parts += Part.Literal(literal.toString())
      return parts
    }
  }
}

/**
 * Adds what is at [start] of [pattern], a character or a text in quotes, to [into], and returns
 * where it ends. Two quotes are one quote, in a text and out of it.
 */
internal fun readLiteral(pattern: String, start: Int, into: StringBuilder): Int {
  if (pattern[start] != '\'') {
    into.append(pattern[start])
    return start + 1
  }
  if (pattern.getOrNull(start + 1) == '\'') {
    into.append('\'')
    return start + 2
  }
  var at = start + 1
  while (at < pattern.length) {
    if (pattern[at] != '\'') {
      into.append(pattern[at++])
    } else if (pattern.getOrNull(at + 1) == '\'') {
      into.append('\'')
      at += 2
    } else {
      return at + 1
    }
  }
  throw IllegalArgumentException("A quote in '$pattern' isn't closed")
}
