package ee.schimke.composeai.rclocalised

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

val RcLocalisedTextTest by testSuite {
  val time = RcTimeFields.Weekday + RcTimeFields.Time
  val operations =
    listOf(
      RcRelativeTime(50, RcInstant.Seconds(51), RcTextWidth.Short, 7),
      RcDateTime(50, RcInstant.Fixed(1_776_693_900_123), time, 0),
      RcDateTime(50, RcInstant.Fixed(1), RcTimePattern("EEE d 'de' MMM, HH:mm"), 53),
      RcTimeRange(50, RcInstant.Millis(51), RcInstant.Iso(52), RcTimeFields.Time, 53),
      RcDuration(50, RcFloatWord.literal(90f), RcTextWidth.Narrow, 2),
      RcNumber(
        50,
        RcFloatWord(0x7fc00000 or 51),
        "kilowatt-hour",
        RcTextWidth.Long,
        RcNumberFormat(2, 1, 3, RcGrouping.Min2, "≈", "!"),
      ),
      RcPlural(
        50,
        RcFloatWord.literal(3f),
        "pl",
        mapOf(RcPluralCategory.Few to 51, RcPluralCategory.Other to 52),
      ),
      RcTimePhase(50, RcInstant.Seconds(51), RcInstant.Seconds(52)),
      RcTimeBetween(50, RcInstant.Seconds(51), RcInstant.Now, RcTimeUnit.Day),
      RcDurationBetween(50, RcInstant.Now, RcInstant.Iso(52), RcTextWidth.Long, 4),
    )
  for (operation in operations) {
    test("${operation.codec.spec.name} reads back as it was written") {
      val writer = RcWireWriter()
      @Suppress("UNCHECKED_CAST")
      (operation.codec as RcOperationCodec<RcLocalisedOperation>).encode(writer, operation)
      val reader = RcWireReader(writer.toByteArray())
      assertEquals(operation, operation.codec.decode(reader))
      reader.ensureExhausted()
    }
  }

  test("the time between two is not in a unit whose length varies") {
    assertFailsWith<IllegalArgumentException> {
      RcTimeBetween(50, RcInstant.Now, RcInstant.Fixed(1), RcTimeUnit.Month)
    }
  }

  test("every operation has a number of its own, in the range that is these operations'") {
    val opcodes = RcLocalisedText.codecs.map { it.spec.opcode }
    assertEquals(operations.map { it.opcode }.distinct(), opcodes)
    assertEquals(opcodes.distinct(), opcodes)
    assertTrue(opcodes.all { RcExtendedOpcode.localId(it) in RcLocalisedText.OPCODES })
  }

  test("fields are put in order, whichever way they are added") {
    assertEquals("yMMMEEEdjm", (time + RcTimeFields.Date).skeleton)
  }

  for (skeleton in listOf("", "dM", "m", "js", "jS", "jm?s", "QQQ", "GMMMd", "yyyy")) {
    test("'$skeleton' is refused as fields") {
      assertFailsWith<IllegalArgumentException> { RcTimeFields(skeleton) }
    }
  }

  // The first examples of ICU4X's own documentation, and one of each option.
  val fieldSets =
    mapOf(
      "yMMMd" to RcTimeFields.of(RcDateFields.YearMonthDay),
      "GyMMMd" to RcTimeFields.of(RcDateFields.YearMonthDay, yearStyle = RcYearStyle.WithEra),
      "yyMd" to RcTimeFields.of(RcDateFields.YearMonthDay, length = RcDateLength.Short),
      "MMMMEEEEdjm" to
        RcTimeFields.of(
          RcDateFields.MonthDayWeekday,
          RcTimePrecision.Minute,
          length = RcDateLength.Long,
        ),
      "jjmsSS" to RcTimeFields.of(time = RcTimePrecision.Subsecond2, aligned = true),
      "jm?vvvv" to
        RcTimeFields.of(time = RcTimePrecision.MinuteOptional, zone = RcZoneStyle.GenericLong),
      "yMMMM" to RcTimeFields.of(RcDateFields.YearMonth, length = RcDateLength.Long),
    )
  for ((skeleton, fields) in fieldSets) {
    test("the field set of $skeleton") { assertEquals(skeleton, fields.skeleton) }
  }

  test("a month can't have a time") {
    assertFailsWith<IllegalArgumentException> {
      RcTimeFields.of(RcDateFields.Month, RcTimePrecision.Hour)
    }
  }

  test("a pattern is fields and text") {
    assertEquals(
      listOf(
        RcTimePattern.Part.Field('d', 1),
        RcTimePattern.Part.Literal(" de "),
        RcTimePattern.Part.Field('M', 4),
        RcTimePattern.Part.Literal(", 'o'"),
      ),
      RcTimePattern("d 'de' MMMM, '''o'''").parts,
    )
  }

  for ((expected, fields) in
    listOf(
      "yMMMMd" to RcTimeFields.Date + RcTimeFields.LongDate,
      "yMMMd" to RcTimeFields.LongDate + RcTimeFields.Date,
      "EEEE" to RcTimeFields.Weekday + RcTimeFields.LongWeekday,
      "GyMMMd" to RcTimeFields("Gy") + RcTimeFields.Date,
      "jmsv" to RcTimeFields("jmsz") + RcTimeFields("jm?v"),
    )) {
    test("fields that share some of theirs are $expected") {
      assertEquals(expected, fields.skeleton)
    }
  }

  for (pattern in listOf("", "d de MMMM", "Y", "ddd", "HH 'h", "E e", "EEEEEE")) {
    test("'$pattern' is refused as a pattern of a time") {
      assertFailsWith<IllegalArgumentException> { RcTimePattern(pattern) }
    }
  }

  val numbers =
    mapOf(
      "#,##0.00" to RcNumberFormat(1, 2, 2),
      "0.###" to RcNumberFormat(1, 0, 3, RcGrouping.Never),
      "00" to RcNumberFormat(2, 0, 0, RcGrouping.Never),
      "#" to RcNumberFormat(1, 0, 0, RcGrouping.Never),
      "#,##,##0" to RcNumberFormat(1, 0, 0),
      "~#,##0 'talks'" to RcNumberFormat(1, 0, 0, prefix = "~", suffix = " talks"),
      "0.0 %" to RcNumberFormat(1, 1, 1, RcGrouping.Never),
    )
  for ((pattern, format) in numbers) {
    test("the number pattern $pattern") { assertEquals(format, RcNumberPattern(pattern).format) }
  }

  test("only a pattern with % is a percentage") {
    assertTrue(RcNumberPattern("0.0 %").isPercent)
    assertTrue(!RcNumberPattern("0.0 '%'").isPercent)
  }

  for (pattern in listOf("", "talks", "0.0E0", "\u00A40.00", "0;(0)", "0#", "0.#0", "0,", "@@#")) {
    test("'$pattern' is refused as a pattern of a number") {
      assertFailsWith<IllegalArgumentException> { RcNumberPattern(pattern) }
    }
  }

  val zeroInPortuguese =
    mapOf(
      "pt" to RcPluralCategory.One,
      "pt-BR" to RcPluralCategory.One,
      "pt-PT" to RcPluralCategory.Other,
      "pt_PT" to RcPluralCategory.Other,
      "pt-Latn-PT-u-nu-latn" to RcPluralCategory.Other,
      "pt-u-nu-pt" to RcPluralCategory.One,
    )
  for ((language, category) in zeroInPortuguese) {
    test("0 is $category in $language") {
      assertEquals(category, RcPluralRules.category(language, 0.0))
    }
  }

  test("a plural needs a form for every number") {
    assertFailsWith<IllegalArgumentException> {
      RcPlural(50, RcFloatWord.literal(1f), "en", mapOf(RcPluralCategory.One to 51))
    }
  }
}
