package ee.schimke.composeai.rccreation.common

/**
 * LOCAL PATCH (rc-players): what a part of a render read of the state it shares with the rest of
 * the render, and what it left there, so that the part can be written again by copying its bytes
 * when nothing it read has changed (rc-players' RC_CHANGESETS.md, "Capturing without rendering").
 *
 * A render writes one document through one writer, a creation state and a canvas, which share state
 * from one component to the next: the counters ids come from, the caches that let a value be
 * declared once, the paint the player was last sent. A component that did not change writes the
 * same bytes only if that shared state is as it was too, and the components after it see what it
 * left behind. Each part of that state is a cell: a table and a key, which is an entry of a map, a
 * member of a set, or one field ([REGISTER]). Whoever owns a cell reports reading it ([read]) and
 * writing it ([write]) while a part of the render is recorded ([open] to [close]).
 *
 * A recorded part ([Recorded]) is what it read and wrote, in order, with the record of each part
 * inside it in its place. It can stand in for rendering the same part again ([replay]) when every
 * cell it read before writing it reads the same now: its writes are then applied, and the caller
 * copies its bytes. Recording costs an append per read and write, and closing a part nothing more:
 * what a part read is compared only when it is replayed, in place of a render that costs far more.
 *
 * Whatever a part does that this cannot follow ([uncacheable]) leaves it, and every part around it,
 * without a record: it is rendered again each time.
 */
public class RcRenderJournal {
  /** Something that owns cells: it answers their current values and applies recorded ones. */
  public interface Owner {
    /** The value of [key] in [table] now: [ABSENT] for an entry or member that is not there. */
    public fun current(table: Int, key: Any?): Any?

    /** Sets [key] in [table] to [value], removing it for [ABSENT]; nothing is reported. */
    public fun apply(table: Int, key: Any?, value: Any?)
  }

  private class Cell(val table: Int, val key: Any?) {
    override fun equals(other: Any?): Boolean =
      other is Cell && other.table == table && other.key == key

    override fun hashCode(): Int = table * 31 + (key?.hashCode() ?: 0)
  }

  private class Frame {
    // Four slots an entry: READ or WRITE, table, key, value; or PART, a record, and two nulls.
    val log = ArrayList<Any?>()
    var reason: String? = null
  }

  /** A recorded part: see [RcRenderJournal]. */
  public class Recorded internal constructor(internal val log: Array<Any?>) {
    /** How many reads and writes it and the parts in it recorded. */
    public val entryCount: Int
      get() {
        var count = 0
        var i = 0
        while (i < log.size) {
          count += if (log[i] === PART) (log[i + 1] as Recorded).entryCount else 1
          i += 4
        }
        return count
      }
  }

  /**
   * By table, for the tables numbered here: a session registers and releases them at each render.
   */
  private val owners = arrayOfNulls<Owner>(CANVAS_PAINT_FLAGS + 1)

  /** By table, for a table of any other number. */
  private val otherOwners = HashMap<Int, Owner>()
  private val frames = ArrayList<Frame>()

  /** Whether a part is being recorded: if not, nothing needs reporting. */
  public val recording: Boolean
    get() = frames.isNotEmpty()

  /** Why the innermost part being recorded will have no record, if it will not. */
  public val uncacheableReason: String?
    get() = frames.lastOrNull()?.reason

  /** [owner] answers for [tables] from now on (a render's new writer, say). */
  public fun register(owner: Owner, vararg tables: Int) {
    for (table in tables) {
      if (table in owners.indices) owners[table] = owner else otherOwners[table] = owner
    }
  }

  /** Forgets every owner: a journal kept for the next render does not keep this one's document. */
  public fun releaseOwners() {
    owners.fill(null)
    otherOwners.clear()
  }

  /** [table]'s [key] was read, and held [value] ([ABSENT] if it was not there). */
  public fun read(table: Int, key: Any?, value: Any?) {
    val log = frames.lastOrNull()?.log ?: return
    log += READ
    log += table
    log += key
    log += snapshot(value)
  }

  /** [table]'s [key] now holds [value] ([ABSENT] once removed). */
  public fun write(table: Int, key: Any?, value: Any?) {
    val log = frames.lastOrNull()?.log ?: return
    log += WRITE
    log += table
    log += key
    log += snapshot(value)
  }

  /** The part being recorded did something that is not followed: it has no record. */
  public fun uncacheable(reason: String) {
    val frame = frames.lastOrNull() ?: return
    if (frame.reason == null) frame.reason = reason
  }

  /** Starts recording a part, inside the part being recorded if there is one. */
  public fun open() {
    frames += Frame()
  }

  /**
   * Ends the innermost part, returning its record, or null if it has none. What it read and wrote
   * is the part around it's too.
   */
  public fun close(): Recorded? {
    val frame = frames.removeAt(frames.lastIndex)
    val recorded = Recorded(compact(frame.log))
    frames.lastOrNull()?.let { outer ->
      if (frame.reason != null) {
        if (outer.reason == null) outer.reason = frame.reason
      } else {
        outer.log += PART
        outer.log += recorded
        outer.log += null
        outer.log += null
      }
    }
    return if (frame.reason != null) null else recorded
  }

  /**
   * Applies [recorded]'s writes if each cell it read before writing it holds what it read then, and
   * returns whether it did. The caller writes the part's bytes after a true answer, and renders it
   * after false. A replayed part is in the part being recorded, as if it had been rendered there.
   */
  public fun replay(recorded: Recorded): Boolean {
    if (!holds(recorded, HashMap())) return false
    apply(recorded)
    frames.lastOrNull()?.log?.let {
      it += PART
      it += recorded
      it += null
      it += null
    }
    return true
  }

  /** Whether each read in [recorded] reads the same now, given what it wrote before it. */
  private fun holds(recorded: Recorded, written: HashMap<Cell, Any?>): Boolean {
    val log = recorded.log
    var i = 0
    while (i < log.size) {
      when (log[i]) {
        PART -> if (!holds(log[i + 1] as Recorded, written)) return false
        WRITE -> written[Cell(log[i + 1] as Int, log[i + 2])] = log[i + 3]
        else -> {
          val table = log[i + 1] as Int
          val key = log[i + 2]
          val cell = Cell(table, key)
          val now = if (cell in written) written[cell] else currentValue(table, key)
          if (!same(log[i + 3], now)) return false
        }
      }
      i += 4
    }
    return true
  }

  private fun apply(recorded: Recorded) {
    val log = recorded.log
    var i = 0
    while (i < log.size) {
      when (log[i]) {
        PART -> apply(log[i + 1] as Recorded)
        WRITE -> {
          val table = log[i + 1] as Int
          owner(table).apply(table, log[i + 2], log[i + 3])
        }
      }
      i += 4
    }
  }

  /**
   * [log] with only what replaying it needs: between one inner part and the next, the first read of
   * each cell that was not written before it there, and the last write of each cell.
   */
  private fun compact(log: ArrayList<Any?>): Array<Any?> {
    val out = ArrayList<Any?>(log.size)
    val seen = HashMap<Cell, Int>() // a cell's write in `out`, or -1 for a read alone
    var i = 0
    while (i < log.size) {
      val kind = log[i]
      if (kind === PART) {
        seen.clear()
        for (j in 0 until 4) out += log[i + j]
      } else {
        val cell = Cell(log[i + 1] as Int, log[i + 2])
        val at = seen[cell]
        if (kind === WRITE) {
          if (at != null && at >= 0) {
            out[at + 3] = log[i + 3]
          } else {
            seen[cell] = out.size
            for (j in 0 until 4) out += log[i + j]
          }
        } else if (at == null) {
          seen[cell] = -1
          for (j in 0 until 4) out += log[i + j]
        }
      }
      i += 4
    }
    return out.toTypedArray()
  }

  /** The value of a cell now. */
  public fun currentValue(table: Int, key: Any?): Any? = owner(table).current(table, key)

  private fun owner(table: Int): Owner =
    (if (table in owners.indices) owners[table] else otherOwners[table])
      ?: error("Nothing answers for journal table $table")

  public companion object {
    /** The value of an entry or member that is not there. */
    public val ABSENT: Any = Absent

    /** The key of a table that is one field. */
    public val REGISTER: Any = Register

    private object Absent {
      override fun toString(): String = "ABSENT"
    }

    private object Register {
      override fun toString(): String = "REGISTER"
    }

    private val READ = Any()
    private val WRITE = Any()
    private val PART = Any()

    /** Arrays are compared and kept by content: a cached array is the one read only by content. */
    private fun snapshot(value: Any?): Any? =
      when (value) {
        is FloatArray -> value.copyOf()
        is LongArray -> value.copyOf()
        is IntArray -> value.copyOf()
        is ByteArray -> value.copyOf()
        else -> value
      }

    /** Equal values, arrays by content, floats by bits (a NaN is an id, and each is its own). */
    public fun same(a: Any?, b: Any?): Boolean =
      when {
        a === b -> true
        a is FloatArray && b is FloatArray ->
          a.size == b.size && a.indices.all { a[it].toRawBits() == b[it].toRawBits() }
        a is LongArray && b is LongArray -> a.contentEquals(b)
        a is IntArray && b is IntArray -> a.contentEquals(b)
        a is ByteArray && b is ByteArray -> a.contentEquals(b)
        a is Float && b is Float -> a.toRawBits() == b.toRawBits()
        else -> a == b
      }

    // The writer's tables.
    public const val WRITER_NEXT_DATA_ID: Int = 1
    public const val WRITER_NEXT_COMPONENT_ID: Int = 2
    public const val WRITER_LAST_COMPONENT_ID: Int = 3
    public const val WRITER_PAINT_RESET: Int = 4
    public const val WRITER_ID_SCOPE: Int = 5
    public const val WRITER_SCOPE_ORDINALS: Int = 6
    public const val WRITER_KEYED_IDS: Int = 7
    public const val WRITER_TEXT_IDS: Int = 8
    public const val WRITER_PATH_IDS: Int = 9
    public const val WRITER_NAMED_IDS: Int = 10
    public const val WRITER_TEXT_FROM_FLOAT_IDS: Int = 11
    public const val WRITER_BITMAP_URL_IDS: Int = 12
    public const val WRITER_INLINE_BITMAP_IDS: Int = 13
    public const val WRITER_COMPONENT_VALUE_IDS: Int = 14
    public const val WRITER_DOCUMENT_IDS: Int = 15
    public const val WRITER_READ_IDS: Int = 16
    public const val WRITER_RETIRED_IDS: Int = 17
    public const val WRITER_FLAGS: Int = 18
    public const val WRITER_GLOBAL_INSERT_POINT: Int = 19
    public const val WRITER_CANVAS_CONTENTS: Int = 20
    public const val WRITER_NEXT_ARRAY_ID: Int = 21

    // The creation state's.
    public const val STATE_VARIABLE_IDS: Int = 40
    public const val STATE_FLOAT_EXPRESSION_IDS: Int = 41
    public const val STATE_INT_EXPRESSION_IDS: Int = 42
    public const val STATE_FLOAT_ARRAYS: Int = 43
    public const val STATE_LONG_ARRAYS: Int = 44
    public const val STATE_NAMED_VARIABLES: Int = 45
    public const val STATE_CLAIMED_COMPONENT_IDS: Int = 46
    public const val STATE_NEXT_COMPONENT_ID: Int = 47
    public const val STATE_LAST_COMPONENT_ID: Int = 48
    public const val STATE_DATA_ID_SCOPE: Int = 49
    public const val STATE_TOKENS: Int = 50
    public const val STATE_LATE_COMPONENT_VALUES: Int = 51

    // The canvas's.
    public const val CANVAS_PAINT: Int = 60
    public const val CANVAS_PAINT_FLAGS: Int = 61
  }
}

/**
 * LOCAL PATCH (rc-players): a map whose entries are cells of [table] in [journal] (see
 * [RcRenderJournal]): looking a key up reads its cell, putting or removing one writes it. Changes
 * through its views are not reported; whatever makes them has to say so itself.
 */
public class RcJournaledMap<K, V : Any>(
  private val table: Int,
  private val journal: () -> RcRenderJournal?,
  private val backing: MutableMap<K, V> = HashMap(),
) : MutableMap<K, V> by backing, RcRenderJournal.Owner {
  override fun get(key: K): V? {
    val value = backing[key]
    journal()?.read(table, key, value ?: RcRenderJournal.ABSENT)
    return value
  }

  override fun containsKey(key: K): Boolean = get(key) != null

  override fun put(key: K, value: V): V? {
    journal()?.write(table, key, value)
    return backing.put(key, value)
  }

  override fun remove(key: K): V? {
    journal()?.write(table, key, RcRenderJournal.ABSENT)
    return backing.remove(key)
  }

  override fun current(table: Int, key: Any?): Any? {
    @Suppress("UNCHECKED_CAST")
    return backing[key as K] ?: RcRenderJournal.ABSENT
  }

  override fun apply(table: Int, key: Any?, value: Any?) {
    @Suppress("UNCHECKED_CAST")
    if (value === RcRenderJournal.ABSENT) backing.remove(key as K)
    else backing[key as K] = value as V
  }
}

/**
 * LOCAL PATCH (rc-players): a set whose members are cells of [table]; see [RcJournaledMap]. With
 * [addReads], adding a member reads it too, for a caller that goes by whether it was added.
 */
public class RcJournaledSet<E>(
  private val table: Int,
  private val journal: () -> RcRenderJournal?,
  private val addReads: Boolean = false,
  private val backing: MutableSet<E> = HashSet(),
) : MutableSet<E> by backing, RcRenderJournal.Owner {
  override fun contains(element: E): Boolean {
    val present = element in backing
    journal()?.read(table, element, if (present) true else RcRenderJournal.ABSENT)
    return present
  }

  override fun add(element: E): Boolean {
    val added = backing.add(element)
    journal()?.let {
      if (addReads) it.read(table, element, if (added) RcRenderJournal.ABSENT else true)
      it.write(table, element, true)
    }
    return added
  }

  override fun remove(element: E): Boolean {
    journal()?.write(table, element, RcRenderJournal.ABSENT)
    return backing.remove(element)
  }

  override fun current(table: Int, key: Any?): Any? {
    @Suppress("UNCHECKED_CAST")
    return if ((key as E) in backing) true else RcRenderJournal.ABSENT
  }

  override fun apply(table: Int, key: Any?, value: Any?) {
    @Suppress("UNCHECKED_CAST")
    if (value === RcRenderJournal.ABSENT) backing.remove(key as E) else backing.add(key as E)
  }
}
