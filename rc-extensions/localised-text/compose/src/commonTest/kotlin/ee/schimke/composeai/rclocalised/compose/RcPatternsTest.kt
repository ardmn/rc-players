package ee.schimke.composeai.rclocalised.compose

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rclocalised.RcDateFields
import ee.schimke.composeai.rclocalised.RcDateLength
import ee.schimke.composeai.rclocalised.RcGrouping
import ee.schimke.composeai.rclocalised.RcNumberFormat
import ee.schimke.composeai.rclocalised.RcNumberPattern
import ee.schimke.composeai.rclocalised.RcTextWidth
import ee.schimke.composeai.rclocalised.RcTimeFields
import ee.schimke.composeai.rclocalised.RcTimeFormat
import ee.schimke.composeai.rclocalised.RcTimePattern
import ee.schimke.composeai.rclocalised.RcTimePrecision
import ee.schimke.composeai.rclocalised.RcUnits
import ee.schimke.composeai.rclocalised.RcYearStyle
import ee.schimke.composeai.rclocalised.RcZoneStyle
import kotlin.test.assertEquals

/** ICU4X's patterns and field sets, which every platform's formatter has to write the same. */
val RcPatternsTest by testSuite {
  val moment = 1_776_693_907_089 // Monday 2026-04-20T14:05:07.089Z
  val midnight = 1_767_225_600_000 // Thursday 2026-01-01T00:00:00Z

  val patterns =
    listOf(
      Written("en", "EEE d MMM, HH:mm", "Mon 20 Apr, 14:05"),
      Written("de", "EEEE, d. MMMM yyyy", "Montag, 20. April 2026"),
      // The weekday in a date, and alone.
      Written("de", "EEE", "Mo."),
      Written("de", "ccc", "Mo"),
      Written("es", "d 'de' MMMM 'de' y", "20 de abril de 2026"),
      // A month in a date, and one on its own.
      Written("pl", "d MMMM", "20 kwietnia"),
      Written("pl", "LLLL", "kwiecień"),
      Written("ja", "y年MMMMd日 EEEE", "2026年4月20日 月曜日"),
      Written("ja", "MMMMM LLLLL MMM LLL", "4 4 4月 4月"),
      Written("fi", "MMMMM LLLLL", "H H"),
      Written("en", "dd/MM/yy", "20/04/26"),
      Written("en", "hh:mm:ss a", "02:05:07 PM"),
      Written("en", "H 'o''clock'", "14 o'clock"),
      Written("en", "h a", "12 AM", midnight),
      Written("en", "K HH", "0 00", midnight),
      Written("en", "s.S s.SS s.SSS", "7.0 7.08 7.089"),
      Written("en", "D DDD", "110 110"),
      Written("en", "DDD", "001", midnight),
      Written("en", "y G", "2026 AD"),
      Written("en", "EEEEE MMMMM", "M A"),
      Written("en", "HH:mm x xx xxx", "19:35 +0530 +0530 +05:30", zone = "Asia/Kolkata"),
      Written("en", "HH:mm x XXX", "10:05 -04 -04:00", zone = "America/New_York"),
      Written("en", "X XXX", "Z Z"),
      // Paris in 1900, before zones were whole minutes.
      Written(
        "en",
        "xxx xxxx XXXXX",
        "+00:09 +000921 +00:09:21",
        -2_208_988_800_000L,
        "Europe/Paris",
      ),
      Written("en", "z O OOOO", "EDT GMT-4 GMT-04:00", zone = "America/New_York"),
      Written("en", "zzzz", "Eastern Daylight Time", zone = "America/New_York"),
      Written("en", "v vvvv", "ET Eastern Time", zone = "America/New_York"),
      // The digits are the language's too, and so is the calendar.
      Written("ar-EG", "dd/MM", "٢٠/٠٤"),
      Written("fa", "y D", "۱۴۰۵ ۳۱"),
      Written("zh-u-ca-chinese", "y", "43"),
      Written("ko-u-ca-dangi", "yy", "43"),
      // The sixth month a second time, on 1 August 2025.
      Written("en-u-ca-chinese", "M MM", "6bis 06bis", 1_754_006_400_000L),
      // The first day of an era, 1 May 2019, which isn't the first of a year.
      Written("en-u-ca-japanese", "y D", "1 121", 1_556_668_800_000L),
      Written("ja-u-ca-japanese", "y yy", "1 01", 1_556_668_800_000L),
      Written("ja-u-ca-chinese", "M/d", "3/4"),
      // Where a browser has a name for the month and no number.
      Written("he-u-ca-hebrew", "MM", "08"),
      Written("en-u-nu-deva", "HH:mm", "१४:०५"),
    )
  for (case in patterns) {
    test("${case.language}: ${case.pattern} is ${case.expected}") {
      val text = written(case.language, RcTimePattern(case.pattern), case.at ?: moment, case.zone)
      assertEquals(case.expected, text.plainSpaces())
    }
  }

  val day = RcDateFields.YearMonthDay
  val minute = RcTimePrecision.MinuteOptional
  val fields =
    listOf(
      RcTimeFields.of(day) to "Apr 20, 2026",
      RcTimeFields.of(day, length = RcDateLength.Long) to "April 20, 2026",
      RcTimeFields.of(day, length = RcDateLength.Short) to "4/20/26",
      RcTimeFields.of(day, length = RcDateLength.Short, yearStyle = RcYearStyle.Full) to
        "4/20/2026",
      RcTimeFields.of(day, yearStyle = RcYearStyle.WithEra) to "Apr 20, 2026 AD",
      RcTimeFields.of(RcDateFields.YearMonth, length = RcDateLength.Long) to "April 2026",
      RcTimeFields.of(time = RcTimePrecision.Hour) to "2 PM",
      RcTimeFields.of(time = RcTimePrecision.Second) to "2:05:07 PM",
      RcTimeFields.of(time = RcTimePrecision.Subsecond1) to "2:05:07.0 PM",
      RcTimeFields.of(time = RcTimePrecision.Minute, aligned = true) to "02:05 PM",
      RcTimeFields.of(time = minute) to "2:05 PM",
    )
  for ((format, expected) in fields) {
    test("the fields ${format.skeleton} are $expected") {
      assertEquals(expected, written("en-US", format, moment, null).plainSpaces())
    }
  }

  for ((pattern, expected) in
    listOf("h:mm a" to "hh:mm a", "HH:mm" to "HH:mm", "H 'h' mm" to "HH 'h' mm")) {
    test("the hour of $pattern made wide is $expected") {
      assertEquals(expected, withWideHour(pattern))
    }
  }

  val zones =
    mapOf(
      RcZoneStyle.SpecificShort to "EDT",
      RcZoneStyle.SpecificLong to "Eastern Daylight Time",
      RcZoneStyle.LocalizedOffsetShort to "GMT-4",
      RcZoneStyle.LocalizedOffsetLong to "GMT-04:00",
      RcZoneStyle.GenericShort to "ET",
      RcZoneStyle.GenericLong to "Eastern Time",
    )
  for ((style, expected) in zones) {
    test("the zone alone, $style, is $expected") {
      val format = RcTimeFields.of(zone = style)
      assertEquals(expected, written("en-US", format, moment, "America/New_York"))
    }
  }

  test("a minute that is nought is left out, in the zone that is shown") {
    val format = RcTimeFields.of(time = minute)
    assertEquals("12 AM", written("en-US", format, midnight, null).plainSpaces())
    assertEquals("5:30 AM", written("en-US", format, midnight, "Asia/Kolkata").plainSpaces())
  }

  val numbers =
    listOf(
      Number("en", 1234.5, "#,##0.00", "1,234.50"),
      Number("de", 1234.5, "#,##0.00", "1.234,50"),
      Number("fr", 1234567.0, "#,##0", "1 234 567"),
      Number("hi", 1234567.0, "#,##0", "12,34,567"),
      Number("en", 1234.5, "0.00", "1234.50"),
      Number("en", 7.0, "000", "007"),
      Number("en", 0.125, "0.##", "0.12"),
      Number("en", -5.0, "≈#,##0' pts'", "-≈5 pts"),
      Number("ar-EG", 1234.0, "0", "١٢٣٤"),
    )
  for (case in numbers) {
    test("${case.language}: ${case.value} as ${case.pattern} is ${case.expected}") {
      val format = RcNumberPattern(case.pattern).format
      assertEquals(case.expected, number(case.language, case.value, format))
    }
  }

  test("a percentage has the language's sign, where the language has it") {
    val format = RcNumberPattern("0.0%").format
    assertEquals("12.5%", number("en", 12.5, format, RcUnits.PERCENT))
    assertEquals("12,5 %", number("de", 12.5, format, RcUnits.PERCENT))
  }

  for ((value, expected) in listOf(1234.0 to "1234", 12345.0 to "12,345", -12345.0 to "-12,345")) {
    test("grouped from five digits on, $value is $expected") {
      assertEquals(expected, number("en", value, RcNumberFormat(grouping = RcGrouping.Min2)))
    }
  }
}

private fun written(language: String, format: RcTimeFormat, at: Long, zone: String?): String =
  platformLocaleFormatter(RcLocaleSettings(language, "UTC")).dateTime(at, format, zone)

private fun number(language: String, value: Double, format: RcNumberFormat, unit: String? = null) =
  affixed(format, value) {
      platformLocaleFormatter(RcLocaleSettings(language))
        .number(it, format, unit, RcTextWidth.Short)
    }
    .plainSpaces()

private class Written(
  val language: String,
  val pattern: String,
  val expected: String,
  val at: Long? = null,
  val zone: String? = null,
)

private class Number(
  val language: String,
  val value: Double,
  val pattern: String,
  val expected: String,
)

/** Languages put spaces of many widths between their words, which look alike here. */
private fun String.plainSpaces(): String = replace(Regex("[\\u00A0\\u2009\\u202F]"), " ")
