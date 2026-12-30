package ee.schimke.composeai.rctimeseries

import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter

/**
 * Readings in the order they were taken: a value at each time, in epoch milliseconds. A NaN value
 * says that from then on there was none, until the next reading: a sensor that was unavailable.
 *
 * It never changes; adding a reading makes another.
 */
@ExperimentalRcTimeSeries
public class RcTimePoints
private constructor(
  private val times: LongArray,
  private val values: FloatArray,
) {
  public val size: Int
    get() = times.size

  public fun time(index: Int): Long = times[index]

  public fun value(index: Int): Float = values[index]

  /** These and then [later], none of which may be older than the last of these. */
  public operator fun plus(later: RcTimePoints): RcTimePoints =
    when {
      later.size == 0 -> this
      size == 0 -> later
      else -> {
        require(later.times[0] >= times[size - 1]) {
          "A reading at ${later.times[0]} is older than the last, at ${times[size - 1]}"
        }
        RcTimePoints(times + later.times, values + later.values)
      }
    }

  /** The last [count] of these, or all when there are fewer. */
  public fun takeLast(count: Int): RcTimePoints =
    if (count >= size) this
    else RcTimePoints(times.copyOfRange(size - count, size), values.copyOfRange(size - count, size))

  /** Those taken after [time]. */
  public fun after(time: Long): RcTimePoints = takeLast(size - firstAfter(time))

  /** The index of the first taken after [time]; [size] when there is none. */
  internal fun firstAfter(time: Long): Int {
    var low = 0
    var high = size
    while (low < high) {
      val middle = (low + high) ushr 1
      if (times[middle] <= time) low = middle + 1 else high = middle
    }
    return low
  }

  override fun equals(other: Any?): Boolean =
    other is RcTimePoints && times.contentEquals(other.times) && values.contentEquals(other.values)

  override fun hashCode(): Int = times.contentHashCode() * 31 + values.contentHashCode()

  override fun toString(): String =
    if (size == 0) "RcTimePoints()"
    else "RcTimePoints($size from ${times[0]} to ${times[size - 1]})"

  public companion object {
    public val Empty: RcTimePoints = RcTimePoints(LongArray(0), FloatArray(0))

    /** The most readings a document or a message may hold of one series. */
    public const val MAX_SIZE: Int = 100_000

    /** Ten thousand years, so that sums of times cannot overflow. */
    internal const val MAX_TIME = 10_000L * 366 * 86_400_000

    /** [values] at [times], which have to be in order and as many. */
    public fun of(times: LongArray, values: FloatArray): RcTimePoints {
      require(times.size == values.size) { "${times.size} times for ${values.size} values" }
      for (i in 1..<times.size) {
        require(times[i] >= times[i - 1]) { "Reading $i is older than the one before it" }
      }
      return RcTimePoints(times.copyOf(), values.copyOf())
    }

    public fun of(vararg readings: Pair<Long, Float>): RcTimePoints =
      of(
        LongArray(readings.size) { readings[it].first },
        FloatArray(readings.size) { readings[it].second },
      )

    /**
     * Seven bytes for a reading a minute after another: the milliseconds since the last one, seven
     * bits to a byte with the low ones first, and the value.
     */
    internal fun encode(output: RcWireWriter, points: RcTimePoints) {
      require(points.size <= MAX_SIZE) { "${points.size} readings are more than $MAX_SIZE" }
      output.writeInt(points.size)
      if (points.size == 0) return
      var last = points.time(0)
      output.writeLong(last)
      for (i in 0..<points.size) {
        var since = points.time(i) - last
        last = points.time(i)
        while (since >= 0x80) {
          output.writeU8((since and 0x7F).toInt() or 0x80)
          since = since ushr 7
        }
        output.writeU8(since.toInt())
        output.writeFloatWord(RcFloatWord.literal(points.value(i)))
      }
    }

    internal fun decode(input: RcWireReader): RcTimePoints {
      val size = input.readCount("points", MAX_SIZE)
      if (size == 0) return Empty
      var time = input.readLong("start")
      if (time !in -MAX_TIME..MAX_TIME) input.fail("start", "Time $time is out of range")
      val times = LongArray(size)
      val values = FloatArray(size)
      for (i in 0..<size) {
        var since = 0L
        var shift = 0
        do {
          if (shift > 56) input.fail("points[$i].since", "The time of a reading is too long")
          val byte = input.readU8("points[$i].since")
          since = since or ((byte and 0x7F).toLong() shl shift)
          shift += 7
        } while (byte and 0x80 != 0)
        if (since > MAX_TIME - time) {
          input.fail("points[$i].since", "The time of a reading is out of range")
        }
        time += since
        times[i] = time
        // Not a float word: a NaN here is no value, and never an id.
        val value = Float.fromBits(input.readInt("points[$i].value"))
        values[i] = if (value.isInfinite()) Float.NaN else value
      }
      return RcTimePoints(times, values)
    }
  }
}
