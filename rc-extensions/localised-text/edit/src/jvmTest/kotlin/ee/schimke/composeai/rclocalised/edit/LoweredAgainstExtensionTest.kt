package ee.schimke.composeai.rclocalised.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rclocalised.RcDateTime
import ee.schimke.composeai.rclocalised.RcDuration
import ee.schimke.composeai.rclocalised.RcDurationBetween
import ee.schimke.composeai.rclocalised.RcGrouping
import ee.schimke.composeai.rclocalised.RcInstant
import ee.schimke.composeai.rclocalised.RcNumber
import ee.schimke.composeai.rclocalised.RcNumberFormat
import ee.schimke.composeai.rclocalised.RcRelativeTime
import ee.schimke.composeai.rclocalised.RcTextWidth
import ee.schimke.composeai.rclocalised.RcTimeFields
import ee.schimke.composeai.rclocalised.RcTimePattern
import ee.schimke.composeai.rclocalised.RcTimeRange
import ee.schimke.composeai.rclocalised.compose.RcLocaleSettings
import ee.schimke.composeai.rclocalised.compose.RcLocalisedTextExtension
import ee.schimke.composeai.rclocalised.compose.platformLocaleFormatter
import ee.schimke.composeai.rclowering.RcFloats
import ee.schimke.composeai.rclowering.lowerExtensions
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcExtensionHandler
import ee.schimke.composeai.rcplayer.runtime.RcExtensionValues
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.RcTimeSnapshot
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import java.time.Instant
import java.time.ZoneId
import kotlin.test.assertEquals

/** A lowered document says what the extension does, in the language it was lowered for. */
val LoweredAgainstExtensionTest by testSuite {
  val fixed = RcInstant.Fixed(MOMENT)
  val seconds = RcInstant.Seconds(50)
  val value = RcFloats.value(51)
  val times =
    listOf(RcTimeFields.Time, RcTimeFields.Date, RcTimeFields.Weekday + RcTimeFields.Time) +
      listOf("yMMMMEEEEd", "MMMd", "jms", "jm?").map(::RcTimeFields) +
      listOf("EEEE d. MMMM y", "h:mm a", "LLL yy").map(::RcTimePattern)
  val operations = buildMap {
    for (format in times) {
      put("the time as ${format.name()}", RcDateTime(OUT, fixed, format, 0))
      put("now as ${format.name()}", RcDateTime(OUT, RcInstant.Now, format, 0))
      put("the host's time as ${format.name()}", RcDateTime(OUT, seconds, format, 0))
    }
    for (width in RcTextWidth.entries) {
      put("$width relative time", RcRelativeTime(OUT, fixed, width, 0))
      put("$width relative time, or the date", RcRelativeTime(OUT, fixed, width, 7))
      put("$width duration", RcDuration(OUT, value, width, 2))
      put("$width time left", RcDurationBetween(OUT, RcInstant.Now, seconds, width, 3))
      put("$width temperature", RcNumber(OUT, value, "celsius", width, RcNumberFormat(1, 0, 1)))
    }
    put("the number", RcNumber(OUT, value, "", RcTextWidth.Short, RcNumberFormat(1, 0, 2)))
    put("two decimals", RcNumber(OUT, value, "", RcTextWidth.Short, RcNumberFormat(1, 2, 2)))
    for ((length, until) in
      listOf(1L to "soon", 4L to "tonight", 26L to "tomorrow", 0L to "none")) {
      val end = RcInstant.Fixed(MOMENT + length * HOUR)
      put("a range of times, $until", RcTimeRange(OUT, fixed, end, RcTimeFields.Time, 0))
      val dated = RcTimeFields.MonthDay + RcTimeFields.Time
      put("a range of days and times, $until", RcTimeRange(OUT, fixed, end, dated, 0))
    }
    for (format in listOf("y", "yMMM")) {
      for (days in listOf(9, 40, 400)) {
        val end = RcInstant.Fixed(MOMENT + days * DAY)
        put("a range of $format, $days days", RcTimeRange(OUT, fixed, end, RcTimeFields(format), 0))
      }
    }
    for ((least, grouping) in
      listOf(2 to RcGrouping.Auto, 4 to RcGrouping.Auto, 5 to RcGrouping.Auto) +
        listOf(7 to RcGrouping.Min2, 12 to RcGrouping.Auto, 12 to RcGrouping.Never)) {
      val format = RcNumberFormat(least, 0, 1, grouping)
      put("$least digits, $grouping", RcNumber(OUT, value, "", RcTextWidth.Short, format))
    }
    for ((length, until) in listOf(1 to "tomorrow", 9 to "the same month", 40 to "the same year")) {
      val end = RcInstant.Fixed(MOMENT + length * DAY)
      put("a range of days, $until", RcTimeRange(OUT, fixed, end, RcTimeFields.Date, 0))
      put(
        "a range of days, without the year, $until",
        RcTimeRange(OUT, fixed, end, RcTimeFields.MonthDay, 0),
      )
    }
    put("a range to the host's time", RcTimeRange(OUT, fixed, seconds, RcTimeFields.Time, 0))
    put("a range from now", RcTimeRange(OUT, RcInstant.Now, seconds, RcTimeFields.Time, 0))
  }
  val moments =
    listOf(0L, 50_000L, 2 * HOUR, -3 * HOUR, 5 * HOUR, 47 * HOUR, 3 * DAY, 9 * DAY, -100 * DAY)
  val numbers =
    listOf(0f, 1f, -3.25f, 21.5f, 59.6f, 1234.5f, 93_784f, -0.3f, 0.125f, 1_234_567f, 20_304_050f) +
      listOf(106_617_600f, 1_000_000_000f)

  for (language in
    listOf("en-US", "en-GB", "de", "fr", "pl", "ja", "ar-EG", "hi", "fa-u-ca-gregory")) {
    val settings = RcLocaleSettings(language, ZONE)
    val extension = RcLocalisedTextExtension(platformLocaleFormatter(settings))
    val lowering = RcLocalisedTextLowering(icuLanguage(language))
    for ((name, operation) in operations) {
      val document = document(operation)
      val lowered by lazy { document.lowerExtensions(listOf(lowering)).document }
      numbers.forEachIndexed { index, number ->
        val after = moments[index % moments.size]
        test("$language: $name, $after ms later and of $number") {
          val now = MOMENT + after
          val expected = document.text(now, number, extension)
          assertEquals(expected, lowered.text(now, number, extension = null))
        }
      }
    }
  }

  for ((language, calendar) in mapOf("fa" to "persian", "th" to "buddhist", "de" to null)) {
    test("a date in $language is Gregorian, with a note if it usually isn't") {
      val document = document(RcDateTime(OUT, fixed, RcTimePattern("d MMMM y"), 0))
      val lowered = lowered(document, language)
      val messages = lowered.notes.map { it.message }
      if (calendar == null) assertEquals(emptyList(), messages)
      else assertEquals(1, messages.count { calendar in it })
      val gregorian = lowered(document, "$language-u-ca-gregory")
      assertEquals(emptyList(), gregorian.notes)
      assertEquals(
        gregorian.document.text(MOMENT, 0f, extension = null),
        lowered.document.text(MOMENT, 0f, extension = null),
      )
    }
  }
}

private const val MOMENT = 1_776_693_907_000 // Monday 2026-04-20T14:05:07Z
private const val HOUR = 3_600_000L
private const val DAY = 24 * HOUR
private const val OUT = 45
private const val ZONE = "Asia/Kolkata"

private fun Any.name() =
  when (this) {
    is RcTimeFields -> "the fields $skeleton"
    is RcTimePattern -> "'$pattern'"
    else -> toString()
  }

private fun lowered(document: RcDocument, language: String) =
  document.lowerExtensions(listOf(RcLocalisedTextLowering(icuLanguage(language))))

private fun document(operation: RcOperation) =
  RcDocument(
    RcHeader(RcVersion(1, 1, 0)),
    listOf(
      RcIntegerConstant(50, ((MOMENT + 5 * HOUR) / 1000).toInt()),
      RcNamedVariable(50, RcNamedVariable.INT_TYPE, "USER:time"),
      RcFloatConstant(51, RcFloatWord.literal(0f)),
      RcNamedVariable(51, RcNamedVariable.FLOAT_TYPE, "USER:number"),
      operation,
    ),
  )

private fun RcDocument.text(
  now: Long,
  number: Float,
  extension: RcLocalisedTextExtension?,
): String? {
  // As if the host had set them: what is lowered can't rely on what the document has at first.
  val document =
    copy(
      operations =
        operations.map {
          if (it is RcFloatConstant && it.id == 51) it.copy(value = RcFloatWord.literal(number))
          else it
        },
    )
  val state = RcPlayerState(document, timeSource = clock(now))
  val session = extension?.createSession(document, state)
  if (session != null) {
    state.extensionHandler =
      object : RcExtensionHandler {
        override fun evaluate(operation: RcExtensionOperation, values: RcExtensionValues) =
          session.evaluate(operation, values)

        override fun perform(operation: RcExtensionOperation, values: RcExtensionValues) = Unit
      }
  }
  state.beginFrame(0f)
  state.applyContentStateOperations(RcDocumentLinker.link(document).operations)
  return state.text(OUT)
}

private fun clock(now: Long) =
  object : RcTimeSource {
    override fun currentTimeMillis() = now

    override fun snapshot(epochMillis: Long): RcTimeSnapshot {
      val local = Instant.ofEpochMilli(epochMillis).atZone(ZoneId.of(ZONE))
      return RcTimeSnapshot(
        epochMillis,
        local.year,
        local.monthValue,
        local.dayOfMonth,
        local.dayOfYear,
        local.hour,
        local.minute,
        local.second,
        local.dayOfWeek.value,
        local.offset.totalSeconds,
      )
    }
  }
