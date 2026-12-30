package ee.schimke.composeai.rclocalised.compose

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rclocalised.RcNumberFormat
import ee.schimke.composeai.rclocalised.RcTextWidth
import ee.schimke.composeai.rclocalised.RcTimeFields
import ee.schimke.composeai.rclocalised.RcTimeUnit
import ee.schimke.composeai.rclocalised.RcUnits
import kotlin.test.assertEquals

/** The desktop's words. ICU4J's version is fixed, so they are too until it is moved. */
val IcuLocaleFormatterTest by testSuite {
  val monday = 1_776_693_900_000 // 2026-04-20T14:05:00Z
  val later = monday + 45 * 60_000
  val dayTime = RcTimeFields.Weekday + RcTimeFields.Time

  val short = RcTextWidth.Short
  val long = RcTextWidth.Long
  val narrow = RcTextWidth.Narrow
  val cases =
    listOf(
      case("en", "now", "now") { relativeTime(0, RcTimeUnit.Second, short) },
      case("en", "past", "5 min. ago") { relativeTime(-5, RcTimeUnit.Minute, short) },
      case("en", "one", "1 minute ago") { relativeTime(-1, RcTimeUnit.Minute, long) },
      case("en", "future", "in 2h") { relativeTime(2, RcTimeUnit.Hour, narrow) },
      case("de", "past", "vor 5 Minuten") { relativeTime(-5, RcTimeUnit.Minute, long) },
      case("fr", "future", "dans 10 minutes") { relativeTime(10, RcTimeUnit.Minute, long) },
      case("pl", "few", "2 godziny temu") { relativeTime(-2, RcTimeUnit.Hour, long) },
      case("ja", "past", "5 分前") { relativeTime(-5, RcTimeUnit.Minute, short) },
      case("en-US", "time", "Mon 2:05 PM") { dateTime(monday, dayTime, null) },
      case("en-GB", "time", "Mon 14:05") { dateTime(monday, dayTime, null) },
      case("de", "zone", "Mo., 16:05") { dateTime(monday, dayTime, "Europe/Berlin") },
      case("de", "unknown zone", "Mo., 14:05") { dateTime(monday, dayTime, "Mars/Base") },
      case("fr", "date", "20 avr. 2026") { dateTime(monday, RcTimeFields.Date, null) },
      case("en-US", "date", "Apr 20, 2026") { dateTime(monday, RcTimeFields.Date, null) },
      case("en-US", "range", "2:05 – 2:50 PM") {
        timeRange(monday, later, RcTimeFields.Time, null)
      },
      case("de", "range", "14:05–14:50 Uhr") {
        timeRange(monday, later, RcTimeFields.Time, null)
      },
      case("en", "duration", "1 hr, 5 min") { duration(HOUR_AND_FIVE, short) },
      case("de", "duration", "1 Stunde, 5 Minuten") { duration(HOUR_AND_FIVE, long) },
      case("de", "temperature", "21,5 °C") {
        number(21.5, RcNumberFormat(1, 0, 1), "celsius", short)
      },
      case("en", "power", "1,250.5 W") { number(1250.5, RcNumberFormat(1, 0, 1), "watt", short) },
      case("fr", "percent", "42 %") {
        number(42.0, RcNumberFormat(1, 0, 0), RcUnits.PERCENT, short)
      },
      case("en", "decimals", "3.10") { number(3.1, RcNumberFormat(1, 2, 2), null, short) },
    )
  for (case in cases) {
    test("${case.language}: ${case.what} is ${case.expected}") {
      val formatter = platformLocaleFormatter(RcLocaleSettings(case.language, "UTC"))
      assertEquals(case.expected, formatter.(case.text)().plainSpaces())
    }
  }

  for ((hour24, expected) in listOf(true to "14:05", false to "2:05 PM")) {
    test("the reader's own clock is kept: 24 hours, $hour24") {
      val formatter = platformLocaleFormatter(RcLocaleSettings("en", "UTC", hour24))
      assertEquals(expected, formatter.dateTime(monday, RcTimeFields.Time, null).plainSpaces())
    }
  }

  val formatter = platformLocaleFormatter(RcLocaleSettings("en"))
  for (unit in RcUnits.ALL) {
    test("ICU has a word for $unit") {
      val word = formatter.number(2.0, RcNumberFormat(1, 0, 0), unit, long)
      assertEquals(false, word == withSymbol("2", unit), word)
    }
  }
}

private fun case(
  language: String,
  what: String,
  expected: String,
  text: RcLocaleFormatter.() -> String,
) = Case(language, what, expected, text)

private class Case(
  val language: String,
  val what: String,
  val expected: String,
  val text: RcLocaleFormatter.() -> String,
)

private val HOUR_AND_FIVE =
  listOf(RcDurationPart(1, RcTimeUnit.Hour), RcDurationPart(5, RcTimeUnit.Minute))

/** Languages put spaces of many widths between their words, which look alike here. */
private fun String.plainSpaces(): String = replace(Regex("[\\u00A0\\u2009\\u202F]"), " ")
