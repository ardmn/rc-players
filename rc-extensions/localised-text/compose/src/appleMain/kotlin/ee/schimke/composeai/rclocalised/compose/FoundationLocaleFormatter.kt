package ee.schimke.composeai.rclocalised.compose

import androidx.compose.runtime.Composable
import androidx.compose.ui.text.intl.Locale
import ee.schimke.composeai.rclocalised.RcNumberFormat
import ee.schimke.composeai.rclocalised.RcTextWidth
import ee.schimke.composeai.rclocalised.RcTimeFields
import ee.schimke.composeai.rclocalised.RcTimeFormat
import ee.schimke.composeai.rclocalised.RcTimePattern
import ee.schimke.composeai.rclocalised.RcTimeUnit
import ee.schimke.composeai.rclocalised.RcUnits
import platform.Foundation.NSCalendar
import platform.Foundation.NSDate
import platform.Foundation.NSDateComponents
import platform.Foundation.NSDateComponentsFormatter
import platform.Foundation.NSDateComponentsFormatterUnitsStyleAbbreviated
import platform.Foundation.NSDateComponentsFormatterUnitsStyleFull
import platform.Foundation.NSDateComponentsFormatterUnitsStyleShort
import platform.Foundation.NSDateFormatter
import platform.Foundation.NSDateIntervalFormatter
import platform.Foundation.NSFormattingUnitStyle
import platform.Foundation.NSFormattingUnitStyleLong
import platform.Foundation.NSFormattingUnitStyleMedium
import platform.Foundation.NSFormattingUnitStyleShort
import platform.Foundation.NSLocale
import platform.Foundation.NSMeasurement
import platform.Foundation.NSMeasurementFormatter
import platform.Foundation.NSMeasurementFormatterUnitOptionsProvidedUnit
import platform.Foundation.NSNumber
import platform.Foundation.NSNumberFormatter
import platform.Foundation.NSNumberFormatterDecimalStyle
import platform.Foundation.NSNumberFormatterPercentStyle
import platform.Foundation.NSRelativeDateTimeFormatter
import platform.Foundation.NSRelativeDateTimeFormatterStyleNamed
import platform.Foundation.NSRelativeDateTimeFormatterStyleNumeric
import platform.Foundation.NSRelativeDateTimeFormatterUnitsStyleAbbreviated
import platform.Foundation.NSRelativeDateTimeFormatterUnitsStyleFull
import platform.Foundation.NSRelativeDateTimeFormatterUnitsStyleShort
import platform.Foundation.NSTimeZone
import platform.Foundation.NSUnit
import platform.Foundation.NSUnitElectricCurrent
import platform.Foundation.NSUnitElectricPotentialDifference
import platform.Foundation.NSUnitEnergy
import platform.Foundation.NSUnitIlluminance
import platform.Foundation.NSUnitLength
import platform.Foundation.NSUnitMass
import platform.Foundation.NSUnitPower
import platform.Foundation.NSUnitPressure
import platform.Foundation.NSUnitSpeed
import platform.Foundation.NSUnitTemperature
import platform.Foundation.NSUnitVolume
import platform.Foundation.currentLocale
import platform.Foundation.dateWithTimeIntervalSince1970
import platform.Foundation.localTimeZone
import platform.Foundation.localeWithLocaleIdentifier
import platform.Foundation.timeZoneWithName

internal actual fun zoneOffsetSeconds(zone: String?, epochMillis: Long): Int? {
  val timeZone =
    if (zone == null) NSTimeZone.localTimeZone else NSTimeZone.timeZoneWithName(zone) ?: return null
  return timeZone.secondsFromGMTForDate(date(epochMillis)).toInt()
}

internal actual fun deviceTimeZone(): String = NSTimeZone.localTimeZone.name

private fun date(epochMillis: Long) = NSDate.dateWithTimeIntervalSince1970(epochMillis / 1000.0)

public actual fun platformLocaleFormatter(settings: RcLocaleSettings): RcLocaleFormatter =
  FoundationLocaleFormatter(settings)

@Composable
public actual fun currentLocaleSettings(): RcLocaleSettings =
  RcLocaleSettings(Locale.current.toLanguageTag())

/** Foundation's formatter, on Apple's platforms. */
private class FoundationLocaleFormatter(private val settings: RcLocaleSettings) :
  RcLocaleFormatter {
  /** The reader's own locale when it is their language: it knows the clock they have chosen. */
  private val locale: NSLocale =
    if (settings.language == Locale.current.toLanguageTag()) NSLocale.currentLocale
    else NSLocale.localeWithLocaleIdentifier(settings.language)

  override val timeZone: String?
    get() = settings.timeZone

  override fun relativeTime(amount: Long, unit: RcTimeUnit, width: RcTextWidth): String {
    val formatter = NSRelativeDateTimeFormatter()
    formatter.locale = locale
    formatter.unitsStyle =
      when (width) {
        RcTextWidth.Long -> NSRelativeDateTimeFormatterUnitsStyleFull
        RcTextWidth.Short -> NSRelativeDateTimeFormatterUnitsStyleShort
        RcTextWidth.Narrow -> NSRelativeDateTimeFormatterUnitsStyleAbbreviated
      }
    // Named has a word for now, and also for a day ago, which isn't always yesterday.
    formatter.dateTimeStyle =
      if (amount == 0L) NSRelativeDateTimeFormatterStyleNamed
      else NSRelativeDateTimeFormatterStyleNumeric
    val shown = if (amount == 0L) RcTimeUnit.Second else unit
    return formatter.localizedStringFromDateComponents(
      components(listOf(RcDurationPart(amount, shown))),
    )
  }

  private fun components(parts: List<RcDurationPart>) =
    NSDateComponents().apply {
      for ((amount, unit) in parts) {
        when (unit) {
          RcTimeUnit.Second -> second = amount
          RcTimeUnit.Minute -> minute = amount
          RcTimeUnit.Hour -> hour = amount
          RcTimeUnit.Day -> day = amount
          RcTimeUnit.Week -> weekOfMonth = amount
          RcTimeUnit.Month -> month = amount
          RcTimeUnit.Year -> year = amount
        }
      }
    }

  private fun template(fields: RcTimeFields) =
    when (settings.hour24) {
      true -> fields.skeleton.replace('j', 'H')
      false -> fields.skeleton.replace('j', 'h')
      null -> fields.skeleton
    }

  private fun timeZone(id: String?): NSTimeZone =
    listOfNotNull(id, settings.timeZone).firstNotNullOfOrNull { NSTimeZone.timeZoneWithName(it) }
      ?: NSTimeZone.localTimeZone

  override fun dateTime(epochMillis: Long, format: RcTimeFormat, timeZone: String?): String {
    val zone = timeZone(timeZone)
    val formatter = NSDateFormatter()
    formatter.timeZone = zone
    when (format) {
      is RcTimeFields -> {
        formatter.locale = locale
        val fields = format.at(zone.name, epochMillis)
        formatter.setLocalizedDateFormatFromTemplate(template(fields))
        if ("jj" in fields.skeleton) formatter.dateFormat = withWideHour(formatter.dateFormat)
      }
      is RcTimePattern -> {
        // Not the reader's own locale, which would change the pattern's clock to theirs.
        formatter.locale = NSLocale.localeWithLocaleIdentifier(settings.language)
        formatter.dateFormat = format.pattern
      }
    }
    return formatter.stringFromDate(date(epochMillis))
  }

  override fun timeRange(
    startMillis: Long,
    endMillis: Long,
    fields: RcTimeFields,
    timeZone: String?,
  ): String {
    val formatter = NSDateIntervalFormatter()
    formatter.locale = locale
    val zone = timeZone(timeZone)
    formatter.timeZone = zone
    formatter.dateTemplate = template(fields.at(zone.name, startMillis, endMillis))
    return formatter.stringFromDate(date(startMillis), toDate = date(endMillis))
  }

  override fun duration(parts: List<RcDurationPart>, width: RcTextWidth): String {
    val formatter = NSDateComponentsFormatter()
    // Its language is its calendar's.
    formatter.calendar =
      (NSCalendar.currentCalendar.copy() as NSCalendar).also { it.locale = locale }
    formatter.unitsStyle =
      when (width) {
        RcTextWidth.Long -> NSDateComponentsFormatterUnitsStyleFull
        RcTextWidth.Short -> NSDateComponentsFormatterUnitsStyleShort
        RcTextWidth.Narrow -> NSDateComponentsFormatterUnitsStyleAbbreviated
      }
    return formatter.stringFromDateComponents(components(parts)).orEmpty()
  }

  override fun number(
    value: Double,
    format: RcNumberFormat,
    unit: String?,
    width: RcTextWidth,
  ): String {
    val percent = unit == RcUnits.PERCENT
    val numbers = NSNumberFormatter()
    numbers.locale = locale
    numbers.numberStyle =
      if (percent) NSNumberFormatterPercentStyle else NSNumberFormatterDecimalStyle
    numbers.minimumIntegerDigits = format.minimumInteger.toULong()
    numbers.minimumFractionDigits = format.minimumFraction.toULong()
    numbers.maximumFractionDigits = format.maximumFraction.toULong()
    if (!format.grouping.appliesTo(value)) numbers.usesGroupingSeparator = false
    fun write(number: Double) = numbers.stringFromNumber(NSNumber(double = number)).orEmpty()
    if (percent) return write(value / 100)
    if (unit == null) return write(value)
    val measured = UNITS[unit]?.invoke() ?: return withSymbol(write(value), unit)
    val formatter = NSMeasurementFormatter()
    formatter.locale = locale
    // As given, and not turned into what the reader's country uses.
    formatter.unitOptions = NSMeasurementFormatterUnitOptionsProvidedUnit
    formatter.unitStyle = width.unitStyle
    formatter.numberFormatter = numbers
    return formatter.stringFromMeasurement(NSMeasurement(doubleValue = value, unit = measured))
  }

  private val RcTextWidth.unitStyle: NSFormattingUnitStyle
    get() =
      when (this) {
        RcTextWidth.Long -> NSFormattingUnitStyleLong
        RcTextWidth.Short -> NSFormattingUnitStyleMedium
        RcTextWidth.Narrow -> NSFormattingUnitStyleShort
      }
}

/** Foundation's units. The others are written with their symbols. */
private val UNITS: Map<String, () -> NSUnit> =
  mapOf(
    "celsius" to { NSUnitTemperature.celsius },
    "fahrenheit" to { NSUnitTemperature.fahrenheit },
    "kelvin" to { NSUnitTemperature.kelvin },
    "millimeter" to { NSUnitLength.millimeters },
    "centimeter" to { NSUnitLength.centimeters },
    "meter" to { NSUnitLength.meters },
    "kilometer" to { NSUnitLength.kilometers },
    "inch" to { NSUnitLength.inches },
    "foot" to { NSUnitLength.feet },
    "mile" to { NSUnitLength.miles },
    "gram" to { NSUnitMass.grams },
    "kilogram" to { NSUnitMass.kilograms },
    "ounce" to { NSUnitMass.ounces },
    "pound" to { NSUnitMass.poundsMass },
    "milliliter" to { NSUnitVolume.milliliters },
    "liter" to { NSUnitVolume.liters },
    "meter-per-second" to { NSUnitSpeed.metersPerSecond },
    "kilometer-per-hour" to { NSUnitSpeed.kilometersPerHour },
    "mile-per-hour" to { NSUnitSpeed.milesPerHour },
    "hectopascal" to { NSUnitPressure.hectopascals },
    "lux" to { NSUnitIlluminance.lux },
    "volt" to { NSUnitElectricPotentialDifference.volts },
    "ampere" to { NSUnitElectricCurrent.amperes },
    "watt" to { NSUnitPower.watts },
    "kilowatt" to { NSUnitPower.kilowatts },
    "kilowatt-hour" to { NSUnitEnergy.kilowattHours },
  )
