package ee.schimke.composeai.rclocalised.compose

import com.ibm.icu.text.DateIntervalFormat
import com.ibm.icu.text.DateTimePatternGenerator
import com.ibm.icu.text.DisplayContext
import com.ibm.icu.text.MeasureFormat
import com.ibm.icu.text.NumberFormat
import com.ibm.icu.text.RelativeDateTimeFormatter
import com.ibm.icu.text.SimpleDateFormat
import com.ibm.icu.util.DateInterval
import com.ibm.icu.util.Measure
import com.ibm.icu.util.MeasureUnit
import com.ibm.icu.util.TimeZone
import com.ibm.icu.util.ULocale
import ee.schimke.composeai.rclocalised.RcNumberFormat
import ee.schimke.composeai.rclocalised.RcTextWidth
import ee.schimke.composeai.rclocalised.RcTimeFields
import ee.schimke.composeai.rclocalised.RcTimeFormat
import ee.schimke.composeai.rclocalised.RcTimePattern
import ee.schimke.composeai.rclocalised.RcTimeUnit
import ee.schimke.composeai.rclocalised.RcUnits
import java.util.Date
import kotlin.math.abs

internal actual fun zoneOffsetSeconds(zone: String?, epochMillis: Long): Int? {
  val timeZone = if (zone == null) deviceZone() else TimeZone.getTimeZone(zone)
  return if (timeZone.id == TimeZone.UNKNOWN_ZONE_ID) null
  else timeZone.getOffset(epochMillis) / 1000
}

internal actual fun deviceTimeZone(): String = java.util.TimeZone.getDefault().id

/** Java's, since ICU4J keeps the first default it had. */
private fun deviceZone(): TimeZone = TimeZone.getTimeZone(deviceTimeZone())

public actual fun platformLocaleFormatter(settings: RcLocaleSettings): RcLocaleFormatter =
  IcuLocaleFormatter(settings)

/**
 * ICU's formatter: ICU4J's on the desktop, and on Android its own (`android.icu`), for which the
 * build changes the imports. It is held to what Android has had since API 24.
 */
private class IcuLocaleFormatter(private val settings: RcLocaleSettings) : RcLocaleFormatter {
  private val locale = ULocale.forLanguageTag(settings.language)

  override val timeZone: String?
    get() = settings.timeZone

  /** The hour in a skeleton: the 24-hour clock's, the 12-hour one's, or the language's own. */
  private val hour =
    when (settings.hour24) {
      true -> "H"
      false -> "h"
      null -> {
        val pattern = DateTimePatternGenerator.getInstance(locale).getBestPattern("j")
        if (pattern.any { it == 'H' || it == 'k' }) "H" else "h"
      }
    }

  private val relative =
    RcTextWidth.entries.associateWith { width ->
      lazy(LazyThreadSafetyMode.NONE) {
        val style =
          when (width) {
            RcTextWidth.Long -> RelativeDateTimeFormatter.Style.LONG
            RcTextWidth.Short -> RelativeDateTimeFormatter.Style.SHORT
            RcTextWidth.Narrow -> RelativeDateTimeFormatter.Style.NARROW
          }
        val context = DisplayContext.CAPITALIZATION_NONE
        RelativeDateTimeFormatter.getInstance(locale, null, style, context)
      }
    }

  override fun relativeTime(amount: Long, unit: RcTimeUnit, width: RcTextWidth): String {
    val formatter = relative.getValue(width).value
    if (amount == 0L) {
      return formatter.format(
        RelativeDateTimeFormatter.Direction.PLAIN,
        RelativeDateTimeFormatter.AbsoluteUnit.NOW,
      )
    }
    val direction =
      if (amount < 0) RelativeDateTimeFormatter.Direction.LAST
      else RelativeDateTimeFormatter.Direction.NEXT
    val relativeUnit =
      when (unit) {
        RcTimeUnit.Second -> RelativeDateTimeFormatter.RelativeUnit.SECONDS
        RcTimeUnit.Minute -> RelativeDateTimeFormatter.RelativeUnit.MINUTES
        RcTimeUnit.Hour -> RelativeDateTimeFormatter.RelativeUnit.HOURS
        RcTimeUnit.Day -> RelativeDateTimeFormatter.RelativeUnit.DAYS
        RcTimeUnit.Week -> RelativeDateTimeFormatter.RelativeUnit.WEEKS
        RcTimeUnit.Month -> RelativeDateTimeFormatter.RelativeUnit.MONTHS
        RcTimeUnit.Year -> RelativeDateTimeFormatter.RelativeUnit.YEARS
      }
    return formatter.format(abs(amount).toDouble(), direction, relativeUnit)
  }

  private fun skeleton(fields: RcTimeFields) = fields.skeleton.replace("j", hour)

  /** The language's pattern for [fields], with an hour of two digits when that is asked for. */
  private fun pattern(fields: RcTimeFields): String {
    val lengths =
      if ("jj" in fields.skeleton) DateTimePatternGenerator.MATCH_HOUR_FIELD_LENGTH
      else DateTimePatternGenerator.MATCH_NO_OPTIONS
    return DateTimePatternGenerator.getInstance(locale).getBestPattern(skeleton(fields), lengths)
  }

  private fun timeZone(id: String?): TimeZone =
    listOfNotNull(id, settings.timeZone).map(TimeZone::getTimeZone).firstOrNull {
      it.id != TimeZone.UNKNOWN_ZONE_ID
    } ?: deviceZone()

  override fun dateTime(epochMillis: Long, format: RcTimeFormat, timeZone: String?): String {
    val zone = timeZone(timeZone)
    val formatter =
      when (format) {
        is RcTimeFields -> SimpleDateFormat(pattern(format.at(zone.id, epochMillis)), locale)
        is RcTimePattern -> SimpleDateFormat(format.pattern, locale)
      }
    formatter.timeZone = zone
    return formatter.format(Date(epochMillis))
  }

  override fun timeRange(
    startMillis: Long,
    endMillis: Long,
    fields: RcTimeFields,
    timeZone: String?,
  ): String {
    val zone = timeZone(timeZone)
    val shown = fields.at(zone.id, startMillis, endMillis)
    val formatter = DateIntervalFormat.getInstance(skeleton(shown), locale)
    formatter.timeZone = zone
    return formatter.format(DateInterval(startMillis, endMillis))
  }

  override fun duration(parts: List<RcDurationPart>, width: RcTextWidth): String {
    val measures = parts.map { (amount, unit) ->
      val measureUnit =
        when (unit) {
          RcTimeUnit.Second -> MeasureUnit.SECOND
          RcTimeUnit.Minute -> MeasureUnit.MINUTE
          RcTimeUnit.Hour -> MeasureUnit.HOUR
          RcTimeUnit.Day -> MeasureUnit.DAY
          RcTimeUnit.Week -> MeasureUnit.WEEK
          RcTimeUnit.Month -> MeasureUnit.MONTH
          RcTimeUnit.Year -> MeasureUnit.YEAR
        }
      Measure(amount, measureUnit)
    }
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
          ?: withSymbol(numbers.format(value), unit)
    }
  }
}

/** ICU's units by name. Older versions of Android don't have them all. */
private val UNITS: Map<String, MeasureUnit> by lazy {
  MeasureUnit.getAvailable().associateBy { it.subtype }
}
