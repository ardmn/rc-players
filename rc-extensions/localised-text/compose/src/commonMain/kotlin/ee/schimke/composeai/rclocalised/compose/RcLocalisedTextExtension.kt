package ee.schimke.composeai.rclocalised.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import ee.schimke.composeai.rclocalised.ExperimentalRcLocalisedText
import ee.schimke.composeai.rclocalised.RcDateTime
import ee.schimke.composeai.rclocalised.RcDuration
import ee.schimke.composeai.rclocalised.RcDurationBetween
import ee.schimke.composeai.rclocalised.RcInstant
import ee.schimke.composeai.rclocalised.RcLocalisedOperation
import ee.schimke.composeai.rclocalised.RcLocalisedText
import ee.schimke.composeai.rclocalised.RcNumber
import ee.schimke.composeai.rclocalised.RcNumberFormat
import ee.schimke.composeai.rclocalised.RcPlural
import ee.schimke.composeai.rclocalised.RcPluralCategory
import ee.schimke.composeai.rclocalised.RcPluralRules
import ee.schimke.composeai.rclocalised.RcRelativeTime
import ee.schimke.composeai.rclocalised.RcTextWidth
import ee.schimke.composeai.rclocalised.RcTimeBetween
import ee.schimke.composeai.rclocalised.RcTimeFields
import ee.schimke.composeai.rclocalised.RcTimeFormat
import ee.schimke.composeai.rclocalised.RcTimePattern
import ee.schimke.composeai.rclocalised.RcTimePhase
import ee.schimke.composeai.rclocalised.RcTimeRange
import ee.schimke.composeai.rclocalised.RcTimeUnit
import ee.schimke.composeai.rcplayer.compose.RcExtensionSession
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.runtime.RcExtensionValues
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.math.abs
import kotlin.math.roundToLong
import kotlin.time.Instant
import kotlinx.datetime.LocalDateTime
import kotlinx.datetime.TimeZone
import kotlinx.datetime.toInstant

/**
 * Shows the localised text of the documents a player plays, as [formatter] writes it. Setting
 * another writes it all again.
 */
@ExperimentalRcLocalisedText
public class RcLocalisedTextExtension(formatter: RcLocaleFormatter) : RcPlayerExtension {
  public var formatter: RcLocaleFormatter by mutableStateOf(formatter)

  override val wire: RcLocalisedText = RcLocalisedText

  override fun createSession(document: RcDocument, state: RcPlayerState): RcExtensionSession =
    RcLocalisedTextSession(::formatter)
}

/** The extension for the reader [settings] describe, which follows them as they change. */
@ExperimentalRcLocalisedText
@Composable
public fun rememberRcLocalisedText(
  settings: RcLocaleSettings = currentLocaleSettings(),
): RcLocalisedTextExtension {
  val formatter = remember(settings) { platformLocaleFormatter(settings) }
  val extension = remember { RcLocalisedTextExtension(formatter) }
  SideEffect { extension.formatter = formatter }
  return extension
}

private class RcLocalisedTextSession(private val formatter: () -> RcLocaleFormatter) :
  RcExtensionSession {
  /** What each operation's text was made of, and the text: a frame asks for it several times. */
  private val written = HashMap<Int, Pair<Any, String>>()

  override fun evaluate(operation: RcExtensionOperation, values: RcExtensionValues) {
    val state = values.state
    when (operation) {
      is RcRelativeTime -> relativeTime(operation, values)
      is RcDateTime -> {
        val zone = state.zone(operation.zoneId)
        val time = state.millis(operation.instant, zone)
        if (operation.instant == RcInstant.Now) state.tick(operation.format.hasSeconds())
        write(operation, values, time?.let { listOf(it, zone) }) {
          dateTime(checkNotNull(time), operation.format, zone)
        }
      }
      is RcTimeRange -> timeRange(operation, values)
      is RcDuration -> {
        val seconds = state.finite(operation.seconds)?.let { abs(it).roundToLong() }
        write(operation, values, seconds) {
          duration(durationParts(checkNotNull(seconds), operation.maxUnits), operation.width)
        }
      }
      is RcNumber -> {
        val value = state.finite(operation.value)
        write(operation, values, value) {
          val number = checkNotNull(value)
          val unit = operation.unit.ifEmpty { null }
          affixed(operation.format, number) {
            number(it, operation.format, unit, operation.width)
          }
        }
      }
      is RcPlural -> plural(operation, values)
      is RcDurationBetween -> {
        val millis = between(operation.start, operation.end, state)
        val seconds = millis?.let { (abs(it) / MILLIS_PER_SECOND.toDouble()).roundToLong() }
        if (seconds != null && operation.goesOn()) {
          // The parts it has a minute from now, when it may be counting down.
          val next = durationParts((seconds - 60).coerceAtLeast(0), RcTimeUnit.OfDurations.size)
          val units = RcTimeUnit.OfDurations
          val smallest = units.indexOf(next.first().unit) + operation.maxUnits - 1
          state.tick(everySecond = smallest >= units.lastIndex)
        }
        write(operation, values, seconds) {
          duration(durationParts(checkNotNull(seconds), operation.maxUnits), operation.width)
        }
      }
      is RcTimeBetween -> {
        val millis = between(operation.start, operation.end, state)
        val length = operation.unit.seconds * MILLIS_PER_SECOND.toDouble()
        values.setFloat(operation.outId, millis?.let { (it / length).toFloat() } ?: 0f)
        if (millis != null && operation.goesOn()) {
          // One in hours changes little in a minute, but should pass 0 when it does.
          state.tick(everySecond = operation.unit <= RcTimeUnit.Minute || abs(millis) < SOON)
        }
      }
      is RcTimePhase -> {
        val zone = formatter().timeZone
        val start = state.millis(operation.start, zone)
        val end = state.millis(operation.end, zone)
        if (start == null || end == null) {
          values.setInteger(operation.outId, RcTimePhase.BEFORE)
        } else {
          val now = state.now()
          val phase =
            when {
              now < start -> RcTimePhase.BEFORE
              now < end -> RcTimePhase.DURING
              else -> RcTimePhase.AFTER
            }
          values.setInteger(operation.outId, phase)
          // A clock that is put back can bring back a phase that has passed.
          state.tick(everySecond = minOf(abs(start - now), abs(end - now)) < SOON)
        }
      }
    }
  }

  /** The zone the text [id] names, or the reader's for none and for one that isn't known. */
  private fun RcPlayerState.zone(id: Int): String? {
    val named = if (id == 0) null else text(id)?.ifEmpty { null }
    return named?.takeIf { zoneOffsetSeconds(it, epochMillis = 0) != null } ?: formatter().timeZone
  }

  /** The milliseconds from [start] to [end], or null when either is no time. */
  private fun between(start: RcInstant, end: RcInstant, state: RcPlayerState): Long? {
    val zone = formatter().timeZone
    val from = state.millis(start, zone) ?: return null
    return state.millis(end, zone)?.let { it - from }
  }

  private fun relativeTime(operation: RcRelativeTime, values: RcExtensionValues) {
    val time = values.state.millis(operation.instant, formatter().timeZone)
    val distance = time?.let { relativeDistance(it - values.state.now(), operation.dateAfterDays) }
    if (time != null) {
      values.state.tick(everySecond = distance != null && distance.unit < RcTimeUnit.Hour)
    }
    // Only the date depends on the time itself, so the same words are kept while the clock moves.
    write(operation, values, time?.let { distance ?: it }) {
      if (distance == null) dateTime(checkNotNull(time), RcTimeFields.Date, timeZone = null)
      else relativeTime(distance.amount, distance.unit, operation.width)
    }
  }

  private fun timeRange(operation: RcTimeRange, values: RcExtensionValues) {
    val zone = values.state.zone(operation.zoneId)
    val start = values.state.millis(operation.start, zone)
    val end = values.state.millis(operation.end, zone)
    if (operation.start == RcInstant.Now || operation.end == RcInstant.Now) {
      values.state.tick(operation.fields.hasSeconds())
    }
    write(operation, values, start?.let { listOf(it, end, zone) }) {
      if (end == null || end <= checkNotNull(start)) {
        dateTime(checkNotNull(start), operation.fields, zone)
      } else {
        timeRange(start, end, operation.fields, zone)
      }
    }
  }

  private fun plural(operation: RcPlural, values: RcExtensionValues) {
    val value = values.state.finite(operation.value)
    val category = value?.let { RcPluralRules.category(operation.language, it) }
    val textId = operation.forms[category] ?: operation.forms.getValue(RcPluralCategory.Other)
    val text = values.state.text(textId).orEmpty()
    write(operation, values, value?.let { it to text }) {
      val format = RcNumberFormat(maximumFraction = RcPluralRules.FRACTION_DIGITS)
      text.replace("#", number(checkNotNull(value), format, null, RcTextWidth.Short))
    }
  }

  /** Sets the text of [operation], made of [inputs]: nothing when they aren't there. */
  private fun write(
    operation: RcLocalisedOperation,
    values: RcExtensionValues,
    inputs: Any?,
    text: RcLocaleFormatter.() -> String,
  ) {
    if (inputs == null) return values.setText(operation.outId, "")
    val formatter = formatter()
    // For a reader with no zone of their own, the device's can change with nothing else.
    val zone = formatter.timeZone ?: deviceTimeZone()
    val key = listOf(operation, formatter, zone, inputs)
    val known = written[operation.outId]?.takeIf { it.first == key }
    val made = known ?: (key to formatter.text()).also { written[operation.outId] = it }
    values.setText(operation.outId, made.second)
  }
}

/**
 * What [write] makes of [value], with the prefix and the suffix of [format] right around the
 * digits: the sign stays where the language has it, outside them.
 */
internal fun affixed(format: RcNumberFormat, value: Double, write: (Double) -> String): String {
  val text = write(value)
  if (format.prefix.isEmpty() && format.suffix.isEmpty()) return text
  val digits = write(abs(value))
  return text.replaceFirst(digits, format.prefix + digits + format.suffix)
}

/** The time of this frame. What is made of it changes only with [tick]. */
private fun RcPlayerState.now(): Long =
  (integer(RcSystemVariables.EPOCH_SECOND) ?: 0) * MILLIS_PER_SECOND

/**
 * Has the document drawn again on the next second, or on the next minute, which is enough for a
 * time hours away and lets the device sleep. A player does so for one that reads the clock's own
 * floats.
 */
private fun RcPlayerState.tick(everySecond: Boolean) {
  resolve(if (everySecond) EVERY_SECOND else EVERY_MINUTE)
}

private fun RcPlayerState.finite(word: RcFloatWord): Double? =
  resolve(word).takeIf { it.isFinite() }?.let(::asWritten)

/** [value] as it is written, so that the float 21.3 is 21.3 and not 21.299999237060547. */
private fun asWritten(value: Float): Double = value.toString().toDouble()

private fun RcPlayerState.millis(instant: RcInstant, zone: String?): Long? =
  when (instant) {
    is RcInstant.Fixed -> instant.epochMillis
    is RcInstant.Seconds -> integer(instant.id)?.takeIf { it != 0 }?.let { it * MILLIS_PER_SECOND }
    is RcInstant.Millis -> long(instant.id)?.takeIf { it != 0L }
    is RcInstant.Iso -> text(instant.id)?.let { isoMillis(it, zone) }
    // Its caller has it drawn again, as often as what it makes of the time changes.
    RcInstant.Now -> now()
  }

/** Whether exactly one end is now: from now to now is 0, whenever that is. */
private fun RcDurationBetween.goesOn() = (start == RcInstant.Now) != (end == RcInstant.Now)

private fun RcTimeBetween.goesOn() = (start == RcInstant.Now) != (end == RcInstant.Now)

private fun RcTimeFormat.hasSeconds(): Boolean =
  when (this) {
    is RcTimeFields -> skeleton.any { it in SECONDS }
    is RcTimePattern -> parts.any { it is RcTimePattern.Part.Field && it.symbol in SECONDS }
  }

internal fun isoMillis(text: String, zone: String?): Long? {
  if (text.isEmpty()) return null
  Instant.parseOrNull(text)?.let {
    return it.toEpochMilliseconds()
  }
  val local = LocalDateTime.Formats.ISO.parseOrNull(text) ?: return null
  val asUtc = local.toInstant(TimeZone.UTC).toEpochMilliseconds()
  fun offsetAt(epochMillis: Long) =
    (zoneOffsetSeconds(zone, epochMillis) ?: zoneOffsetSeconds(null, epochMillis) ?: 0) *
      MILLIS_PER_SECOND
  // The offset is that of the time itself, which the first guess is within a day of.
  return asUtc - offsetAt(asUtc - offsetAt(asUtc))
}

/**
 * How far away [millis] is in the one unit it is told in, or null when it is [dateAfterDays] days
 * or more, unless that is 0. The steps are Home Assistant's: 45 seconds, 45 minutes, 22 hours, a
 * week.
 */
internal fun relativeDistance(millis: Long, dateAfterDays: Int): RcDurationPart? {
  // Whole seconds, as the clock is: 60.4 seconds and 59.6 are a minute.
  val seconds = abs(millis) / MILLIS_PER_SECOND
  val minutes = seconds.dividedBy(60)
  val hours = seconds.dividedBy(3_600)
  val days = seconds.dividedBy(86_400)
  val (amount, unit) =
    when {
      seconds < 45 -> 0L to RcTimeUnit.Second
      minutes < 45 -> minutes to RcTimeUnit.Minute
      hours < 22 -> hours to RcTimeUnit.Hour
      dateAfterDays != 0 && days >= dateAfterDays -> return null
      days < 7 -> days to RcTimeUnit.Day
      days < 30 -> days.dividedBy(7) to RcTimeUnit.Week
      days < 365 -> seconds.dividedBy(RcTimeUnit.Month.seconds).coerceIn(1, 11) to RcTimeUnit.Month
      else -> seconds.dividedBy(RcTimeUnit.Year.seconds).coerceAtLeast(1) to RcTimeUnit.Year
    }
  return RcDurationPart(if (millis < 0) -amount else amount, unit)
}

/** [seconds] in at most [maxUnits] units from its largest, rounded to the last, without noughts. */
internal fun durationParts(seconds: Long, maxUnits: Int): List<RcDurationPart> {
  val units = RcTimeUnit.OfDurations
  fun largest(length: Long) = units.indexOfFirst { length >= it.seconds }
  val first = largest(seconds)
  if (first < 0) return listOf(RcDurationPart(0, RcTimeUnit.Second))
  val last = units[(first + maxUnits - 1).coerceAtMost(units.lastIndex)]
  // Rounding can carry into a larger unit: 59 min 40 s in one unit is 1 h.
  var rest = seconds.dividedBy(last.seconds) * last.seconds
  return units
    .subList(largest(rest), units.size)
    .map { unit ->
      RcDurationPart(rest / unit.seconds, unit).also { rest %= unit.seconds }
    }
    .take(maxUnits)
    .filter { it.amount != 0L }
}

/** Divided and rounded, half up. */
private fun Long.dividedBy(divisor: Long): Long = (this + divisor / 2) / divisor

private const val MILLIS_PER_SECOND = 1000L

/** The letters of a second, and of its decimals. */
private const val SECONDS = "sS"

/** Two minutes: further away than the next tick of a minute. */
private const val SOON = 120 * MILLIS_PER_SECOND

/** A float that is the value of the id in its low bits. */
private const val NAN_REFERENCE = 0x7fc00000

private val EVERY_SECOND = RcFloatWord(NAN_REFERENCE or RcSystemVariables.TIME_IN_SEC)
private val EVERY_MINUTE = RcFloatWord(NAN_REFERENCE or RcSystemVariables.TIME_IN_MIN)
