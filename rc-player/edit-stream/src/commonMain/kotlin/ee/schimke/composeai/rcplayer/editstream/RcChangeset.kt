package ee.schimke.composeai.rcplayer.editstream

import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.startsContainer

/**
 * How a stream turns one version of a document into the next, modelled on Compose's change lists
 * (docs/design/RC_CHANGESETS.md): the document is a tree of groups, as Compose's slot table is, and
 * a changeset is the cursor operations that edit that tree in place.
 *
 * ```
 * changeset := CHANGESET varint(previous operation count) u32(next contentHash) varint(next length)
 *              varint(steps) { varint(start - previous start) zigzag(delta) }
 *              { varint(n << 3 | op) operands }
 *   (the steps are an [RcIdRemap]: the previous document's ids move by it before the edits)
 *   SKIP n     leave the next n items (an operation, or a whole group) as they are
 *   DOWN       enter the group at the cursor: the cursor moves to its first child
 *   UP         leave the current group: the rest of its children are kept
 *   REMOVE n   drop the next n items
 *   MOVE n     varint(count): bring the count items n items ahead to the cursor
 *   INSERT n   n literal bytes, whole items, before the cursor
 *   UPDATE n   n literal bytes, one operation, in place of the operation at the cursor (a group's
 *              head keeps its children); the cursor does not move
 *   PATCH n    UPDATE with the operation at the cursor's own bytes: varint(prefix) varint(suffix)
 *              of them kept around n literal bytes
 * ```
 *
 * A group is an operation that opens a container ([RcOpcodes.CONTAINER_STARTS]) through its
 * `CONTAINER_END`. The derivation matches a group's children by key, as Compose matches a group's
 * children by their composition keys: a layout component by its component id, a declaration by the
 * id it declares, anything else by its call site, its opcode, so by position among its kind. A
 * creator that keys its components and data ids by composition key gives them identity; anything
 * else is positional, as an unkeyed child is in Compose. So an edit names what it changes by id,
 * and a player that applies one learns which groups changed ([RcSlotTable.apply]) without comparing
 * anything.
 *
 * Ids move by a remap applied to the whole previous document first ([rcIdRemap]), so a renumbering
 * costs a few bytes rather than a change to every operation naming a later id.
 *
 * Every decision compares bytes, so a replay is exact whatever the matching found: a poor match
 * costs bytes, never correctness. A replay is checked against the next document's hash, so one onto
 * a different previous document fails rather than making another document.
 */
public object RcChangeset {
  /** The first byte of a changeset: the format's tag, so a reader can refuse another. */
  public const val CHANGESET: Int = 2

  internal const val SKIP: Int = 0
  internal const val DOWN: Int = 1
  internal const val UP: Int = 2
  internal const val REMOVE: Int = 3
  internal const val MOVE: Int = 4
  internal const val INSERT: Int = 5
  internal const val UPDATE: Int = 6
  internal const val PATCH: Int = 7

  /** Whether [bytes] is a changeset. */
  public fun isChangeset(bytes: ByteArray): Boolean =
    bytes.isNotEmpty() && bytes[0].toInt() == CHANGESET

  /** The changeset that makes [next] from [previous]. */
  public fun derive(previous: RcWireIndex, next: RcWireIndex, remap: Boolean = true): ByteArray =
    derive(previous, next, remap, captured = null)

  /**
   * [derive], with what the creator saw change ([RcCapturedChanges]) from [previous] to [next]: a
   * component it says did not change is skipped without comparing it.
   */
  public fun derive(
    previous: RcWireIndex,
    next: RcWireIndex,
    remap: Boolean,
    captured: RcCapturedChanges?,
  ): ByteArray {
    // Without [remap] (a player that cannot move ids) a renumbered operation is rewritten instead.
    val remap =
      if (remap && captured?.stableIds != true) rcIdRemap(previous, next) else RcIdRemap.Identity
    return RcChangesetDerivation(
        RcGroupTree(previous, remap = remap),
        RcGroupTree(next),
        remap,
        captured,
      )
      .derive()
  }

  /**
   * The changeset that makes [next] from [previous], for any two documents, checked to make it.
   * [captured] (what the creator saw change between them, over any number of versions:
   * [RcCapturedChanges.then]) is only a hint: it is tried first, then without its promise that ids
   * kept their meaning (a structural change can move ids the creator did not see move), and when
   * neither makes [next], every component is compared.
   */
  public fun deriveChecked(
    previous: RcWireIndex,
    next: RcWireIndex,
    remap: Boolean = true,
    captured: RcCapturedChanges? = null,
  ): ByteArray {
    if (captured != null) {
      derive(previous, next, remap, captured)
        .takeIf { makes(previous, next, it) }
        ?.let {
          return it
        }
      if (remap && captured.stableIds) {
        val moved = RcCapturedChanges(captured.keyedComponents, captured.changedComponents, false)
        derive(previous, next, remap, moved)
          .takeIf { makes(previous, next, it) }
          ?.let {
            return it
          }
      }
    }
    return derive(previous, next, remap)
  }

  /** Whether [changeset] makes [next] from [previous]. */
  internal fun makes(previous: RcWireIndex, next: RcWireIndex, changeset: ByteArray): Boolean =
    try {
      RcSlotTable.of(previous).also { it.apply(changeset) }.bytes().contentEquals(next.bytes)
    } catch (e: RuntimeException) {
      false
    }

  /** [derive], for two documents' bytes. */
  public fun derive(previous: ByteArray, next: ByteArray): ByteArray =
    derive(RcWireIndex.of(previous), RcWireIndex.of(next))

  /** The next document's bytes: [changeset] applied to [previous]. */
  public fun apply(previous: ByteArray, changeset: ByteArray): ByteArray =
    RcSlotTable.of(previous).also { it.apply(changeset) }.bytes()

  /** How [changeset] moves the previous document's ids. */
  public fun remapOf(changeset: ByteArray): RcIdRemap {
    val r = RcByteReader(changeset, 1)
    r.varint()
    r.int32()
    r.varint()
    return r.remap()
  }

  /** [changeset]'s operations, one a line, with each literal's operations decoded. */
  public fun describe(changeset: ByteArray): String = describe(changeset, RcWireExtensions.None)

  /** [describe], for a document that may use the operations of [extensions]. */
  @ExperimentalRcWireExtension
  public fun describe(changeset: ByteArray, extensions: RcWireExtensions): String = buildString {
    val r = RcByteReader(changeset, 1)
    r.varint()
    r.int32()
    r.varint()
    appendLine("remap ${r.remap()}")
    var depth = 0
    val names = listOf("SKIP", "DOWN", "UP", "REMOVE", "MOVE", "INSERT", "UPDATE", "PATCH")
    while (r.remaining() > 0) {
      val word = r.varint()
      val op = word and 7
      val n = word ushr 3
      if (op == UP) depth--
      append("  ".repeat(depth.coerceAtLeast(0))).append(names[op])
      if (op == PATCH) {
        append(" keep ").append(r.varint()).append("+").append(r.varint())
        append(" with ").append(n).append(" bytes")
        r.skip(n)
      } else if (op == MOVE) {
        append(" ").append(n).append(" x").append(r.varint())
      } else if (op == INSERT || op == UPDATE) {
        val from = r.skip(n)
        val fragment = changeset.copyOfRange(from, from + n)
        val index = RcWireIndex.of(fragment, extensions)
        append(" ")
          .append((0 until index.operationCount).joinToString { index.operation(it).toString() })
      } else if (op != DOWN && op != UP) {
        append(" ").append(n)
      }
      appendLine()
      if (op == DOWN) depth++
    }
  }

  /** What [changeset] does, counted, for logs and measurements. */
  public fun summarize(changeset: ByteArray): RcChangesetSummary {
    val r = RcByteReader(changeset, 1)
    r.varint()
    r.int32()
    r.varint()
    r.remap()
    val counts = IntArray(8)
    var literal = 0
    while (r.remaining() > 0) {
      val word = r.varint()
      val op = word and 7
      val n = word ushr 3
      counts[op]++
      if (op == MOVE) r.varint()
      if (op == PATCH) {
        r.varint()
        r.varint()
      }
      if (op == INSERT || op == UPDATE || op == PATCH) {
        literal += n
        r.skip(n)
      }
    }
    return RcChangesetSummary(
      bytes = changeset.size,
      literalBytes = literal,
      skips = counts[SKIP],
      downs = counts[DOWN],
      removes = counts[REMOVE],
      moves = counts[MOVE],
      inserts = counts[INSERT],
      updates = counts[UPDATE] + counts[PATCH],
    )
  }

  /** Whether [opcode] opens a group. A wire `MacroDefine` with an empty body does too. */
  internal fun opensGroup(index: RcWireIndex, operation: Int): Boolean {
    val opcode = index.opcode(operation)
    if (opcode in RcOpcodes.CONTAINER_STARTS) return true
    if (RcExtendedOpcode.isExtended(opcode)) return index.operation(operation).startsContainer
    if (opcode != RcOpcodes.MACRO_DEFINE) return false
    val define = index.operation(operation)
    return define is ee.schimke.composeai.rcplayer.protocol.RcMacroDefine && define.body.isEmpty()
  }

  /**
   * The key [operation] is matched by among its siblings, as Compose matches a group's children by
   * composition key: a layout component's id (which a keyed creator takes from the composition
   * key), the id a declaration declares (likewise), or else its call site, its opcode.
   */
  internal fun key(
    index: RcWireIndex,
    operation: Int,
    remap: RcIdRemap = RcIdRemap.Identity,
  ): Long {
    val opcode = index.opcode(operation)
    if (opcode in KEYED_BY_FIRST_WORD && index.end(operation) - index.start(operation) >= 5) {
      val word = index.word(index.start(operation) + 1)
      return (opcode.toLong() shl 32) or (remap.map(word).toLong() and 0xffffffffL)
    }
    if (
      index.idFieldCount(operation) > 0 &&
        index.idFieldOffset(operation, 0) == index.payload(operation)
    ) {
      val id = remap.map(index.idFieldValue(operation, 0))
      return (opcode.toLong() shl 32) or (id.toLong() and 0xffffffffL)
    }
    // No composition key: keyed by its call site, as Compose keys a child with no key of its own,
    // which for an operation is what wrote it, its opcode. Such children match by position, and a
    // changed one is updated in place; a creator that wants identity gives a key. Kept off the
    // keyed values' space by the top bit.
    return opcode.toLong() or Long.MIN_VALUE
  }

  /** Layout operations whose first word is their component id. */
  private val KEYED_BY_FIRST_WORD: Set<Int> =
    setOf(
      RcOpcodes.LAYOUT_ROOT,
      RcOpcodes.LAYOUT_CONTENT,
      RcOpcodes.LAYOUT_CUSTOM,
      RcOpcodes.LAYOUT_BOX,
      RcOpcodes.LAYOUT_TEXT_INPUT,
      RcOpcodes.LAYOUT_ROW,
      RcOpcodes.LAYOUT_COLUMN,
      RcOpcodes.LAYOUT_STATE,
      RcOpcodes.LAYOUT_FLOW,
      RcOpcodes.LAYOUT_COLLAPSIBLE_ROW,
      RcOpcodes.LAYOUT_COLLAPSIBLE_COLUMN,
      RcOpcodes.LAYOUT_CANVAS,
      RcOpcodes.LAYOUT_CANVAS_CONTENT,
      RcOpcodes.LAYOUT_FIT_BOX,
      RcOpcodes.LAYOUT_IMAGE,
      RcOpcodes.LAYOUT_TEXT,
    )
}

/** What a changeset does, counted ([RcChangeset.summarize]). */
public data class RcChangesetSummary(
  val bytes: Int,
  val literalBytes: Int,
  val skips: Int,
  val downs: Int,
  val removes: Int,
  val moves: Int,
  val inserts: Int,
  val updates: Int,
)

/** A document's operations as a tree of groups: each item's end, and each operation's key. */
internal class RcGroupTree(
  val index: RcWireIndex,
  head: Boolean = false,
  /** How this document's ids move: keys and bytes are read as they will be after the move. */
  val remap: RcIdRemap = RcIdRemap.Identity,
) {
  /** For each operation, the index past its item: past its `CONTAINER_END` for a group's head. */
  val itemEnd = IntArray(index.operationCount)
  val opens = BooleanArray(index.operationCount)

  init {
    val stack = ArrayList<Int>()
    for (i in 0 until index.operationCount) {
      itemEnd[i] = i + 1
      if (index.opcode(i) == RcOpcodes.CONTAINER_END && stack.isNotEmpty()) {
        itemEnd[stack.removeAt(stack.size - 1)] = i + 1
      } else if (RcChangeset.opensGroup(index, i)) {
        opens[i] = true
        stack += i
      }
    }
    // A group's head on its own (an UPDATE's operation) is the one unclosed group allowed.
    require(stack.isEmpty() || (head && stack == listOf(0) && index.operationCount == 1)) {
      "Unclosed group at operation ${stack.last()}"
    }
  }

  private val keys = LongArray(index.operationCount)
  private val keyed = BooleanArray(index.operationCount)

  fun key(i: Int): Long {
    if (!keyed[i]) {
      keys[i] = RcChangeset.key(index, i, remap)
      keyed[i] = true
    }
    return keys[i]
  }

  /** The items from [from] up to [to]: a group's children, or the document's top level. */
  fun items(from: Int, to: Int): IntArray {
    val out = ArrayList<Int>()
    var i = from
    while (i < to) {
      out += i
      i = itemEnd[i]
    }
    return out.toIntArray()
  }

  /** The end of the children of the group headed at [head]: its `CONTAINER_END`. */
  fun childrenEnd(head: Int): Int = itemEnd[head] - 1

  fun start(i: Int): Int = index.start(i)

  /** Operation [i]'s bytes, its ids moved by [remap]. */
  fun operation(i: Int): ByteArray = index.operationBytes(i, remap)

  /** The bytes from operation [i] up to operation [j]. */
  fun end(j: Int): Int = if (j == index.operationCount) index.bytes.size else index.start(j)
}

private class RcChangesetDerivation(
  private val a: RcGroupTree,
  private val b: RcGroupTree,
  private val remap: RcIdRemap,
  private val captured: RcCapturedChanges?,
) {
  private val out = RcByteBuffer(64)
  private var pendingSkips = 0

  fun derive(): ByteArray {
    out.u8(RcChangeset.CHANGESET)
    out.varint(a.index.operationCount)
    out.int32(b.index.contentHash)
    out.varint(b.index.bytes.size)
    out.varint(remap.size)
    var previousStart = 0
    for (k in 0 until remap.size) {
      out.varint(remap.starts[k] - previousStart)
      out.zigzag(remap.deltas[k])
      previousStart = remap.starts[k]
    }
    reconcile(
      a.items(0, a.index.operationCount),
      b.items(0, b.index.operationCount),
      topLevel = true,
    )
    return out.toByteArray()
  }

  /**
   * Edits the previous siblings [previous] into [next] as Compose's composer reconciles a group's
   * children (its `Pending`): each next sibling takes the first previous sibling left with its key,
   * wherever that is; one the cursor is at is kept (and reconciled), one further on is moved to the
   * cursor, a next sibling no previous one has is inserted, and a previous sibling no next one took
   * is removed. Where consecutive next siblings take consecutive previous ones, they move as one
   * run, as Compose's applier moves a run of nodes.
   */
  private fun reconcile(previous: IntArray, next: IntArray, topLevel: Boolean) {
    val m = previous.size
    val byKey = HashMap<Long, ArrayDeque<Int>>()
    for (p in 0 until m) byKey.getOrPut(a.key(previous[p])) { ArrayDeque() }.addLast(p)
    val pair = IntArray(next.size) { byKey[b.key(next[it])]?.removeFirstOrNull() ?: -1 }
    val used = BooleanArray(m)
    for (q in pair) if (q >= 0) used[q] = true
    // The previous siblings still ahead of the cursor are those not yet taken or removed, in their
    // previous order: a move's distance is how many of them come before the one it moves.
    val ahead = RcPositionCounter(m)
    val gone = BooleanArray(m)
    var front = 0
    fun take(p: Int) {
      gone[p] = true
      ahead.remove(p)
      while (front < m && gone[front]) front++
    }
    var j = 0
    while (j < next.size) {
      val q = pair[j]
      // A previous sibling no next one took is removed when the cursor reaches it, unless an
      // operation no previous one has takes its place: rewritten in place, as a recomposition
      // rewrites a node's properties, rather than removed and sent.
      var removed = 0
      while (front < m && !used[front] && (q >= 0 || !replaces(previous[front], next[j]))) {
        take(front)
        removed++
      }
      if (removed > 0) op(RcChangeset.REMOVE, removed)
      if (q < 0) {
        if (front < m && !used[front]) {
          rewrite(previous[front], next[j])
          pendingSkips++
          take(front)
        } else {
          literal(RcChangeset.INSERT, b.index.bytes, b.start(next[j]), b.end(b.itemEnd[next[j]]))
        }
        j++
        continue
      }
      var count = 1
      if (q != front) {
        while (j + count < next.size && q + count < m && pair[j + count] == q + count) count++
        op(RcChangeset.MOVE, ahead.before(q))
        out.varint(count)
      }
      for (k in 0 until count) {
        take(q + k)
        match(previous[q + k], next[j + k])
      }
      j += count
    }
    if (ahead.size > 0) op(RcChangeset.REMOVE, ahead.size)
    if (!topLevel) op(RcChangeset.UP, 0)
  }

  /** Previous item [i] becomes next item [j], which has its key. */
  private fun match(i: Int, j: Int) {
    if (capturedUnchanged(j) && a.itemEnd[i] - i == b.itemEnd[j] - j) {
      pendingSkips++
      return
    }
    if (sameItem(i, j)) {
      pendingSkips++
      return
    }
    if (a.opens[i] != b.opens[j]) {
      // A leaf and a group that share a key: replaced.
      op(RcChangeset.REMOVE, 1)
      literal(RcChangeset.INSERT, b.index.bytes, b.start(j), b.end(b.itemEnd[j]))
      return
    }
    if (!sameOperation(i, j)) rewrite(i, j)
    if (!a.opens[i]) {
      // A leaf, now rewritten: past it.
      pendingSkips++
      return
    }
    op(RcChangeset.DOWN, 0)
    reconcile(a.items(i + 1, a.childrenEnd(i)), b.items(j + 1, b.childrenEnd(j)), topLevel = false)
  }

  /** Whether the creator says next item [j] is a component that did not change. */
  private fun capturedUnchanged(j: Int): Boolean {
    val captured = captured ?: return false
    val component = rcComponentIdOfKey(b.key(j)) ?: return false
    return captured.unchanged(component)
  }

  /** Whether previous leaf [i] can be rewritten into next leaf [j]: the same kind of operation. */
  private fun replaces(i: Int, j: Int): Boolean =
    !a.opens[i] && !b.opens[j] && a.index.opcode(i) == b.index.opcode(j)

  /** Rewrites previous operation [i] into next operation [j], as a patch when that is smaller. */
  private fun rewrite(i: Int, j: Int) {
    val x = a.operation(i)
    val y = b.index.bytes
    val from = b.start(j)
    val to = b.end(j + 1)
    var prefix = 0
    while (prefix < x.size && from + prefix < to && x[prefix] == y[from + prefix]) prefix++
    var suffix = 0
    while (
      suffix < x.size - prefix &&
        to - suffix > from + prefix &&
        x[x.size - 1 - suffix] == y[to - 1 - suffix]
    ) suffix++
    val middle = to - suffix - (from + prefix)
    val patch = varintSize(middle shl 3) + varintSize(prefix) + varintSize(suffix) + middle
    val whole = varintSize((to - from) shl 3) + (to - from)
    if (patch < whole) {
      flushSkips()
      out.varint(middle shl 3 or RcChangeset.PATCH)
      out.varint(prefix)
      out.varint(suffix)
      out.bytes(y, from + prefix, to - suffix)
    } else {
      literal(RcChangeset.UPDATE, y, from, to)
    }
  }

  /** Whether previous operation [i], its ids moved, is next operation [j]'s bytes. */
  private fun sameOperation(i: Int, j: Int): Boolean {
    val x = a.operation(i)
    val from = b.start(j)
    if (x.size != b.end(j + 1) - from) return false
    val y = b.index.bytes
    for (k in x.indices) if (x[k] != y[from + k]) return false
    return true
  }

  /** Whether previous item [i] is next item [j], operation by operation. */
  private fun sameItem(i: Int, j: Int): Boolean {
    if (a.itemEnd[i] - i != b.itemEnd[j] - j) return false
    for (k in 0 until a.itemEnd[i] - i) if (!sameOperation(i + k, j + k)) return false
    return true
  }

  private fun flushSkips() {
    if (pendingSkips > 0) {
      out.varint(pendingSkips shl 3 or RcChangeset.SKIP)
      pendingSkips = 0
    }
  }

  private fun op(code: Int, n: Int) {
    flushSkips()
    out.varint(n shl 3 or code)
  }

  private fun literal(code: Int, bytes: ByteArray, from: Int, to: Int) {
    flushSkips()
    out.varint((to - from) shl 3 or code)
    out.bytes(bytes, from, to)
  }
}

/**
 * Which of `size` positions are still present, counting those before a position in log time (a
 * Fenwick tree): what a move's distance is measured in, as the previous siblings ahead of the
 * cursor are taken out of order.
 */
private class RcPositionCounter(private val n: Int) {
  private val tree = IntArray(n + 1)
  var size: Int = n
    private set

  init {
    for (i in 1..n) {
      tree[i]++
      val parent = i + (i and -i)
      if (parent <= n) tree[parent] += tree[i]
    }
  }

  fun remove(position: Int) {
    var i = position + 1
    while (i <= n) {
      tree[i]--
      i += i and -i
    }
    size--
  }

  /** How many present positions come before [position]. */
  fun before(position: Int): Int {
    var i = position
    var count = 0
    while (i > 0) {
      count += tree[i]
      i -= i and -i
    }
    return count
  }
}
