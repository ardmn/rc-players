package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamRecordingFormat
import kotlin.math.round

// The bytes the stream tools pipe to each other are a recording's (`.rcrec`): each message with its
// time, one after another, whole as soon as it is written. So a pipe, a TCP connection and a file
// are the same thing, and `rcsocat … > session.rcrec` needs no tool to save it.

/** One record of a recording: a stream message, or something of the recording's own. */
internal class Record(val micros: Long, val track: Int, val payload: ByteArray) {
  val type: Int
    get() = payload[0].toInt() and 0xff

  /** The stream message this is, or null for a record that is none. */
  val message: RcStreamMessage?
    get() = if (type < 0x80) RcStreamMessage.decode(payload) else null
}

/** Takes a recording's bytes as they arrive, and gives each record once it is whole. */
internal class RecordReader {
  private var bytes = ByteArray(0)
  private var at = 0
  /** The time of the last record, which ends the recording. */
  var micros = 0L
    private set

  private var opened = false

  /** Whether the recording said it was finished: what follows is its index. */
  var finished = false
    private set

  /** Bytes received that make no whole record yet. */
  val left: Int
    get() = if (finished) 0 else bytes.size - at

  fun take(more: ByteArray): List<Record> {
    if (finished) return emptyList()
    bytes = bytes.copyOfRange(at, bytes.size) + more
    at = 0
    val records = ArrayList<Record>()
    if (!opened) {
      val magic = RcStreamRecordingFormat.MAGIC
      if (magic.indices.any { it < bytes.size && bytes[it] != magic[it] })
        fail("not a stream: it does not start as a recording does")
      if (bytes.size <= magic.size) return records
      at = magic.size
      val version = varint() ?: return records.also { at = 0 }
      if (version != RcStreamRecordingFormat.VERSION.toLong())
        fail("a recording of version $version")
      opened = true
    }
    while (!finished) {
      val start = at
      val delta = varint()
      val track = varint()
      val size = varint()
      if (size != null && size !in 0..MAX_RECORD) fail("a record of $size bytes")
      if (delta == null || track == null || size == null || size > bytes.size - at) {
        at = start
        break
      }
      micros += delta
      val payload = bytes.copyOfRange(at, at + size.toInt())
      at += size.toInt()
      if (payload.isEmpty()) continue
      val record = Record(micros, track.toInt(), payload)
      if (record.type == RcStreamRecordingFormat.INDEX) finished = true else records += record
    }
    return records
  }

  private fun varint(): Long? {
    var value = 0L
    var shift = 0
    while (at < bytes.size) {
      val b = bytes[at++].toInt()
      value = value or ((b and 0x7f).toLong() shl shift)
      if (b and 0x80 == 0) return value
      shift += 7
      if (shift > 63) fail("a damaged stream")
    }
    return null
  }

  private companion object {
    const val MAX_RECORD = 64L * 1024 * 1024
  }
}

/** [value], which is finite, as C's `%.Nf` or `%.Ne` writes it, to the last digit. */
internal expect fun decimals(value: Double, conversion: Char, places: Int): String

/** Microseconds as seconds with [places] decimals. */
internal fun seconds(micros: Long, places: Int = 3): String = decimals(micros / 1e6, 'f', places)

internal fun micros(seconds: Double): Long = round(seconds * 1e6).toLong()

/** A recording of [messages] on one track, all at its start. */
internal fun recordingOf(messages: List<ByteArray>): ByteArray {
  val bytes = ArrayList<Byte>()
  bytes += RcStreamRecordingFormat.MAGIC.toList()
  fun varint(value: Int) {
    var left = value
    while (left > 0x7f) {
      bytes += (left and 0x7f or 0x80).toByte()
      left = left ushr 7
    }
    bytes += left.toByte()
  }
  varint(RcStreamRecordingFormat.VERSION)
  for (message in messages) {
    varint(0)
    varint(1)
    varint(message.size)
    bytes += message.toList()
  }
  return bytes.toByteArray()
}

internal fun joined(chunks: List<ByteArray>): ByteArray {
  val all = ByteArray(chunks.sumOf { it.size })
  var at = 0
  for (chunk in chunks) {
    chunk.copyInto(all, at)
    at += chunk.size
  }
  return all
}
