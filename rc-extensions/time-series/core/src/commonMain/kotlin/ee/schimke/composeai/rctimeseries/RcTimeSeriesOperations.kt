package ee.schimke.composeai.rctimeseries

import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperationSpec
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter

/** The time series operations, 0x30 to 0x3F of vendor [VENDOR_ID] in AndroidX's OEM format. */
@ExperimentalRcTimeSeries
public object RcTimeSeriesExtension : RcWireExtension {
  /** The one `:rc-structured-data` has, which other operations of ours are under too. */
  public const val VENDOR_ID: Int = 0x5953

  override val id: String = "ee.schimke.composeai.rctimeseries"

  override val version: Int = 1

  override val codecs: List<RcOperationCodec<out RcTimeSeriesOperation>> =
    listOf(
      TimeSeriesCodec,
      TimeBucketsCodec,
      TimeScaleCodec,
      DrawTimeSeriesCodec,
      DrawTimeBandCodec,
      TimeValueCodec,
      TimeTextCodec,
    )
}

/** An operation of [RcTimeSeriesExtension]. */
@ExperimentalRcTimeSeries
public sealed interface RcTimeSeriesOperation : RcExtensionOperation {
  override val extensionId: String
    get() = RcTimeSeriesExtension.id

  override val codec: RcOperationCodec<out RcTimeSeriesOperation>

  override val opcode: Int
    get() = codec.spec.opcode
}

/**
 * Declares the series [name], which the host adds readings to, as [id]. It has [initial] until the
 * host gives it others.
 *
 * Two readings more than [gapMillis] apart have a gap between them; with 0 only a NaN reading makes
 * one. A series that [holds] has each value until the next reading, as a thermostat's target does,
 * and is drawn in steps. Of any other, the values between two readings are on the line between
 * them.
 */
@ExperimentalRcTimeSeries
public data class RcTimeSeries(
  val id: Int,
  val name: String,
  val gapMillis: Long,
  val holds: Boolean,
  val initial: RcTimePoints,
) : RcTimeSeriesOperation {
  override val codec: RcOperationCodec<RcTimeSeries>
    get() = TimeSeriesCodec

  override val declaredIds: Set<Int>
    get() = setOf(id)
}

/** What [RcTimeBuckets] makes of the readings in one stretch of time. The order is the format's. */
@ExperimentalRcTimeSeries
public enum class RcTimeAggregate {
  /** Of the readings as they are, however long each one lasted. */
  Mean,
  Min,
  Max,
  Sum,
  Last,
}

/**
 * Declares another series, [id]: one value for each [bucketMillis] of [seriesId] that has readings.
 * They start at whole multiples in the player's time zone, so one of 24 hours is a day there.
 */
@ExperimentalRcTimeSeries
public data class RcTimeBuckets(
  val id: Int,
  val seriesId: Int,
  val bucketMillis: Long,
  val aggregate: RcTimeAggregate,
) : RcTimeSeriesOperation {
  override val codec: RcOperationCodec<RcTimeBuckets>
    get() = TimeBucketsCodec

  override val declaredIds: Set<Int>
    get() = setOf(id)
}

/** Where a scale's time ends. The order is the format's. */
@ExperimentalRcTimeSeries
public enum class RcTimeEnd {
  /** At the last reading of any of its series, so nothing moves between readings. */
  Latest,

  /** At the player's own time, so the graph moves as time passes and shows how old the last is. */
  Now,
}

/**
 * Declares what the drawings of one graph share, as [id]: the time they cover and the values from
 * bottom to top.
 *
 * It covers the [durationMillis] up to [end], or all there is of [seriesIds] with 0. A bound that
 * is null is worked out from the readings shown, each time they change, with a little room. With
 * [includesZero] a worked out range always has 0 in it, which bars need.
 */
@ExperimentalRcTimeSeries
public data class RcTimeScale(
  val id: Int,
  val seriesIds: List<Int>,
  val durationMillis: Long,
  val end: RcTimeEnd,
  val low: RcFloatWord?,
  val high: RcFloatWord?,
  val includesZero: Boolean,
) : RcTimeSeriesOperation {
  override val codec: RcOperationCodec<RcTimeScale>
    get() = TimeScaleCodec

  override val declaredIds: Set<Int>
    get() = setOf(id)
}

/** How [RcDrawTimeSeries] draws. The order is the format's. */
@ExperimentalRcTimeSeries
public enum class RcTimeDrawing {
  /** A line, `size` wide. */
  Line,

  /** What is between the line and 0, or the nearest bound to it. */
  Area,

  /** As [Area], fading out from the paint's colour at the top of the graph. */
  FadingArea,

  /** A bar for each bucket, `size` apart; or for a series without buckets, `size` wide. */
  Bars,
}

/** Draws [seriesId] on [scaleId] over the whole canvas, in the paint's colour. */
@ExperimentalRcTimeSeries
public data class RcDrawTimeSeries(
  val scaleId: Int,
  val seriesId: Int,
  val drawing: RcTimeDrawing,
  val size: RcFloatWord,
) : RcTimeSeriesOperation {
  override val codec: RcOperationCodec<RcDrawTimeSeries>
    get() = DrawTimeSeriesCodec
}

/** Fills what is between two series, where there is a value of both. */
@ExperimentalRcTimeSeries
public data class RcDrawTimeBand(val scaleId: Int, val lowId: Int, val highId: Int) :
  RcTimeSeriesOperation {
  override val codec: RcOperationCodec<RcDrawTimeBand>
    get() = DrawTimeBandCodec
}

/** What [RcTimeValue] reads. The order is the format's. */
@ExperimentalRcTimeSeries
public enum class RcTimeRead(
  /** Whether the value it is read into is an integer, and not a float. */
  public val isInteger: Boolean = false,
) {
  /** The reading's value; 0 where there is none, which [Present] tells apart. */
  Value,

  /** Where the reading is, from 0 at the left of the graph to 1. */
  X,

  /** Where the reading is, from 0 at the top of the graph to 1. */
  Y,

  /** An integer: 1 when there is a reading there, and 0 in a gap. */
  Present(isInteger = true),

  /** The value at the bottom of the graph. */
  Low,

  /** The value at the top of the graph. */
  High,

  /** An integer: when the reading was taken, in seconds since 1970. */
  EpochSecond(isInteger = true),
}

/**
 * Declares the value [id], read at [position] of a graph, from 0 at its left to 1: of the reading
 * of [seriesId] nearest to there, or of the graph itself with [NoSeries].
 */
@ExperimentalRcTimeSeries
public data class RcTimeValue(
  val id: Int,
  val scaleId: Int,
  val seriesId: Int,
  val position: RcFloatWord,
  val read: RcTimeRead,
) : RcTimeSeriesOperation {
  override val codec: RcOperationCodec<RcTimeValue>
    get() = TimeValueCodec

  override val declaredIds: Set<Int>
    get() = setOf(id)

  public companion object {
    public const val NoSeries: Int = -1
  }
}

/** How [RcTimeText] writes a time, in digits any language reads. The order is the format's. */
@ExperimentalRcTimeSeries
public enum class RcTimeFormat {
  /** `14:05` */
  HourMinute,

  /** `2026-12-28` */
  Date,

  /** `2026-12-28 14:05` */
  DateTime,
}

/**
 * Declares the text [id]: when the reading was taken that a [RcTimeValue] of the same fields reads,
 * or with [RcTimeValue.NoSeries] the time at [position] itself. It is empty where there is none.
 */
@ExperimentalRcTimeSeries
public data class RcTimeText(
  val id: Int,
  val scaleId: Int,
  val seriesId: Int,
  val position: RcFloatWord,
  val format: RcTimeFormat,
) : RcTimeSeriesOperation {
  override val codec: RcOperationCodec<RcTimeText>
    get() = TimeTextCodec

  override val declaredIds: Set<Int>
    get() = setOf(id)
}

private fun spec(local: Int, name: String) =
  RcOperationSpec(RcExtendedOpcode.of(RcTimeSeriesExtension.VENDOR_ID, local), name)

private fun <E : Enum<E>> RcWireReader.readEnum(field: String, entries: List<E>): E {
  val value = readU8(field)
  return entries.getOrNull(value) ?: fail(field, "Unknown $field $value")
}

/** A length of time, which is never negative. */
private fun RcWireReader.readMillis(field: String, atLeast: Long = 0): Long {
  val value = readLong(field)
  if (value !in atLeast..RcTimePoints.MAX_TIME) fail(field, "$value ms is out of range")
  return value
}

private const val MAX_SERIES = 100

private fun RcWireWriter.writeOptional(value: RcFloatWord?) {
  writeBoolean(value != null)
  if (value != null) writeFloatWord(value)
}

private fun RcWireReader.readOptional(field: String): RcFloatWord? =
  if (readBoolean("$field.given")) readFloatWord(field) else null

private object TimeSeriesCodec : RcOperationCodec<RcTimeSeries> {
  override val spec = spec(0x30, "TimeSeries")

  override fun decode(input: RcWireReader) =
    RcTimeSeries(
      id = input.readDeclaredId("id"),
      name = input.readUtf8("name"),
      gapMillis = input.readMillis("gapMillis"),
      holds = input.readBoolean("holds"),
      initial = RcTimePoints.decode(input),
    )

  override fun encode(output: RcWireWriter, value: RcTimeSeries) {
    output.writeInt(value.id)
    output.writeUtf8(value.name)
    output.writeLong(value.gapMillis)
    output.writeBoolean(value.holds)
    RcTimePoints.encode(output, value.initial)
  }
}

private object TimeBucketsCodec : RcOperationCodec<RcTimeBuckets> {
  override val spec = spec(0x31, "TimeBuckets")

  override fun decode(input: RcWireReader) =
    RcTimeBuckets(
      id = input.readDeclaredId("id"),
      seriesId = input.readId("seriesId"),
      bucketMillis = input.readMillis("bucketMillis", atLeast = 1),
      aggregate = input.readEnum("aggregate", RcTimeAggregate.entries),
    )

  override fun encode(output: RcWireWriter, value: RcTimeBuckets) {
    output.writeInt(value.id)
    output.writeInt(value.seriesId)
    output.writeLong(value.bucketMillis)
    output.writeU8(value.aggregate.ordinal)
  }
}

private object TimeScaleCodec : RcOperationCodec<RcTimeScale> {
  override val spec = spec(0x32, "TimeScale")

  override fun decode(input: RcWireReader) =
    RcTimeScale(
      id = input.readDeclaredId("id"),
      seriesIds = List(input.readCount("seriesIds", MAX_SERIES)) { input.readId("seriesIds[$it]") },
      durationMillis = input.readMillis("durationMillis"),
      end = input.readEnum("end", RcTimeEnd.entries),
      low = input.readOptional("low"),
      high = input.readOptional("high"),
      includesZero = input.readBoolean("includesZero"),
    )

  override fun encode(output: RcWireWriter, value: RcTimeScale) {
    output.writeInt(value.id)
    output.writeInt(value.seriesIds.size)
    value.seriesIds.forEach(output::writeInt)
    output.writeLong(value.durationMillis)
    output.writeU8(value.end.ordinal)
    output.writeOptional(value.low)
    output.writeOptional(value.high)
    output.writeBoolean(value.includesZero)
  }
}

private object DrawTimeSeriesCodec : RcOperationCodec<RcDrawTimeSeries> {
  override val spec = spec(0x33, "DrawTimeSeries")

  override fun decode(input: RcWireReader) =
    RcDrawTimeSeries(
      scaleId = input.readId("scaleId"),
      seriesId = input.readId("seriesId"),
      drawing = input.readEnum("drawing", RcTimeDrawing.entries),
      size = input.readFloatWord("size"),
    )

  override fun encode(output: RcWireWriter, value: RcDrawTimeSeries) {
    output.writeInt(value.scaleId)
    output.writeInt(value.seriesId)
    output.writeU8(value.drawing.ordinal)
    output.writeFloatWord(value.size)
  }
}

private object DrawTimeBandCodec : RcOperationCodec<RcDrawTimeBand> {
  override val spec = spec(0x34, "DrawTimeBand")

  override fun decode(input: RcWireReader) =
    RcDrawTimeBand(input.readId("scaleId"), input.readId("lowId"), input.readId("highId"))

  override fun encode(output: RcWireWriter, value: RcDrawTimeBand) {
    output.writeInt(value.scaleId)
    output.writeInt(value.lowId)
    output.writeInt(value.highId)
  }
}

private object TimeValueCodec : RcOperationCodec<RcTimeValue> {
  override val spec = spec(0x35, "TimeValue")

  override fun decode(input: RcWireReader) =
    RcTimeValue(
      id = input.readDeclaredId("id"),
      scaleId = input.readId("scaleId"),
      seriesId = input.readId("seriesId"),
      position = input.readFloatWord("position"),
      read = input.readEnum("read", RcTimeRead.entries),
    )

  override fun encode(output: RcWireWriter, value: RcTimeValue) {
    output.writeInt(value.id)
    output.writeInt(value.scaleId)
    output.writeInt(value.seriesId)
    output.writeFloatWord(value.position)
    output.writeU8(value.read.ordinal)
  }
}

private object TimeTextCodec : RcOperationCodec<RcTimeText> {
  override val spec = spec(0x36, "TimeText")

  override fun decode(input: RcWireReader) =
    RcTimeText(
      id = input.readDeclaredId("id"),
      scaleId = input.readId("scaleId"),
      seriesId = input.readId("seriesId"),
      position = input.readFloatWord("position"),
      format = input.readEnum("format", RcTimeFormat.entries),
    )

  override fun encode(output: RcWireWriter, value: RcTimeText) {
    output.writeInt(value.id)
    output.writeInt(value.scaleId)
    output.writeInt(value.seriesId)
    output.writeFloatWord(value.position)
    output.writeU8(value.format.ordinal)
  }
}
