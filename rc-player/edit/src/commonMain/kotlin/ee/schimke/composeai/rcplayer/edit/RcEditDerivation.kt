package ee.schimke.composeai.rcplayer.edit

import ee.schimke.composeai.rcplayer.editstream.RcEditListWriter
import ee.schimke.composeai.rcplayer.editstream.RcEdits
import ee.schimke.composeai.rcplayer.editstream.RcIdRemap
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.editstream.applyEdits
import ee.schimke.composeai.rcplayer.editstream.operationBytes

/**
 * The edits that make [next] from this document, in `rc-player-edit-stream`'s encoding ([RcEdits]):
 * what a host streams instead of [next] when the player already has this document. [applyEdits]
 * replays them, byte for byte.
 *
 * Operations are matched by their shape ([RcWireIndex.shapeHash], their bytes with ids blanked), so
 * a renumbering does not hide a match: the ids the matched operations name give the id remap, and
 * an operation that differs only by that remap is copied, not sent. An operation that changed is
 * sent as a patch of the one it replaced (a clock's text, a translation's floats) when that is
 * smaller than the operation. The result is never more than one byte larger than [next]: when the
 * edits would be, they are [next] itself ([RcEdits.whole]).
 *
 * Every decision compares bytes, so the replay is exact whatever the matching found: a wrong match
 * costs bytes, never correctness.
 */
public fun RcWireIndex.editsTo(next: RcWireIndex, maxEditDistance: Int = 2_000): ByteArray =
  RcEditDerivation(this, next, maxEditDistance).derive()

/** [RcWireIndex.editsTo], for two documents' bytes. */
public fun rcEdits(previous: ByteArray, next: ByteArray): ByteArray =
  RcWireIndex.of(previous).editsTo(RcWireIndex.of(next))

/**
 * A sender's end of an edit stream: each [encode] returns what to send for the next document, the
 * whole document first and edits from then on, and keeps that document's index for the next call,
 * so each frame scans only its own bytes.
 */
public class RcEditEncoder(private val maxEditDistance: Int = 2_000) {
  /** The last document encoded, which the next edits are against; null before the first. */
  public var previous: RcWireIndex? = null
    private set

  /** What to send for [next]: whole on the first call or after [reset], edits after that. */
  public fun encode(next: ByteArray): ByteArray = encode(RcWireIndex.of(next))

  /** [encode], for a document already indexed. */
  public fun encode(next: RcWireIndex): ByteArray {
    val base = previous
    previous = next
    return if (base == null) RcEdits.whole(next.bytes) else base.editsTo(next, maxEditDistance)
  }

  /** Forgets the previous document: the next [encode] sends a whole one, as after a reconnect. */
  public fun reset() {
    previous = null
  }
}

private class RcEditDerivation(
  private val a: RcWireIndex,
  private val b: RcWireIndex,
  private val maxEditDistance: Int,
) {
  private val n = a.operationCount
  private val m = b.operationCount
  /** For each operation of [b], the operation of [a] it was matched with, or -1. */
  private val matchOf = IntArray(m) { -1 }

  fun derive(): ByteArray {
    if (a.bytes.contentEquals(b.bytes)) {
      return RcEditListWriter(n, b.contentHash, b.bytes.size, RcIdRemap.Identity)
        .apply { copy(n) }
        .toByteArray()
    }
    align()
    val remap = remap()
    val writer = RcEditListWriter(n, b.contentHash, b.bytes.size, remap)
    emit(writer, remap)
    val edits = writer.toByteArray()
    return if (edits.size > b.bytes.size) RcEdits.whole(b.bytes) else edits
  }

  // --- Matching -------------------------------------------------------------------------------

  /** Matches operations of equal shape: the common prefix and suffix, then Myers between them. */
  private fun align() {
    var prefix = 0
    while (prefix < n && prefix < m && a.shapeHash(prefix) == b.shapeHash(prefix)) {
      matchOf[prefix] = prefix
      prefix++
    }
    var suffix = 0
    while (
      suffix < n - prefix &&
        suffix < m - prefix &&
        a.shapeHash(n - 1 - suffix) == b.shapeHash(m - 1 - suffix)
    ) {
      matchOf[m - 1 - suffix] = n - 1 - suffix
      suffix++
    }
    val x = LongArray(n - prefix - suffix) { a.shapeHash(prefix + it) }
    val y = LongArray(m - prefix - suffix) { b.shapeHash(prefix + it) }
    myers(x, y) { i, j -> matchOf[prefix + j] = prefix + i }
  }

  /**
   * Myers' O((N+M)D) diff of [x] and [y], reporting each matched pair to [match]. Gives up,
   * matching nothing, past [maxEditDistance] edits: two unrelated documents are sent whole anyway.
   */
  private inline fun myers(x: LongArray, y: LongArray, match: (Int, Int) -> Unit) {
    val nx = x.size
    val ny = y.size
    if (nx == 0 || ny == 0) return
    val max = nx + ny
    val limit = minOf(max, maxEditDistance)
    val offset = max + 1
    val v = IntArray(2 * max + 3)
    // trace[d] is v for k in -d..d before round d.
    val trace = ArrayList<IntArray>()
    var found = -1
    rounds@ for (d in 0..limit) {
      trace += v.copyOfRange(offset - d, offset + d + 1)
      var k = -d
      while (k <= d) {
        var i =
          if (k == -d || (k != d && v[offset + k - 1] < v[offset + k + 1])) v[offset + k + 1]
          else v[offset + k - 1] + 1
        var j = i - k
        while (i < nx && j < ny && x[i] == y[j]) {
          i++
          j++
        }
        v[offset + k] = i
        if (i >= nx && j >= ny) {
          found = d
          break@rounds
        }
        k += 2
      }
    }
    if (found < 0) return
    var i = nx
    var j = ny
    for (d in found downTo 1) {
      val before = trace[d]
      val k = i - j
      val previousK =
        if (k == -d || (k != d && before[k - 1 + d] < before[k + 1 + d])) k + 1 else k - 1
      val previousI = before[previousK + d]
      val previousJ = previousI - previousK
      while (i > previousI && j > previousJ) {
        i--
        j--
        match(i, j)
      }
      i = previousI
      j = previousJ
    }
    while (i > 0 && j > 0) {
      i--
      j--
      match(i, j)
    }
  }

  /**
   * The id remap the matched operations agree on: each document id a matched operation of [a]
   * names, moved to the id its match in [b] names in the same field.
   */
  private fun remap(): RcIdRemap {
    val moves = HashMap<Int, Int>()
    var moved = false
    for (j in 0 until m) {
      val i = matchOf[j]
      if (i < 0) continue
      val fields = a.idFieldCount(i)
      if (fields == 0 || fields != b.idFieldCount(j)) continue
      for (f in 0 until fields) {
        if (a.idFieldKind(i, f) != b.idFieldKind(j, f)) continue
        val from = a.idFieldValue(i, f)
        if (from < RcIdRemap.FIRST_ID || from >= RcIdRemap.FIRST_OPERATOR) continue
        val to = b.idFieldValue(j, f)
        if (to < RcIdRemap.FIRST_ID || to >= RcIdRemap.FIRST_OPERATOR) continue
        if (from !in moves) {
          moves[from] = to
          if (from != to) moved = true
        }
      }
    }
    if (!moved) return RcIdRemap.Identity
    val from = moves.keys.toIntArray().apply { sort() }
    val to = IntArray(from.size) { moves.getValue(from[it]) }
    return RcIdRemap.of(from, to)
  }

  // --- Emission -------------------------------------------------------------------------------

  private fun emit(writer: RcEditListWriter, remap: RcIdRemap) {
    var i = 0
    var j = 0
    for (mj in 0 until m) {
      val mi = matchOf[mj]
      if (mi < 0) continue
      gap(writer, remap, i, mi, j, mj)
      pair(writer, remap, mi, mj)
      i = mi + 1
      j = mj + 1
    }
    gap(writer, remap, i, n, j, m)
  }

  /** A matched pair: copied (ids moved or not) when that makes [j], patched or sent otherwise. */
  private fun pair(writer: RcEditListWriter, remap: RcIdRemap, i: Int, j: Int) {
    if (!remap.isIdentity && a.idFieldCount(i) > 0 && sameBytes(a.operationBytes(i, remap), j)) {
      writer.copyRemapped(1)
    } else if (sameSpan(i, j)) {
      // Under a remap, an operation naming no id copies in the remapped run around it.
      if (!remap.isIdentity && a.idFieldCount(i) == 0) writer.copyRemapped(1) else writer.copy(1)
    } else {
      replace(writer, remap, i, j)
    }
  }

  /**
   * Operations [i0] until [i1] of [a] went and [j0] until [j1] of [b] came: each one that came is
   * patched from a gone one of its opcode (in order) when that is smaller, and sent otherwise.
   */
  private fun gap(writer: RcEditListWriter, remap: RcIdRemap, i0: Int, i1: Int, j0: Int, j1: Int) {
    var next = i0
    for (j in j0 until j1) {
      var candidate = -1
      val opcode = b.opcode(j)
      var probe = next
      while (probe < i1 && probe < next + PATCH_LOOKAHEAD) {
        if (a.opcode(probe) == opcode) {
          candidate = probe
          break
        }
        probe++
      }
      if (candidate >= 0 && patchCost(remap, candidate, j) < sendCost(j)) {
        writer.skip(candidate - next)
        patch(writer, remap, candidate, j)
        next = candidate + 1
      } else {
        writer.insert(b.bytes, b.start(j), b.end(j))
      }
    }
    writer.skip(i1 - next)
  }

  /** A matched pair whose bytes differ beyond the remap: patched, or skipped and sent. */
  private fun replace(writer: RcEditListWriter, remap: RcIdRemap, i: Int, j: Int) {
    if (patchCost(remap, i, j) < sendCost(j)) {
      patch(writer, remap, i, j)
    } else {
      writer.skip(1)
      writer.insert(b.bytes, b.start(j), b.end(j))
    }
  }

  private fun sendCost(j: Int): Int = b.end(j) - b.start(j)

  private fun patchCost(remap: RcIdRemap, i: Int, j: Int): Int =
    minOf(
      patchOf(a.operationBytes(i, null), j).cost,
      if (remap.isIdentity) Int.MAX_VALUE else patchOf(a.operationBytes(i, remap), j).cost,
    )

  private fun patch(writer: RcEditListWriter, remap: RcIdRemap, i: Int, j: Int) {
    val raw = patchOf(a.operationBytes(i, null), j)
    val moved = if (remap.isIdentity) null else patchOf(a.operationBytes(i, remap), j)
    val chosen = if (moved != null && moved.cost < raw.cost) moved else raw
    writer.patch(
      remapped = chosen === moved,
      prefix = chosen.prefix,
      suffix = chosen.suffix,
      bytes = b.bytes,
      from = b.start(j) + chosen.prefix,
      to = b.end(j) - chosen.suffix,
    )
  }

  private class Patch(val prefix: Int, val suffix: Int, val length: Int) {
    val cost: Int =
      1 +
        RcEditListWriter.varintSize(prefix) +
        RcEditListWriter.varintSize(suffix) +
        RcEditListWriter.varintSize(length) +
        length
  }

  /** Keeps [base]'s common prefix and suffix with operation [j] of [b]. */
  private fun patchOf(base: ByteArray, j: Int): Patch {
    val from = b.start(j)
    val to = b.end(j)
    val length = to - from
    val most = minOf(base.size, length)
    var prefix = 0
    while (prefix < most && base[prefix] == b.bytes[from + prefix]) prefix++
    var suffix = 0
    while (suffix < most - prefix && base[base.size - 1 - suffix] == b.bytes[to - 1 - suffix]) {
      suffix++
    }
    return Patch(prefix, suffix, length - prefix - suffix)
  }

  private fun sameBytes(operation: ByteArray, j: Int): Boolean {
    val from = b.start(j)
    if (operation.size != b.end(j) - from) return false
    for (k in operation.indices) if (operation[k] != b.bytes[from + k]) return false
    return true
  }

  private fun sameSpan(i: Int, j: Int): Boolean {
    val ai = a.start(i)
    val bj = b.start(j)
    val length = a.end(i) - ai
    if (length != b.end(j) - bj) return false
    for (k in 0 until length) if (a.bytes[ai + k] != b.bytes[bj + k]) return false
    return true
  }

  private companion object {
    /** How far past the last pairing a gap looks for a gone operation to patch from. */
    const val PATCH_LOOKAHEAD = 16
  }
}
