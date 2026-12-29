package ee.schimke.composeai.rclocalised.edit

import ee.schimke.composeai.rclocalised.ExperimentalRcLocalisedText
import ee.schimke.composeai.rclocalised.RcDateTime
import ee.schimke.composeai.rclocalised.RcDuration
import ee.schimke.composeai.rclocalised.RcDurationBetween
import ee.schimke.composeai.rclocalised.RcGrouping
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
import ee.schimke.composeai.rclowering.RcExtensionLowering
import ee.schimke.composeai.rclowering.RcFloats
import ee.schimke.composeai.rclowering.RcInt
import ee.schimke.composeai.rclowering.RcLoweringNote.Change
import ee.schimke.composeai.rclowering.RcLoweringScope
import ee.schimke.composeai.rclowering.RcText
import ee.schimke.composeai.rclowering.abs as rcAbs
import ee.schimke.composeai.rclowering.bit
import ee.schimke.composeai.rclowering.choose
import ee.schimke.composeai.rclowering.div
import ee.schimke.composeai.rclowering.ifPositive
import ee.schimke.composeai.rclowering.isAtLeast
import ee.schimke.composeai.rclowering.isLess
import ee.schimke.composeai.rclowering.max
import ee.schimke.composeai.rclowering.min
import ee.schimke.composeai.rclowering.minus
import ee.schimke.composeai.rclowering.plus
import ee.schimke.composeai.rclowering.rc
import ee.schimke.composeai.rclowering.rem
import ee.schimke.composeai.rclowering.times
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import kotlin.math.abs
import kotlin.math.roundToLong

/**
 * Writes localised text with built-in operations, in [language]. Times stay in the reader's zone
 * and go on with the player's clock; the words no longer follow the reader's language, since a
 * plain document has the ones it was made with.
 */
@ExperimentalRcLocalisedText
public class RcLocalisedTextLowering(private val language: RcLanguage = RcEnglish) :
  RcExtensionLowering {
  override val extension: RcWireExtension
    get() = RcLocalisedText

  override fun lower(operation: RcExtensionOperation, scope: RcLoweringScope) {
    val text = LoweredText(scope, language)
    when (operation as RcLocalisedOperation) {
      is RcTimeBetween -> scope.timeBetween(operation as RcTimeBetween)
      is RcTimePhase -> scope.timePhase(operation as RcTimePhase)
      is RcRelativeTime ->
        scope.emitText(operation.outId, text.relativeTime(operation as RcRelativeTime))
      is RcDateTime -> scope.emitText(operation.outId, text.dateTime(operation as RcDateTime))
      is RcTimeRange -> scope.emitText(operation.outId, text.timeRange(operation as RcTimeRange))
      is RcDuration -> scope.emitText(operation.outId, text.duration(operation as RcDuration))
      is RcDurationBetween ->
        scope.emitText(operation.outId, text.durationBetween(operation as RcDurationBetween))
      is RcNumber -> scope.emitText(operation.outId, text.number(operation as RcNumber))
      is RcPlural -> scope.emitText(operation.outId, text.plural(operation as RcPlural))
    }
  }

  private fun LoweredText.dateTime(operation: RcDateTime): List<RcText> {
    val moment = scope.moment(operation.instant, operation.zoneId) ?: return emptyList()
    return dateTime(operation.format, moment, moment.exists)
  }

  private fun LoweredText.dateTime(
    format: RcTimeFormat,
    moment: Moment,
    shown: RcInt?,
  ): List<RcText> =
    when (format) {
      is RcTimePattern -> dateTime(format, moment, shown)
      is RcTimeFields -> {
        val full = language.pattern(RcTimeFields(format.skeleton.replace("m?", "m")))
        if ("m?" !in format.skeleton) dateTime(full, moment, shown)
        else {
          val onTheHour = ifPositive(moment.fields.minute, 0.rc(), 1.rc())
          val short = language.pattern(RcTimeFields(format.skeleton.replace("m?", "")))
          either(onTheHour, shown, { dateTime(short, moment, it) }, { dateTime(full, moment, it) })
        }
      }
    }

  /** What [then] writes while [condition] is more than 0, and what [otherwise] does when not. */
  private fun LoweredText.either(
    condition: RcInt,
    shown: RcInt?,
    then: (RcInt?) -> List<RcText>,
    otherwise: (RcInt?) -> List<RcText>,
  ): List<RcText> {
    if (condition is RcInt.Constant)
      return if (condition.value > 0) then(shown) else otherwise(shown)
    val stored = scope.store(condition)
    return then(both(shown, stored)) + otherwise(both(shown, 1.rc() - stored))
  }

  private fun LoweredText.timeRange(operation: RcTimeRange): List<RcText> {
    val start = scope.moment(operation.start, operation.zoneId) ?: return emptyList()
    val end = scope.moment(operation.end, operation.zoneId)
    val fields = operation.fields
    if (end == null) return dateTime(fields, start, start.exists)
    // Up to a start that is later there is no range, only the start.
    val isRange =
      if (start.fixed != null && end.fixed != null) {
        if (end.fixed > start.fixed) null else return dateTime(fields, start, start.exists)
      } else both(end.exists, start.seconds isLess end.seconds)
    if ("m?" in fields.skeleton) {
      scope.note(Change.Approximate, "a range of times always has its minutes")
    }
    val hasTime = 'j' in fields.skeleton
    val spans =
      if (hasTime) RcRangeSpan.entries - RcRangeSpan.Month
      else listOf(RcRangeSpan.Month, RcRangeSpan.Year, RcRangeSpan.Apart)
    // Spans that a language writes the same way are one: with a 24-hour clock, halves of a day.
    val patterns = spans.map { language.range(fields, it) }
    val written = patterns.distinct()
    val apart = differences(start, end)
    // 0 is the start alone, which is also what a range of days in one day is.
    val used =
      choose(
        spans.dropLast(1).mapIndexed { index, span ->
          apart.getValue(span) to (written.indexOf(patterns[index]) + 1).rc()
        },
        (written.indexOf(patterns.last()) + 1).rc(),
      )
    val ofDays = if (hasTime) used else ifPositive(apart.getValue(RcRangeSpan.Day), 0.rc(), used)
    val which = scope.store(if (isRange == null) ofDays else ifPositive(isRange, ofDays, 0.rc()))
    fun during(index: Int, text: (RcInt?) -> List<RcText>): List<RcText> {
      val gate = 1.rc() - rcAbs(which - index)
      if (gate is RcInt.Constant && gate.value <= 0) return emptyList()
      return text(both(start.exists, gate))
    }
    val alone =
      if (isRange == null && hasTime) emptyList() else during(0) { dateTime(fields, start, it) }
    return alone +
      written.flatMapIndexed { index, (from, to) ->
        during(index + 1) {
          dateTime(from, start, it) + if (to == null) emptyList() else dateTime(to, end, it)
        }
      }
  }

  /** For each span, more than 0 when [a] and [b] are no further apart than that. */
  private fun LoweredText.differences(a: Moment, b: Moment): Map<RcRangeSpan, RcInt> {
    fun apart(field: (Fields) -> RcInt) = rcAbs(field(a.fields) - field(b.fields))
    val years = apart { it.year }
    val days = scope.store(years + apart { it.dayOfYear })
    fun none(difference: RcInt) = 1.rc() - difference
    return mapOf(
      RcRangeSpan.Half to none(days + apart { it.hour / 12 }),
      RcRangeSpan.Day to none(days),
      RcRangeSpan.Month to none(years + apart { it.month }),
      RcRangeSpan.Year to none(years),
    )
  }

  private fun LoweredText.relativeTime(operation: RcRelativeTime): List<RcText> {
    val moment = scope.moment(operation.instant) ?: return emptyList()
    val width = operation.width
    val dateAfter = operation.dateAfterDays
    // It changes at half a minute, or 45 seconds, from a time that can be at any second.
    val now = clockSeconds(scope, everySecond = true)
    scope.noteFarAway(moment)
    // Whole seconds of a time that has a fraction, as the extension has them.
    val future = scope.store(moment.seconds - now)
    val seconds = scope.store(max(future, now - moment.secondsUp))
    val minutes = scope.store((seconds + 30) / 60)
    val hours = scope.store((seconds + 1_800) / 3_600)
    val days = scope.store((seconds + 43_200) / 86_400)
    fun averages(unit: RcTimeUnit) = (seconds + (unit.seconds / 2).toInt()) / unit.seconds.toInt()
    val until = if (dateAfter == 0) Int.MAX_VALUE else dateAfter
    val steps =
      listOf(
          Step(RcTimeUnit.Minute, 1..44, minutes isLess 45.rc(), minutes),
          Step(RcTimeUnit.Hour, 1..21, hours isLess 22.rc(), hours),
          Step(RcTimeUnit.Day, 1..6, days isLess 7.rc(), days, from = 1),
          Step(RcTimeUnit.Week, 1..4, days isLess 30.rc(), (days + 3) / 7, from = 7),
          Step(
            RcTimeUnit.Month,
            1..11,
            days isLess 365.rc(),
            min(max(averages(RcTimeUnit.Month), 1.rc()), 11.rc()),
            from = 30,
          ),
          Step(
            RcTimeUnit.Year,
            1..70,
            1.rc(),
            max(averages(RcTimeUnit.Year), 1.rc()),
            from = 365,
          ),
        )
        .filter { it.from < until }
    fun rows(step: Step, direction: Int) =
      Rows.of(step.amounts, ::digitsOf) {
        language.relativeTime(it.toLong() * direction, step.unit, width)
      }
    val past = steps.map { rows(it, -1) }
    val ahead = steps.map { rows(it, 1) }
    val withoutNumber = (past + ahead).maxOf { it.lastWithout }.coerceAtLeast(0)

    // One table: `now`, then each unit's rows for the past, then the same for what is ahead.
    val counts =
      past.zip(ahead) { a, b -> maxOf(a.lastDifferent, b.lastDifferent, withoutNumber + 1) }
    val table = ArrayList<Rows.Row>()
    table += Rows.row(language.relativeTime(0, RcTimeUnit.Second, width), "\u0000")
    for (direction in listOf(past, ahead)) {
      direction.forEachIndexed { index, rows ->
        for (amount in 1..counts[index]) {
          val row = rows.row(amount)
          table +=
            if (amount > withoutNumber || !row.hasNumber) row
            else Rows.Row(row.before + digitsOf(amount) + row.after, "", false)
        }
      }
    }
    val bases = counts.runningFold(1) { base, count -> base + count }
    val isDate =
      if (dateAfter == 0) null
      else {
        val far = ifPositive(hours isAtLeast 22.rc(), days isAtLeast dateAfter.rc(), 0.rc())
        both(moment.exists, far)
      }
    val isSoon = seconds isLess 45.rc()
    val amount =
      scope.store(
        choose(
          listOfNotNull(isDate?.let { it to 0.rc() }, isSoon to 0.rc()) +
            steps.dropLast(1).map { it.condition to it.amount },
          steps.last().amount,
        ),
      )
    val unitRow =
      choose(
        steps.dropLast(1).mapIndexed { index, step ->
          step.condition to (min(amount, counts[index].rc()) + (bases[index] - 1))
        },
        min(amount, counts.last().rc()) + (bases[steps.lastIndex] - 1),
      )
    val row =
      ifPositive(isSoon, 0.rc(), unitRow + ifPositive(future, (bases.last() - 1).rc(), 0.rc()))
    val told =
      if (isDate == null) moment.exists else both(moment.exists, ifPositive(isDate, 0.rc(), 1.rc()))
    val index = scope.store(row)
    val words =
      listOf(oneOf(table.map { it.before }, index, told)) +
        number(amount, 1, 2, both(told, amount isAtLeast (withoutNumber + 1).rc())) +
        oneOf(table.map { it.after }, index, told)
    return if (isDate == null) words else words + dateTime(RcTimeFields.Date, moment, isDate)
  }

  private class Step(
    val unit: RcTimeUnit,
    val amounts: IntRange,
    val condition: RcInt,
    val amount: RcInt,
    /** The days from which on it is used. */
    val from: Int = 0,
  )

  private fun LoweredText.duration(operation: RcDuration): List<RcText> {
    val always = scope.constantFloat(operation.seconds)
    if (always != null) {
      if (!always.isFinite()) return emptyList()
      return listOf(
        constantDuration(abs(always.toDouble()).roundToLong(), operation.width, operation.maxUnits),
      )
    }
    val shown = scope.isFinite(operation.seconds)
    val whole = scope.newId()
    val seconds = scope.finite(operation.seconds, shown)
    scope.emitFloat(whole, listOf(seconds, RcFloats.ABSOLUTE, RcFloats.ROUND))
    return durationOf(RcInt.Variable(whole), shown, operation.width, operation.maxUnits)
  }

  private fun constantDuration(seconds: Long, width: RcTextWidth, maxUnits: Int): RcText {
    val units = RcTimeUnit.OfDurations
    val first = units.indexOfFirst { seconds >= it.seconds }
    if (first < 0) return RcText.Literal(language.duration(listOf(0L to RcTimeUnit.Second), width))
    val last = units[(first + maxUnits - 1).coerceAtMost(units.lastIndex)].seconds
    var rest = (seconds + last / 2) / last * last
    val parts = units.map { unit -> (rest / unit.seconds to unit).also { rest %= unit.seconds } }
    return RcText.Literal(language.duration(parts.filter { it.first != 0L }, width))
  }

  private fun LoweredText.durationBetween(operation: RcDurationBetween): List<RcText> {
    val start = scope.moment(operation.start) ?: return emptyList()
    val end = scope.moment(operation.end) ?: return emptyList()
    if (start.fixed != null && end.fixed != null) {
      val seconds = (abs(end.fixed - start.fixed) / 1000.0).roundToLong()
      return listOf(constantDuration(seconds, operation.width, operation.maxUnits))
    }
    if (operation.start == RcInstant.Now && operation.end == RcInstant.Now) {
      return listOf(constantDuration(0, operation.width, operation.maxUnits))
    }
    scope.noteFarAway(start, end)
    val now = clockSeconds(scope, everySecond = true)
    fun up(moment: Moment, instant: RcInstant) =
      if (instant == RcInstant.Now) now else moment.secondsOf { (it + 500).floorDiv(1000L) }
    fun down(moment: Moment, instant: RcInstant) =
      if (instant == RcInstant.Now) now else moment.secondsOf { -(500 - it).floorDiv(1000L) }
    // Whichever is later, half a second rounds up.
    val length =
      max(
        up(end, operation.end) - down(start, operation.start),
        up(start, operation.start) - down(end, operation.end),
      )
    val shown = both(start.exists, end.exists)
    return durationOf(length, shown, operation.width, operation.maxUnits)
  }

  private fun LoweredText.durationOf(
    length: RcInt,
    shown: RcInt?,
    width: RcTextWidth,
    maxUnits: Int,
  ): List<RcText> {
    val units = RcTimeUnit.OfDurations
    val sizes = units.map { it.seconds.toInt() }
    val exact = scope.store(length)
    // The smallest unit it is told in goes by its largest.
    fun last(first: Int) = sizes[(first + maxUnits - 1).coerceAtMost(units.lastIndex)]
    val smallest =
      choose(units.indices.map { (exact isAtLeast sizes[it].rc()) to last(it).rc() }, 1.rc())
    val step = scope.store(smallest)
    val rounded = scope.store((exact + step / 2) / step * step)
    val amounts =
      units.indices.map { index ->
        val inUnit = rounded / sizes[index]
        scope.store(
          when (index) {
            0 -> inUnit
            1 -> inUnit % 24
            else -> inUnit % 60
          },
        )
      }
    val nothing = scope.store(ifPositive(rounded, 0.rc(), 1.rc()))
    val there =
      units.indices.map { index ->
        val some = min(amounts[index], 1.rc())
        scope.store(if (index == units.lastIndex) some + nothing else some)
      }
    val before = there.runningFold<RcInt, RcInt>(0.rc()) { sum, part -> scope.store(sum + part) }
    val separators = separators(width)
    val parts = ArrayList<RcText>()
    units.forEachIndexed { index, unit ->
      val gate = both(shown, there[index])
      if (index > 0) {
        // After the first of two, after the last but one of more, and between any others.
        val follows = scope.store(before.last() - before[index + 1])
        val which = ifPositive(follows, 1.rc(), ifPositive(before[index] - 1, 2.rc(), 0.rc()))
        parts += oneOf(separators, which, both(gate, before[index]))
      }
      parts += amountOf(amounts[index], unit, width, gate)
    }
    return parts
  }

  private fun LoweredText.amountOf(
    amount: RcInt,
    unit: RcTimeUnit,
    width: RcTextWidth,
    shown: RcInt?,
  ): List<RcText> {
    val most = if (unit == RcTimeUnit.Day) 199 else 59
    val rows =
      Rows.of(0..most, ::digitsOf) { language.duration(listOf(it.toLong() to unit), width) }
    val withoutNumber = rows.lastWithout
    val table =
      (0..maxOf(rows.lastDifferent, withoutNumber + 1)).map { value ->
        val row = rows.row(value)
        if (value > withoutNumber || !row.hasNumber) row
        else Rows.Row(row.before + digitsOf(value) + row.after, "", false)
      }
    // Languages go by the last two digits of a large number.
    val large =
      if (table.size > 100) ifPositive(amount isAtLeast 200.rc(), amount % 100 + 100, amount)
      else amount
    val index = scope.store(min(large, table.lastIndex.rc()))
    val numbered =
      both(shown, if (withoutNumber < 0) null else amount isAtLeast (withoutNumber + 1).rc())
    return listOf(oneOf(table.map { it.before }, index, shown)) +
      (if (unit == RcTimeUnit.Day) days(amount, numbered) else number(amount, 1, 2, numbered)) +
      oneOf(table.map { it.after }, index, shown)
  }

  /** A number of days, which is less than 100,000 in the seconds that an integer has. */
  private fun LoweredText.days(amount: RcInt, shown: RcInt?): List<RcText> {
    val separator = groupSeparator ?: return number(amount, 1, 5, shown)
    fun digits(places: IntProgression) = places.map { place ->
      val used = if (place == 0) null else amount isAtLeast LoweredText.POWERS[place].rc()
      digit(amount, place, both(shown, used), isFirst = place == 4)
    }
    val from = if (groupsFourDigits) 1_000 else 10_000
    return digits(4 downTo 3) +
      literal(separator, both(shown, amount isAtLeast from.rc())) +
      digits(2 downTo 0)
  }

  /** What is between two parts, between the first ones of more, and before the last of those. */
  private fun separators(width: RcTextWidth): List<String> {
    val units = listOf(RcTimeUnit.Hour, RcTimeUnit.Minute, RcTimeUnit.Second)
    val parts = units.mapIndexed { index, unit -> index + 7L to unit }
    val single = parts.map { language.duration(listOf(it), width) }
    fun between(text: String, index: Int): String =
      text.substringAfter(single[index], ", ").substringBefore(single[index + 1])
    val two = language.duration(parts.take(2), width)
    val three = language.duration(parts, width)
    return listOf(between(two, 0), between(three, 0), between(three, 1))
  }

  private fun RcLoweringScope.timeBetween(operation: RcTimeBetween) {
    val start = moment(operation.start)
    val end = moment(operation.end)
    val length = operation.unit.seconds
    if (start == null || end == null) {
      return emit(RcFloatConstant(operation.outId, RcFloats.literal(0f)))
    }
    if (start.fixed != null && end.fixed != null) {
      val value = ((end.fixed - start.fixed) / (length * 1000.0)).toFloat()
      return emit(RcFloatConstant(operation.outId, RcFloats.literal(value)))
    }
    noteFarAway(start, end)
    // One in hours changes little in a minute, but should pass 0 when it does.
    val isFine = operation.unit <= RcTimeUnit.Minute
    val passes = start.isWholeMinute(operation.start) && end.isWholeMinute(operation.end)
    val now = clockSeconds(this, everySecond = isFine || !passes)
    fun secondsOf(moment: Moment, instant: RcInstant) =
      if (instant == RcInstant.Now) now else moment.seconds
    fun millisOf(moment: Moment) = moment.fixed?.mod(1000) ?: 0
    val seconds = secondsOf(end, operation.end) - secondsOf(start, operation.start)
    val shown = LoweredText(this, language).both(start.exists, end.exists)
    val whole = store(if (shown == null) seconds else ifPositive(shown, seconds, 0.rc()))
    val words = ArrayList<RcFloatWord>()
    words += whole.word()
    val millis = millisOf(end) - millisOf(start)
    if (millis != 0) {
      words += RcFloats.literal(millis / 1000f)
      if (shown != null) {
        words += store(ifPositive(shown, 1.rc(), 0.rc())).word()
        words += RcFloats.MULTIPLY
      }
      words += RcFloats.ADD
    }
    words += RcFloats.literal(length.toFloat())
    words += RcFloats.DIVIDE
    emitFloat(operation.outId, words)
  }

  private fun RcLoweringScope.noteFarAway(vararg moments: Moment) {
    if (moments.all { it.fixed == null || it.fixed / 1000 in 0..Int.MAX_VALUE }) return
    note(
      Change.Approximate,
      "a time before 1970 or after January 2038 counts as the nearest in them",
    )
  }

  /** Whether the clock can only pass this on a new minute, or it is the clock itself. */
  private fun Moment.isWholeMinute(instant: RcInstant) =
    instant == RcInstant.Now || fixed?.mod(60_000) == 0

  private fun RcLoweringScope.timePhase(operation: RcTimePhase) {
    val start = moment(operation.start)
    val end = moment(operation.end)
    if (start == null || end == null) return emitInt(operation.outId, RcTimePhase.BEFORE.rc())
    val passes = start.isWholeMinute(operation.start) && end.isWholeMinute(operation.end)
    val now = clockSeconds(this, everySecond = !passes)
    fun secondsOf(moment: Moment, instant: RcInstant) =
      if (instant == RcInstant.Now) now else moment.secondsUp
    val phase =
      choose(
        listOf(
          (now isLess secondsOf(start, operation.start)) to RcTimePhase.BEFORE.rc(),
          (now isLess secondsOf(end, operation.end)) to RcTimePhase.DURING.rc(),
        ),
        RcTimePhase.AFTER.rc(),
      )
    val shown = LoweredText(this, language).both(start.exists, end.exists)
    emitInt(
      operation.outId,
      if (shown == null) phase else ifPositive(shown, phase, RcTimePhase.BEFORE.rc()),
    )
  }

  private fun LoweredText.number(operation: RcNumber): List<RcText> {
    val always = scope.constantFloat(operation.value)
    val unit = operation.unit.ifEmpty { null }
    val format = operation.format
    fun written(value: Double) = language.number(value, format, unit, operation.width)
    if (always != null) {
      if (!always.isFinite()) return emptyList()
      val value = always.toString().toDouble()
      val text = written(value)
      if (format.prefix.isEmpty() && format.suffix.isEmpty()) return listOf(RcText.Literal(text))
      val digits = written(abs(value))
      return listOf(
        RcText.Literal(text.replaceFirst(digits, format.prefix + digits + format.suffix)),
      )
    }
    val shown = scope.isFinite(operation.value)
    val number = LiveNumber(this, scope.finite(operation.value, shown), format)
    // The number alone, in the text with its unit.
    fun alone(value: Double) = language.number(value, format, null, operation.width)
    val negative = written(-7.0)
    val sign = alone(-7.0).substringBefore(alone(7.0), "-")
    // Outside the unit in most languages, and next to the digits in Japanese: `摂氏 -3 度`.
    val isOutside = negative.startsWith(sign)
    val before =
      if (isOutside) listOf(literal(sign, both(shown, number.isNegative))) else emptyList()
    return before +
      literal(format.prefix, shown) +
      number.within({ Rows.row(written(it), alone(it)) }, if (isOutside) "" else sign, shown) +
      literal(format.suffix, shown)
  }

  /** More than 0 while [value] is a number: there is no text for any other. */
  private fun RcLoweringScope.isFinite(value: RcFloatWord): RcInt {
    val id = newId()
    val room = listOf(RcFloats.literal(Float.MAX_VALUE), value, RcFloats.ABSOLUTE)
    val choice = listOf(RcFloats.literal(0f), RcFloats.literal(1f)) + room
    emitFloat(id, choice + RcFloats.SUBTRACT + RcFloats.IF_ELSE)
    return RcInt.Variable(id)
  }

  /**
   * [value], or 0 while it isn't [isFinite]. AndroidX's players drop the whole document when an
   * expression comes to no number, as infinity less infinity does.
   */
  private fun RcLoweringScope.finite(value: RcFloatWord, isFinite: RcInt): RcFloatWord {
    val id = newId()
    emitFloat(id, listOf(RcFloats.literal(0f), value, isFinite.word(), RcFloats.IF_ELSE))
    return RcFloats.value(id)
  }

  /** A float as whole numbers a player can write in the language's way. */
  private inner class LiveNumber(
    private val text: LoweredText,
    value: RcFloatWord,
    private val format: RcNumberFormat,
  ) {
    private val scope = text.scope
    private val places = format.maximumFraction
    val whole: RcInt
    val fraction: RcInt
    val isNegative: RcInt

    init {
      val size = float(listOf(value, RcFloats.ABSOLUTE))
      // As many decimals as a float of this size has, so that they are true and fit an integer.
      var power = RcFloats.literal(1f)
      for (place in 1..places) {
        val next = RcFloats.literal(LoweredText.POWERS[place].toFloat())
        val room = listOf(RcFloats.literal(EXACT), size, next, RcFloats.MULTIPLY, RcFloats.SUBTRACT)
        power = float(listOf(power, next) + room + RcFloats.IF_ELSE)
      }
      val exact = float(listOf(size, power, RcFloats.MULTIPLY))
      val below = float(listOf(exact, RcFloats.FLOOR))
      val two = RcFloats.literal(2f)
      val even = listOf(below, two, RcFloats.DIVIDE, RcFloats.FLOOR, two, RcFloats.MULTIPLY)
      val isOdd = float(listOf(below) + even + RcFloats.SUBTRACT)
      // The float that the half would be written as: `1.055` times 100 isn't `105.5` in floats, but
      // `105.5` over 100 is `1.055`.
      val half = listOf(below, RcFloats.literal(0.5f), RcFloats.ADD, power, RcFloats.DIVIDE)
      val overHalf = listOf(size) + half + RcFloats.SUBTRACT
      // More than 0 past the half, and at it when the digit is odd: halves go to the even one.
      val pastHalf =
        float(overHalf + listOf(isOdd, RcFloats.literal(LEAST), RcFloats.MULTIPLY, RcFloats.ADD))
      // A float so large that it has no halves is whole already.
      val left = listOf(exact, below, RcFloats.SUBTRACT)
      val isUp = listOf(RcFloats.literal(0f), pastHalf) + left + RcFloats.IF_ELSE
      val above = listOf(below, RcFloats.literal(1f), RcFloats.ADD)
      val rounded = float(listOf(below) + above + isUp + RcFloats.IF_ELSE)
      // What rounds to nothing keeps its sign, as it does in ICU.
      val zero = RcFloats.literal(0f)
      val isBelowZero = listOf(zero, value, RcFloats.SUBTRACT)
      val negative = float(listOf(zero, RcFloats.literal(1f)) + isBelowZero + RcFloats.IF_ELSE)
      val scaled = integer(rounded)
      isNegative = integer(negative)
      if (places == 0) {
        whole = scaled
        fraction = 0.rc()
      } else {
        val used = scope.store(max(integer(power), 1.rc()))
        whole = scope.store(scaled / used)
        fraction = scope.store(scaled % used * (LoweredText.POWERS[places].rc() / used))
      }
    }

    /** What [words] come to, to read in other expressions. */
    private fun float(words: List<RcFloatWord>): RcFloatWord {
      val id = scope.newId()
      scope.emitFloat(id, words)
      return RcFloats.value(id)
    }

    /** A value of [float] in integer expressions. */
    private fun integer(value: RcFloatWord): RcInt =
      scope.store(RcInt.Variable(value.bits and 0x3fffff))

    /**
     * The number in the words [row] has for it. Whole numbers and those with a fraction can be
     * different ones: `1 mile`, `1.5 miles`. [sign] is before the digits of a negative one.
     */
    fun within(
      row: (Double) -> Rows.Row,
      sign: String,
      shown: RcInt? = null,
    ): List<RcText> {
      val wholes = Rows(0, (0..199).map { row(it.toDouble()) })
      val wholeRows = (0..wholes.lastDifferent).map(wholes::row)
      val large =
        if (wholeRows.size > 100) ifPositive(whole isAtLeast 200.rc(), whole % 100 + 100, whole)
        else whole
      var table = wholeRows
      var index = min(large, wholeRows.lastIndex.rc())
      // In the Romance languages `1 000 000 de personnes`.
      val millions = row(MILLION.toDouble())
      if (!millions.isLike(wholes.row(100))) {
        val isMillions = min(whole / MILLION, 1.rc() - whole % MILLION)
        index = ifPositive(isMillions, table.size.rc(), index)
        table = table + millions
      }
      if (places > 0) {
        val (fractionRows, ofFraction) = fractions(row)
        val isOne = table.size == 1 && fractionRows.size == 1 && table[0].isLike(fractionRows[0])
        if (!isOne) {
          index =
            ifPositive(fraction, min(ofFraction, fractionRows.lastIndex.rc()) + table.size, index)
          table = table + fractionRows
        }
      }
      val stored = scope.store(index)
      val numbered = numbered(table, stored, shown)
      val minus =
        if (sign.isEmpty()) emptyList()
        else listOf(text.literal(sign, text.both(numbered, isNegative)))
      return listOf(text.oneOf(table.map { it.before }, stored, shown)) +
        minus +
        digits(numbered) +
        text.oneOf(table.map { it.after }, stored, shown)
    }

    /** The words of numbers with a fraction, and which of them this number has. */
    private fun fractions(row: (Double) -> Rows.Row): Pair<List<Rows.Row>, RcInt> {
      // In Croatian it is the last digits that choose, `1.1 sat` but `1.5 sati`; in others the
      // whole part, if anything.
      val of = if (places == 1) 10 else 100
      val byDigits = Rows(0, listOf(row(0.5)) + (1 until of).map { row(it.toDouble() / of) })
      if (byDigits.lastDifferent == 0) {
        val byWhole = Rows(0, (0..3).map { row(it + 0.5) })
        return (0..byWhole.lastDifferent).map(byWhole::row) to whole
      }
      // Of more than two decimals, the last two there are.
      var last: RcInt = fraction
      repeat(places - 2) { last = scope.store(ifPositive(last % 10, last, last / 10)) }
      return byDigits.rows to if (places > 2) last % 100 else last
    }

    /** Shown while the row at [index] of [table] has a number in it. */
    private fun numbered(table: List<Rows.Row>, index: RcInt, shown: RcInt?): RcInt? {
      if (table.all { it.hasNumber }) return shown
      // A bit for each row, in the integers of 31 that it takes.
      val flags =
        table.chunked(31).map { rows ->
          rows.foldIndexed(0) { bit, bits, row -> if (row.hasNumber) bits or (1 shl bit) else bits }
        }
      val cases = flags.mapIndexed { chunk, bits ->
        (index isLess (31 * (chunk + 1)).rc()) to bits.rc()
      }
      val bits = choose(cases.dropLast(1), cases.last().second)
      return text.both(shown, bit(bits, index % 31))
    }

    fun digits(shown: RcInt?): List<RcText> {
      val parts = ArrayList<RcText>()
      parts += wholeDigits(shown)
      if (places == 0) return parts
      val some = if (format.minimumFraction > 0) null else fraction
      parts += text.literal(decimalSeparator, text.both(shown, some))
      for (place in 1..places) {
        val digit = fraction / LoweredText.POWERS[places - place] % 10
        // As far as there is anything but noughts.
        val rest = fraction % LoweredText.POWERS[places - place + 1]
        val used = if (place <= format.minimumFraction) null else rest
        parts += text.digit(digit, 0, text.both(shown, used), isFirst = true)
      }
      return parts
    }

    private fun wholeDigits(shown: RcInt?): List<RcText> {
      val separator = groupSeparator
      val grouped = format.grouping != RcGrouping.Never && separator != null
      if (!grouped) {
        // An integer has ten digits.
        val zeros = (11..format.minimumInteger).map { text.digit(0.rc(), 0, shown) }
        return zeros + text.number(whole, format.minimumInteger.coerceAtMost(10), 10, shown)
      }
      if (
        language.digits != LoweredText.LATIN ||
          shown != null ||
          format.grouping == RcGrouping.Min2 ||
          format.minimumInteger > 1 ||
          !groupsFourDigits ||
          groupPlaces != THREES
      ) {
        return groupedDigits(shown, checkNotNull(separator))
      }
      val flag = SEPARATORS[separator to decimalSeparator] ?: return groupedDigits(null, separator)
      val id = scope.newId()
      val flags =
        LoweredText.NOTHING_AFTER or LoweredText.NOTHING_BEFORE or THOUSANDS or (flag shl 6)
      // From 10,000,000 a player writes `.0` after it, so the last six digits are apart.
      val isLarge = scope.store(whole isAtLeast MILLION.rc())
      val first = scope.store(ifPositive(isLarge, whole / MILLION, whole))
      scope.emit(RcTextFromFloat(id, first.word(), 13, 0, flags))
      val parts = arrayListOf<RcText>(RcText.Id(id))
      for (place in 5 downTo 0) {
        if (place % 3 == 2) parts += text.literal(separator, isLarge)
        parts += text.digit(whole, place, isLarge)
      }
      return parts
    }

    /** For what the player's own grouping can't write. */
    private fun groupedDigits(shown: RcInt?, separator: String): List<RcText> {
      val padded = format.minimumInteger
      val isMin2 = format.grouping == RcGrouping.Min2
      val from = if (isMin2 || !groupsFourDigits) 10_000 else 1_000
      val parts = ArrayList<RcText>()
      for (place in (padded - 1).coerceAtLeast(9) downTo 0) {
        val used = if (place < padded) null else whole isAtLeast LoweredText.POWERS[place].rc()
        val isShown = text.both(shown, used)
        // An integer has ten digits.
        parts +=
          if (place > 9) text.digit(0.rc(), 0, isShown)
          else text.digit(whole, place, isShown, isFirst = place == 9)
        if (place !in groupPlaces) continue
        val separated =
          when {
            place >= padded && place > 3 -> used
            place >= padded || isMin2 -> whole isAtLeast from.rc()
            place == 3 && !groupsFourDigits && padded == 4 -> whole isAtLeast from.rc()
            else -> null
          }
        parts += text.literal(separator, text.both(shown, separated))
      }
      return parts
    }
  }

  private fun LoweredText.plural(operation: RcPlural): List<RcText> {
    val format = RcNumberFormat(maximumFraction = RcPluralRules.FRACTION_DIGITS)
    val forms =
      operation.forms.mapValues { (_, id) ->
        scope.constantText(id)
          ?: scope.initialText(id).orEmpty().also {
            scope.note(Change.Fixed, "a plural's texts stay what the document has them as at first")
          }
      }
    fun form(value: Double) =
      forms[RcPluralRules.category(operation.language, value)]
        ?: forms.getValue(RcPluralCategory.Other)
    val always = scope.constantFloat(operation.value)
    if (always != null) {
      if (!always.isFinite()) return emptyList()
      val value = always.toString().toDouble()
      val number = language.number(value, format, null, RcTextWidth.Short)
      return listOf(RcText.Literal(form(value).replace("#", number)))
    }
    val shown = scope.isFinite(operation.value)
    val number = LiveNumber(this, scope.finite(operation.value, shown), format)
    if (forms.values.any { form -> form.count { it == '#' } > 1 }) {
      scope.note(Change.Approximate, "only the first number in a plural's text is written")
    }
    val sign =
      language.number(-7.0, format, null, RcTextWidth.Short).substringBefore(digitsOf(7), "-")
    // The sign belongs to the number, which is inside the words.
    fun row(value: Double): Rows.Row {
      val text = form(value)
      return Rows.row(
        text.substringBefore('#') +
          (if ('#' in text) "#" else "") +
          text.substringAfter('#', "").replace("#", ""),
        "#",
      )
    }
    return number.within(::row, sign, shown)
  }

  private fun digitsOf(amount: Int): String =
    language.number(amount.toDouble(), RcNumberFormat(), null, RcTextWidth.Short)

  private val decimalSeparator: String by lazy {
    language.number(1.5, RcNumberFormat(), null, RcTextWidth.Short).drop(1).dropLast(1)
  }

  /** What is between the thousands of a large number, or null for nothing. */
  private val groupSeparator: String? by lazy {
    digitsOf(12_345).filter { it !in language.digits }.ifEmpty { null }
  }

  /** How many digits there are after each separator: in Hindi `1,23,45,67,890` has other ones. */
  private val groupPlaces: Set<Int> by lazy {
    val number = 123_456_789_012_345.0
    val text = language.number(number, RcNumberFormat(), null, RcTextWidth.Short)
    text.indices
      .filter { text[it] !in language.digits }
      .map { at -> text.drop(at).count { it in language.digits } }
      .toSet()
  }

  /** Whether 1,000 has a separator, which in Spanish it hasn't. */
  private val groupsFourDigits: Boolean by lazy {
    digitsOf(1_000).any { it !in language.digits }
  }

  private companion object {
    /** The fields of a time, and of its zone. */
    const val TIME = "jmsSzOv"

    const val THOUSANDS = 1 shl 4

    const val MILLION = 1_000_000

    val THREES = setOf(3, 6, 9, 12)

    /** Up to here a float has every whole number. */
    const val EXACT = 16_777_216f

    /** Less than any two floats that are the halves of a number's last digit are apart. */
    const val LEAST = 1e-20f

    /** A day on which the clocks go back. */
    const val DAY_MILLIS = 25 * 3_600_000L

    /** The separators of groups and of decimals that a player has, by its number for them. */
    val SEPARATORS = mapOf(("," to ".") to 0, ("." to ",") to 1, (" " to ",") to 2)
  }
}

private fun RcInt.word(): RcFloatWord =
  when (this) {
    is RcInt.Constant -> RcFloats.literal(value.toFloat())
    is RcInt.Variable -> RcFloats.value(id)
    is RcInt.Operation -> error("Not stored")
  }
