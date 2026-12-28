package ee.schimke.composeai.rcplayer.editstream

/**
 * One message of an RC stream's session protocol (docs/design/RC_STREAM.md): [Downstream] from a
 * creator to a player, [Upstream] back. Each is one binary frame on whatever channel carries the
 * stream ([encode], [decode]); the protocol needs the channel to keep order and not to lose a
 * message silently, and recovers from everything else.
 *
 * Versions are named by [RcWireIndex.contentHash64]: `0` names no version.
 */
public sealed class RcStreamMessage {
  /** This message as one frame: a type byte, then its fields. */
  public fun encode(): ByteArray = RcStreamWriter().also { write(it) }.toByteArray()

  internal abstract fun write(out: RcStreamWriter)

  /** A message from the creator to a player. */
  public sealed class Downstream : RcStreamMessage()

  /** A message from a player to the creator. */
  public sealed class Upstream : RcStreamMessage()

  /**
   * A stream begins. [stream] is random per creator stream, so a creator that restarted is a new
   * stream and a player drops what it held from the old one. With [oneWay] the creator reads
   * nothing back, and a player recovers at the next keyframe.
   */
  public data class Start(
    val stream: Long,
    val oneWay: Boolean = false,
    val version: Int = PROTOCOL_VERSION,
  ) : Downstream() {
    override fun write(out: RcStreamWriter) {
      out.u8(START)
      out.varint(version.toLong())
      out.u64(stream)
      out.varint(if (oneWay) 1 else 0)
    }
  }

  /** The whole version [to]: valid whatever the player holds. */
  public class Document(public val seq: Long, public val to: Long, public val bytes: ByteArray) :
    Downstream() {
    override fun write(out: RcStreamWriter) {
      out.u8(DOCUMENT)
      out.varint(seq)
      out.u64(to)
      out.bytes(bytes)
    }

    override fun equals(other: Any?): Boolean =
      other is Document && seq == other.seq && to == other.to && bytes.contentEquals(other.bytes)

    override fun hashCode(): Int = (seq * 31 + to).hashCode() * 31 + bytes.contentHashCode()

    override fun toString(): String = "Document(seq=$seq, to=${hex(to)}, ${bytes.size} bytes)"
  }

  /**
   * The version [to] as [changeset] ([RcChangeset]) against the version [from]. A player holding
   * anything other than [from] does not apply it.
   */
  public class Changeset(
    public val seq: Long,
    public val from: Long,
    public val to: Long,
    public val changeset: ByteArray,
  ) : Downstream() {
    override fun write(out: RcStreamWriter) {
      out.u8(CHANGESET)
      out.varint(seq)
      out.u64(from)
      out.u64(to)
      out.bytes(changeset)
    }

    override fun equals(other: Any?): Boolean =
      other is Changeset &&
        seq == other.seq &&
        from == other.from &&
        to == other.to &&
        changeset.contentEquals(other.changeset)

    override fun hashCode(): Int =
      ((seq * 31 + from) * 31 + to).hashCode() * 31 + changeset.contentHashCode()

    override fun toString(): String =
      "Changeset(seq=$seq, from=${hex(from)}, to=${hex(to)}, ${changeset.size} bytes)"
  }

  /**
   * The stream is over for good: [END_DONE], [END_ERROR], [END_REPLACED] or [END_GONE]. A player
   * does not resume it: nothing it holds of the stream is named again, and a [Start] of the same
   * stream after this is a new one. A connection that closes without an `End` may be resumed.
   */
  public data class End(val reason: Int = END_DONE) : Downstream() {
    override fun write(out: RcStreamWriter) {
      out.u8(END)
      out.varint(reason.toLong())
    }
  }

  /**
   * Something for the player's half of the extension [id], which alone knows what [payload] says:
   * new data for its operations, say. It makes no version and has no sequence number, and a player
   * without the extension passes over it.
   */
  public class ToExtension(public val id: String, public val payload: ByteArray) : Downstream() {
    override fun write(out: RcStreamWriter) {
      out.u8(TO_EXTENSION)
      out.string(id)
      out.bytes(payload)
    }

    override fun equals(other: Any?): Boolean =
      other is ToExtension && id == other.id && payload.contentEquals(other.payload)

    override fun hashCode(): Int = id.hashCode() * 31 + payload.contentHashCode()

    override fun toString(): String = "ToExtension(id=$id, ${payload.size} bytes)"
  }

  /**
   * A player's first message on a stream, and its answer to every [Start]: what it can apply
   * ([features]: [FEATURE_REMAP]) and the version [held] from [stream] it still has, or 0.
   */
  public data class Hello(
    val stream: Long,
    val held: Long,
    val features: Int = FEATURE_REMAP,
    val version: Int = PROTOCOL_VERSION,
  ) : Upstream() {
    override fun write(out: RcStreamWriter) {
      out.u8(HELLO)
      out.varint(version.toLong())
      out.varint(features.toLong())
      out.u64(stream)
      out.u64(held)
    }
  }

  /**
   * The extensions whose operations the player reads: the newest version it knows of each, by id.
   * It is sent ahead of [Hello], so the first version sent is already one the player can read. A
   * player that says nothing reads none.
   */
  public data class Extensions(val versions: Map<String, Int>) : Upstream() {
    override fun write(out: RcStreamWriter) {
      out.u8(EXTENSIONS)
      out.varint(versions.size.toLong())
      for ((id, version) in versions) {
        out.string(id)
        out.varint(version.toLong())
      }
    }
  }

  /** What the player's half of the extension [id] tells the creator's; see [ToExtension]. */
  public class FromExtension(public val id: String, public val payload: ByteArray) : Upstream() {
    override fun write(out: RcStreamWriter) {
      out.u8(FROM_EXTENSION)
      out.string(id)
      out.bytes(payload)
    }

    override fun equals(other: Any?): Boolean =
      other is FromExtension && id == other.id && payload.contentEquals(other.payload)

    override fun hashCode(): Int = id.hashCode() * 31 + payload.contentHashCode()

    override fun toString(): String = "FromExtension(id=$id, ${payload.size} bytes)"
  }

  /** What the creator should render for; sent after [Hello] and whenever it changes. */
  public data class Display(
    val widthPx: Int,
    val heightPx: Int,
    val density: Float,
    val fontScale: Float = 1f,
    val dark: Boolean = false,
    val locale: String = "",
  ) : Upstream() {
    override fun write(out: RcStreamWriter) {
      out.u8(DISPLAY)
      out.varint(widthPx.toLong())
      out.varint(heightPx.toLong())
      out.f32(density)
      out.f32(fontScale)
      out.varint(if (dark) 1 else 0)
      out.string(locale)
    }
  }

  /** The player shows [version], which arrived as message [seq]. */
  public data class Ack(val seq: Long, val version: Long) : Upstream() {
    override fun write(out: RcStreamWriter) {
      out.u8(ACK)
      out.varint(seq)
      out.u64(version)
    }
  }

  /**
   * The player cannot continue from what it was sent, for [reason] ([RESYNC_UNKNOWN_FROM] …), and
   * now holds [held] (0 for nothing).
   */
  public data class Resync(val held: Long, val reason: Int) : Upstream() {
    override fun write(out: RcStreamWriter) {
      out.u8(RESYNC)
      out.u64(held)
      out.varint(reason.toLong())
    }
  }

  /** A player event for the creator: what a host action in the document reported. */
  public data class Event(val event: RcStreamEvent) : Upstream() {
    override fun write(out: RcStreamWriter) {
      out.u8(EVENT)
      event.write(out)
    }
  }

  public companion object {
    /** The protocol's version; a peer with a higher one may send what this one cannot read. */
    public const val PROTOCOL_VERSION: Int = 1

    /** [Hello.features]: the player rewrites id fields, so a changeset may move ids. */
    public const val FEATURE_REMAP: Int = 1

    /** [End.reason]: the document is finished; the last version sent is its final state. */
    public const val END_DONE: Int = 0
    /** [End.reason]: the creator failed. */
    public const val END_ERROR: Int = 1
    /** [End.reason]: another subscription replaced this one. */
    public const val END_REPLACED: Int = 2
    /**
     * [End.reason]: the document no longer exists: what the player shows of it is stale, and
     * reconnecting finds nothing.
     */
    public const val END_GONE: Int = 3

    /** [Resync.reason]: a changeset named a `from` the player does not hold. */
    public const val RESYNC_UNKNOWN_FROM: Int = 1
    /** [Resync.reason]: applying a changeset failed or made a version other than `to`. */
    public const val RESYNC_REPLAY_FAILED: Int = 2
    /** [Resync.reason]: a message is missing. */
    public const val RESYNC_GAP: Int = 3
    /** [Resync.reason]: a whole document could not be read, or was not `to`. */
    public const val RESYNC_DOCUMENT_REJECTED: Int = 4
    /** [Resync.reason]: the player lost what it held. */
    public const val RESYNC_LOST_STATE: Int = 5

    internal const val START = 0x01
    internal const val DOCUMENT = 0x02
    internal const val CHANGESET = 0x03
    internal const val END = 0x04
    internal const val TO_EXTENSION = 0x05
    internal const val HELLO = 0x41
    internal const val DISPLAY = 0x42
    internal const val ACK = 0x43
    internal const val RESYNC = 0x44
    internal const val EVENT = 0x45
    internal const val EXTENSIONS = 0x46
    internal const val FROM_EXTENSION = 0x47

    /**
     * The message in [frame], or null for a type this version does not know (which a peer ignores).
     * Throws [IllegalArgumentException] on a malformed frame. Nothing is allocated past the frame's
     * own size.
     */
    public fun decode(frame: ByteArray): RcStreamMessage? {
      val r = RcStreamReader(frame)
      return when (r.u8()) {
        START -> {
          val version = r.varint().toInt()
          val stream = r.u64()
          Start(stream, oneWay = (r.varint() and 1L) != 0L, version = version)
        }
        DOCUMENT -> Document(r.varint(), r.u64(), r.bytes())
        CHANGESET -> Changeset(r.varint(), r.u64(), r.u64(), r.bytes())
        END -> End(r.varint().toInt())
        HELLO -> {
          val version = r.varint().toInt()
          val features = r.varint().toInt()
          Hello(stream = r.u64(), held = r.u64(), features = features, version = version)
        }
        DISPLAY ->
          Display(
            r.varint().toInt(),
            r.varint().toInt(),
            r.f32(),
            r.f32(),
            (r.varint() and 1L) != 0L,
            r.string(),
          )
        ACK -> Ack(r.varint(), r.u64())
        RESYNC -> Resync(r.u64(), r.varint().toInt())
        EVENT -> RcStreamEvent.read(r)?.let(::Event)
        TO_EXTENSION -> ToExtension(r.string(), r.bytes())
        EXTENSIONS -> Extensions(List(r.count(2)) { r.string() to r.varint().toInt() }.toMap())
        FROM_EXTENSION -> FromExtension(r.string(), r.bytes())
        else -> null
      }
    }

    /** [decode] for a downstream frame: null for an upstream or unknown one. */
    public fun decodeDownstream(frame: ByteArray): Downstream? = decode(frame) as? Downstream

    /** [decode] for an upstream frame: null for a downstream or unknown one. */
    public fun decodeUpstream(frame: ByteArray): Upstream? = decode(frame) as? Upstream

    /**
     * [messages] in one body, each prefixed with its length as 4 bytes, big-endian: for a transport
     * that does not keep message boundaries, such as one HTTP response per long-poll.
     */
    public fun encodeFrames(messages: List<RcStreamMessage>): ByteArray {
      val frames = messages.map { it.encode() }
      val out = ByteArray(frames.sumOf { 4 + it.size })
      var at = 0
      for (frame in frames) {
        for (shift in intArrayOf(24, 16, 8, 0)) out[at++] = (frame.size ushr shift).toByte()
        frame.copyInto(out, at)
        at += frame.size
      }
      return out
    }

    /**
     * The messages [encodeFrames] wrote, skipping types this version does not know. Throws
     * [IllegalArgumentException] on a malformed body.
     */
    public fun decodeFrames(body: ByteArray): List<RcStreamMessage> {
      val messages = ArrayList<RcStreamMessage>()
      var at = 0
      while (at < body.size) {
        require(body.size - at >= 4) { "A frame's length is cut short" }
        var size = 0
        repeat(4) { size = (size shl 8) or (body[at++].toInt() and 0xff) }
        require(size >= 0 && body.size - at >= size) { "A frame is cut short" }
        decode(body.copyOfRange(at, at + size))?.let { messages += it }
        at += size
      }
      return messages
    }

    internal fun hex(version: Long): String = version.toULong().toString(16)
  }
}

/**
 * A player event carried upstream: the host actions a document reports (the CMP runtime's
 * `RcPlayerEvent`), in a form that needs no runtime.
 */
public sealed class RcStreamEvent {
  internal abstract fun write(out: RcStreamWriter)

  /** A host action by id. */
  public data class HostAction(val actionId: Int) : RcStreamEvent() {
    override fun write(out: RcStreamWriter) {
      out.varint(1)
      out.varint(actionId.toLong() and 0xffffffffL)
    }
  }

  /** A host action by id, with the metadata text the document attached to it. */
  public data class HostActionMetadata(val actionId: Int, val metadata: String) : RcStreamEvent() {
    override fun write(out: RcStreamWriter) {
      out.varint(2)
      out.varint(actionId.toLong() and 0xffffffffL)
      out.string(metadata)
    }
  }

  /** A named host action and its value. */
  public data class HostNamedAction(val name: String, val value: RcStreamValue) : RcStreamEvent() {
    override fun write(out: RcStreamWriter) {
      out.varint(3)
      out.string(name)
      value.write(out)
    }
  }

  internal companion object {
    fun read(r: RcStreamReader): RcStreamEvent? =
      when (r.varint().toInt()) {
        1 -> HostAction(r.varint().toInt())
        2 -> HostActionMetadata(r.varint().toInt(), r.string())
        3 -> HostNamedAction(r.string(), RcStreamValue.read(r))
        else -> null
      }
  }
}

/** A named host action's value. */
public sealed class RcStreamValue {
  internal abstract fun write(out: RcStreamWriter)

  public data object None : RcStreamValue() {
    override fun write(out: RcStreamWriter) = out.varint(0)
  }

  public data class FloatValue(val value: Float) : RcStreamValue() {
    override fun write(out: RcStreamWriter) {
      out.varint(1)
      out.f32(value)
    }
  }

  public data class IntegerValue(val value: Int) : RcStreamValue() {
    override fun write(out: RcStreamWriter) {
      out.varint(2)
      out.u32(value)
    }
  }

  public data class TextValue(val value: String) : RcStreamValue() {
    override fun write(out: RcStreamWriter) {
      out.varint(3)
      out.string(value)
    }
  }

  public class FloatListValue(public val values: FloatArray) : RcStreamValue() {
    override fun write(out: RcStreamWriter) {
      out.varint(4)
      out.varint(values.size.toLong())
      values.forEach(out::f32)
    }

    override fun equals(other: Any?): Boolean =
      other is FloatListValue && values.contentEquals(other.values)

    override fun hashCode(): Int = values.contentHashCode()

    override fun toString(): String = "FloatListValue(${values.contentToString()})"
  }

  internal companion object {
    fun read(r: RcStreamReader): RcStreamValue =
      when (val kind = r.varint().toInt()) {
        0 -> None
        1 -> FloatValue(r.f32())
        2 -> IntegerValue(r.u32())
        3 -> TextValue(r.string())
        4 -> {
          val count = r.count(4)
          FloatListValue(FloatArray(count) { r.f32() })
        }
        else -> throw IllegalArgumentException("Unknown value kind $kind")
      }
  }
}

internal class RcStreamWriter {
  private var array = ByteArray(32)
  private var size = 0

  fun u8(value: Int) {
    ensure(1)
    array[size++] = value.toByte()
  }

  fun varint(value: Long) {
    var v = value
    while (v and 0x7fL.inv() != 0L) {
      u8(((v and 0x7f) or 0x80).toInt())
      v = v ushr 7
    }
    u8(v.toInt())
  }

  fun u32(value: Int) {
    for (shift in 24 downTo 0 step 8) u8(value ushr shift)
  }

  fun u64(value: Long) {
    for (shift in 56 downTo 0 step 8) u8((value ushr shift).toInt())
  }

  fun f32(value: Float) = u32(value.toRawBits())

  fun bytes(value: ByteArray) {
    varint(value.size.toLong())
    ensure(value.size)
    value.copyInto(array, size)
    size += value.size
  }

  fun string(value: String) = bytes(value.encodeToByteArray())

  fun toByteArray(): ByteArray = array.copyOf(size)

  private fun ensure(extra: Int) {
    if (size + extra > array.size) array = array.copyOf(maxOf(size + extra, array.size * 2))
  }
}

internal class RcStreamReader(private val frame: ByteArray, start: Int = 0) {
  var position = start
    private set

  val remaining: Int
    get() = frame.size - position

  fun u8(): Int {
    require(position < frame.size) { "Truncated stream message" }
    return frame[position++].toInt() and 0xff
  }

  fun varint(): Long {
    var result = 0L
    var shift = 0
    while (true) {
      require(shift < 64) { "Varint too long" }
      val b = u8()
      result = result or ((b and 0x7f).toLong() shl shift)
      if (b and 0x80 == 0) return result
      shift += 7
    }
  }

  fun u32(): Int {
    var v = 0
    repeat(4) { v = (v shl 8) or u8() }
    return v
  }

  fun u64(): Long {
    var v = 0L
    repeat(8) { v = (v shl 8) or u8().toLong() }
    return v
  }

  fun f32(): Float = Float.fromBits(u32())

  /** A count of items of at least [itemBytes] each, bounded by what is left of the frame. */
  fun count(itemBytes: Int): Int {
    val n = varint()
    // Divided, not multiplied: a count near the varint's limit would overflow the product and pass.
    require(n >= 0 && n <= (frame.size - position) / itemBytes) { "Count $n past the message" }
    return n.toInt()
  }

  fun bytes(): ByteArray {
    val n = count(1)
    return frame.copyOfRange(position, position + n).also { position += n }
  }

  fun string(): String = bytes().decodeToString()
}
