package ee.schimke.composeai.rclocalised.edit

import ee.schimke.composeai.rclocalised.RcInstant
import ee.schimke.composeai.rclowering.RcFloats
import ee.schimke.composeai.rclowering.RcInt
import ee.schimke.composeai.rclowering.RcLoweringNote.Change
import ee.schimke.composeai.rclowering.RcLoweringScope
import ee.schimke.composeai.rclowering.abs as rcAbs
import ee.schimke.composeai.rclowering.div
import ee.schimke.composeai.rclowering.ifPositive
import ee.schimke.composeai.rclowering.isLess
import ee.schimke.composeai.rclowering.max
import ee.schimke.composeai.rclowering.minus
import ee.schimke.composeai.rclowering.plus
import ee.schimke.composeai.rclowering.rc
import ee.schimke.composeai.rclowering.rem
import ee.schimke.composeai.rclowering.times
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcTimeAttribute
import ee.schimke.composeai.rcplayer.protocol.RcTimeAttributeType
import kotlin.time.Instant
import kotlinx.datetime.LocalDateTime
import kotlinx.datetime.TimeZone
import kotlinx.datetime.number
import kotlinx.datetime.offsetAt
import kotlinx.datetime.toInstant
import kotlinx.datetime.toLocalDateTime

/** A point in time as a player without the extension can work it out. */
internal class Moment(
  /** More than 0 while it is a time at all, or null when it always is one. */
  val exists: RcInt?,
  val fields: Fields,
  /** Milliseconds since the epoch, for one that is always the same. */
  val fixed: Long? = null,
  private val epochSeconds: () -> RcInt,
) {
  /**
   * Whole seconds since the epoch, as it is: a fixed one is rounded by [secondsOf]. A time before
   * 1970 is 0 here, so that what is between it and another fits in an integer.
   */
  val seconds: RcInt by lazy(LazyThreadSafetyMode.NONE, epochSeconds)

  /** Whole seconds since the epoch, rounded up. */
  val secondsUp: RcInt
    get() = secondsOf { -(-it).floorDiv(1000L) }

  /** [seconds], with what [round] makes of the milliseconds of a fixed time. */
  fun secondsOf(round: (Long) -> Long): RcInt =
    if (fixed == null) seconds
    // The player's integers end in 2038. Nothing here needs a time further away to the second.
    else round(fixed).coerceIn(0L, Int.MAX_VALUE.toLong()).toInt().rc()
}

/** The parts of a date and a time in one zone. */
internal interface Fields {
  val year: RcInt
  /** From 0. */
  val month: RcInt
  val day: RcInt
  val dayOfYear: RcInt
  /** From 0, which is Monday. */
  val weekday: RcInt
  val hour: RcInt
  val minute: RcInt
  val second: RcInt
  /** 0 when the player has no way to know. */
  val millis: Int
  /** Seconds ahead of UTC. */
  val offset: RcInt
  /** The zone, where it was known when the document was lowered. */
  val zone: String?
}

/** The moment [instant] is, in the zone the text [zoneId] names, or null for one that never is. */
internal fun RcLoweringScope.moment(instant: RcInstant, zoneId: Int = 0): Moment? {
  val zone = zone(zoneId)
  return when (instant) {
    is RcInstant.Fixed -> fixed(instant.epochMillis, zone)
    RcInstant.Now -> {
      val fields =
        if (zone == null) ClockFields(this) else inZone(clockSeconds(this), zone, isClock = true)
      Moment(null, fields) { RcInt.Variable(RcSystemVariables.EPOCH_SECOND) }
    }
    is RcInstant.Seconds -> {
      val always = constantInteger(instant.id)
      if (always != null) return if (always == 0) null else fixed(always * 1000L, zone)
      val seconds = RcInt.Variable(instant.id)
      Moment(store(rcAbs(seconds)), inZone(seconds, zone)) { store(max(seconds, 0.rc())) }
    }
    is RcInstant.Millis -> {
      val always = constantLong(instant.id)
      if (always != null) return if (always == 0L) null else fixed(always, zone)
      val fields = LongFields(this, instant.id)
      val seconds by lazy(LazyThreadSafetyMode.NONE) { store(fields.epochSeconds) }
      // A long that isn't set is 0, which is no hours since the epoch. Any other is a part of one.
      val exists = newId()
      val any = listOf(RcFloats.ABSOLUTE, RcFloats.literal(1e7f), RcFloats.MULTIPLY)
      val one = listOf(RcFloats.literal(1f), RcFloats.MIN)
      emitFloat(exists, listOf(RcFloats.value(fields.hoursSinceEpoch)) + any + one)
      Moment(
        RcInt.Variable(exists),
        if (zone == null) fields else inZone(seconds, zone),
      ) {
        store(max(seconds, 0.rc()))
      }
    }
    is RcInstant.Iso -> {
      val always = constantText(instant.id)
      if (always == null) {
        note(Change.Fixed, "a time that is ISO text stays what the document has it as at first")
      }
      iso(always ?: initialText(instant.id).orEmpty(), zone)
    }
  }
}

/** The zone the text [id] names, or null for the reader's. */
private fun RcLoweringScope.zone(id: Int): TimeZone? {
  if (id == 0) return null
  val name = constantText(id)
  if (name == null) {
    note(Change.Fixed, "a time zone that can change stays what the document has it as at first")
  }
  val named =
    (name ?: initialText(id)).orEmpty().ifEmpty {
      return null
    }
  return try {
    TimeZone.of(named)
  } catch (_: IllegalArgumentException) {
    null
  }
}

private fun RcLoweringScope.fixed(epochMillis: Long, zone: TimeZone?): Moment {
  val fields =
    if (zone == null) LongFields(this, long(epochMillis), epochMillis.mod(1000))
    else {
      val instant = Instant.fromEpochMilliseconds(epochMillis)
      KnownFields(
        instant.toLocalDateTime(zone),
        zone.offsetAt(instant).totalSeconds.rc(),
        zone.id,
      )
    }
  val seconds = epochMillis.floorDiv(1000L)
  return Moment(null, fields, epochMillis) {
    seconds.coerceIn(0L, Int.MAX_VALUE.toLong()).toInt().rc()
  }
}

private fun RcLoweringScope.iso(text: String, zone: TimeZone?): Moment? {
  if (text.isEmpty()) return null
  Instant.parseOrNull(text)?.let {
    return fixed(it.toEpochMilliseconds(), zone)
  }
  val local = LocalDateTime.Formats.ISO.parseOrNull(text) ?: return null
  if (zone != null) return fixed(local.toInstant(zone).toEpochMilliseconds(), zone)
  // It is the same on the clock whatever the reader's zone is, and only when it is differs.
  val offset = RcInt.Variable(RcSystemVariables.OFFSET_TO_UTC)
  val asUtc = local.toInstant(TimeZone.UTC).epochSeconds
  return Moment(null, KnownFields(local, offset, null)) {
    store(asUtc.coerceIn(0L, Int.MAX_VALUE.toLong()).toInt().rc() - offset)
  }
}

/**
 * [seconds] since the epoch, in [zone] or the reader's, with the offset it has at the moment. With
 * [isClock] they are the player's own, which it follows by the minute.
 */
private fun RcLoweringScope.inZone(
  seconds: RcInt,
  zone: TimeZone?,
  isClock: Boolean = false,
): Fields {
  if (zone == null) {
    note(Change.Approximate, "a time from seconds is an hour off across a change of the clocks")
    return CivilFields(this, seconds, RcInt.Variable(RcSystemVariables.OFFSET_TO_UTC), null)
  }
  val now = kotlin.time.Clock.System.now()
  val offset = zone.offsetAt(now).totalSeconds
  val year = List(12) { zone.offsetAt(now.plus((it * 31L).days())).totalSeconds }
  if (year.any { it != offset }) {
    note(Change.Fixed, "a time in ${zone.id} keeps the offset that zone has now")
  }
  return CivilFields(this, seconds, offset.rc(), zone.id, isClock)
}

private fun Long.days() = kotlin.time.Duration.parse("${this}d")

/** The time it is, read so that the player draws again on the next minute. */
internal fun clockSeconds(scope: RcLoweringScope, everySecond: Boolean = false): RcInt {
  // A player follows the floats of the clock, and not the integer: they are added as nothing.
  val clock = if (everySecond) RcSystemVariables.TIME_IN_SEC else RcSystemVariables.TIME_IN_MIN
  return scope.store(RcInt.Variable(RcSystemVariables.EPOCH_SECOND) + RcInt.Variable(clock) * 0)
}

/** What was known when the document was lowered. */
private class KnownFields(
  time: LocalDateTime,
  override val offset: RcInt,
  override val zone: String?,
) : Fields {
  override val year = time.year.rc()
  override val month = (time.month.number - 1).rc()
  override val day = time.day.rc()
  override val dayOfYear = time.dayOfYear.rc()
  override val weekday = time.dayOfWeek.ordinal.rc()
  override val hour = time.hour.rc()
  override val minute = time.minute.rc()
  override val second = time.second.rc()
  override val millis = time.nanosecond / 1_000_000
}

/** The parts of a long, which a player tells in its own zone. */
private class LongFields(
  private val scope: RcLoweringScope,
  private val longId: Int,
  override val millis: Int = 0,
) : Fields {
  private val known = HashMap<RcTimeAttributeType, Int>()

  private fun attribute(type: RcTimeAttributeType, vararg arguments: Int): Int =
    known.getOrPut(type) {
      scope.newId().also {
        scope.emit(RcTimeAttribute(it, longId, type, arguments.toList()))
      }
    }

  private fun field(type: RcTimeAttributeType) = RcInt.Variable(attribute(type))

  override val year
    get() = field(RcTimeAttributeType.Year)

  override val month
    get() = field(RcTimeAttributeType.MonthZeroBased)

  override val day
    get() = field(RcTimeAttributeType.DayOfMonth)

  override val dayOfYear
    get() = field(RcTimeAttributeType.DayOfYear)

  override val weekday
    get() = field(RcTimeAttributeType.DayOfWeekZeroBased)

  override val hour
    get() = field(RcTimeAttributeType.Hour)

  override val minute
    get() = field(RcTimeAttributeType.Minute)

  override val second
    get() = field(RcTimeAttributeType.Second)

  override val zone: String?
    get() = null

  /** The float of this many hours since the epoch, right to two minutes. */
  val hoursSinceEpoch: Int
    get() = attribute(RcTimeAttributeType.FromArgumentHours, scope.long(0))

  private val localSeconds: RcInt by
    lazy(LazyThreadSafetyMode.NONE) {
      val days = daysBefore(scope.store(year)) + dayOfYear - 1
      scope.store(((days * 24 + hour) * 60 + minute) * 60 + second)
    }

  /**
   * No operation tells a long's seconds, only its parts in the reader's zone, and how long it is
   * since another as a float that is minutes off. The offset is what is between the two, which is a
   * number of whole quarters of an hour.
   */
  override val offset: RcInt by
    lazy(LazyThreadSafetyMode.NONE) {
      val coarse = scope.newId()
      val words =
        listOf(RcFloats.value(hoursSinceEpoch), RcFloatWord.literal(3600f), RcFloats.MULTIPLY)
      scope.emitFloat(coarse, words)
      val difference = localSeconds - RcInt.Variable(coarse)
      scope.store((difference + QUARTER * 100 + QUARTER / 2) / QUARTER * QUARTER - QUARTER * 100)
    }

  val epochSeconds: RcInt
    get() = localSeconds - offset

  private companion object {
    const val QUARTER = 900
  }
}

/** The player's own clock. */
private class ClockFields(private val scope: RcLoweringScope) : Fields {
  private val minutes by
    lazy(LazyThreadSafetyMode.NONE) {
      scope.store(RcInt.Variable(RcSystemVariables.TIME_IN_MIN))
    }

  /** A part of the date, read with the minute so that the next day's is drawn when it comes. */
  private fun date(id: Int): RcInt = scope.store(RcInt.Variable(id) + minutes * 0)

  /**
   * A part of the date counted from 0 instead of 1, and below [count] whatever the player has in
   * it. AndroidX's embedded player works a document out once before it sets its clock, and a list
   * read past its end fails the whole document.
   */
  private fun fromZero(id: Int, count: Int): RcInt = scope.store((date(id) + (count - 1)) % count)

  override val year
    get() = date(RcSystemVariables.YEAR)

  override val month
    get() = fromZero(RcSystemVariables.CALENDAR_MONTH, 12)

  override val day
    get() = date(RcSystemVariables.DAY_OF_MONTH)

  override val dayOfYear
    get() = date(RcSystemVariables.DAY_OF_YEAR)

  override val weekday
    get() = fromZero(RcSystemVariables.WEEK_DAY, 7)

  override val hour by lazy(LazyThreadSafetyMode.NONE) { scope.store(minutes / 60) }

  override val minute by lazy(LazyThreadSafetyMode.NONE) { scope.store(minutes % 60) }

  override val second by
    lazy(LazyThreadSafetyMode.NONE) {
      scope.store(RcInt.Variable(RcSystemVariables.TIME_IN_SEC) % 60)
    }

  override val millis = 0

  override val offset: RcInt
    get() = date(RcSystemVariables.OFFSET_TO_UTC)

  override val zone: String? = null
}

/** The parts of a number of seconds, worked out from the calendar's rules. */
private class CivilFields(
  private val scope: RcLoweringScope,
  seconds: RcInt,
  override val offset: RcInt,
  override val zone: String?,
  private val isClock: Boolean = false,
) : Fields {
  private val local by lazy(LazyThreadSafetyMode.NONE) { scope.store(seconds + offset) }
  /** Of the day, also for one before 1970. */
  private val within by
    lazy(LazyThreadSafetyMode.NONE) { scope.store((local % 86_400 + 86_400) % 86_400) }
  private val days by lazy(LazyThreadSafetyMode.NONE) { scope.store((local - within) / 86_400) }

  // Years that start in March and come in fours of centuries, which are all the same.
  private val sinceMarch by lazy(LazyThreadSafetyMode.NONE) { scope.store(days + 719_468) }
  private val dayOfEra by lazy(LazyThreadSafetyMode.NONE) { scope.store(sinceMarch % 146_097) }
  private val yearOfEra by
    lazy(LazyThreadSafetyMode.NONE) {
      val leaps = dayOfEra / 1_460 - dayOfEra / 36_524 + dayOfEra / 146_096
      scope.store((dayOfEra - leaps) / 365)
    }
  private val dayFromMarch by
    lazy(LazyThreadSafetyMode.NONE) {
      scope.store(dayOfEra - (yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100))
    }
  private val monthFromMarch by
    lazy(LazyThreadSafetyMode.NONE) {
      scope.store((dayFromMarch * 5 + 2) / 153)
    }

  override val month by lazy(LazyThreadSafetyMode.NONE) { scope.store((monthFromMarch + 2) % 12) }

  override val year by
    lazy(LazyThreadSafetyMode.NONE) {
      val next = ifPositive(month isLess 2.rc(), 1.rc(), 0.rc())
      scope.store(yearOfEra + sinceMarch / 146_097 * 400 + next)
    }

  override val day by
    lazy(LazyThreadSafetyMode.NONE) {
      scope.store(dayFromMarch - (monthFromMarch * 153 + 2) / 5 + 1)
    }

  override val dayOfYear by
    lazy(LazyThreadSafetyMode.NONE) {
      scope.store(days - daysBefore(year) + 1)
    }

  override val weekday by lazy(LazyThreadSafetyMode.NONE) { scope.store((sinceMarch + 2) % 7) }

  override val hour by lazy(LazyThreadSafetyMode.NONE) { scope.store(within / 3_600) }

  override val minute by lazy(LazyThreadSafetyMode.NONE) { scope.store(within % 3_600 / 60) }

  /** Read with the second the clock is at, so that the next one is drawn when it comes. */
  override val second by
    lazy(LazyThreadSafetyMode.NONE) {
      val second = within % 60
      val clock = RcInt.Variable(RcSystemVariables.TIME_IN_SEC)
      scope.store(if (isClock) second + clock * 0 else second)
    }

  override val millis = 0
}

/** The days from the epoch to the first of [year]. */
private fun daysBefore(year: RcInt): RcInt =
  (year - 1970) * 365 + (year - 1) / 4 - (year - 1) / 100 + (year - 1) / 400 - 477
