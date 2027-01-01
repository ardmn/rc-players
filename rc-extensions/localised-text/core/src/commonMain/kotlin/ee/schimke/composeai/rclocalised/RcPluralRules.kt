package ee.schimke.composeai.rclocalised

import kotlin.math.abs
import kotlin.math.round

/** CLDR's plural categories: which form of a noun a number takes. */
@ExperimentalRcLocalisedText
public enum class RcPluralCategory {
  Zero,
  One,
  Two,
  Few,
  Many,
  Other,
}

/**
 * CLDR's rules for which form a number takes, for the languages below. They are here since Apple's
 * platforms have them only inside string resources. A test holds them to ICU's.
 */
@ExperimentalRcLocalisedText
public object RcPluralRules {
  /** The decimals a number is taken to be shown with, at most. */
  public const val FRACTION_DIGITS: Int = 2

  /** The languages whose rules these are; any other has [RcPluralCategory.One] for 1 alone. */
  public val LANGUAGES: Set<String>
    get() = RULES.keys

  /** The form [value] takes in [language], a BCP 47 tag such as `pt-BR`. */
  public fun category(language: String, value: Double): RcPluralCategory {
    val subtags = language.replace('_', '-').lowercase().split('-')
    // The region is before any extension, which starts with a single letter.
    val region = subtags.drop(1).takeWhile { it.length > 1 }.firstOrNull { it.length == 2 }
    val rule = RULES["${subtags[0]}-$region"] ?: RULES[subtags[0]] ?: ::onlyOne
    return rule(Operands.of(value))
  }

  /**
   * CLDR's operands: [i] is the whole part, [v] the number of decimals shown and [f] those
   * decimals. No trailing zeros are shown, so `w` and `t` are the same two.
   */
  private class Operands(val i: Long, val v: Int, val f: Int) {
    val whole: Boolean
      get() = v == 0

    fun isIn(range: LongRange) = whole && i in range

    fun mod(divisor: Int, range: IntRange) = whole && (i % divisor).toInt() in range

    companion object {
      fun of(value: Double): Operands {
        // Ties go to the even digit, as in the number that is shown. The first rounding is for the
        // ties that a double can't hold: 1.015 is a little less.
        val hundredths = round(round(abs(value) * 1e8) / 1e6).toLong()
        val decimals = (hundredths % 100).toInt()
        return when {
          decimals == 0 -> Operands(hundredths / 100, 0, 0)
          decimals % 10 == 0 -> Operands(hundredths / 100, 1, decimals / 10)
          else -> Operands(hundredths / 100, 2, decimals)
        }
      }
    }
  }

  private fun onlyOne(n: Operands) =
    if (n.isIn(1L..1L)) RcPluralCategory.One else RcPluralCategory.Other

  private fun none(@Suppress("UNUSED_PARAMETER") n: Operands) = RcPluralCategory.Other

  /** Nought and one, and what is between them. */
  private fun oneBelowTwo(n: Operands) =
    if (n.i in 0..1) RcPluralCategory.One else RcPluralCategory.Other

  /** One, and anything up to it. */
  private fun oneUpToOne(n: Operands) =
    if (n.i == 0L || n.isIn(1L..1L)) RcPluralCategory.One else RcPluralCategory.Other

  /** The Romance languages have a form for whole millions: `1 000 000 de personnes`. */
  private fun orMillions(rule: (Operands) -> RcPluralCategory) = { n: Operands ->
    if (n.whole && n.i != 0L && n.i % 1_000_000 == 0L) RcPluralCategory.Many else rule(n)
  }

  private fun danish(n: Operands) =
    if (n.isIn(1L..1L) || !n.whole && n.i in 0..1) RcPluralCategory.One else RcPluralCategory.Other

  private fun icelandic(n: Operands) =
    if (endsInOne(if (n.whole) n.i else n.f.toLong())) RcPluralCategory.One
    else RcPluralCategory.Other

  private fun eastSlavic(n: Operands) =
    when {
      !n.whole -> RcPluralCategory.Other
      endsInOne(n.i) -> RcPluralCategory.One
      endsInTwoToFour(n.i) -> RcPluralCategory.Few
      else -> RcPluralCategory.Many
    }

  private fun polish(n: Operands) =
    when {
      !n.whole -> RcPluralCategory.Other
      n.i == 1L -> RcPluralCategory.One
      endsInTwoToFour(n.i) -> RcPluralCategory.Few
      else -> RcPluralCategory.Many
    }

  private fun czech(n: Operands) =
    when {
      !n.whole -> RcPluralCategory.Many
      n.i == 1L -> RcPluralCategory.One
      n.i in 2..4 -> RcPluralCategory.Few
      else -> RcPluralCategory.Other
    }

  private fun southSlavic(n: Operands): RcPluralCategory {
    val last = if (n.whole) n.i else n.f.toLong()
    return when {
      endsInOne(last) -> RcPluralCategory.One
      endsInTwoToFour(last) -> RcPluralCategory.Few
      else -> RcPluralCategory.Other
    }
  }

  private fun slovenian(n: Operands) =
    when {
      n.mod(100, 1..1) -> RcPluralCategory.One
      n.mod(100, 2..2) -> RcPluralCategory.Two
      n.mod(100, 3..4) || !n.whole -> RcPluralCategory.Few
      else -> RcPluralCategory.Other
    }

  private fun lithuanian(n: Operands) =
    when {
      !n.whole -> RcPluralCategory.Many
      n.mod(100, 11..19) || n.mod(10, 0..0) -> RcPluralCategory.Other
      n.mod(10, 1..1) -> RcPluralCategory.One
      else -> RcPluralCategory.Few
    }

  private fun latvian(n: Operands) =
    when {
      n.mod(10, 0..0) || n.mod(100, 11..19) || n.v == 2 && n.f in 11..19 -> RcPluralCategory.Zero
      n.whole && endsInOne(n.i) -> RcPluralCategory.One
      n.v == 2 && endsInOne(n.f.toLong()) || n.v == 1 && n.f == 1 -> RcPluralCategory.One
      else -> RcPluralCategory.Other
    }

  private fun romanian(n: Operands) =
    when {
      n.isIn(1L..1L) -> RcPluralCategory.One
      !n.whole || n.i == 0L || n.mod(100, 1..19) -> RcPluralCategory.Few
      else -> RcPluralCategory.Other
    }

  private fun hebrew(n: Operands) =
    when {
      n.isIn(1L..1L) || n.i == 0L && !n.whole -> RcPluralCategory.One
      n.isIn(2L..2L) -> RcPluralCategory.Two
      else -> RcPluralCategory.Other
    }

  private fun arabic(n: Operands) =
    when {
      n.isIn(0L..0L) -> RcPluralCategory.Zero
      n.isIn(1L..1L) -> RcPluralCategory.One
      n.isIn(2L..2L) -> RcPluralCategory.Two
      n.mod(100, 3..10) -> RcPluralCategory.Few
      n.mod(100, 11..99) -> RcPluralCategory.Many
      else -> RcPluralCategory.Other
    }

  private fun irish(n: Operands) =
    when {
      n.isIn(1L..1L) -> RcPluralCategory.One
      n.isIn(2L..2L) -> RcPluralCategory.Two
      n.isIn(3L..6L) -> RcPluralCategory.Few
      n.isIn(7L..10L) -> RcPluralCategory.Many
      else -> RcPluralCategory.Other
    }

  private fun welsh(n: Operands) =
    when {
      n.isIn(0L..0L) -> RcPluralCategory.Zero
      n.isIn(1L..1L) -> RcPluralCategory.One
      n.isIn(2L..2L) -> RcPluralCategory.Two
      n.isIn(3L..3L) -> RcPluralCategory.Few
      n.isIn(6L..6L) -> RcPluralCategory.Many
      else -> RcPluralCategory.Other
    }

  private fun endsInOne(n: Long) = n % 10 == 1L && n % 100 != 11L

  private fun endsInTwoToFour(n: Long) = n % 10 in 2..4 && n % 100 !in 12..14

  private val RULES: Map<String, (Operands) -> RcPluralCategory> = buildMap {
    fun rule(languages: String, rule: (Operands) -> RcPluralCategory) =
      languages.split(' ').forEach { put(it, rule) }
    rule("id ja km ko lo ms my th vi yue zh", ::none)
    rule(
      "af az bg de el en et eu fi gl hu ka kk ky ml mn nb ne nl nn no sq sv sw ta te tr ur uz",
      ::onlyOne,
    )
    rule("am bn fa gu hi kn zu", ::oneUpToOne)
    rule("hy", ::oneBelowTwo)
    rule("fr pt", orMillions(::oneBelowTwo))
    rule("ca es it pt-pt", orMillions(::onlyOne))
    rule("da", ::danish)
    rule("is mk", ::icelandic)
    rule("be ru uk", ::eastSlavic)
    rule("pl", ::polish)
    rule("cs sk", ::czech)
    rule("bs hr sr", ::southSlavic)
    rule("sl", ::slovenian)
    rule("lt", ::lithuanian)
    rule("lv", ::latvian)
    rule("ro", ::romanian)
    rule("he", ::hebrew)
    rule("ar", ::arabic)
    rule("ga", ::irish)
    rule("cy", ::welsh)
  }
}
