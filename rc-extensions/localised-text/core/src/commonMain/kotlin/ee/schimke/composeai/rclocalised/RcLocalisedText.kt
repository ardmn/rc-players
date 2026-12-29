package ee.schimke.composeai.rclocalised

import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperationSpec
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter

/**
 * The localised text operations, as an extension in AndroidX's OEM format. Each declares a text
 * (or, for [RcTimePhase] and [RcTimeBetween], a number) that the player works out: the document
 * holds the instant or the number, and how it is to look, and never the finished words.
 */
@ExperimentalRcLocalisedText
public object RcLocalisedText : RcWireExtension {
  /** Shared with `rc-structured-data` and the others of rc-players: see [OPCODES]. */
  public const val VENDOR_ID: Int = 0x5953

  /** The vendor's own numbers that are these operations'. */
  public val OPCODES: IntRange = 0x20..0x2F

  override val id: String = "ee.schimke.composeai.rclocalised"

  override val version: Int = 1

  override val codecs: List<RcOperationCodec<out RcLocalisedOperation>> =
    listOf(
      RelativeTimeCodec,
      DateTimeCodec,
      TimeRangeCodec,
      DurationCodec,
      NumberCodec,
      PluralCodec,
      TimePhaseCodec,
      TimeBetweenCodec,
      DurationBetweenCodec,
    )
}

/** An operation of [RcLocalisedText], which declares [outId]. */
@ExperimentalRcLocalisedText
public sealed interface RcLocalisedOperation : RcExtensionOperation {
  public val outId: Int

  override val extensionId: String
    get() = RcLocalisedText.id

  override val codec: RcOperationCodec<out RcLocalisedOperation>

  override val opcode: Int
    get() = codec.spec.opcode

  override val declaredIds: Set<Int>
    get() = setOf(outId)
}

/** A point in time an operation reads. One that isn't there makes an empty text. */
@ExperimentalRcLocalisedText
public sealed interface RcInstant {
  /** Known when the document was made, in milliseconds since the epoch. */
  public data class Fixed(val epochMillis: Long) : RcInstant

  /** The integer [id], in seconds since the epoch. 0 is no time. */
  public data class Seconds(val id: Int) : RcInstant

  /** The long [id], in milliseconds since the epoch. 0 is no time. */
  public data class Millis(val id: Int) : RcInstant

  /**
   * The text [id], in ISO 8601: `2026-04-20T14:05:00Z`, or with an offset. One with neither is a
   * local time in the operation's zone. Anything else, empty text included, is no time.
   */
  public data class Iso(val id: Int) : RcInstant

  /** The time it is, in whole seconds. What is made of it goes on with the clock. */
  public data object Now : RcInstant
}

/** How much room the words may take: `5 minutes ago`, `5 min. ago` or `5m ago`. */
@ExperimentalRcLocalisedText
public enum class RcTextWidth {
  Long,
  Short,
  Narrow,
}

/**
 * Text [outId]: [instant] as it is from now, `5 minutes ago` or `in 2 hours`. It counts on by
 * itself. From [dateAfterDays] days away on, it is the date instead; 0 is never.
 */
@ExperimentalRcLocalisedText
public data class RcRelativeTime(
  override val outId: Int,
  val instant: RcInstant,
  val width: RcTextWidth,
  val dateAfterDays: Int,
) : RcLocalisedOperation {
  override val codec: RcOperationCodec<RcRelativeTime>
    get() = RelativeTimeCodec
}

/** Text [outId]: [instant] as [format], in the time zone text [zoneId] names; 0 is the reader's. */
@ExperimentalRcLocalisedText
public data class RcDateTime(
  override val outId: Int,
  val instant: RcInstant,
  val format: RcTimeFormat,
  val zoneId: Int,
) : RcLocalisedOperation {
  override val codec: RcOperationCodec<RcDateTime>
    get() = DateTimeCodec
}

/** Text [outId]: from [start] to [end], with what they share written once: `2:00 – 2:45 PM`. */
@ExperimentalRcLocalisedText
public data class RcTimeRange(
  override val outId: Int,
  val start: RcInstant,
  val end: RcInstant,
  val fields: RcTimeFields,
  val zoneId: Int,
) : RcLocalisedOperation {
  override val codec: RcOperationCodec<RcTimeRange>
    get() = TimeRangeCodec
}

/** Text [outId]: a length of [seconds], in its [maxUnits] largest units: `1 hr, 5 min`. */
@ExperimentalRcLocalisedText
public data class RcDuration(
  override val outId: Int,
  val seconds: RcFloatWord,
  val width: RcTextWidth,
  val maxUnits: Int,
) : RcLocalisedOperation {
  override val codec: RcOperationCodec<RcDuration>
    get() = DurationCodec
}

/**
 * Text [outId]: [value] in [unit], one of CLDR's identifiers in [RcUnits], or none when that is
 * empty: `21,5 °C`. How many digits it has is [format]'s.
 */
@ExperimentalRcLocalisedText
public data class RcNumber(
  override val outId: Int,
  val value: RcFloatWord,
  val unit: String,
  val width: RcTextWidth,
  val format: RcNumberFormat,
) : RcLocalisedOperation {
  override val codec: RcOperationCodec<RcNumber>
    get() = NumberCodec
}

/**
 * Text [outId]: the one of [forms] that [language] uses for [value], with the number, as the reader
 * writes it, in place of each `#`. [language] is that of the texts, since it is their grammar.
 * [forms] are the ids of texts, and always have one for [RcPluralCategory.Other].
 */
@ExperimentalRcLocalisedText
public data class RcPlural(
  override val outId: Int,
  val value: RcFloatWord,
  val language: String,
  val forms: Map<RcPluralCategory, Int>,
) : RcLocalisedOperation {
  init {
    require(RcPluralCategory.Other in forms) { "A plural needs a form for Other" }
  }

  override val codec: RcOperationCodec<RcPlural>
    get() = PluralCodec
}

/**
 * Integer [outId]: [BEFORE] until [start], [DURING] until [end], and [AFTER] from then on. It is
 * [BEFORE] while either is no time.
 */
@ExperimentalRcLocalisedText
public data class RcTimePhase(
  override val outId: Int,
  val start: RcInstant,
  val end: RcInstant,
) : RcLocalisedOperation {
  override val codec: RcOperationCodec<RcTimePhase>
    get() = TimePhaseCodec

  public companion object {
    public const val BEFORE: Int = 0
    public const val DURING: Int = 1
    public const val AFTER: Int = 2
  }
}

/**
 * Float [outId]: how many of [unit], one of [RcTimeUnit.OfDurations], there are from [start] to
 * [end], with a fraction. It is negative when [end] is the earlier one, and 0 while either is no
 * time.
 */
@ExperimentalRcLocalisedText
public data class RcTimeBetween(
  override val outId: Int,
  val start: RcInstant,
  val end: RcInstant,
  val unit: RcTimeUnit,
) : RcLocalisedOperation {
  init {
    require(unit in RcTimeUnit.OfDurations) { "The length of a $unit varies" }
  }

  override val codec: RcOperationCodec<RcTimeBetween>
    get() = TimeBetweenCodec
}

/**
 * Text [outId]: the length of the time between [start] and [end], whichever is first, as
 * [RcDuration] has it.
 */
@ExperimentalRcLocalisedText
public data class RcDurationBetween(
  override val outId: Int,
  val start: RcInstant,
  val end: RcInstant,
  val width: RcTextWidth,
  val maxUnits: Int,
) : RcLocalisedOperation {
  override val codec: RcOperationCodec<RcDurationBetween>
    get() = DurationBetweenCodec
}

private fun spec(local: Int, name: String) =
  RcOperationSpec(RcExtendedOpcode.of(RcLocalisedText.VENDOR_ID, local), name)

private object RelativeTimeCodec : RcOperationCodec<RcRelativeTime> {
  override val spec = spec(0x20, "LocalisedRelativeTime")

  override fun decode(input: RcWireReader) =
    RcRelativeTime(
      input.readDeclaredId("outId"),
      input.readInstant("instant"),
      input.readWidth(),
      input.readIntIn("dateAfterDays", 0..MAX_DAYS),
    )

  override fun encode(output: RcWireWriter, value: RcRelativeTime) {
    output.writeInt(value.outId)
    output.writeInstant(value.instant)
    output.writeU8(value.width.ordinal)
    output.writeInt(value.dateAfterDays)
  }
}

private object DateTimeCodec : RcOperationCodec<RcDateTime> {
  override val spec = spec(0x21, "LocalisedDateTime")

  override fun decode(input: RcWireReader) =
    RcDateTime(
      input.readDeclaredId("outId"),
      input.readInstant("instant"),
      input.readTimeFormat(),
      input.readZone(),
    )

  override fun encode(output: RcWireWriter, value: RcDateTime) {
    output.writeInt(value.outId)
    output.writeInstant(value.instant)
    output.writeTimeFormat(value.format)
    output.writeInt(value.zoneId)
  }
}

private object TimeRangeCodec : RcOperationCodec<RcTimeRange> {
  override val spec = spec(0x22, "LocalisedTimeRange")

  override fun decode(input: RcWireReader) =
    RcTimeRange(
      input.readDeclaredId("outId"),
      input.readInstant("start"),
      input.readInstant("end"),
      input.readFields(),
      input.readZone(),
    )

  override fun encode(output: RcWireWriter, value: RcTimeRange) {
    output.writeInt(value.outId)
    output.writeInstant(value.start)
    output.writeInstant(value.end)
    output.writeUtf8(value.fields.skeleton)
    output.writeInt(value.zoneId)
  }
}

private object DurationCodec : RcOperationCodec<RcDuration> {
  override val spec = spec(0x23, "LocalisedDuration")

  override fun decode(input: RcWireReader) =
    RcDuration(
      input.readDeclaredId("outId"),
      input.readFloatWord("seconds"),
      input.readWidth(),
      input.readIntIn("maxUnits", 1..RcTimeUnit.OfDurations.size),
    )

  override fun encode(output: RcWireWriter, value: RcDuration) {
    output.writeInt(value.outId)
    output.writeFloatWord(value.seconds)
    output.writeU8(value.width.ordinal)
    output.writeInt(value.maxUnits)
  }
}

private object NumberCodec : RcOperationCodec<RcNumber> {
  override val spec = spec(0x24, "LocalisedNumber")

  override fun decode(input: RcWireReader): RcNumber {
    val outId = input.readDeclaredId("outId")
    val value = input.readFloatWord("value")
    val unit = input.readUtf8("unit", MAX_NAME)
    if (unit.isNotEmpty() && unit !in RcUnits.ALL) input.fail("unit", "Unknown unit '$unit'")
    val width = input.readWidth()
    return RcNumber(outId, value, unit, width, input.readNumberFormat())
  }

  override fun encode(output: RcWireWriter, value: RcNumber) {
    output.writeInt(value.outId)
    output.writeFloatWord(value.value)
    output.writeUtf8(value.unit)
    output.writeU8(value.width.ordinal)
    output.writeNumberFormat(value.format)
  }
}

private object PluralCodec : RcOperationCodec<RcPlural> {
  override val spec = spec(0x25, "LocalisedPlural")

  override fun decode(input: RcWireReader): RcPlural {
    val outId = input.readDeclaredId("outId")
    val value = input.readFloatWord("value")
    val language = input.readUtf8("language", MAX_NAME)
    val categories = RcPluralCategory.entries
    val forms =
      List(input.readCount("forms", categories.size)) {
          val category = categories[input.readIntIn("category", categories.indices)]
          category to input.readId("textId")
        }
        .toMap()
    if (RcPluralCategory.Other !in forms) input.fail("forms", "No form for Other")
    return RcPlural(outId, value, language, forms)
  }

  override fun encode(output: RcWireWriter, value: RcPlural) {
    output.writeInt(value.outId)
    output.writeFloatWord(value.value)
    output.writeUtf8(value.language)
    output.writeInt(value.forms.size)
    for ((category, textId) in value.forms) {
      output.writeInt(category.ordinal)
      output.writeInt(textId)
    }
  }
}

private object TimePhaseCodec : RcOperationCodec<RcTimePhase> {
  override val spec = spec(0x26, "LocalisedTimePhase")

  override fun decode(input: RcWireReader) =
    RcTimePhase(
      input.readDeclaredId("outId"),
      input.readInstant("start"),
      input.readInstant("end"),
    )

  override fun encode(output: RcWireWriter, value: RcTimePhase) {
    output.writeInt(value.outId)
    output.writeInstant(value.start)
    output.writeInstant(value.end)
  }
}

private object TimeBetweenCodec : RcOperationCodec<RcTimeBetween> {
  override val spec = spec(0x27, "LocalisedTimeBetween")

  override fun decode(input: RcWireReader): RcTimeBetween {
    val outId = input.readDeclaredId("outId")
    val start = input.readInstant("start")
    val end = input.readInstant("end")
    // In seconds, so that it doesn't hang on the order of the units.
    val seconds = input.readInt("unit")
    val unit =
      RcTimeUnit.OfDurations.firstOrNull { it.seconds == seconds.toLong() }
        ?: input.fail("unit", "No unit of $seconds seconds")
    return RcTimeBetween(outId, start, end, unit)
  }

  override fun encode(output: RcWireWriter, value: RcTimeBetween) {
    output.writeInt(value.outId)
    output.writeInstant(value.start)
    output.writeInstant(value.end)
    output.writeInt(value.unit.seconds.toInt())
  }
}

private object DurationBetweenCodec : RcOperationCodec<RcDurationBetween> {
  override val spec = spec(0x28, "LocalisedDurationBetween")

  override fun decode(input: RcWireReader) =
    RcDurationBetween(
      input.readDeclaredId("outId"),
      input.readInstant("start"),
      input.readInstant("end"),
      input.readWidth(),
      input.readIntIn("maxUnits", 1..RcTimeUnit.OfDurations.size),
    )

  override fun encode(output: RcWireWriter, value: RcDurationBetween) {
    output.writeInt(value.outId)
    output.writeInstant(value.start)
    output.writeInstant(value.end)
    output.writeU8(value.width.ordinal)
    output.writeInt(value.maxUnits)
  }
}

private const val FIXED = 0
private const val SECONDS = 1
private const val MILLIS = 2
private const val ISO = 3
private const val NOW = 4

private fun RcWireReader.readInstant(field: String): RcInstant =
  when (val kind = readU8("$field.kind")) {
    FIXED -> RcInstant.Fixed(readLong(field))
    SECONDS -> RcInstant.Seconds(readId(field))
    MILLIS -> RcInstant.Millis(readId(field))
    ISO -> RcInstant.Iso(readId(field))
    NOW -> RcInstant.Now
    else -> fail("$field.kind", "Unknown kind of instant $kind")
  }

private fun RcWireWriter.writeInstant(value: RcInstant) {
  when (value) {
    is RcInstant.Fixed -> {
      writeU8(FIXED)
      writeLong(value.epochMillis)
    }
    is RcInstant.Seconds -> {
      writeU8(SECONDS)
      writeInt(value.id)
    }
    is RcInstant.Millis -> {
      writeU8(MILLIS)
      writeInt(value.id)
    }
    is RcInstant.Iso -> {
      writeU8(ISO)
      writeInt(value.id)
    }
    RcInstant.Now -> writeU8(NOW)
  }
}

private fun RcWireReader.readWidth(): RcTextWidth {
  val ordinal = readU8("width")
  return RcTextWidth.entries.getOrNull(ordinal) ?: fail("width", "Unknown width $ordinal")
}

private fun RcWireReader.readFields(): RcTimeFields = read("fields", MAX_NAME) { RcTimeFields(it) }

private const val FIELDS = 0
private const val PATTERN = 1

private fun RcWireReader.readTimeFormat(): RcTimeFormat =
  when (val kind = readU8("format.kind")) {
    FIELDS -> readFields()
    PATTERN -> read("pattern", RcTimePattern.MAX_LENGTH * MAX_BYTES) { RcTimePattern(it) }
    else -> fail("format.kind", "Unknown kind of format $kind")
  }

private fun RcWireWriter.writeTimeFormat(value: RcTimeFormat) {
  when (value) {
    is RcTimeFields -> {
      writeU8(FIELDS)
      writeUtf8(value.skeleton)
    }
    is RcTimePattern -> {
      writeU8(PATTERN)
      writeUtf8(value.pattern)
    }
  }
}

/** The text [field] as what [make] makes of it, which refuses one that isn't right. */
private fun <T> RcWireReader.read(field: String, maximum: Int, make: (String) -> T): T {
  val text = readUtf8(field, maximum)
  return try {
    make(text)
  } catch (e: IllegalArgumentException) {
    fail(field, e.message ?: "Not right: '$text'")
  }
}

private fun RcWireReader.readNumberFormat(): RcNumberFormat {
  val minimumInteger = readIntIn("minimumInteger", 1..RcNumberFormat.MAX_INTEGER)
  val minimumFraction = readIntIn("minimumFraction", 0..RcNumberFormat.MAX_FRACTION)
  return RcNumberFormat(
    minimumInteger,
    minimumFraction,
    readIntIn("maximumFraction", minimumFraction..RcNumberFormat.MAX_FRACTION),
    RcGrouping.entries[readIntIn("grouping", RcGrouping.entries.indices)],
    readUtf8("prefix", RcNumberFormat.MAX_AFFIX * MAX_BYTES),
    readUtf8("suffix", RcNumberFormat.MAX_AFFIX * MAX_BYTES),
  )
}

private fun RcWireWriter.writeNumberFormat(value: RcNumberFormat) {
  writeInt(value.minimumInteger)
  writeInt(value.minimumFraction)
  writeInt(value.maximumFraction)
  writeInt(value.grouping.ordinal)
  writeUtf8(value.prefix)
  writeUtf8(value.suffix)
}

/** An id, or 0 for none. */
private fun RcWireReader.readZone(): Int = readId("zoneId")

private fun RcWireReader.readIntIn(field: String, range: IntRange): Int {
  val value = readInt(field)
  if (value !in range) fail(field, "$value is not in $range")
  return value
}

/** What a character can take in UTF-8. */
private const val MAX_BYTES = 3
private const val MAX_NAME = 64
private const val MAX_DAYS = 36_500
