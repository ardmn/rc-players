package ee.schimke.composeai.rclocalised.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rclocalised.RcDateTime
import ee.schimke.composeai.rclocalised.RcDuration
import ee.schimke.composeai.rclocalised.RcDurationBetween
import ee.schimke.composeai.rclocalised.RcGrouping
import ee.schimke.composeai.rclocalised.RcInstant
import ee.schimke.composeai.rclocalised.RcNumber
import ee.schimke.composeai.rclocalised.RcNumberFormat
import ee.schimke.composeai.rclocalised.RcNumberPattern
import ee.schimke.composeai.rclocalised.RcPlural
import ee.schimke.composeai.rclocalised.RcPluralCategory
import ee.schimke.composeai.rclocalised.RcRelativeTime
import ee.schimke.composeai.rclocalised.RcTextWidth
import ee.schimke.composeai.rclocalised.RcTimeBetween
import ee.schimke.composeai.rclocalised.RcTimeFields
import ee.schimke.composeai.rclocalised.RcTimePattern
import ee.schimke.composeai.rclocalised.RcTimePhase
import ee.schimke.composeai.rclocalised.RcTimeRange
import ee.schimke.composeai.rclocalised.RcTimeUnit
import ee.schimke.composeai.rclowering.RcFloats
import ee.schimke.composeai.rclowering.RcLoweringNote.Change
import ee.schimke.composeai.rclowering.lowerExtensions
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcLongConstant
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.RcTimeSnapshot
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.time.Instant
import kotlinx.datetime.UtcOffset
import kotlinx.datetime.asTimeZone
import kotlinx.datetime.toLocalDateTime

/** What a player with no extension shows of a lowered document. */
val LoweredTextTest by testSuite {
  val patterns =
    mapOf(
      "EEE d MMM, HH:mm" to "Mon 20 Apr, 19:35",
      "EEEE, d. MMMM yyyy" to "Monday, 20. April 2026",
      "dd/MM/yy" to "20/04/26",
      "h:mm:ss a" to "7:35:07 PM",
      "hh K H" to "07 7 19",
      "s.SSS" to "7.089",
      "D DDD" to "110 110",
      "y G" to "2026 AD",
      "HH:mm x xx xxx X" to "19:35 +0530 +0530 +05:30 +0530",
      "O OOOO" to "GMT+5:30 GMT+05:30",
    )
  val instants =
    mapOf(
      "a fixed time" to Case(RcInstant.Fixed(MOMENT)),
      "the time it is" to Case(RcInstant.Now),
      "seconds" to
        Case(RcInstant.Seconds(50), RcIntegerConstant(50, (MOMENT / 1000).toInt()), named(50, INT)),
      "milliseconds" to Case(RcInstant.Millis(50), RcLongConstant(50, MOMENT), named(50, LONG)),
      "ISO text" to Case(RcInstant.Iso(50), RcTextData(50, "2026-04-20T14:05:07.089Z")),
      "constant seconds" to
        Case(RcInstant.Seconds(50), RcIntegerConstant(50, (MOMENT / 1000).toInt())),
    )
  for ((pattern, expected) in patterns) {
    for ((name, case) in instants) {
      test("$pattern of $name") {
        val wholeSeconds =
          name in listOf("the time it is", "seconds", "milliseconds", "constant seconds")
        val text = if (wholeSeconds) expected.replace(".089", ".000") else expected
        val operation = RcDateTime(OUT, case.instant, RcTimePattern(pattern), 0)
        assertEquals(text, played(case.values + operation).text())
      }
    }
  }

  // Leap years, the ends of years and of centuries.
  val days =
    listOf(
      "1901-12-31T00:00:00Z" to "Tue 31 Dec 1901 365",
      "1960-03-01T00:00:00Z" to "Tue 1 Mar 1960 61",
      "1969-12-31T18:29:59Z" to "Wed 31 Dec 1969 365",
      "1970-01-01T00:00:00Z" to "Thu 1 Jan 1970 1",
      "1999-12-31T23:59:59Z" to "Fri 31 Dec 1999 365",
      "2000-02-29T12:00:00Z" to "Tue 29 Feb 2000 60",
      "2000-03-01T00:00:00Z" to "Wed 1 Mar 2000 61",
      "2024-12-31T00:00:00Z" to "Tue 31 Dec 2024 366",
      "2025-01-01T00:00:00Z" to "Wed 1 Jan 2025 1",
      "2037-07-15T08:00:00Z" to "Wed 15 Jul 2037 196",
    )
  for ((iso, expected) in days) {
    test("$iso from its seconds is $expected") {
      val seconds = (Instant.parse(iso).epochSeconds).toInt()
      // 0 is no time, so the first one is a second later.
      val value = RcIntegerConstant(50, if (seconds == 0) 1 else seconds)
      val operation = RcDateTime(OUT, RcInstant.Seconds(50), RcTimePattern("EEE d MMM y D"), 0)
      assertEquals(expected, played(listOf(value, named(50, INT), operation), offset = 0).text())
    }
    // How long ago it is is counted from 1970.
    if (Instant.parse(iso).epochSeconds >= 0)
      test("$iso from its milliseconds is as many seconds") {
        val at = Instant.parse(iso).toEpochMilliseconds().coerceAtLeast(3_600_000L)
        val values = listOf(RcLongConstant(50, at), named(50, LONG))
        val now = at + 5 * 60_000
        val operation = RcRelativeTime(OUT, RcInstant.Millis(50), RcTextWidth.Long, 0)
        assertEquals("5 minutes ago", played(values + operation, now).text())
        assertEquals("5 minutes ago", played(values + operation, now, offset = -34_200).text())
      }
  }

  val fields =
    listOf(
      Triple("jm", MOMENT, "7:35\u202FPM"),
      Triple("jm?", MOMENT, "7:35\u202FPM"),
      Triple("jm?", MOMENT - 35 * 60_000, "7\u202FPM"),
      Triple("yMMMEEEdjm", MOMENT, "Mon, Apr 20, 2026, 7:35\u202FPM"),
      Triple("yMd", MOMENT, "4/20/2026"),
    )
  for ((skeleton, at, expected) in fields) {
    test("the fields $skeleton at $at are $expected") {
      val operation = RcDateTime(OUT, RcInstant.Fixed(at), RcTimeFields(skeleton), 0)
      assertEquals(expected, played(listOf(operation)).text())
    }
  }

  val zones =
    mapOf(
      "Asia/Tokyo" to "23:05 GMT+9",
      "" to "19:35 GMT+5:30",
      "Mars/Base" to "19:35 GMT+5:30",
    )
  for ((zone, expected) in zones) for (instant in listOf(RcInstant.Fixed(MOMENT), RcInstant.Now)) {
    test("in the zone '$zone' $instant is $expected") {
      val format = RcTimePattern("HH:mm O")
      val values = listOf(RcTextData(50, zone))
      assertEquals(expected, played(values + RcDateTime(OUT, instant, format, 50)).text())
    }
  }

  for ((zone, hour) in mapOf("" to "19:35", "UTC" to "14:05")) {
    for ((pattern, text) in mapOf("HH:mm" to hour, "HH:mm:ss" to "$hour:07")) {
      test("a clock in the zone '$zone' as $pattern follows the time it shows") {
        val time = RcDateTime(OUT, RcInstant.Now, RcTimePattern(pattern), 50)
        val operations = listOf(RcTextData(50, zone), time)
        assertEquals(text, played(operations).text())
        val lowered =
          document(operations).lowerExtensions(listOf(RcLocalisedTextLowering())).document
        // A player that has nothing else to draw wakes for the clocks that a document reads.
        assertEquals("ss" in pattern, lowered.reads(RcSystemVariables.TIME_IN_SEC))
        assertTrue(lowered.reads(RcSystemVariables.TIME_IN_MIN))
      }
    }
  }

  for ((start, expected) in mapOf(100 to 0.5f, 101 to -0.5f, 0 to 0f)) {
    test("from the host's $start seconds to 100.5 is $expected") {
      val values = listOf(RcIntegerConstant(50, start), named(50, INT))
      val end = RcInstant.Fixed(100_500)
      val between = RcTimeBetween(OUT, RcInstant.Seconds(50), end, RcTimeUnit.Second)
      assertEquals(expected, played(values + between).float(OUT))
    }
  }

  // Whether it is set, which isn't whether it is after 1970.
  for ((millis, expected) in
    mapOf(1L to "00:00", 1_800_000L to "00:30", -1L to "23:59", -1_800_000L to "23:30")) {
    for (zone in listOf("", "UTC")) {
      test("$millis milliseconds is a time in the zone '$zone'") {
        val zoned = listOf(RcLongConstant(50, millis), named(50, LONG), RcTextData(51, zone))
        val time = RcDateTime(OUT, RcInstant.Millis(50), RcTimePattern("HH:mm"), 51)
        assertEquals(expected, played(zoned + time, offset = 0).text())
        val phase = RcTimePhase(OUT, RcInstant.Millis(50), RcInstant.Fixed(MOMENT + HOUR))
        assertEquals(1, played(zoned + phase).integer(OUT))
      }
    }
  }
  test("seconds before 1970 are a time") {
    val values = listOf(RcIntegerConstant(50, -1_000_000_000), named(50, INT))
    val phase = RcTimePhase(OUT, RcInstant.Seconds(50), RcInstant.Fixed(MOMENT + HOUR))
    assertEquals(1, played(values + phase).integer(OUT))
  }

  val minute = RcInstant.Fixed(MOMENT - MOMENT % MINUTE)
  val other = RcInstant.Fixed(MOMENT)
  val live = RcInstant.Seconds(50)
  val now = RcInstant.Now
  val clocks =
    mapOf(
      "a relative time" to (RcRelativeTime(OUT, minute, RcTextWidth.Long, 0) to true),
      "a duration" to (RcDurationBetween(OUT, now, minute, RcTextWidth.Long, 2) to true),
      "minutes to a time" to (RcTimeBetween(OUT, now, minute, RcTimeUnit.Minute) to true),
      "hours to a whole minute" to (RcTimeBetween(OUT, now, minute, RcTimeUnit.Hour) to false),
      "hours to another time" to (RcTimeBetween(OUT, now, other, RcTimeUnit.Hour) to true),
      "hours to the host's time" to (RcTimeBetween(OUT, now, live, RcTimeUnit.Hour) to true),
      "a phase of whole minutes" to (RcTimePhase(OUT, minute, minute) to false),
      "a phase of another time" to (RcTimePhase(OUT, minute, other) to true),
      "a phase of the host's times" to (RcTimePhase(OUT, live, live) to true),
    )
  for ((name, clock) in clocks) {
    val (operation, everySecond) = clock
    test("$name is worked out every ${if (everySecond) "second" else "minute"}") {
      val values = listOf(RcIntegerConstant(50, 0), named(50, INT))
      val lowered =
        document(values + operation).lowerExtensions(listOf(RcLocalisedTextLowering())).document
      assertEquals(everySecond, lowered.reads(RcSystemVariables.TIME_IN_SEC))
      assertEquals(!everySecond, lowered.reads(RcSystemVariables.TIME_IN_MIN))
    }
  }

  for ((name, instant, value) in
    listOf(
      Triple("seconds", RcInstant.Seconds(50), listOf(RcIntegerConstant(50, 0), named(50, INT))),
      Triple("milliseconds", RcInstant.Millis(50), listOf(RcLongConstant(50, 0), named(50, LONG))),
      Triple("constant seconds", RcInstant.Seconds(50), listOf(RcIntegerConstant(50, 0))),
      Triple("ISO text", RcInstant.Iso(50), listOf(RcTextData(50, ""))),
    )) {
    val operations =
      listOf(
        RcDateTime(OUT, instant, RcTimeFields("yMMMEEEdjmz"), 0),
        RcRelativeTime(OUT, instant, RcTextWidth.Short, 7),
        RcTimeRange(OUT, instant, RcInstant.Now, RcTimeFields("jm"), 0),
        RcDurationBetween(OUT, instant, RcInstant.Now, RcTextWidth.Short, 2),
      )
    for (operation in operations) {
      test("no $name is an empty ${operation::class.simpleName}") {
        assertEquals("", played(value + operation).text())
      }
    }
  }

  val distances =
    listOf(
      0L to "now",
      44_000L to "now",
      45_000L to "1 minute ago",
      -45_000L to "in 1 minute",
      90_000L to "2 minutes ago",
      44 * MINUTE to "44 minutes ago",
      45 * MINUTE to "1 hour ago",
      -3 * HOUR to "in 3 hours",
      21 * HOUR to "21 hours ago",
      22 * HOUR to "1 day ago",
      6 * DAY to "6 days ago",
      8 * DAY to "1 week ago",
      -20 * DAY to "in 3 weeks",
      40 * DAY to "1 month ago",
      300 * DAY to "10 months ago",
      800 * DAY to "2 years ago",
      14 * 365 * DAY to "14 years ago",
    )
  for ((after, expected) in distances) {
    test("$after ms after it, a time is $expected") {
      val wholeSecond = MOMENT - MOMENT % 1000
      val operation = RcRelativeTime(OUT, RcInstant.Fixed(wholeSecond), RcTextWidth.Long, 0)
      assertEquals(expected, played(listOf(operation), wholeSecond + after).text())
    }
  }
  test("from a week away a relative time is the date") {
    val operation = RcRelativeTime(OUT, RcInstant.Fixed(MOMENT), RcTextWidth.Short, 7)
    assertEquals("5 days ago", played(listOf(operation), MOMENT + 5 * DAY).text())
    assertEquals("Apr 20, 2026", played(listOf(operation), MOMENT + 7 * DAY).text())
    assertEquals("in 2 hr.", played(listOf(operation), MOMENT - 2 * HOUR).text())
  }

  val ranges =
    listOf(
      Range("jm", 45 * MINUTE, "7:35\u2009–\u20098:20\u202FPM"),
      Range("jm", 5 * HOUR, "4/20/2026, 7:35\u202FPM\u2009–\u20094/21/2026, 12:35\u202FAM"),
      Range("jm", -5 * HOUR, "7:35\u202FPM"),
      Range("MMMdjm", 45 * MINUTE, "Apr 20, 7:35\u2009–\u20098:20\u202FPM"),
      Range("MMMdjm", 2 * DAY, "Apr 20, 7:35\u202FPM\u2009–\u2009Apr 22, 7:35\u202FPM"),
      Range("MMMd", 2 * DAY, "Apr 20\u2009–\u200922"),
      Range("MMMd", HOUR, "Apr 20"),
    )
  for (range in ranges) {
    test("$range") {
      val end = RcInstant.Fixed(MOMENT + range.length)
      val operation = RcTimeRange(OUT, RcInstant.Fixed(MOMENT), end, RcTimeFields(range.fields), 0)
      assertEquals(range.expected, played(listOf(operation)).text())
      val values = listOf(RcLongConstant(50, MOMENT), named(50, LONG))
      assertEquals(
        range.expected,
        played(values + operation.copy(start = RcInstant.Millis(50))).text(),
      )
    }
  }

  val durations =
    listOf(
      Triple(0f, 2, "0 sec"),
      Triple(3_900f, 2, "1 hr, 5 min"),
      Triple(-3_900f, 2, "1 hr, 5 min"),
      Triple(3_580f, 1, "1 hr"),
      Triple(3_600f, 3, "1 hr"),
      Triple(93_784f, 4, "1 day, 2 hr, 3 min, 4 sec"),
      Triple(93_784f, 2, "1 day, 2 hr"),
      Triple(86_399f, 2, "1 day"),
      Triple(172_805f, 4, "2 days, 5 sec"),
      Triple(59.6f, 2, "1 min"),
    )
  for ((seconds, units, expected) in durations) {
    test("$seconds seconds in $units units are $expected") {
      val operation = RcDuration(OUT, RcFloats.literal(seconds), RcTextWidth.Short, units)
      assertEquals(expected, played(listOf(operation)).text())
      val values = listOf(RcFloatConstant(50, RcFloats.literal(seconds)), named(50, FLOAT))
      assertEquals(expected, played(values + operation.copy(seconds = RcFloats.value(50))).text())
    }
  }
  for ((before, expected) in mapOf(5_400 to "1h 30m", 61 to "1m 1s", 0 to "0s", -90 to "1m 30s")) {
    test("$before seconds before the end, $expected is between now and it") {
      val end = RcInstant.Fixed(1_776_700_000_000)
      val text = RcDurationBetween(OUT, RcInstant.Now, end, RcTextWidth.Narrow, 2)
      val number = RcTimeBetween(OUT, RcInstant.Now, end, RcTimeUnit.Minute)
      val now = 1_776_700_000_000 - before * 1_000L
      assertEquals(expected, played(listOf(text), now).text())
      assertEquals(before / 60f, played(listOf(number), now).float(OUT))
    }
  }

  for ((now, phase) in mapOf(MOMENT - 1000 to 0, MOMENT + 1000 to 1, MOMENT + HOUR + 1000 to 2)) {
    test("$now is phase $phase") {
      val operation = RcTimePhase(OUT, RcInstant.Fixed(MOMENT), RcInstant.Fixed(MOMENT + HOUR))
      assertEquals(phase, played(listOf(operation), now).integer(OUT))
      val values = listOf(RcLongConstant(50, MOMENT), named(50, LONG))
      val live = operation.copy(start = RcInstant.Millis(50))
      assertEquals(phase, played(values + live, now).integer(OUT))
    }
  }

  val numbers =
    listOf(
      Triple(21.5f, "celsius", RcNumberFormat()),
      Triple(21.3f, "celsius", RcNumberFormat()),
      Triple(-3.25f, "", RcNumberFormat()),
      Triple(0f, "percent", RcNumberFormat(maximumFraction = 0)),
      Triple(42.6f, "percent", RcNumberFormat(maximumFraction = 0)),
      Triple(1f, "mile", RcNumberFormat()),
      Triple(1_234.5f, "", RcNumberFormat(minimumFraction = 2)),
      Triple(1_234.5f, "", RcNumberFormat(grouping = RcGrouping.Never, maximumFraction = 1)),
      Triple(1_234f, "", RcNumberFormat(grouping = RcGrouping.Min2)),
      Triple(98_765f, "", RcNumberFormat(grouping = RcGrouping.Min2)),
      Triple(9f, "", RcNumberFormat(minimumInteger = 3)),
      Triple(1_250.5f, "", RcNumberPattern("~#,##0.00 'talks'").format),
      Triple(0.05f, "", RcNumberFormat()),
      Triple(2_000_000f, "", RcNumberFormat()),
      // Halves go to the even digit.
      Triple(0.5f, "", RcNumberFormat(maximumFraction = 0)),
      Triple(-0.5f, "", RcNumberFormat(maximumFraction = 0)),
      Triple(2.5f, "", RcNumberFormat(maximumFraction = 0)),
      Triple(-2.5f, "", RcNumberFormat(maximumFraction = 0)),
      Triple(3.5f, "", RcNumberFormat(maximumFraction = 0)),
      Triple(0.49999997f, "", RcNumberFormat(maximumFraction = 0)),
      Triple(1.15f, "", RcNumberFormat(maximumFraction = 1)),
      Triple(0.125f, "", RcNumberFormat()),
      Triple(0.375f, "", RcNumberFormat()),
      Triple(1.055f, "", RcNumberFormat()),
      Triple(-1.055f, "", RcNumberFormat()),
      Triple(1.0549999f, "", RcNumberFormat()),
      Triple(1.065f, "", RcNumberFormat()),
      Triple(1.0650001f, "", RcNumberFormat()),
      Triple(0.45f, "", RcNumberFormat(maximumFraction = 1)),
      Triple(0.45000002f, "", RcNumberFormat(maximumFraction = 1)),
      Triple(1.0005f, "", RcNumberFormat(maximumFraction = 3)),
      // More digits than an integer or a float has room for.
      Triple(3_000f, "", RcNumberFormat(maximumFraction = 6)),
      Triple(-3_000.1f, "", RcNumberFormat(maximumFraction = 6)),
      Triple(12_345.678f, "", RcNumberFormat(maximumFraction = 3)),
      Triple(999_999.94f, "", RcNumberFormat(maximumFraction = 1)),
      Triple(100_000_000f, "", RcNumberFormat(minimumFraction = 2)),
      Triple(20_304_050f, "byte", RcNumberFormat()),
      Triple(20_304_050f, "", RcNumberFormat(grouping = RcGrouping.Never)),
      Triple(2_000_000_000f, "", RcNumberFormat()),
      Triple(2_000_000_000f, "", RcNumberFormat(grouping = RcGrouping.Min2)),
    )
  for (width in listOf(RcTextWidth.Short, RcTextWidth.Long)) for ((value, unit, format) in
    numbers) {
    test("$value as a $width number in '$unit' as $format is the same live") {
      val operation = RcNumber(OUT, RcFloats.literal(value), unit, width, format)
      val expected = played(listOf(operation)).text()
      val values = listOf(RcFloatConstant(50, RcFloats.literal(value)), named(50, FLOAT))
      assertEquals(expected, played(values + operation.copy(value = RcFloats.value(50))).text())
    }
  }

  val number = RcFloats.value(50)
  val ofNumbers =
    mapOf(
      "a number" to RcNumber(OUT, number, "celsius", RcTextWidth.Long, RcNumberFormat(2, 1, 2)),
      "a whole number" to RcNumber(OUT, number, "", RcTextWidth.Short, RcNumberFormat(1, 0, 0)),
      "a price" to
        RcNumber(OUT, number, "", RcTextWidth.Short, RcNumberPattern("'EUR' 0.00 'each'").format),
      "a duration" to RcDuration(OUT, number, RcTextWidth.Long, 2),
      "a plural" to RcPlural(OUT, number, "en", mapOf(RcPluralCategory.Other to 60)),
    )
  for ((name, operation) in ofNumbers) {
    for (value in listOf(Float.NaN, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY)) {
      test("$name has no text while it is of $value") {
        val values = listOf(RcFloatConstant(50, RcFloats.literal(value)), named(50, FLOAT))
        assertEquals("", played(values + RcTextData(60, "# items") + operation).text())
      }
    }
    test("$name has no text while it is divided by 0") {
      val none = RcFloatConstant(51, RcFloats.literal(0f))
      val words = listOf(RcFloats.literal(1f), RcFloats.value(51), RcFloats.DIVIDE)
      val values = listOf(none, named(51, FLOAT), RcFloatExpression(50, words, null))
      assertEquals("", played(values + RcTextData(60, "# items") + operation).text())
    }
  }

  val polish =
    mapOf(
      0f to "0 minut",
      1f to "jedna minuta",
      2f to "2 minuty",
      5f to "5 minut",
      22f to "22 minuty",
      112f to "112 minut",
      1.5f to "1.5 minuty!",
      1_202f to "1,202 minuty",
    )
  for ((count, expected) in polish) {
    test("$count in Polish is $expected") {
      val forms =
        listOf(
          RcTextData(60, "# minuty!"),
          RcTextData(61, "jedna minuta"),
          RcTextData(62, "# minuty"),
          RcTextData(63, "# minut"),
        )
      val operation =
        RcPlural(
          OUT,
          RcFloats.value(50),
          "pl",
          mapOf(
            RcPluralCategory.Other to 60,
            RcPluralCategory.One to 61,
            RcPluralCategory.Few to 62,
            RcPluralCategory.Many to 63,
          ),
        )
      val value = RcFloatConstant(50, RcFloats.literal(count))
      assertEquals(expected, played(forms + value + operation).text())
      assertEquals(expected, played(forms + value + named(50, FLOAT) + operation).text())
    }
  }

  for ((count, expected) in
    mapOf(-1f to "a single item", -2f to "-2 items", 1f to "a single item")) {
    test("$count of what has no number for one is $expected") {
      val forms = listOf(RcTextData(60, "# items"), RcTextData(61, "a single item"))
      val categories = mapOf(RcPluralCategory.Other to 60, RcPluralCategory.One to 61)
      val operation = RcPlural(OUT, RcFloats.value(50), "en", categories)
      val value = RcFloatConstant(50, RcFloats.literal(count))
      assertEquals(expected, played(forms + value + operation).text())
      assertEquals(expected, played(forms + value + named(50, FLOAT) + operation).text())
    }
  }

  val counts =
    listOf(0f, 1f, 2f, 5f, 0.05f, 1.1f, 1.2f, 1.5f, 1.11f, 2.1f, 21.21f, 1e6f, 3e6f, 1_000_100f)
  for (language in listOf("en", "hr", "is", "da", "lv", "fr", "es", "cs", "ar")) for (count in
    counts) {
    test("$count in the plural of $language is the same live") {
      val forms = RcPluralCategory.entries.mapIndexed { at, it -> RcTextData(60 + at, "# $it") }
      val categories = RcPluralCategory.entries.mapIndexed { at, it -> it to 60 + at }.toMap()
      val operation = RcPlural(OUT, RcFloats.value(50), language, categories)
      val value = RcFloatConstant(50, RcFloats.literal(count))
      val expected = played(forms + value + operation).text()
      assertEquals(expected, played(forms + value + named(50, FLOAT) + operation).text())
    }
  }

  test("a lowered document has no vendor's operations left, and says so in its header") {
    val lowered =
      document(listOf(RcRelativeTime(OUT, RcInstant.Now, RcTextWidth.Long, 7)))
        .lowerExtensions(listOf(RcLocalisedTextLowering()))
    assertTrue(lowered.document.operations.none { it is RcExtensionOperation })
    assertEquals(emptyList(), lowered.notes)
  }
  test("a time that is ISO text of the host's is fixed, and that is a note") {
    val values = listOf(RcTextData(50, "2026-04-20T14:05:07Z"), named(50, TEXT))
    val operation = RcDateTime(OUT, RcInstant.Iso(50), RcTimeFields.Time, 0)
    val lowered = document(values + operation).lowerExtensions(listOf(RcLocalisedTextLowering()))
    assertEquals(listOf(Change.Fixed), lowered.notes.map { it.change })
  }
}

private const val MOMENT = 1_776_693_907_089 // Monday 2026-04-20T14:05:07.089Z
private const val MINUTE = 60_000L
private const val HOUR = 60 * MINUTE
private const val DAY = 24 * HOUR
private const val OUT = 45
private const val INT = RcNamedVariable.INT_TYPE
private const val LONG = RcNamedVariable.LONG_TYPE
private const val FLOAT = RcNamedVariable.FLOAT_TYPE
private const val TEXT = RcNamedVariable.STRING_TYPE

private class Case(val instant: RcInstant, vararg values: RcOperation) {
  val values: List<RcOperation> = values.toList()
}

private data class Range(val fields: String, val length: Long, val expected: String)

/** A name the host may set the value by, so that it is no constant. */
private fun named(id: Int, type: Int) = RcNamedVariable(id, type, "USER:value$id")

private fun document(operations: List<RcOperation>) =
  RcDocument(RcHeader(RcVersion(1, 1, 0)), operations)

private fun RcDocument.reads(id: Int) =
  operations.filterIsInstance<RcIntegerExpression>().any { expression ->
    expression.values.indices.any { expression.isMarked(it) && expression.values[it] == id }
  }

/** [operations] lowered, written and read back, and played for a reader half past from UTC. */
private fun played(
  operations: List<RcOperation>,
  now: Long = MOMENT,
  offset: Int = 19_800,
): RcPlayerState {
  val lowered = document(operations).lowerExtensions(listOf(RcLocalisedTextLowering())).document
  val read = RcDocumentCodec.decode(RcDocumentCodec.encode(lowered))
  val clock =
    object : RcTimeSource {
      override fun currentTimeMillis() = now

      override fun snapshot(epochMillis: Long): RcTimeSnapshot {
        val zone = UtcOffset(seconds = offset).asTimeZone()
        val local = Instant.fromEpochMilliseconds(epochMillis).toLocalDateTime(zone)
        return RcTimeSnapshot(
          epochMillis,
          local.year,
          local.month.ordinal + 1,
          local.day,
          local.dayOfYear,
          local.hour,
          local.minute,
          local.second,
          local.dayOfWeek.ordinal + 1,
          offset,
        )
      }
    }
  val state = RcPlayerState(read, timeSource = clock)
  state.beginFrame(0f)
  state.applyContentStateOperations(RcDocumentLinker.link(read).operations)
  return state
}

private fun RcPlayerState.text() = text(OUT)
