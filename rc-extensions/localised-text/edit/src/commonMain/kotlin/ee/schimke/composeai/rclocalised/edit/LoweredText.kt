package ee.schimke.composeai.rclocalised.edit

import ee.schimke.composeai.rclocalised.RcTimePattern
import ee.schimke.composeai.rclocalised.RcTimePattern.Part
import ee.schimke.composeai.rclowering.RcFloats
import ee.schimke.composeai.rclowering.RcInt
import ee.schimke.composeai.rclowering.RcLoweringNote.Change
import ee.schimke.composeai.rclowering.RcLoweringScope
import ee.schimke.composeai.rclowering.RcText
import ee.schimke.composeai.rclowering.abs
import ee.schimke.composeai.rclowering.div
import ee.schimke.composeai.rclowering.flag
import ee.schimke.composeai.rclowering.ifPositive
import ee.schimke.composeai.rclowering.isAtLeast
import ee.schimke.composeai.rclowering.plus
import ee.schimke.composeai.rclowering.rc
import ee.schimke.composeai.rclowering.rem
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat

/**
 * Text put together from parts. A part can be [shown] only at times: while it is more than 0, or
 * always when it is null. The player has no operation for that which is in every version of it, so
 * each such part is chosen from a list that also has an empty text.
 */
internal class LoweredText(val scope: RcLoweringScope, private val language: RcLanguage) {
  private val digits = language.digits.map { it.toString() }

  fun literal(text: String, shown: RcInt? = null): RcText =
    if (shown == null) RcText.Literal(text)
    else scope.pick(listOf(text, ""), ifPositive(shown, 0.rc(), 1.rc()))

  /** The one of [texts] at [index], which has to be there even while it isn't [shown]. */
  fun oneOf(texts: List<String>, index: RcInt, shown: RcInt? = null): RcText =
    if (shown == null) scope.pick(texts, index)
    else scope.pick(texts + "", ifPositive(shown, index, texts.size.rc()))

  /** [value], which isn't negative, in [least] to [most] digits. */
  fun number(value: RcInt, least: Int, most: Int, shown: RcInt? = null): List<RcText> {
    if (value is RcInt.Constant && shown == null) {
      val text = value.value.toString().padStart(least, '0')
      return listOf(RcText.Literal(text.map { language.digits[it - '0'] }.joinToString("")))
    }
    val stored = scope.store(value)
    // A player writes `.0` after a number of more digits than that.
    val isWritten = language.digits == LATIN && most <= 7 && (least == 1 || least == most)
    if (shown == null && isWritten) {
      val id = scope.newId()
      val word = RcFloats.value((stored as RcInt.Variable).id)
      val padding = if (least == most) ZERO_BEFORE else NOTHING_BEFORE
      scope.emit(RcTextFromFloat(id, word, most, 0, padding or NOTHING_AFTER))
      return listOf(RcText.Id(id))
    }
    return (most - 1 downTo 0).map { place ->
      val used = if (place < least) null else stored isAtLeast POWERS[place].rc()
      digit(stored, place, both(used, shown), isFirst = place == most - 1)
    }
  }

  /**
   * The digit of [value] at [place], from 0 for the last. Where it [isFirst] there are no others
   * before it.
   */
  fun digit(value: RcInt, place: Int, shown: RcInt?, isFirst: Boolean = false): RcText {
    val digit = value / POWERS[place]
    return oneOf(digits, if (isFirst) digit else digit % 10, shown)
  }

  /** [pattern] as [moment] has it. */
  fun dateTime(pattern: RcTimePattern, moment: Moment, shown: RcInt? = null): List<RcText> =
    pattern.parts.flatMap { part ->
      when (part) {
        is Part.Literal -> listOf(literal(part.text, shown))
        is Part.Field -> field(part.symbol, part.length, moment, shown)
      }
    }

  private fun field(symbol: Char, length: Int, moment: Moment, shown: RcInt?): List<RcText> {
    val time = moment.fields
    if (symbol in "GyMLdD") {
      language.calendar?.let {
        scope.note(Change.Approximate, "dates are in the Gregorian calendar and not the $it one")
      }
    }
    fun number(value: RcInt, most: Int = 2) = number(value, length.coerceAtMost(most), most, shown)
    return when (symbol) {
      'G' -> listOf(literal(language.names(symbol, length)[1], shown))
      'y' ->
        if (length == 2) number(scope.store(time.year) % 100)
        else number(time.year, least = length, most = 4, shown)
      'M',
      'L' ->
        if (length <= 2) number(scope.store(time.month) + 1)
        else listOf(oneOf(language.names(symbol, length), time.month, shown))
      'd' -> number(time.day)
      'D' -> number(time.dayOfYear, most = 3)
      'E',
      'c' -> listOf(oneOf(language.names(symbol, length), time.weekday, shown))
      'a' -> listOf(oneOf(language.names(symbol, length), time.hour / 12, shown))
      'h' -> number((time.hour + 11) % 12 + 1)
      'H' -> number(time.hour)
      'K' -> number(time.hour % 12)
      'm' -> number(time.minute)
      's' -> number(time.second)
      'S' -> {
        if (moment.fixed == null) {
          scope.note(Change.Fixed, "decimals of a second that can change are noughts")
        }
        val text = time.millis.toString().padStart(3, '0').take(length)
        listOf(literal(text.map { language.digits[it - '0'] }.joinToString(""), shown))
      }
      else -> zone(symbol, length, moment, shown)
    }
  }

  private fun zone(symbol: Char, length: Int, moment: Moment, shown: RcInt?): List<RcText> {
    val zone = moment.fields.zone
    if (symbol == 'z' || symbol == 'v') {
      val at = moment.fixed ?: kotlin.time.Clock.System.now().toEpochMilliseconds()
      if (zone != null) {
        language.zoneName(zone, at, symbol, length)?.let {
          return listOf(literal(it, shown))
        }
      }
      scope.note(Change.Approximate, "a time zone is written as its offset, and not as its name")
    }
    val offset = scope.store(moment.fields.offset)
    val distance = scope.store(abs(offset) / 60)
    val sign = ifPositive(offset isAtLeast 0.rc(), 0.rc(), 1.rc())
    // An `X` is `Z` where the offset is nought, and an `O` is `GMT` alone.
    val some = distance
    val inUtc = both(shown, ifPositive(some, 0.rc(), 1.rc()))
    val away = if (symbol == 'x') shown else both(shown, some)
    val minutes = distance % 60
    val before =
      when (symbol) {
        'x' -> emptyList()
        'X' -> listOf(literal("Z", inUtc))
        else -> listOf(literal("GMT", shown))
      }
    val signed = before + oneOf(listOf("+", "-"), sign, away)
    val hours = distance / 60
    return when {
      symbol == 'x' || symbol == 'X' -> {
        val withMinutes = if (length == 1) both(away, minutes) else away
        val colon = if (length == 3 || length == 5) literal(":", withMinutes) else literal("")
        signed + number(hours, 2, 2, away) + colon + number(minutes, 2, 2, withMinutes)
      }
      length == 4 ->
        signed + number(hours, 2, 2, away) + literal(":", away) + number(minutes, 2, 2, away)
      else -> {
        val withMinutes = both(away, minutes)
        signed +
          number(hours, 1, 2, away) +
          literal(":", withMinutes) +
          number(minutes, 2, 2, withMinutes)
      }
    }
  }

  /** More than 0 while [a] and [b] are, either of which may be null for always. */
  fun both(a: RcInt?, b: RcInt?): RcInt? {
    val gate =
      when {
        a == null -> b?.let(scope::store)
        b == null -> scope.store(a)
        else -> scope.store(ifPositive(a, b, 0.rc()).flag())
      }
    return if (gate is RcInt.Constant && gate.value > 0) null else gate
  }

  internal companion object {
    const val LATIN = "0123456789"
    val POWERS = generateSequence(1) { it * 10 }.take(10).toList()

    /** Flags of [RcTextFromFloat]. */
    const val NOTHING_AFTER = 1
    const val NOTHING_BEFORE = 1 shl 2
    const val ZERO_BEFORE = 3 shl 2
  }
}

/**
 * The words around a number for each amount from [first] on: `in # minutes`. Amounts past the last
 * row have the last one's.
 */
internal class Rows(val first: Int, val rows: List<Row>) {
  class Row(val before: String, val after: String, val hasNumber: Boolean) {
    fun isLike(other: Row) =
      before == other.before && after == other.after && hasNumber == other.hasNumber
  }

  /** The largest amount whose words don't have the number: `gestern`, or a dual. */
  val lastWithout: Int = rows.indexOfLast { !it.hasNumber }.let { if (it < 0) -1 else first + it }

  /** Until where the rows differ. */
  val lastDifferent: Int =
    (rows.indices.lastOrNull { it > 0 && !rows[it].isLike(rows[it - 1]) } ?: 0) + first

  fun row(amount: Int): Row = rows[(amount - first).coerceIn(rows.indices)]

  companion object {
    /** What [text] writes for each of [amounts], in which [number] says how the number looks. */
    fun of(amounts: IntRange, number: (Int) -> String, text: (Int) -> String): Rows =
      Rows(amounts.first, amounts.map { row(text(it), number(it)) })

    fun row(text: String, number: String): Row {
      val at = text.indexOf(number)
      return if (at < 0) Row(text, "", false)
      else Row(text.substring(0, at), text.substring(at + number.length), true)
    }
  }
}
