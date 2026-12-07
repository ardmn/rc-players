package ee.schimke.composeai.rcplayer.editstream

import ee.schimke.composeai.rcplayer.protocol.RcWireIdField

/**
 * The edit list's wire encoding: how to make the next version of a document from the previous one.
 * See docs/design/RC_EDIT_STREAM.md for the reasoning; in short:
 * ```
 * edits    := WHOLE document-bytes
 *           | EDITS varint(previous operation count) u32(next contentHash) varint(next length)
 *                   varint(steps) { varint(start - previous start) zigzag(delta) }
 *                   { instruction }
 * instruction := varint(n << 3 | op) operands
 *   COPY n         the previous document's next n operations, as they are
 *   COPY_REMAPPED n  the same, with every id field moved by the steps
 *   SKIP n         drop the previous document's next n operations
 *   INSERT n       n literal bytes: whole operations
 *   PATCH flags    one previous operation (ids moved when flags & 1), keeping varint(prefix) bytes
 *                  of its start and varint(suffix) of its end, with varint(length) literal bytes
 *                  between them
 * ```
 *
 * The edits name the next document by its 32-bit [RcWireIndex.contentHash], so a replay onto the
 * wrong previous document fails rather than producing a different one. Replay is byte-exact: what
 * [applyEdits] makes is the next document's bytes, not a re-encoding of them.
 */
public object RcEdits {
  /** The edits are the whole next document. */
  public const val WHOLE: Int = 0

  /** The edits are instructions against the previous document. */
  public const val EDITS: Int = 1

  internal const val COPY: Int = 0
  internal const val COPY_REMAPPED: Int = 1
  internal const val SKIP: Int = 2
  internal const val INSERT: Int = 3
  internal const val PATCH: Int = 4

  internal const val PATCH_REMAPPED: Int = 1

  /** An edit list that is the whole of [next]: one byte more than [next]. */
  public fun whole(next: ByteArray): ByteArray =
    ByteArray(next.size + 1).also {
      it[0] = WHOLE.toByte()
      next.copyInto(it, 1)
    }

  /** Whether [edits] carry the whole next document rather than edits to the previous one. */
  public fun isWhole(edits: ByteArray): Boolean = edits[0].toInt() == WHOLE

  /** The next document's bytes: [edits] applied to [previous], which is scanned to apply them. */
  public fun apply(previous: ByteArray, edits: ByteArray): ByteArray =
    if (isWhole(edits)) edits.copyOfRange(1, edits.size)
    else RcWireIndex.of(previous).applyEdits(edits).bytes

  /** What [edits] does, counted, for logs and measurements. */
  public fun summarize(edits: ByteArray): RcEditSummary {
    if (isWhole(edits)) return RcEditSummary(whole = true, insertedBytes = edits.size - 1)
    val r = RcEditReader(edits, 1)
    r.varint()
    r.int32()
    val nextLength = r.varint()
    val steps = r.varint()
    repeat(steps) {
      r.varint()
      r.varint()
    }
    var copied = 0
    var remapped = 0
    var skipped = 0
    var inserted = 0
    var patched = 0
    var patchBytes = 0
    var instructions = 0
    while (r.position < edits.size) {
      instructions++
      val head = r.varint()
      val n = head ushr 3
      when (head and 7) {
        COPY -> copied += n
        COPY_REMAPPED -> remapped += n
        SKIP -> skipped += n
        INSERT -> {
          inserted += n
          r.position += n
        }
        PATCH -> {
          patched++
          r.varint()
          r.varint()
          val length = r.varint()
          patchBytes += length
          r.position += length
        }
        else -> error("Unknown edit instruction ${head and 7}")
      }
    }
    return RcEditSummary(
      whole = false,
      nextLength = nextLength,
      remapSteps = steps,
      instructions = instructions,
      copiedOperations = copied,
      remappedOperations = remapped,
      skippedOperations = skipped,
      insertedBytes = inserted,
      patchedOperations = patched,
      patchBytes = patchBytes,
    )
  }
}

/** What an edit list does, from [RcEdits.summarize]. */
public data class RcEditSummary(
  val whole: Boolean,
  val nextLength: Int = 0,
  val remapSteps: Int = 0,
  val instructions: Int = 0,
  val copiedOperations: Int = 0,
  val remappedOperations: Int = 0,
  val skippedOperations: Int = 0,
  val insertedBytes: Int = 0,
  val patchedOperations: Int = 0,
  val patchBytes: Int = 0,
)

/**
 * The next document's index: these edits applied to this one's document.
 *
 * Costs a copy of the next document's bytes, a pass over the id fields of the operations the edits
 * copy with their ids moved, and a scan of the bytes they insert or patch. Nothing else is decoded:
 * every copied operation keeps its decoded form (unless its ids moved), its id fields and its
 * shape. With [verify], the result's [RcWireIndex.contentHash] is checked against the one the edits
 * name, which catches edits replayed onto a different previous document.
 */
public fun RcWireIndex.applyEdits(edits: ByteArray, verify: Boolean = true): RcWireIndex {
  require(edits.isNotEmpty()) { "Empty edit list" }
  if (RcEdits.isWhole(edits)) return RcWireIndex.of(edits.copyOfRange(1, edits.size), limits)
  val r = RcEditReader(edits, 0)
  val kind = r.u8()
  require(kind == RcEdits.EDITS) { "Unknown edit list kind $kind" }
  val previousCount = r.varint()
  require(previousCount == operationCount) {
    "Edits are for a document of $previousCount operations, not $operationCount"
  }
  val nextHash = r.int32()
  val nextLength = r.varint()
  // Read off the packet: bounded as a decoded document is, before it sizes an allocation.
  require(nextLength in 0..limits.maxDocumentBytes) {
    "Edits name a document of $nextLength bytes"
  }
  val remap = r.remap()
  val out = ByteArray(nextLength)
  val builder = RcWireIndex.Builder(out, operationCount + 8, limits)
  var position = 0
  var cursor = 0
  while (r.position < edits.size) {
    val head = r.varint()
    val n = head ushr 3
    when (head and 7) {
      RcEdits.COPY,
      RcEdits.COPY_REMAPPED -> {
        require(cursor + n <= operationCount) { "Copy past the previous document's end" }
        val from = start(cursor)
        val to = end(cursor + n - 1)
        bytes.copyInto(out, position, from, to)
        builder.copyRun(this, cursor, n, position)
        if (head and 7 == RcEdits.COPY_REMAPPED && !remap.isIdentity) {
          for (k in cursor until cursor + n) {
            val at = position + (start(k) - from)
            var changed = false
            for (f in idStarts[k] until idStarts[k + 1]) {
              val entry = idFields[f]
              val offset = at + (entry and RcWireIndex.OFFSET_MASK)
              val fieldKind = entry ushr RcWireIndex.KIND_SHIFT
              val id = RcWireIdField.read(out, offset, fieldKind)
              val moved = remap.map(id)
              if (moved != id) {
                RcWireIdField.write(out, offset, fieldKind, moved)
                changed = true
              }
            }
            if (changed) builder.forget(cursor + n - 1 - k)
          }
        }
        position += to - from
        cursor += n
      }
      RcEdits.SKIP -> {
        require(cursor + n <= operationCount) { "Skip past the previous document's end" }
        cursor += n
      }
      RcEdits.INSERT -> {
        require(n <= r.remaining() && position + n <= nextLength) { "Insert past the edits' end" }
        edits.copyInto(out, position, r.position, r.position + n)
        r.position += n
        builder.scan(position, position + n)
        position += n
      }
      RcEdits.PATCH -> {
        require(cursor < operationCount) { "Patch past the previous document's end" }
        val prefix = r.varint()
        val suffix = r.varint()
        val length = r.varint()
        require(prefix >= 0 && suffix >= 0 && length in 0..r.remaining()) { "Malformed patch" }
        val base = operationBytes(cursor, if (n and RcEdits.PATCH_REMAPPED != 0) remap else null)
        require(prefix + suffix <= base.size) { "Patch keeps more than the operation has" }
        require(position + prefix + length + suffix <= nextLength) {
          "Patch past the next document's end"
        }
        base.copyInto(out, position, 0, prefix)
        edits.copyInto(out, position + prefix, r.position, r.position + length)
        base.copyInto(out, position + prefix + length, base.size - suffix, base.size)
        r.position += length
        val written = prefix + length + suffix
        builder.scan(position, position + written)
        position += written
        cursor++
      }
      else -> error("Unknown edit instruction ${head and 7}")
    }
  }
  require(position == nextLength) { "Edits wrote $position bytes, not $nextLength" }
  val next = builder.build(hash = if (verify) null else nextHash)
  if (verify) {
    check(next.contentHash == nextHash) {
      "Edits made a different document than they name: replayed onto the wrong previous one?"
    }
  }
  return next
}

/** A copy of operation [index]'s bytes, with its id fields moved by [remap] when there is one. */
public fun RcWireIndex.operationBytes(index: Int, remap: RcIdRemap? = null): ByteArray {
  val from = start(index)
  val copy = bytes.copyOfRange(from, end(index))
  if (remap == null || remap.isIdentity) return copy
  for (f in idStarts[index] until idStarts[index + 1]) {
    val entry = idFields[f]
    val offset = entry and RcWireIndex.OFFSET_MASK
    val kind = entry ushr RcWireIndex.KIND_SHIFT
    val id = RcWireIdField.read(copy, offset, kind)
    val moved = remap.map(id)
    if (moved != id) RcWireIdField.write(copy, offset, kind, moved)
  }
  return copy
}

internal class RcEditReader(private val bytes: ByteArray, var position: Int) {
  fun u8(): Int = bytes[position++].toInt() and 0xff

  fun varint(): Int {
    var result = 0
    var shift = 0
    while (true) {
      require(shift < 35) { "Malformed varint" }
      val b = u8()
      result = result or ((b and 0x7f) shl shift)
      if (b and 0x80 == 0) return result
      shift += 7
    }
  }

  fun zigzag(): Int = varint().let { (it ushr 1) xor -(it and 1) }

  fun int32(): Int = (u8() shl 24) or (u8() shl 16) or (u8() shl 8) or u8()

  /** Bytes left to read: what any length read off the packet must fit in before it sizes a copy. */
  fun remaining(): Int = bytes.size - position

  fun remap(): RcIdRemap {
    val steps = varint()
    if (steps == 0) return RcIdRemap.Identity
    // Each step is two varints, so at least two bytes: a count past that is malformed, and is
    // refused before it sizes an allocation.
    require(steps in 1..remaining() / 2) { "Edits name $steps remap steps in ${remaining()} bytes" }
    val starts = IntArray(steps)
    val deltas = IntArray(steps)
    var start = 0
    for (i in 0 until steps) {
      start += varint()
      starts[i] = start
      deltas[i] = zigzag()
    }
    return RcIdRemap(starts, deltas)
  }
}

/**
 * Writes an edit list: [RcEdits]' encoding, with consecutive instructions of one kind merged. The
 * derivation in `rc-player-edit` drives it; a host with its own idea of what changed can too.
 */
public class RcEditListWriter(
  previousOperationCount: Int,
  nextContentHash: Int,
  nextLength: Int,
  private val remap: RcIdRemap,
) {
  private val out = RcByteBuffer(64)
  private var pendingOp = -1
  private var pendingCount = 0
  private val pendingInsert = RcByteBuffer(0)

  init {
    out.u8(RcEdits.EDITS)
    out.varint(previousOperationCount)
    out.int32(nextContentHash)
    out.varint(nextLength)
    out.varint(remap.size)
    var previous = 0
    for (i in 0 until remap.size) {
      out.varint(remap.starts[i] - previous)
      out.zigzag(remap.deltas[i])
      previous = remap.starts[i]
    }
  }

  /** Copies the previous document's next [count] operations as they are. */
  public fun copy(count: Int): Unit = run(RcEdits.COPY, count)

  /** Copies the previous document's next [count] operations with their ids moved. */
  public fun copyRemapped(count: Int): Unit = run(RcEdits.COPY_REMAPPED, count)

  /** Drops the previous document's next [count] operations. */
  public fun skip(count: Int): Unit = run(RcEdits.SKIP, count)

  /** Writes `bytes[from until to]`, whole operations, as they are. */
  public fun insert(bytes: ByteArray, from: Int, to: Int) {
    if (from == to) return
    if (pendingOp != RcEdits.INSERT) flush()
    pendingOp = RcEdits.INSERT
    pendingInsert.bytes(bytes, from, to)
  }

  /**
   * Replaces the previous document's next operation by its first [prefix] and last [suffix] bytes
   * (ids moved first when [remapped]) with `bytes[from until to]` between them.
   */
  public fun patch(
    remapped: Boolean,
    prefix: Int,
    suffix: Int,
    bytes: ByteArray,
    from: Int,
    to: Int,
  ) {
    flush()
    out.varint((if (remapped) RcEdits.PATCH_REMAPPED else 0) shl 3 or RcEdits.PATCH)
    out.varint(prefix)
    out.varint(suffix)
    out.varint(to - from)
    out.bytes(bytes, from, to)
  }

  /** The edit list. */
  public fun toByteArray(): ByteArray {
    flush()
    return out.toByteArray()
  }

  /** The edit list's size so far, pending instructions included approximately. */
  public val size: Int
    get() = out.size + pendingInsert.size + 4

  private fun run(op: Int, count: Int) {
    if (count == 0) return
    if (pendingOp != op) {
      flush()
      pendingOp = op
    }
    pendingCount += count
  }

  private fun flush() {
    when (pendingOp) {
      -1 -> return
      RcEdits.INSERT -> {
        out.varint(pendingInsert.size shl 3 or RcEdits.INSERT)
        out.bytes(pendingInsert.array, 0, pendingInsert.size)
        pendingInsert.clear()
      }
      else -> out.varint(pendingCount shl 3 or pendingOp)
    }
    pendingOp = -1
    pendingCount = 0
  }

  public companion object {
    /**
     * The bytes a varint holding [value] takes: how a caller weighs one encoding against another.
     */
    public fun varintSize(value: Int): Int {
      var v = value ushr 7
      var n = 1
      while (v != 0) {
        v = v ushr 7
        n++
      }
      return n
    }
  }
}

internal class RcByteBuffer(capacity: Int) {
  var array = ByteArray(capacity.coerceAtLeast(16))
  var size = 0
    private set

  private fun ensure(extra: Int) {
    if (size + extra > array.size) array = array.copyOf(maxOf(size + extra, array.size * 2))
  }

  fun u8(value: Int) {
    ensure(1)
    array[size++] = value.toByte()
  }

  fun varint(value: Int) {
    var v = value
    while (v and 0x7f.inv() != 0) {
      u8((v and 0x7f) or 0x80)
      v = v ushr 7
    }
    u8(v)
  }

  fun zigzag(value: Int) = varint((value shl 1) xor (value shr 31))

  fun int32(value: Int) {
    u8(value ushr 24)
    u8(value ushr 16)
    u8(value ushr 8)
    u8(value)
  }

  fun bytes(source: ByteArray, from: Int, to: Int) {
    ensure(to - from)
    source.copyInto(array, size, from, to)
    size += to - from
  }

  fun clear() {
    size = 0
  }

  fun toByteArray(): ByteArray = array.copyOf(size)
}
