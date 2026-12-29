package ee.schimke.composeai.rclocalised.creation

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.remember
import ee.schimke.composeai.rccreation.compose.layout.RemoteExtensionScope
import ee.schimke.composeai.rccreation.compose.layout.remoteExtensionFloat
import ee.schimke.composeai.rccreation.compose.layout.remoteExtensionInt
import ee.schimke.composeai.rccreation.compose.layout.remoteExtensionString
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteInt
import ee.schimke.composeai.rccreation.compose.state.RemoteLong
import ee.schimke.composeai.rccreation.compose.state.RemoteString
import ee.schimke.composeai.rclocalised.ExperimentalRcLocalisedText
import ee.schimke.composeai.rclocalised.RcDateTime
import ee.schimke.composeai.rclocalised.RcDuration
import ee.schimke.composeai.rclocalised.RcDurationBetween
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
import ee.schimke.composeai.rclocalised.RcTimeFormat
import ee.schimke.composeai.rclocalised.RcTimePhase
import ee.schimke.composeai.rclocalised.RcTimeRange
import ee.schimke.composeai.rclocalised.RcTimeUnit
import ee.schimke.composeai.rclocalised.RcUnits

// What content calls. Each value is worked out by the player, in its reader's language, and again
// whenever what it reads changes. `fallback` is what a player without the extension shows.

/** A point in time in a document: one of its values, or a time known as it is made. */
@ExperimentalRcLocalisedText
@Immutable
public sealed interface RemoteInstant {
  public companion object {
    /** The time it is for the reader, in whole seconds. What is made of it goes on by itself. */
    public val Now: RemoteInstant = NowInstant

    /** A time that is the same for as long as the document is. */
    public fun ofEpochMillis(epochMillis: Long): RemoteInstant = FixedInstant(epochMillis)

    /** [value] is in seconds since the epoch, and 0 for no time. */
    public fun ofEpochSeconds(value: RemoteInt): RemoteInstant = SecondsInstant(value)

    /** [value] is in milliseconds since the epoch, and 0 for no time. */
    public fun ofEpochMillis(value: RemoteLong): RemoteInstant = MillisInstant(value)

    /**
     * [value] is in ISO 8601, `2026-04-20T14:05:00Z`, as JSON mostly has it. With no `Z` or offset
     * it is a local time, in the zone it is shown in.
     */
    public fun ofIsoText(value: RemoteString): RemoteInstant = IsoInstant(value)
  }
}

private data object NowInstant : RemoteInstant

private data class FixedInstant(val epochMillis: Long) : RemoteInstant

private data class SecondsInstant(val value: RemoteInt) : RemoteInstant

private data class MillisInstant(val value: RemoteLong) : RemoteInstant

private data class IsoInstant(val value: RemoteString) : RemoteInstant

private fun RemoteExtensionScope.instant(instant: RemoteInstant): RcInstant =
  when (instant) {
    NowInstant -> RcInstant.Now
    is FixedInstant -> RcInstant.Fixed(instant.epochMillis)
    is SecondsInstant -> RcInstant.Seconds(id(instant.value))
    is MillisInstant -> RcInstant.Millis(id(instant.value))
    is IsoInstant -> RcInstant.Iso(id(instant.value))
  }

/** The id of [zone], or 0 for the reader's own. */
private fun RemoteExtensionScope.zone(zone: RemoteString?): Int = zone?.let { id(it) } ?: 0

/**
 * [instant] as it is from now: `5 min. ago`, `in 2 hr.`, `now`. It counts on by itself. From
 * [dateAfterDays] days away on it is the date, and with 0 it never is.
 */
@ExperimentalRcLocalisedText
@Composable
public fun rememberRelativeTime(
  instant: RemoteInstant,
  width: RcTextWidth = RcTextWidth.Short,
  dateAfterDays: Int = 7,
  fallback: RemoteString = NoText,
): RemoteString =
  remember(instant, width, dateAfterDays, fallback) {
    remoteExtensionString(fallback) { id ->
      RcRelativeTime(id, instant(instant), width, dateAfterDays)
    }
  }

/**
 * [instant] as [format], in the time zone [zone] names (`Europe/Rome`), or else the reader's. The
 * format is fields for the language to lay out, `RcTimeFields.Date`, or a pattern,
 * `RcTimePattern("d MMM, HH:mm")`.
 */
@ExperimentalRcLocalisedText
@Composable
public fun rememberDateTime(
  instant: RemoteInstant,
  format: RcTimeFormat,
  zone: RemoteString? = null,
  fallback: RemoteString = NoText,
): RemoteString =
  remember(instant, format, zone, fallback) {
    remoteExtensionString(fallback) { id -> RcDateTime(id, instant(instant), format, zone(zone)) }
  }

/** From [start] to [end], with what they share written once: `2:00 – 2:45 PM`. */
@ExperimentalRcLocalisedText
@Composable
public fun rememberTimeRange(
  start: RemoteInstant,
  end: RemoteInstant,
  fields: RcTimeFields = RcTimeFields.Time,
  zone: RemoteString? = null,
  fallback: RemoteString = NoText,
): RemoteString =
  remember(start, end, fields, zone, fallback) {
    remoteExtensionString(fallback) { id ->
      RcTimeRange(id, instant(start), instant(end), fields, zone(zone))
    }
  }

/** A length of [seconds], in its [maxUnits] largest units, days to seconds: `1 hr, 5 min`. */
@ExperimentalRcLocalisedText
@Composable
public fun rememberDuration(
  seconds: RemoteFloat,
  width: RcTextWidth = RcTextWidth.Short,
  maxUnits: Int = 2,
  fallback: RemoteString = NoText,
): RemoteString {
  require(maxUnits in 1..RcTimeUnit.OfDurations.size) { "A duration has no $maxUnits units" }
  return remember(seconds, width, maxUnits, fallback) {
    remoteExtensionString(fallback) { id -> RcDuration(id, float(seconds), width, maxUnits) }
  }
}

/**
 * The length of the time between [start] and [end], whichever is first, as [rememberDuration] of
 * seconds has it: `1 hr, 5 min`. With [RemoteInstant.Now] as one of them it is how long is left, or
 * how long it has been.
 */
@ExperimentalRcLocalisedText
@Composable
public fun rememberDuration(
  start: RemoteInstant,
  end: RemoteInstant,
  width: RcTextWidth = RcTextWidth.Short,
  maxUnits: Int = 2,
  fallback: RemoteString = NoText,
): RemoteString {
  require(maxUnits in 1..RcTimeUnit.OfDurations.size) { "A duration has no $maxUnits units" }
  return remember(start, end, width, maxUnits, fallback) {
    remoteExtensionString(fallback) { id ->
      RcDurationBetween(id, instant(start), instant(end), width, maxUnits)
    }
  }
}

/**
 * The time from [start] to [end] as a number to calculate with, in [unit] and with a fraction: 90
 * minutes are 1.5 hours. It is negative when [end] is the earlier one, and 0 while either is no
 * time, as it is in a player without the extension.
 *
 * [unit] is a day, of 24 hours, or a smaller one. A number of seconds is exact up to 194 days,
 * which is a float's precision; [rememberDuration] is exact for any length.
 */
@ExperimentalRcLocalisedText
@Composable
public fun rememberTimeBetween(
  start: RemoteInstant,
  end: RemoteInstant,
  unit: RcTimeUnit = RcTimeUnit.Second,
): RemoteFloat {
  require(unit in RcTimeUnit.OfDurations) { "The length of a $unit varies" }
  return remember(start, end, unit) {
    remoteExtensionFloat { id -> RcTimeBetween(id, instant(start), instant(end), unit) }
  }
}

/**
 * [value] as the reader writes numbers, in [unit], one of [RcUnits], if there is one: `21,5 °C`. A
 * percentage is out of 100. [format] says how many digits it has.
 */
@ExperimentalRcLocalisedText
@Composable
public fun rememberLocalisedNumber(
  value: RemoteFloat,
  unit: String? = null,
  width: RcTextWidth = RcTextWidth.Short,
  format: RcNumberFormat = RcNumberFormat(),
  fallback: RemoteString = NoText,
): RemoteString {
  require(unit == null || unit in RcUnits.ALL) { "'$unit' is none of ${RcUnits.ALL}" }
  return remember(value, unit, width, format, fallback) {
    remoteExtensionString(fallback) { id ->
      RcNumber(id, float(value), unit.orEmpty(), width, format)
    }
  }
}

/**
 * [value] laid out as [pattern] says: `RcNumberPattern("#,##0.00")` is `1,234.50`, or `1.234,50`
 * for a German reader, and `RcNumberPattern("0%")` has 0.25 as `25%`.
 */
@ExperimentalRcLocalisedText
@Composable
public fun rememberLocalisedNumber(
  value: RemoteFloat,
  pattern: RcNumberPattern,
  fallback: RemoteString = NoText,
): RemoteString =
  rememberLocalisedNumber(
    value = if (pattern.isPercent) remember(value) { value * 100f } else value,
    unit = if (pattern.isPercent) RcUnits.PERCENT else null,
    format = pattern.format,
    fallback = fallback,
  )

/**
 * A text in each of the forms its [language] has for a number, with `#` where the number goes:
 * `RemotePlurals("en", other = "# talks".rs, one = "# talk".rs)`. A form that is missing is
 * [other].
 */
@ExperimentalRcLocalisedText
@Immutable
public data class RemotePlurals(
  val language: String,
  val other: RemoteString,
  val zero: RemoteString? = null,
  val one: RemoteString? = null,
  val two: RemoteString? = null,
  val few: RemoteString? = null,
  val many: RemoteString? = null,
) {
  internal val forms: List<Pair<RcPluralCategory, RemoteString>>
    get() =
      listOf(
          RcPluralCategory.Zero to zero,
          RcPluralCategory.One to one,
          RcPluralCategory.Two to two,
          RcPluralCategory.Few to few,
          RcPluralCategory.Many to many,
          RcPluralCategory.Other to other,
        )
        .mapNotNull { (category, text) -> text?.let { category to it } }
}

/** The one of [forms] that goes with [count], with [count] in it. */
@ExperimentalRcLocalisedText
@Composable
public fun rememberPlural(
  count: RemoteFloat,
  forms: RemotePlurals,
  fallback: RemoteString = NoText,
): RemoteString =
  remember(count, forms, fallback) {
    remoteExtensionString(fallback) { id ->
      RcPlural(
        id,
        float(count),
        forms.language,
        forms.forms.associate { (category, text) -> category to id(text) },
      )
    }
  }

/**
 * Where now is: [RcTimePhase.BEFORE] [start], [RcTimePhase.DURING] or, from [end] on,
 * [RcTimePhase.AFTER]. A player without the extension takes it to be before.
 */
@ExperimentalRcLocalisedText
@Composable
public fun rememberTimePhase(start: RemoteInstant, end: RemoteInstant): RemoteInt =
  remember(start, end) {
    remoteExtensionInt { id -> RcTimePhase(id, instant(start), instant(end)) }
  }

private val NoText = RemoteString("")
