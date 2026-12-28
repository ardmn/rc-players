package ee.schimke.composeai.rclocalised

import com.ibm.icu.number.NumberFormatter
import com.ibm.icu.number.Precision
import com.ibm.icu.text.PluralRules
import com.ibm.icu.util.ULocale
import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals

/** [RcPluralRules] says what ICU does, in each language it has rules for. */
val RcPluralRulesIcuTest by testSuite {
  val whole = (0..230).map { it.toDouble() } + listOf(1_000.0, 1_000_000.0, 1_000_001.0, 2e6)
  val decimals =
    (0..320).map { it / 100.0 } +
      (100..120).map { it / 10.0 } +
      // Between two hundredths: 0.005 is shown as 0, and 0.015 as 0.02.
      (0..220).map { (it * 10 + 5) / 1000.0 }
  for (language in RcPluralRules.LANGUAGES) {
    test(language) {
      val locale = ULocale.forLanguageTag(language)
      val rules = PluralRules.forLocale(locale)
      val formatter =
        NumberFormatter.withLocale(locale)
          .precision(Precision.maxFraction(RcPluralRules.FRACTION_DIGITS))
      val expected = (whole + decimals).associateWith { rules.select(formatter.format(it)) }
      val actual = expected.mapValues { (n, _) -> RcPluralRules.category(language, n) }
      assertEquals(expected, actual.mapValues { it.value.name.lowercase() })
    }
  }
}
