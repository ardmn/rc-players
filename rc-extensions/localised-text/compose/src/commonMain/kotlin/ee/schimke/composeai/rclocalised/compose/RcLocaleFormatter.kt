package ee.schimke.composeai.rclocalised.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import ee.schimke.composeai.rclocalised.ExperimentalRcLocalisedText
import ee.schimke.composeai.rclocalised.RcNumberFormat
import ee.schimke.composeai.rclocalised.RcTextWidth
import ee.schimke.composeai.rclocalised.RcTimeFields
import ee.schimke.composeai.rclocalised.RcTimeFormat
import ee.schimke.composeai.rclocalised.RcTimeUnit
import ee.schimke.composeai.rclocalised.RcUnits

/**
 * Writes times and numbers in one language. [platformLocaleFormatter] is the platform's own. Give
 * the player another for words of the app's choosing, or for a test that must read the same
 * everywhere, since platforms differ in their wording.
 *
 * A player calls it on the thread it draws on, and keeps what it returned for as long as the same
 * is asked for. A time zone it doesn't know is taken to be the reader's.
 */
@ExperimentalRcLocalisedText
public interface RcLocaleFormatter {
  /** The reader's time zone, or null for the device's. */
  public val timeZone: String?
    get() = null

  /** [amount] of [unit] from now, before it if negative; 0 is `now`, whatever the unit. */
  public fun relativeTime(amount: Long, unit: RcTimeUnit, width: RcTextWidth): String

  public fun dateTime(epochMillis: Long, format: RcTimeFormat, timeZone: String?): String

  /** [startMillis] is not after [endMillis]. */
  public fun timeRange(
    startMillis: Long,
    endMillis: Long,
    fields: RcTimeFields,
    timeZone: String?,
  ): String

  /** A length made of [parts], one or more, the largest unit first. */
  public fun duration(parts: List<RcDurationPart>, width: RcTextWidth): String

  /**
   * [value] in [unit], one of [RcUnits], or null for a number alone, with the digits of [format].
   * Its prefix and suffix are the player's to add.
   */
  public fun number(
    value: Double,
    format: RcNumberFormat,
    unit: String?,
    width: RcTextWidth,
  ): String
}

@ExperimentalRcLocalisedText
public data class RcDurationPart(val amount: Long, val unit: RcTimeUnit)

/**
 * Who the reader is: the BCP 47 [language] of the text, their [timeZone] or the device's when it is
 * null, and whether they have the 24-hour clock or, when it is null, what the language has.
 */
@ExperimentalRcLocalisedText
@Immutable
public data class RcLocaleSettings(
  val language: String,
  val timeZone: String? = null,
  val hour24: Boolean? = null,
)

/** The platform's own formatter: ICU, Foundation or the browser's `Intl`. */
@ExperimentalRcLocalisedText
public expect fun platformLocaleFormatter(settings: RcLocaleSettings): RcLocaleFormatter

/** What the platform says of the reader, and says again when it changes. */
@ExperimentalRcLocalisedText @Composable public expect fun currentLocaleSettings(): RcLocaleSettings

/**
 * How far the zone [zone] is ahead of UTC at [epochMillis], in seconds, or null for one that isn't
 * known. No [zone] is the device's.
 */
internal expect fun zoneOffsetSeconds(zone: String?, epochMillis: Long): Int?

/** The id of the device's zone now, which changes as its reader travels. */
internal expect fun deviceTimeZone(): String

/**
 * These fields, with the minute there or not where it is one that is left out when it is nought.
 */
internal fun RcTimeFields.at(zone: String?, vararg epochMillis: Long): RcTimeFields {
  if ("m?" !in skeleton) return this
  val onTheHour = epochMillis.all {
    val local = it.floorDiv(1000) + (zoneOffsetSeconds(zone, it) ?: 0)
    local.mod(3600) < 60
  }
  return RcTimeFields(skeleton.replace("m?", if (onTheHour) "" else "m"))
}

/**
 * [pattern] with an hour of two digits, for a platform that chooses a pattern for a skeleton but
 * keeps the language's own width of the hour.
 */
internal fun withWideHour(pattern: String): String =
  Regex("'[^']*'|([hHkK])\\1*").replace(pattern) { found ->
    val hour = found.groupValues[1]
    if (hour.isEmpty()) found.value else hour + hour
  }

/** For a platform whose formatter doesn't know [unit]: [number], and the unit's symbol after it. */
internal fun withSymbol(number: String, unit: String): String =
  "$number\u00A0${RcUnits.SYMBOLS[unit] ?: unit}"
