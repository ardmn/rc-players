package ee.schimke.composeai.rcplayer.editstream

import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcSkip
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireIdField
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import ee.schimke.composeai.rcplayer.protocol.RcWireScanSink

/**
 * A document's bytes with its top-level operations found: each operation's byte span, where its id
 * fields are, and (on demand) the operation decoded. It is what both ends of a stream hold between
 * versions. [RcWireIndex.of] scans a whole document once; an [RcSlotTable] makes the next one's
 * index from this one ([RcSlotTable.index]), scanning only the bytes a changeset wrote and reusing
 * every unchanged operation's span, id fields and decoded form.
 *
 * Operation 0 is the header. A `Skip` is an operation of its own whose span covers what it skipped,
 * so the spans tile [bytes] exactly.
 */
public class RcWireIndex
internal constructor(
  /** The document. Not copied: neither side may change it. */
  public val bytes: ByteArray,
  /** How many top-level operations the document has, its header included. */
  public val operationCount: Int,
  /** Operation `i`'s span is `starts[i] until starts[i + 1]`; at least `operationCount + 1`. */
  internal val starts: IntArray,
  /** Operation `i`'s id fields are `idFields[idStarts[i] until idStarts[i + 1]]`. */
  internal val idStarts: IntArray,
  /** An id field: its offset from its operation's start, and its kind in the top byte. */
  internal val idFields: IntArray,
  /** Decoded operations, null until [operation] decodes one. */
  private val decoded: Array<RcOperation?>,
  /** Id-insensitive hashes ([shapeHash]), carried from the previous index where known. */
  private var shapes: LongArray?,
  /** [contentHash] of [bytes], when already known. */
  private var hash: Int?,
  /**
   * The limits the document was scanned under, kept for what comes after: operations decoded later
   * and the operations a changeset inserts or rewrites are held to the same ones.
   */
  internal val limits: RcWireLimits,
  /** The vendors' operations the document was scanned with; every version made from it has them. */
  @ExperimentalRcWireExtension public val extensions: RcWireExtensions = RcWireExtensions.None,
) {
  /** The first byte of operation [index]: its opcode. */
  public fun start(index: Int): Int = starts[index]

  /** One past the last byte of operation [index]. */
  public fun end(index: Int): Int = starts[index + 1]

  /**
   * Operation [index]'s opcode: its first byte, or for a vendor's operation the 32-bit opcode after
   * that ([RcExtendedOpcode]).
   */
  public fun opcode(index: Int): Int {
    val first = byte(starts[index])
    if (first != RcExtendedOpcode.ESCAPE) return first
    return word(starts[index] + 1)
  }

  /** The first byte of operation [index]'s payload, past its opcode. */
  internal fun payload(index: Int): Int =
    starts[index] + if (byte(starts[index]) == RcExtendedOpcode.ESCAPE) 5 else 1

  private fun byte(at: Int): Int = bytes[at].toInt() and 0xff

  internal fun word(at: Int): Int =
    (byte(at) shl 24) or (byte(at + 1) shl 16) or (byte(at + 2) shl 8) or byte(at + 3)

  /** How many id fields operation [index] has. */
  public fun idFieldCount(index: Int): Int = idStarts[index + 1] - idStarts[index]

  /** The absolute byte offset of operation [index]'s id field [field]. */
  public fun idFieldOffset(index: Int, field: Int): Int =
    starts[index] + (idFields[idStarts[index] + field] and OFFSET_MASK)

  /** The [RcWireIdField] kind of operation [index]'s id field [field]. */
  public fun idFieldKind(index: Int, field: Int): Int =
    idFields[idStarts[index] + field] ushr KIND_SHIFT

  /** The id operation [index]'s id field [field] holds. */
  public fun idFieldValue(index: Int, field: Int): Int =
    RcWireIdField.read(bytes, idFieldOffset(index, field), idFieldKind(index, field))

  /**
   * Operation [index], decoded. Decoded once and kept; an index made by [RcSlotTable.index] hands
   * back the previous index's instance for every operation whose bytes a changeset left as they
   * were, so a player can tell what changed by identity.
   */
  public fun operation(index: Int): RcOperation {
    decoded[index]?.let {
      return it
    }
    var result: RcOperation? = null
    RcDocumentCodec.scan(
      bytes,
      object : RcWireScanSink {
        override fun idField(offset: Int, kind: Int) = Unit

        override fun operation(start: Int, end: Int, operation: RcOperation) {
          if (result == null) result = operation
        }
      },
      extensions,
      start = starts[index],
      end = starts[index + 1],
      limits = limits,
    )
    return checkNotNull(result).also { decoded[index] = it }
  }

  /** Whether operation [index] is decoded already, so [operation] costs nothing. */
  public fun isDecoded(index: Int): Boolean = decoded[index] != null

  private var cachedDocument: RcDocument? = null

  /**
   * The document [RcDocumentCodec.decode] would decode from [bytes]: the header, then every
   * operation but a `Skip`. Built from [operation], so only operations not decoded yet are.
   */
  public fun document(): RcDocument =
    cachedDocument
      ?: run {
        val header = operation(0) as? RcHeader ?: error("Document must start with Header")
        val operations = ArrayList<RcOperation>(operationCount - 1)
        for (i in 1 until operationCount) {
          val operation = operation(i)
          if (operation !is RcSkip) operations += operation
        }
        RcDocument(header, operations).also { cachedDocument = it }
      }

  /**
   * A 64-bit hash of operation [index]'s bytes with its id fields' id bits cleared: equal for two
   * operations that differ only in which ids they name, which is what a renumbering changes.
   */
  public fun shapeHash(index: Int): Long {
    val all = shapes ?: LongArray(operationCount) { UNKNOWN_SHAPE }.also { shapes = it }
    val known = all[index]
    if (known != UNKNOWN_SHAPE) return known
    return computeShape(index).also { all[index] = it }
  }

  private fun computeShape(index: Int): Long {
    val start = starts[index]
    val end = starts[index + 1]
    var field = idStarts[index]
    val fieldEnd = idStarts[index + 1]
    val h =
      if (field == fieldEnd) {
        hash64(bytes, start, end)
      } else {
        val masked = bytes.copyOfRange(start, end)
        while (field < fieldEnd) {
          val entry = idFields[field++]
          val at = entry and OFFSET_MASK
          val kind = entry ushr KIND_SHIFT
          // Only a document id can be renumbered; a system id, an operator or a path verb cannot.
          val id = RcWireIdField.read(masked, at, kind)
          if (id >= RcIdRemap.FIRST_ID && id < RcIdRemap.FIRST_OPERATOR) {
            RcWireIdField.write(masked, at, kind, 0)
          }
        }
        hash64(masked, 0, masked.size)
      }
    // Never the sentinel: a real hash that happens to equal it is moved off it.
    return if (h == UNKNOWN_SHAPE) h + 1 else h
  }

  /**
   * [hash64] of the whole document: what a stream names a version by (`from`, `to`, `held`; see
   * docs/design/RC_STREAM.md). [contentHash] is its two halves xored.
   */
  public val contentHash64: Long
    get() = hash64Cache ?: hash64(bytes, 0, bytes.size).also { hash64Cache = it }

  /** [contentHash64], once worked out: here, or by whoever made the bytes ([RcSlotTable]). */
  internal var hash64Cache: Long? = null

  /** [contentHash] of [bytes]; what a changeset names the document it makes by. */
  public val contentHash: Int
    get() = hash ?: contentHash(bytes, 0, bytes.size).also { hash = it }

  public companion object {
    /** Scans [bytes], a whole document, once. */
    public fun of(bytes: ByteArray, limits: RcWireLimits = RcWireLimits()): RcWireIndex =
      of(bytes, RcWireExtensions.None, limits)

    /**
     * As [of], for a document that may use the operations of [extensions]. The two ends of a stream
     * need the same ones: an operation only one of them can read is one the other skips (`RcSkip`)
     * or refuses, and they then disagree on what a changeset counts.
     */
    @ExperimentalRcWireExtension
    public fun of(
      bytes: ByteArray,
      extensions: RcWireExtensions,
      limits: RcWireLimits = RcWireLimits(),
    ): RcWireIndex {
      val builder = Builder(bytes, expectedOperations = bytes.size / 16 + 8, limits, extensions)
      builder.scan(0, bytes.size)
      return builder.build(hash = null)
    }

    /**
     * The 32-bit hash a changeset names a document by: [hash64] of `bytes[from until to]`, its two
     * halves xored.
     */
    public fun contentHash(bytes: ByteArray, from: Int, to: Int): Int =
      hash64(bytes, from, to).let { (it xor (it ushr 32)).toInt() }

    /**
     * FNV-1a's step over big-endian 32-bit words rather than bytes (then the 0–3 bytes left, one by
     * one) and a final mix: a quarter of the dependent multiplies, which is what bounds a byte-wise
     * hash of a whole document.
     */
    public fun hash64(bytes: ByteArray, from: Int, to: Int): Long {
      var h = FNV64_OFFSET xor (to - from).toLong()
      var i = from
      val words = to - 3
      while (i < words) {
        val word =
          ((bytes[i].toInt() and 0xff) shl 24) or
            ((bytes[i + 1].toInt() and 0xff) shl 16) or
            ((bytes[i + 2].toInt() and 0xff) shl 8) or
            (bytes[i + 3].toInt() and 0xff)
        h = (h xor (word.toLong() and 0xffffffffL)) * FNV64_PRIME
        i += 4
      }
      while (i < to) h = (h xor (bytes[i++].toLong() and 0xff)) * FNV64_PRIME
      // A 64-bit finalizer (MurmurHash3's fmix64), so every input bit reaches both halves.
      h = (h xor (h ushr 33)) * -0xae502812aa7333L
      h = (h xor (h ushr 33)) * -0x3b314601e57a13adL
      return h xor (h ushr 33)
    }

    internal const val OFFSET_MASK: Int = 0x00ffffff
    internal const val KIND_SHIFT: Int = 24
    internal const val UNKNOWN_SHAPE: Long = 0L
    private const val FNV64_OFFSET: Long = -0x340d631b7bdddcdbL
    private const val FNV64_PRIME: Long = 0x100000001b3L
  }

  /** Appends operations, copied from another index or scanned from new bytes, into a new index. */
  internal class Builder(
    val bytes: ByteArray,
    expectedOperations: Int,
    /**
     * What every scanned run is held to; its [RcWireLimits.maxOperations] counts the whole index,
     * copied and scanned runs together, as a document decoded in one piece is counted, however many
     * runs a changeset makes it from.
     */
    private val limits: RcWireLimits = RcWireLimits(),
    private val extensions: RcWireExtensions = RcWireExtensions.None,
  ) {
    private val maxOperations: Int = limits.maxOperations

    private var starts = IntArray(expectedOperations + 1)
    private var idStarts = IntArray(expectedOperations + 1)
    private var idFields = IntArray(expectedOperations * 2 + 8)
    private var decoded = arrayOfNulls<RcOperation>(expectedOperations)
    private var shapes = LongArray(expectedOperations)
    private var count = 0

    /** How many operations it has so far. */
    val size: Int
      get() = count

    private var fieldCount = 0
    private var anyShape = false

    private fun ensureOperations(extra: Int) {
      val need = count + extra
      require(need <= maxOperations) { "More than $maxOperations operations" }
      if (need + 1 > starts.size) {
        val size = minOf(maxOf(need + 1, starts.size * 2), maxOperations + 1)
        starts = starts.copyOf(size)
        idStarts = idStarts.copyOf(size)
        decoded = decoded.copyOf(size)
        shapes = shapes.copyOf(size)
      }
    }

    private fun ensureFields(extra: Int) {
      if (fieldCount + extra > idFields.size) {
        idFields = idFields.copyOf(maxOf(fieldCount + extra, idFields.size * 2))
      }
    }

    /**
     * Copies operation [index] of [from], now at [at] in [bytes]: its span and id fields, and its
     * decoded form and shape unless [changed] says its bytes differ (its shape never does: only its
     * ids can).
     */
    /**
     * Copies operations [first] until `first + n` of [from], now starting at [at] in [bytes]: their
     * spans, id fields, decoded forms and shapes, in bulk. The caller clears [decoded] for any
     * whose ids it moved ([forget]).
     */
    fun copyRun(from: RcWireIndex, first: Int, n: Int, at: Int) {
      ensureOperations(n)
      val firstField = from.idStarts[first]
      val fields = from.idStarts[first + n] - firstField
      ensureFields(fields)
      from.idFields.copyInto(idFields, fieldCount, firstField, firstField + fields)
      val shift = at - from.starts[first]
      val fieldShift = fieldCount - firstField
      for (k in 0 until n) {
        starts[count + k] = from.starts[first + k] + shift
        idStarts[count + k + 1] = from.idStarts[first + k + 1] + fieldShift
      }
      from.decoded.copyInto(decoded, count, first, first + n)
      val fromShapes = from.shapes
      if (fromShapes != null) {
        fromShapes.copyInto(shapes, count, first, first + n)
        anyShape = true
      } else {
        shapes.fill(UNKNOWN_SHAPE, count, count + n)
      }
      fieldCount += fields
      count += n
    }

    /** Forgets the decoded form of the operation [back] places before the last appended. */
    fun forget(back: Int) {
      decoded[count - 1 - back] = null
    }

    /** Scans `bytes[from until to]`, whole operations, appending each. */
    fun scan(from: Int, to: Int) {
      var opStart = from
      RcDocumentCodec.scan(
        bytes,
        object : RcWireScanSink {
          // Fields arrive before their operation, whose start is the previous one's end.
          override fun idField(offset: Int, kind: Int) {
            ensureFields(1)
            idFields[fieldCount++] = (offset - opStart) or (kind shl KIND_SHIFT)
          }

          override fun operation(start: Int, end: Int, operation: RcOperation) {
            ensureOperations(1)
            starts[count] = start
            decoded[count] = operation
            shapes[count] = UNKNOWN_SHAPE
            count++
            idStarts[count] = fieldCount
            opStart = end
          }
        },
        extensions,
        start = from,
        end = to,
        limits = limits,
      )
    }

    // Invariant: `idStarts[count]` is where the next operation's id fields start.
    fun build(hash: Int?): RcWireIndex {
      ensureOperations(0)
      starts[count] = bytes.size
      // The arrays are handed over as they are, longer than needed: copying them would cost as
      // much again as building them.
      return RcWireIndex(
        bytes,
        count,
        starts,
        idStarts,
        idFields,
        decoded,
        if (anyShape) shapes else null,
        hash,
        limits,
        extensions,
      )
    }
  }
}
