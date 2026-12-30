package ee.schimke.composeai.rclocalised.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rclocalised.RcGrouping
import ee.schimke.composeai.rclocalised.RcNumberFormat
import ee.schimke.composeai.rclocalised.RcTextWidth
import ee.schimke.composeai.rclocalised.RcTimeFields
import ee.schimke.composeai.rclocalised.RcTimePattern
import ee.schimke.composeai.rclocalised.RcTimeUnit
import ee.schimke.composeai.rclocalised.RcUnits
import kotlin.test.assertEquals

/** The English that every platform has says what ICU does. */
val RcEnglishTest by testSuite {
  val icu = icuLanguage("en-US")
  val clock24 = icuLanguage("en-US", hour24 = true)
  // Not those with a day and a year and no month, which ICU writes `2026 (day: 20)`.
  val dates =
    "y yy M MM MMM MMMM EEE EEEE d dd yM yyMM yMMM yMMMM Md MMdd MMMd MMMMd yMd yyMMdd yMMMd " +
      "yMMMMd EEEd MEEEd MMMEEEd MMMMEEEEd yMEEEd yMMMEEEd yMMMMEEEEd Gy GyMMMd GyMd GyMMMEEEd"
  val times = "j jj jm jjm jms jjms jmsS jmsSSS jmz jmzzzz jmO jmv jz jmsz z zzzz O OOOO v vvvv"
  val both = "yMdjm yMMMdjm yMMMMdjm yMMMMEEEEdjm MMMdjm EEEjm EEEEjm EEEdjm yMMMdjmz MMMMdjm djm"
  for (skeleton in "$dates $times $both".split(' ')) {
    test("the pattern for $skeleton") {
      val fields = RcTimeFields(skeleton)
      assertEquals(usualPattern(icu, fields), usualPattern(RcEnglish, fields))
      assertEquals(usualPattern(clock24, fields), usualPattern(RcEnglish(hour24 = true), fields))
    }
  }

  for (width in RcTextWidth.entries) {
    for (unit in RcTimeUnit.entries) for (amount in listOf(-2L, -1L, 0L, 1L, 2L, 44L)) {
      test("a $width relative time of $amount $unit") {
        val expected = icu.relativeTime(amount, unit, width)
        assertEquals(expected, RcEnglish.relativeTime(amount, unit, width))
      }
    }
    val parts = RcTimeUnit.OfDurations.mapIndexed { index, unit -> index + 1L to unit }
    for (count in 1..4) for (more in listOf(0L, 1L, 2_000L)) {
      val shown = parts.takeLast(count).map { it.first + more to it.second }
      test("a $width duration of $shown") {
        assertEquals(icu.duration(shown, width), RcEnglish.duration(shown, width))
      }
    }

    for (unit in RcUnits.ALL + null) {
      for (value in listOf(0.0, 1.0, -1.0, 2.5, -7.0, 21.36, 1_234.0, 98_765.432)) {
        test("$value as a $width number in ${unit ?: "no unit"}") {
          val format = RcNumberFormat(maximumFraction = 1)
          val expected = icu.number(value, format, unit, width)
          assertEquals(expected, RcEnglish.number(value, format, unit, width))
        }
      }
    }
  }

  val formats =
    listOf(
      RcNumberFormat(minimumInteger = 3, maximumFraction = 0),
      RcNumberFormat(minimumFraction = 2, maximumFraction = 4),
      RcNumberFormat(maximumFraction = 6),
      RcNumberFormat(grouping = RcGrouping.Never),
      RcNumberFormat(grouping = RcGrouping.Min2),
    )
  val fractions =
    listOf(
      0.0,
      0.125,
      0.375,
      2.0,
      1_234.5,
      12_345.67891,
      -0.5,
      0.00005,
      0.00015,
      9.99996,
      999.99999,
    ) + listOf(1e13, 40_000_000_000.1, -1.5e18, 3.4028235e38, 1e-12)
  for (format in formats) {
    for (value in fractions) {
      test("$value as $format") {
        val expected = icu.number(value, format, null, RcTextWidth.Short)
        assertEquals(expected, RcEnglish.number(value, format, null, RcTextWidth.Short))
      }
    }
    for (value in listOf(1.0, -1.0, 0.0, 1_001.0)) {
      test("$value metres as $format") {
        val expected = icu.number(value, format, "meter", RcTextWidth.Long)
        assertEquals(expected, RcEnglish.number(value, format, "meter", RcTextWidth.Long))
      }
    }
  }

  for (symbol in "GaMLEc") {
    for (length in 3..5) {
      test("the names for $symbol, $length long") {
        assertEquals(icu.names(symbol, length), RcEnglish.names(symbol, length))
      }
    }
  }

  for (fields in
    listOf(
      "jm",
      "jms",
      "MMMdjm",
      "yMMMEEEdjm",
      "MMMd",
      "yMMMd",
      "yMMMMd",
      "MMMEEEd",
      "y",
      "Gy",
      "GyMMMd",
      "yMMM",
      "yMMMM",
      "yM",
      "MMM",
      "EEE",
    )) {
    for (span in RcRangeSpan.entries) {
      val isTime = 'j' in fields
      if (!isTime && span < RcRangeSpan.Month) continue
      test("a range of $fields that is ${span.name} apart") {
        val written =
          RcEnglish.range(RcTimeFields(fields), span).toList().map { it?.parts?.map(::usual) }
        assertEquals(
          icu.range(RcTimeFields(fields), span).toList().map { it?.parts?.map(::usual) },
          written,
        )
      }
    }
  }
}

/** The pattern of [language] for [fields], with the [usual] names. */
private fun usualPattern(language: RcLanguage, fields: RcTimeFields): String =
  language.pattern(fields).pattern.replace('L', 'M').replace("cccc", "EEEE").replace("ccc", "EEE")

/** English has no other names for a month or a day that is alone. */
private fun usual(part: RcTimePattern.Part) =
  when ((part as? RcTimePattern.Part.Field)?.symbol) {
    'L' -> RcTimePattern.Part.Field('M', part.length)
    'c' -> RcTimePattern.Part.Field('E', part.length)
    else -> part
  }
