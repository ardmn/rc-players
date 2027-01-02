package ee.schimke.composeai.rcplayer.editstream

import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireIdField
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits

/**
 * A document held as Compose holds a composition: its operations in a gap buffer, each group's size
 * kept at its head, edited in place by a changeset ([RcChangeset]) through a cursor, as Compose's
 * `SlotWriter` edits its slot table. An edit moves the gap to the cursor and fills or widens it
 * there, so a change near the last one costs what it changes, not the document's length.
 *
 * Operation bytes live in an append-only arena: the previous document's bytes as they came, then
 * each operation a changeset inserted or rewrote. [bytes] writes the current document out, and
 * [index] indexes it, decoding only what the changesets since the last index wrote: every other
 * operation is the last index's decoded instance.
 */
public class RcSlotTable private constructor(arena: ByteArray, capacity: Int) {
  private var arena = arena
  private var arenaSize = arena.size

  // Parallel gap buffers, one entry per operation: where its bytes are, and its item's size in
  // entries (a group's head counts its children and its CONTAINER_END; anything else is 1).
  private var starts = IntArray(capacity)
  private var lengths = IntArray(capacity)
  private var sizes = IntArray(capacity)
  private var keys = LongArray(capacity)

  /**
   * Where each operation was in [origin], the last index the table made or was made from: -1 for
   * one a changeset inserted or rewrote since. [index] copies the others' decoded forms from it.
   */
  private var origins = IntArray(capacity)
  private var origin: RcWireIndex? = null

  /** What the document was scanned under: every operation a changeset writes is held to it too. */
  private val limits: RcWireLimits
    get() = origin?.limits ?: RcWireLimits()

  /** The vendors' operations the document was scanned with; a changeset may write more of them. */
  private val extensions: RcWireExtensions
    get() = origin?.extensions ?: RcWireExtensions.None

  /** [bytes] as [apply] wrote them to check the changeset, until the table next changes. */
  private var written: ByteArray? = null
  private var writtenHash: Int? = null
  private var writtenHash64: Long? = null
  private var gapStart = 0
  private var gapLength = capacity

  /** The operations in the document. */
  public val operationCount: Int
    get() = starts.size - gapLength

  private fun physical(i: Int): Int = if (i < gapStart) i else i + gapLength

  private fun size(i: Int): Int = sizes[physical(i)]

  /** The key operation [i] was matched by ([RcChangeset.key]), when it heads a changed group. */
  private fun keyOf(i: Int): Long = keys[physical(i)]

  /**
   * Applies [changeset] in place, checking it makes the document it names; returns the keys of the
   * groups it changed (component ids for a layout group, see [RcChangeset.key]), innermost first:
   * what a player rebuilds, keeping every other group as it was. A group put in whole, even one
   * that was inside another group before, is not named: the group it was put in is.
   */
  public fun apply(changeset: ByteArray): RcChangesetResult {
    require(RcChangeset.isChangeset(changeset)) { "Not a changeset" }
    val r = RcByteReader(changeset, 1)
    val previousCount = r.varint()
    require(previousCount == operationCount) {
      "Changeset is for $previousCount operations, the table holds $operationCount"
    }
    written = null
    val nextHash = r.int32()
    val nextLength = r.varint()
    val remap = r.remap()
    // Ids move first, in every operation the table holds: a renumbering is not a change of any
    // group.
    if (!remap.isIdentity) load(index().remapped(remap))
    val heads = ArrayList<Int>()
    val changed = LinkedHashSet<Long>()
    var topChanged = false
    fun touched() {
      if (heads.isEmpty()) topChanged = true else changed += keyOf(heads.last())
    }
    var c = 0
    fun parentEnd(): Int =
      if (heads.isEmpty()) operationCount else heads.last() + size(heads.last()) - 1
    while (r.remaining() > 0) {
      val word = r.varint()
      val n = word ushr 3
      when (word and 7) {
        RcChangeset.SKIP ->
          repeat(n) {
            require(c < parentEnd()) { "Skip past the group's end" }
            c += size(c)
          }
        RcChangeset.DOWN -> {
          require(c < parentEnd() && size(c) > 1) { "Down into an operation that is not a group" }
          heads += c
          c++
        }
        RcChangeset.UP -> {
          require(heads.isNotEmpty()) { "Up from the top level" }
          val head = heads.removeAt(heads.size - 1)
          c = head + size(head)
        }
        RcChangeset.REMOVE -> {
          var span = 0
          repeat(n) {
            require(c + span < parentEnd()) { "Remove past the group's end" }
            span += size(c + span)
          }
          remove(c, span)
          grow(heads, -span)
          touched()
        }
        RcChangeset.MOVE -> {
          val count = r.varint()
          require(count > 0) { "A move of no items" }
          var from = c
          repeat(n) {
            require(from < parentEnd()) { "Move from past the group's end" }
            from += size(from)
          }
          var span = 0
          repeat(count) {
            require(from + span < parentEnd()) { "Move from past the group's end" }
            span += size(from + span)
          }
          val moved =
            (from until from + span).map { physical(it) }.let { at -> at.map { slot(it) } }
          remove(from, span)
          insertSlots(c, moved)
          touched()
        }
        RcChangeset.INSERT -> {
          val from = r.skip(n)
          val slots = scan(changeset, from, from + n)
          insertSlots(c, slots)
          c += slots.size
          grow(heads, slots.size)
          touched()
        }
        RcChangeset.UPDATE -> {
          require(c < parentEnd()) { "Update past the group's end" }
          val from = r.skip(n)
          val slots = scan(changeset, from, from + n, head = true)
          require(slots.size == 1) { "An update is one operation, not ${slots.size}" }
          val p = physical(c)
          starts[p] = slots[0].start
          lengths[p] = slots[0].length
          origins[p] = -1
          if (size(c) > 1) changed += keyOf(c) else touched()
          keys[p] = if (size(c) > 1) keys[p] else slots[0].key
        }
        RcChangeset.PATCH -> {
          val prefix = r.varint()
          val suffix = r.varint()
          val from = r.skip(n)
          require(c < parentEnd()) { "Patch past the group's end" }
          val p = physical(c)
          // Each on its own: a negative count, or two whose sum overflows, would pass as a sum.
          require(prefix in 0..lengths[p] && suffix in 0..lengths[p] - prefix) {
            "Patch keeps more than the operation"
          }
          val op = ByteArray(prefix + n + suffix)
          arena.copyInto(op, 0, starts[p], starts[p] + prefix)
          changeset.copyInto(op, prefix, from, from + n)
          arena.copyInto(op, prefix + n, starts[p] + lengths[p] - suffix, starts[p] + lengths[p])
          val slots = scan(op, 0, op.size, head = true)
          require(slots.size == 1) { "A patch makes one operation, not ${slots.size}" }
          starts[p] = slots[0].start
          lengths[p] = slots[0].length
          origins[p] = -1
          if (size(c) > 1) changed += keyOf(c) else touched()
          keys[p] = if (size(c) > 1) keys[p] else slots[0].key
        }
        else -> error("Unknown changeset operation ${word and 7}")
      }
    }
    require(heads.isEmpty()) { "Changeset ends inside a group" }
    val out = bytes()
    // The 64-bit hash a stream names the version by, worked out once: the changeset's 32-bit hash
    // is its two halves xored, and the index keeps it for the receiver's check.
    val hash64 = RcWireIndex.hash64(out, 0, out.size)
    require(out.size == nextLength && (hash64 xor (hash64 ushr 32)).toInt() == nextHash) {
      "Changeset made a different document"
    }
    // The arena only grows: what a changeset removed or rewrote stays behind. Once that outweighs
    // the document, the document's bytes become the arena.
    if (arenaSize > 2 * out.size + COMPACT_SLACK) compact(out)
    written = out
    writtenHash = nextHash
    writtenHash64 = hash64
    return RcChangesetResult(changed.toList(), topChanged)
  }

  /** The arena's bytes, live or not. */
  internal val arenaBytes: Int
    get() = arenaSize

  /** Makes [document], this table's [bytes], the arena, each slot pointing at its own bytes. */
  private fun compact(document: ByteArray) {
    arena = document.copyOf()
    arenaSize = document.size
    var at = 0
    for (i in 0 until operationCount) {
      val p = physical(i)
      starts[p] = at
      at += lengths[p]
    }
  }

  /**
   * The document as an index: [bytes], with every operation the changesets since the last index
   * left alone copied from that index, decoded form included (the same instance, so a player tells
   * what changed by identity). Only the operations they inserted or rewrote are decoded. The table
   * keeps the index as the one the next copies from.
   */
  public fun index(): RcWireIndex {
    val from = origin
    val bytes = written ?: bytes()
    val builder = RcWireIndex.Builder(bytes, operationCount, limits, extensions)
    var at = 0
    var i = 0
    while (i < operationCount) {
      val o = origins[physical(i)]
      if (o < 0 || from == null) {
        val length = lengths[physical(i)]
        builder.scan(at, at + length)
        at += length
        i++
        continue
      }
      // A run of operations that sat together in the last index: copied in one step.
      var n = 1
      var length = lengths[physical(i)]
      while (i + n < operationCount && origins[physical(i + n)] == o + n) {
        length += lengths[physical(i + n)]
        n++
      }
      builder.copyRun(from, o, n, at)
      at += length
      i += n
    }
    val known = written === bytes
    val index = builder.build(hash = writtenHash.takeIf { known })
    if (known) index.hash64Cache = writtenHash64
    check(index.operationCount == operationCount) { "The table's operations did not index alike" }
    attach(index)
    return index
  }

  /**
   * Makes [index], which holds the table's operations in order, the one [index] copies from next.
   */
  private fun attach(index: RcWireIndex) {
    origin = index
    for (i in 0 until operationCount) origins[physical(i)] = i
  }

  /** The document's bytes. */
  public fun bytes(): ByteArray {
    var total = 0
    for (i in 0 until operationCount) total += lengths[physical(i)]
    val out = ByteArray(total)
    var at = 0
    var i = 0
    while (i < operationCount) {
      // Operations that lie together in the arena (all but what changesets wrote) copy as one run.
      val from = starts[physical(i)]
      var to = from + lengths[physical(i)]
      i++
      while (i < operationCount && starts[physical(i)] == to) {
        to += lengths[physical(i)]
        i++
      }
      arena.copyInto(out, at, from, to)
      at += to - from
    }
    return out
  }

  private class Slot(
    val start: Int,
    val length: Int,
    val size: Int,
    val key: Long,
    val origin: Int = -1,
  )

  private fun slot(p: Int) = Slot(starts[p], lengths[p], sizes[p], keys[p], origins[p])

  /** Every open group's size changes by [delta]: they all contain the cursor. */
  private fun grow(heads: List<Int>, delta: Int) {
    for (head in heads) sizes[physical(head)] += delta
  }

  /** [from, to) of [source], whole operations, appended to the arena as slots with their sizes. */
  private fun scan(source: ByteArray, from: Int, to: Int, head: Boolean = false): List<Slot> {
    val fragment = source.copyOfRange(from, to)
    val index = RcWireIndex.of(fragment, extensions, limits)
    val tree = RcGroupTree(index, head)
    val base = append(fragment)
    return List(index.operationCount) {
      Slot(
        base + index.start(it),
        tree.end(it + 1) - index.start(it),
        if (tree.opens[it]) tree.itemEnd[it] - it else 1,
        tree.key(it),
      )
    }
  }

  private fun append(bytes: ByteArray): Int {
    if (arenaSize + bytes.size > arena.size) {
      arena = arena.copyOf(maxOf(arena.size * 2, arenaSize + bytes.size))
    }
    bytes.copyInto(arena, arenaSize)
    arenaSize += bytes.size
    return arenaSize - bytes.size
  }

  /** Moves the gap to logical index [to]. */
  private fun moveGap(to: Int) {
    if (to == gapStart) return
    if (to < gapStart) {
      val n = gapStart - to
      for (array in intArrays()) array.copyInto(array, to + gapLength, to, gapStart)
      keys.copyInto(keys, to + gapLength, to, gapStart)
      gapStart -= n
    } else {
      val n = to - gapStart
      val from = gapStart + gapLength
      for (array in intArrays()) array.copyInto(array, gapStart, from, from + n)
      keys.copyInto(keys, gapStart, from, from + n)
      gapStart += n
    }
  }

  private fun intArrays() = arrayOf(starts, lengths, sizes, origins)

  private fun remove(at: Int, count: Int) {
    moveGap(at)
    gapLength += count
  }

  private fun insertSlots(at: Int, slots: List<Slot>) {
    if (slots.size > gapLength) widen(slots.size)
    moveGap(at)
    for (slot in slots) {
      starts[gapStart] = slot.start
      lengths[gapStart] = slot.length
      sizes[gapStart] = slot.size
      keys[gapStart] = slot.key
      origins[gapStart] = slot.origin
      gapStart++
      gapLength--
    }
  }

  private fun widen(atLeast: Int) {
    val capacity = maxOf(starts.size * 2, operationCount + atLeast + 16)
    val extra = capacity - starts.size
    val tail = starts.size - (gapStart + gapLength)
    fun IntArray.widened() =
      IntArray(capacity).also {
        copyInto(it, 0, 0, gapStart)
        copyInto(it, capacity - tail, size - tail, size)
      }
    starts = starts.widened()
    lengths = lengths.widened()
    sizes = sizes.widened()
    origins = origins.widened()
    keys =
      LongArray(capacity).also {
        keys.copyInto(it, 0, 0, gapStart)
        keys.copyInto(it, capacity - tail, keys.size - tail, keys.size)
      }
    gapLength += extra
  }

  /** Holds [index]'s document alone, every slot and the arena made afresh. */
  private fun load(index: RcWireIndex) {
    val document = index.bytes
    val tree = RcGroupTree(index)
    val count = index.operationCount
    val capacity = count + 16
    arena = document.copyOf()
    arenaSize = document.size
    starts = IntArray(capacity)
    lengths = IntArray(capacity)
    sizes = IntArray(capacity)
    keys = LongArray(capacity)
    origins = IntArray(capacity)
    for (i in 0 until count) {
      starts[i] = index.start(i)
      lengths[i] = tree.end(i + 1) - index.start(i)
      sizes[i] = if (tree.opens[i]) tree.itemEnd[i] - i else 1
      keys[i] = tree.key(i)
    }
    // The gap starts after the operations, as an empty Compose slot table's does.
    gapStart = count
    gapLength = capacity - count
    written = null
    attach(index)
  }

  public companion object {
    private const val COMPACT_SLACK = 4096

    /** [document]'s operations as a table, ready for changesets. */
    public fun of(document: ByteArray): RcSlotTable = of(RcWireIndex.of(document))

    /**
     * [index]'s document as a table, copying [index]'s decoded operations into the first [index] it
     * makes.
     */
    public fun of(index: RcWireIndex): RcSlotTable =
      RcSlotTable(index.bytes, 0).apply { load(index) }
  }
}

/**
 * This document with [remap] applied to every id field: each operation whose ids did not move keeps
 * its decoded instance.
 */
internal fun RcWireIndex.remapped(remap: RcIdRemap): RcWireIndex {
  val out = bytes.copyOf()
  val builder = RcWireIndex.Builder(out, operationCount, limits, extensions)
  builder.copyRun(this, 0, operationCount, 0)
  for (k in 0 until operationCount) {
    var changed = false
    for (f in idStarts[k] until idStarts[k + 1]) {
      val entry = idFields[f]
      val offset = start(k) + (entry and RcWireIndex.OFFSET_MASK)
      val kind = entry ushr RcWireIndex.KIND_SHIFT
      val id = RcWireIdField.read(out, offset, kind)
      val moved = remap.map(id)
      if (moved != id) {
        RcWireIdField.write(out, offset, kind, moved)
        changed = true
      }
    }
    if (changed) builder.forget(operationCount - 1 - k)
  }
  return builder.build(hash = null)
}

/**
 * What [RcSlotTable.apply] changed: the keys of the groups whose own children or head it edited,
 * innermost first, and whether it edited the document's top level.
 */
public data class RcChangesetResult(val changedGroups: List<Long>, val topLevelChanged: Boolean)

/** The component id in a layout group's key ([RcChangeset.key]), or null for another group. */
public fun rcComponentIdOfKey(key: Long): Int? =
  if (key < 0 || (key ushr 32).toInt() !in RcOpcodes.CONTAINER_STARTS) null else key.toInt()
