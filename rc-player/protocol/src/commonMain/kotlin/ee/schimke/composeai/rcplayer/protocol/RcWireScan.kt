package ee.schimke.composeai.rcplayer.protocol

/**
 * Where an id sits in the word that holds it, as [RcWireScanSink.idField] reports it: the id is
 * `(word ushr shift(kind)) and mask(kind)` of the big-endian 32-bit word at the reported offset,
 * and the word's other bits are not the id's. Everything that names an id on the wire is one of
 * these: a plain id ([FULL]), a NaN-boxed float ([LOW22]), a path's id beside its winding
 * ([LOW24]), a colour expression's alpha id in its mode word ([HIGH16]), and a bitmap-font draw's
 * id beside its spacing flag ([LOW31], [LOW16]). A long-encoded id is reported as its low word,
 * [FULL].
 */
public object RcWireIdField {
  public const val FULL: Int = 0
  public const val LOW22: Int = 1
  public const val LOW24: Int = 2
  public const val HIGH16: Int = 3
  public const val LOW31: Int = 4
  public const val LOW16: Int = 5

  private val SHIFTS = intArrayOf(0, 0, 0, 16, 0, 0)
  private val MASKS = intArrayOf(-1, 0x3fffff, 0xffffff, 0xffff, 0x7fffffff, 0xffff)

  /** The id a field of [kind] holds in [bytes] at [offset]. */
  public fun read(bytes: ByteArray, offset: Int, kind: Int): Int =
    (word(bytes, offset) ushr SHIFTS[kind]) and MASKS[kind]

  /** Writes [id] into the field of [kind] in [bytes] at [offset], keeping the word's other bits. */
  public fun write(bytes: ByteArray, offset: Int, kind: Int, id: Int) {
    val shift = SHIFTS[kind]
    val mask = MASKS[kind] shl shift
    val word = (word(bytes, offset) and mask.inv()) or ((id shl shift) and mask)
    bytes[offset] = (word ushr 24).toByte()
    bytes[offset + 1] = (word ushr 16).toByte()
    bytes[offset + 2] = (word ushr 8).toByte()
    bytes[offset + 3] = word.toByte()
  }

  /** The bits of the word an id of [kind] occupies: what an id-insensitive comparison masks. */
  public fun mask(kind: Int): Int = MASKS[kind] shl SHIFTS[kind]

  private fun word(bytes: ByteArray, offset: Int): Int =
    ((bytes[offset].toInt() and 0xff) shl 24) or
      ((bytes[offset + 1].toInt() and 0xff) shl 16) or
      ((bytes[offset + 2].toInt() and 0xff) shl 8) or
      (bytes[offset + 3].toInt() and 0xff)
}

/**
 * What [RcDocumentCodec.scan] reports: each top-level operation's byte span, and before it the id
 * fields read inside that span. Offsets are into the scanned array.
 */
public interface RcWireScanSink {
  /** An id field of [kind] ([RcWireIdField]) in the 32-bit word at [offset]. */
  public fun idField(offset: Int, kind: Int)

  /**
   * One operation, bytes [start] until [end], decoded as [operation]. A `Skip` is reported as an
   * [RcSkip] whose span includes any bytes it skipped, so the spans tile the scanned range.
   */
  public fun operation(start: Int, end: Int, operation: RcOperation)
}
