package ee.schimke.composeai.rclocalised.edit

import com.ibm.icu.text.ConstrainedFieldPosition
import com.ibm.icu.text.DateFormat
import com.ibm.icu.text.DateFormatSymbols
import com.ibm.icu.text.DateIntervalFormat
import com.ibm.icu.text.DateTimePatternGenerator
import com.ibm.icu.text.DisplayContext
import com.ibm.icu.text.MeasureFormat
import com.ibm.icu.text.NumberFormat
import com.ibm.icu.text.NumberingSystem
import com.ibm.icu.text.RelativeDateTimeFormatter
import com.ibm.icu.text.SimpleDateFormat
import com.ibm.icu.util.Calendar
import com.ibm.icu.util.DateInterval
import com.ibm.icu.util.Measure
import com.ibm.icu.util.MeasureUnit
import com.ibm.icu.util.TimeZone
import com.ibm.icu.util.ULocale
import ee.schimke.composeai.rclocalised.ExperimentalRcLocalisedText
import ee.schimke.composeai.rclocalised.RcNumberFormat
import ee.schimke.composeai.rclocalised.RcTextWidth
import ee.schimke.composeai.rclocalised.RcTimeFields
import ee.schimke.composeai.rclocalised.RcTimePattern
import ee.schimke.composeai.rclocalised.RcTimeUnit
import ee.schimke.composeai.rclocalised.RcUnits
import java.util.Date
import kotlin.math.abs
import kotlin.time.Instant

/**
 * The language [tag] names, a BCP 47 tag such as `de` or `en-GB`, as ICU has it. [hour24] is the
 * clock, or null for the language's own.
 */
@ExperimentalRcLocalisedText
public fun icuLanguage(tag: String, hour24: Boolean? = null): RcLanguage = IcuLanguage(tag, hour24)

private class IcuLanguage(tag: String, hour24: Boolean?) : RcLanguage {
  private val given = ULocale.forLanguageTag(tag)

  override val calendar: String? =
    Calendar.getInstance(given).type.takeIf { it != "gregorian" && it != "iso8601" }

  private val locale =
    if (calendar == null) given else given.setKeywordValue("calendar", "gregorian")
  private val patterns = DateTimePatternGenerator.getInstance(locale)
  private val symbols = DateFormatSymbols.getInstance(locale)

  private val hour =
    when (hour24) {
      true -> "H"
      false -> "h"
      null -> if (patterns.getBestPattern("j").any { it == 'H' || it == 'k' }) "H" else "h"
    }

  override val digits: String =
    NumberingSystem.getInstance(locale)
      .takeIf { !it.isAlgorithmic && it.radix == 10 && it.description.length == 10 }
      ?.description ?: "0123456789"

  override fun pattern(fields: RcTimeFields): RcTimePattern {
    val lengths =
      if ("jj" in fields.skeleton) DateTimePatternGenerator.MATCH_HOUR_FIELD_LENGTH
      else DateTimePatternGenerator.MATCH_NO_OPTIONS
    val pattern = patterns.getBestPattern(fields.skeleton.replace("j", hour), lengths)
    // Day periods such as `in the morning`, which a document can't choose by, and 24 for nought.
    return RcTimePattern(pattern.replace(Regex("B+"), "a").replace('k', 'H'))
  }

  override fun range(
    fields: RcTimeFields,
    span: RcRangeSpan,
  ): Pair<RcTimePattern, RcTimePattern?> {
    val full = pattern(fields)
    val isTime = 'j' in fields.skeleton
    val start = Date(Instant.parse(if (isTime) "2026-04-05T13:05:07Z" else "2026-04-05T00:00:00Z"))
    val end =
      Date(
        Instant.parse(
          when (span) {
            RcRangeSpan.Half -> "2026-04-05T15:08:09Z"
            RcRangeSpan.Day -> "2026-04-05T15:08:09Z"
            RcRangeSpan.Month -> "2026-04-08T15:08:09Z"
            RcRangeSpan.Year -> "2026-07-08T15:08:09Z"
            RcRangeSpan.Apart -> "2028-07-08T15:08:09Z"
          },
        ),
      )
    // On the same day the start is before noon, when it isn't the same half.
    if (span == RcRangeSpan.Day) start.time -= 12 * 3_600_000L
    val skeleton = fields.skeleton.replace("m?", "m").replace("j", hour)
    val formatter = DateIntervalFormat.getInstance(skeleton, locale)
    formatter.timeZone = TimeZone.GMT_ZONE
    val value = formatter.formatToValue(DateInterval(start.time, end.time))
    val text = value.toString()
    val position = ConstrainedFieldPosition()
    val fieldsAt = ArrayList<Triple<DateFormat.Field, Int, Int>>()
    var endsFrom = 0
    while (value.nextPosition(position)) {
      val field = position.field
      if (field is DateFormat.Field) fieldsAt += Triple(field, position.start, position.limit)
      else if (position.fieldValue == 1) endsFrom = position.start
    }
    // What is before the end's own part goes with the start, and what is after it with the end.
    fun part(from: Int, until: Int, at: Date): RcTimePattern {
      val pattern = StringBuilder()
      var next = from
      fun literal(to: Int) {
        if (to > next)
          pattern.append("'").append(text.substring(next, to).replace("'", "''")).append("'")
      }
      for ((field, first, last) in fieldsAt) {
        if (first < from || last > until) continue
        literal(first)
        pattern.append(symbol(field, text.substring(first, last), at, full))
        next = last
      }
      literal(until)
      return RcTimePattern(pattern.toString())
    }
    if (endsFrom == 0) return part(0, text.length, start) to null
    return part(0, endsFrom, start) to part(endsFrom, text.length, end)
  }

  /** The letters that write [field] of [at] as [text], those of [full] first. */
  private fun symbol(field: DateFormat.Field, text: String, at: Date, full: RcTimePattern): String {
    val letters = SYMBOLS[field].orEmpty()
    val candidates =
      full.parts.filterIsInstance<RcTimePattern.Part.Field>().map { it.symbol to it.length } +
        letters.flatMap { letter -> (1..5).map { letter to it } }
    return candidates
      .filter { (letter, _) -> letter in letters }
      .map { (letter, length) -> letter.toString().repeat(length) }
      .firstOrNull {
        val format = SimpleDateFormat(it, locale)
        format.timeZone = TimeZone.GMT_ZONE
        format.format(at) == text
      } ?: "'${text.replace("'", "''")}'"
  }

  override fun names(symbol: Char, length: Int): List<String> =
    when (symbol) {
      'G' -> (if (length == 4) symbols.eraNames else symbols.eras).toList().take(2)
      'a' -> symbols.amPmStrings.toList()
      'M',
      'L' -> symbols.getMonths(context(symbol == 'L'), width(length)).toList().take(12)
      else -> {
        val days = symbols.getWeekdays(context(symbol == 'c'), width(length))
        // From Sunday, at 1.
        days.toList().subList(2, 8) + days[1]
      }
    }

  private fun context(alone: Boolean) =
    if (alone) DateFormatSymbols.STANDALONE else DateFormatSymbols.FORMAT

  private fun width(length: Int) =
    when (length) {
      4 -> DateFormatSymbols.WIDE
      5 -> DateFormatSymbols.NARROW
      else -> DateFormatSymbols.ABBREVIATED
    }

  override fun relativeTime(amount: Long, unit: RcTimeUnit, width: RcTextWidth): String {
    val style =
      when (width) {
        RcTextWidth.Long -> RelativeDateTimeFormatter.Style.LONG
        RcTextWidth.Short -> RelativeDateTimeFormatter.Style.SHORT
        RcTextWidth.Narrow -> RelativeDateTimeFormatter.Style.NARROW
      }
    val context = DisplayContext.CAPITALIZATION_NONE
    val formatter = RelativeDateTimeFormatter.getInstance(locale, null, style, context)
    if (amount == 0L) {
      return formatter.format(
        RelativeDateTimeFormatter.Direction.PLAIN,
        RelativeDateTimeFormatter.AbsoluteUnit.NOW,
      )
    }
    val direction =
      if (amount < 0) RelativeDateTimeFormatter.Direction.LAST
      else RelativeDateTimeFormatter.Direction.NEXT
    val units = RelativeDateTimeFormatter.RelativeUnit.valueOf(unit.name.uppercase() + "S")
    return formatter.format(abs(amount).toDouble(), direction, units)
  }

  override fun duration(parts: List<Pair<Long, RcTimeUnit>>, width: RcTextWidth): String {
    val measures = parts.map { (amount, unit) -> Measure(amount, UNITS.getValue(unit.cldr)) }
    return measureFormat(width, NumberFormat.getInstance(locale))
      .formatMeasures(*measures.toTypedArray())
  }

  private fun measureFormat(width: RcTextWidth, numbers: NumberFormat): MeasureFormat {
    val formatWidth =
      when (width) {
        RcTextWidth.Long -> MeasureFormat.FormatWidth.WIDE
        RcTextWidth.Short -> MeasureFormat.FormatWidth.SHORT
        RcTextWidth.Narrow -> MeasureFormat.FormatWidth.NARROW
      }
    return MeasureFormat.getInstance(locale, formatWidth, numbers)
  }

  override fun number(
    value: Double,
    format: RcNumberFormat,
    unit: String?,
    width: RcTextWidth,
  ): String {
    val percent = unit == RcUnits.PERCENT
    val numbers =
      if (percent) NumberFormat.getPercentInstance(locale) else NumberFormat.getInstance(locale)
    numbers.minimumIntegerDigits = format.minimumInteger
    numbers.minimumFractionDigits = format.minimumFraction
    numbers.maximumFractionDigits = format.maximumFraction
    if (!format.grouping.appliesTo(value)) numbers.isGroupingUsed = false
    return when {
      percent -> numbers.format(value / 100)
      unit == null -> numbers.format(value)
      else ->
        UNITS[unit]?.let { measureFormat(width, numbers).format(Measure(value, it)) }
          ?: "${numbers.format(value)}\u00A0${RcUnits.SYMBOLS[unit]}"
    }
  }

  override fun zoneName(zone: String, epochMillis: Long, symbol: Char, length: Int): String {
    val format = SimpleDateFormat(symbol.toString().repeat(length), locale)
    format.timeZone = TimeZone.getTimeZone(zone)
    return format.format(Date(epochMillis))
  }
}

private fun Date(instant: Instant) = Date(instant.toEpochMilliseconds())

/** What a pattern writes each field with. */
private val SYMBOLS =
  mapOf(
    DateFormat.Field.ERA to "G",
    DateFormat.Field.YEAR to "y",
    DateFormat.Field.MONTH to "ML",
    DateFormat.Field.DAY_OF_MONTH to "d",
    DateFormat.Field.DAY_OF_WEEK to "Ec",
    DateFormat.Field.AM_PM to "a",
    DateFormat.Field.HOUR0 to "K",
    DateFormat.Field.HOUR1 to "h",
    DateFormat.Field.HOUR_OF_DAY0 to "H",
    DateFormat.Field.MINUTE to "m",
    DateFormat.Field.SECOND to "s",
    DateFormat.Field.MILLISECOND to "S",
    DateFormat.Field.TIME_ZONE to "zOv",
  )

private val RcTimeUnit.cldr: String
  get() = name.lowercase()

private val UNITS: Map<String, MeasureUnit> by lazy {
  MeasureUnit.getAvailable().associateBy { it.subtype }
}
