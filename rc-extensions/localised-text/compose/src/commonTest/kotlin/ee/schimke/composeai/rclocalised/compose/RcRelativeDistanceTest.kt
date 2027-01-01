package ee.schimke.composeai.rclocalised.compose

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rclocalised.RcTimeUnit
import kotlin.test.assertEquals

/** What is the same in every language: which units a time is told in, and how it is rounded. */
val RcRelativeDistanceTest by testSuite {
  val minute = 60L
  val hour = 60 * minute
  val day = 24 * hour
  val distances =
    listOf(
      0L to RcDurationPart(0, RcTimeUnit.Second),
      44L to RcDurationPart(0, RcTimeUnit.Second),
      -45L to RcDurationPart(-1, RcTimeUnit.Minute),
      89L to RcDurationPart(1, RcTimeUnit.Minute),
      90L to RcDurationPart(2, RcTimeUnit.Minute),
      44 * minute to RcDurationPart(44, RcTimeUnit.Minute),
      45 * minute to RcDurationPart(1, RcTimeUnit.Hour),
      -21 * hour to RcDurationPart(-21, RcTimeUnit.Hour),
      22 * hour to RcDurationPart(1, RcTimeUnit.Day),
      -6 * day to RcDurationPart(-6, RcTimeUnit.Day),
      7 * day to RcDurationPart(1, RcTimeUnit.Week),
      30 * day to RcDurationPart(1, RcTimeUnit.Month),
      364 * day to RcDurationPart(11, RcTimeUnit.Month),
      -365 * day to RcDurationPart(-1, RcTimeUnit.Year),
      730 * day to RcDurationPart(2, RcTimeUnit.Year),
    )
  for ((seconds, expected) in distances) {
    test("$seconds seconds from now is ${expected.amount} ${expected.unit}") {
      assertEquals(expected, relativeDistance(seconds * 1000, dateAfterDays = 0))
    }
  }

  test("from the day it is asked to, it is a date") {
    assertEquals(
      RcDurationPart(-6, RcTimeUnit.Day),
      relativeDistance(-6 * day * 1000, dateAfterDays = 7),
    )
    assertEquals(null, relativeDistance(-7 * day * 1000, dateAfterDays = 7))
  }

  val durations =
    listOf(
      Triple(0L, 2, "0 Second"),
      Triple(59L, 2, "59 Second"),
      Triple(3_900L, 2, "1 Hour 5 Minute"),
      Triple(3_600L, 2, "1 Hour"),
      Triple(3_929L, 2, "1 Hour 5 Minute"),
      Triple(3_930L, 2, "1 Hour 6 Minute"),
      Triple(3_930L, 3, "1 Hour 5 Minute 30 Second"),
      Triple(3_580L, 1, "1 Hour"),
      Triple(day - 1, 2, "1 Day"),
      Triple(day + 5 * minute, 2, "1 Day"),
      Triple(day + 5 * minute, 3, "1 Day 5 Minute"),
    )
  for ((seconds, units, expected) in durations) {
    test("$seconds seconds in $units units is $expected") {
      val parts = durationParts(seconds, units).joinToString(" ") { "${it.amount} ${it.unit}" }
      assertEquals(expected, parts)
    }
  }

  val moment = 1_776_693_900_000
  val texts =
    listOf(
      Triple("2026-04-20T14:05:00Z", null, moment),
      Triple("2026-04-20T16:05:00+02:00", null, moment),
      Triple("2026-04-20T16:05:00+02:00", "Asia/Tokyo", moment),
      Triple("2026-04-20T14:05", "UTC", moment),
      // In the middle of the day that the clocks change, and in the other half of the year.
      Triple("2026-03-29T12:00", "Europe/Rome", 1_774_778_400_000),
      Triple("2026-01-05T09:30:15", "America/New_York", 1_767_623_415_000),
      Triple("0026-04-20T14:05", "UTC", -61_337_210_100_000),
      Triple("0000-04-20T14:05", "UTC", -62_157_664_500_000),
      Triple("2026-04-20", null, null),
      Triple("tomorrow", null, null),
      Triple("", null, null),
    )
  for ((text, zone, expected) in texts) {
    test("'$text' ${zone.orEmpty()} is $expected") { assertEquals(expected, isoMillis(text, zone)) }
  }
}
