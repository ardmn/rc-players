package ee.schimke.composeai.rclocalised.edit

import ee.schimke.composeai.rclocalised.ExperimentalRcLocalisedText
import ee.schimke.composeai.rclocalised.RcNumberFormat
import ee.schimke.composeai.rclocalised.RcTextWidth
import ee.schimke.composeai.rclocalised.RcTimeFields
import ee.schimke.composeai.rclocalised.RcTimePattern
import ee.schimke.composeai.rclocalised.RcTimeUnit

/**
 * The words a document is lowered into, which stay in it: a plain document has one language.
 * [RcEnglish] is here; on the JVM, `icuLanguage` has every other.
 */
@ExperimentalRcLocalisedText
public interface RcLanguage {
  /** The ten digits, from nought. */
  public val digits: String

  /**
   * The calendar that its dates are usually in, where that isn't the Gregorian one, which is the
   * only one a player has. The patterns and names here are for the Gregorian one all the same.
   */
  public val calendar: String?
    get() = null

  /** The order and the separators of [fields], none of which is optional (`m?`). */
  public fun pattern(fields: RcTimeFields): RcTimePattern

  /**
   * What a range of [fields] is written with when its ends are [span] apart: a pattern for the
   * start, which has what is between the two after it, and one for the end. `Apr 20 – 22, 2026` is
   * `MMM d' – '` and `d, y`. The second is null where the two are written the same, as the years of
   * two days in 2026 are.
   */
  public fun range(fields: RcTimeFields, span: RcRangeSpan): Pair<RcTimePattern, RcTimePattern?>

  /**
   * The names the field [symbol] of a pattern has when it is [length] letters long: the months for
   * `M` and `L`, the days from Monday for `E` and `c`, before and after noon for `a`, and before
   * and after year 1 for `G`.
   */
  public fun names(symbol: Char, length: Int): List<String>

  /** `5 minutes ago`: [amount] of [unit], past ones negative. 0 is `now`. */
  public fun relativeTime(amount: Long, unit: RcTimeUnit, width: RcTextWidth): String

  /** `1 hr, 5 min`. */
  public fun duration(parts: List<Pair<Long, RcTimeUnit>>, width: RcTextWidth): String

  /** `21.5°C`, without the prefix and suffix of [format]. [unit] is one of CLDR's, or null. */
  public fun number(
    value: Double,
    format: RcNumberFormat,
    unit: String?,
    width: RcTextWidth,
  ): String

  /** What the time zone [zone] is called at [epochMillis] for a `z` or `v`, or null if unknown. */
  public fun zoneName(zone: String, epochMillis: Long, symbol: Char, length: Int): String? = null
}

/** How far apart the two ends of a range are, which says what a language writes only once. */
@ExperimentalRcLocalisedText
public enum class RcRangeSpan {
  /** In the same half of a day: both before noon, or both after. */
  Half,
  /** On the same day. */
  Day,
  /** In the same month. */
  Month,
  /** In the same year. */
  Year,
  /** In two years. */
  Apart,
}
