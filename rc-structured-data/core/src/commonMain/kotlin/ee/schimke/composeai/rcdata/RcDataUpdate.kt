package ee.schimke.composeai.rcdata

import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import kotlin.random.Random

/**
 * One change to a structured value. A path says what changes, with a list's elements by their keys,
 * so it means the same whatever else is in the list. What a change writes is in the value's own
 * format, as [RcDataNode.encode] gives it.
 */
@ExperimentalRcStructuredData
public sealed interface RcDataChange {
  public val path: List<RcDataStep>

  /** The scalar at [path] is [value]. */
  public data class Set(override val path: List<RcDataStep>, val value: RcDataScalar) : RcDataChange

  /**
   * The part at [path] is what [bytes] hold: the whole value for an empty path. A list's element
   * that is there keeps its place, and a new one is put before the one whose key is [before], or at
   * the end. Protobuf's repeated fields are only changed an element at a time.
   */
  public class Put(
    override val path: List<RcDataStep>,
    public val bytes: ByteArray,
    public val before: String? = null,
  ) : RcDataChange {
    override fun equals(other: Any?): Boolean =
      other is Put &&
        path == other.path &&
        before == other.before &&
        bytes.contentEquals(other.bytes)

    override fun hashCode(): Int =
      (path.hashCode() * 31 + before.hashCode()) * 31 + bytes.contentHashCode()

    override fun toString(): String = "Put(path=$path, ${bytes.size} bytes, before=$before)"
  }

  /** The element at [path] goes before the one whose key is [before], or to the end. */
  public data class Move(override val path: List<RcDataStep>, val before: String? = null) :
    RcDataChange

  /** The element at [path] is gone. */
  public data class Remove(override val path: List<RcDataStep>) : RcDataChange
}

/**
 * This value with [changes] made in order; throws [RcDataException] for one it has no place for.
 */
@ExperimentalRcStructuredData
public fun RcDataNode.with(changes: List<RcDataChange>, format: RcDataFormat): RcDataNode =
  changes.fold(this) { node, change ->
    node.with(change, format) ?: throw RcDataException("No place for $change")
  }

/**
 * This value with [change] made to a part it has, as [with] makes one; null when the row it is in
 * has gone, or the place can't hold it. A [RcDataChange.Put] adds no element here.
 */
@ExperimentalRcStructuredData
public fun RcDataNode.withPart(change: RcDataChange): RcDataNode? =
  when {
    change is RcDataChange.Set -> set(change.path, change.value)
    change.path.isEmpty() -> null
    change.path.last().let { it is RcDataStep.Key || it is RcDataStep.Index } &&
      get(change.path) == null -> null
    else ->
      try {
        with(change, format = null)
      } catch (_: RcDataException) {
        null
      }
  }

/**
 * This value with what [other] has at [path] there, or with nothing there when [other] has nothing.
 * This one as it is when it has no place for that, or the row that [path] goes through isn't in
 * [other].
 */
@ExperimentalRcStructuredData
public fun RcDataNode.withPartOf(other: RcDataNode, path: List<RcDataStep>): RcDataNode {
  val part = other.get(path)
  if (part != null) return at(path) { part } ?: this
  val missing = path.indices.first { other.get(path.take(it + 1)) == null }
  if (path[missing].let { it is RcDataStep.Key || it is RcDataStep.Index }) return this
  return at(path.dropLast(1)) { parent ->
    val step = path.last()
    parent.absent(step)?.let { parent.withChild(step, it) }
  } ?: this
}

private fun RcDataNode.with(change: RcDataChange, format: RcDataFormat?): RcDataNode? =
  when (change) {
    is RcDataChange.Set -> set(change.path, change.value)
    is RcDataChange.Put ->
      when (val step = change.path.lastOrNull()) {
        null -> format?.parse(change.bytes)
        is RcDataStep.Key ->
          inList(change.path) { list, elements, at ->
            val value = list.decodeElement(change.bytes) ?: return@inList null
            if (value.keyAt(step.by) != step.value) return@inList null
            if (at >= 0) elements.also { it[at] = value }
            else
              elements.also {
                it.add(it.place(step.by, change.before) ?: return@inList null, value)
              }
          }
        is RcDataStep.Index ->
          inList(change.path) { list, elements, at ->
            val value = list.decodeElement(change.bytes)
            if (at < 0 || value == null) null else elements.also { it[at] = value }
          }
        else -> at(change.path) { it.decode(change.bytes) }
      }
    is RcDataChange.Move ->
      inList(change.path) { _, elements, at ->
        val by = (change.path.last() as? RcDataStep.Key)?.by
        if (at < 0 || by == null) return@inList null
        if (elements[at].keyAt(by) == change.before) return@inList elements
        val moved = elements.removeAt(at)
        elements.also { it.add(it.place(by, change.before) ?: return@inList null, moved) }
      }
    is RcDataChange.Remove ->
      inList(change.path) { _, elements, at ->
        if (at < 0) null else elements.also { it.removeAt(at) }
      }
  }

/** Where in this list an element goes to be before the one with the key [before]. */
private fun List<RcDataNode>.place(by: RcDataStep, before: String?): Int? =
  if (before == null) size else indexOfFirst { it.keyAt(by) == before }.takeIf { it >= 0 }

/** This value with [change]'s answer in place of the part at [path], which may be missing. */
private fun RcDataNode.at(
  path: List<RcDataStep>,
  change: (RcDataNode) -> RcDataNode?,
): RcDataNode? {
  if (path.isEmpty()) return change(this)
  val step = path.first()
  val part = child(step) ?: absent(step) ?: return null
  return part.at(path.subList(1, path.size), change)?.let { withChild(step, it) }
}

/** [change]s the elements of the list that [path]'s last step is in, given where that one is. */
private inline fun RcDataNode.inList(
  path: List<RcDataStep>,
  crossinline change:
    (list: RcDataNode, elements: MutableList<RcDataNode>, at: Int) -> List<RcDataNode>?,
): RcDataNode? {
  val step = path.lastOrNull() ?: return null
  return at(path.dropLast(1)) { list ->
    val elements = list.elements.toMutableList()
    change(list, elements, elements.positionOf(step))?.let(list::withElements)
  }
}

/**
 * Which value of a source a player holds: [revision] of the numbering [feed] names. A feed's id is
 * random, so one that started again is another.
 */
@ExperimentalRcStructuredData public data class RcDataRevision(val feed: Long, val revision: Long)

/**
 * Changes that make [source], in [format], the revision [to] of its feed. They are for a player
 * that holds the revision [from] of the same feed; with none, for any player, and the first change
 * puts the whole value.
 *
 * It carries no document's ids, so it can come by the stream the document came by or another way,
 * and by both: a player takes the first and passes over the second.
 */
@ExperimentalRcStructuredData
public data class RcDataUpdate(
  val source: String,
  val format: String,
  val to: RcDataRevision,
  val from: Long?,
  val changes: List<RcDataChange>,
) {
  public fun encode(): ByteArray {
    val out = RcWireWriter()
    out.writeU8(VERSION)
    out.writeUtf8(source)
    out.writeUtf8(format)
    out.writeLong(to.feed)
    out.writeLong(to.revision)
    out.writeBoolean(from != null)
    if (from != null) out.writeLong(from)
    out.writeInt(changes.size)
    changes.forEach { out.writeChange(it) }
    return out.toByteArray()
  }

  /** What a player that holds [held] of [source] does with this. */
  public fun against(held: RcDataRevision?): RcDataUpdateResult =
    when {
      held?.feed == to.feed && held.revision >= to.revision -> RcDataUpdateResult.AlreadyHeld
      from == null || held == RcDataRevision(to.feed, from) -> RcDataUpdateResult.Applied
      else -> RcDataUpdateResult.Missing
    }

  public companion object {
    private const val VERSION = 1

    /** Reads what [encode] wrote; throws [IllegalArgumentException] for anything else. */
    public fun decode(bytes: ByteArray): RcDataUpdate {
      val input = RcWireReader(bytes, RcWireLimits())
      val version = input.readU8("version")
      if (version != VERSION) input.fail("version", "Unknown version $version")
      val source = input.readUtf8("source")
      val format = input.readUtf8("format")
      val to = RcDataRevision(input.readLong("feed"), input.readLong("revision"))
      val from = if (input.readBoolean("hasFrom")) input.readLong("from") else null
      val changes = List(input.readCount("changes", MaxChanges)) { input.readChange() }
      input.ensureExhausted()
      return RcDataUpdate(source, format, to, from, changes)
    }
  }
}

/** What came of an [RcDataUpdate]. */
@ExperimentalRcStructuredData
public enum class RcDataUpdateResult {
  Applied,
  /** It makes a revision the player has: it came another way first. */
  AlreadyHeld,
  /** Changes before it are missing, or it is of another feed: ask for [RcDataFeed.since]. */
  Missing,
}

/**
 * The end that changes a [source]: a [value], which [revision] of its feed that is, and the last
 * changes, to bring a player that missed some up to date. Each change makes another feed.
 */
@ExperimentalRcStructuredData
public class RcDataFeed
private constructor(
  public val source: String,
  public val format: RcDataFormat,
  public val value: RcDataNode,
  public val revision: RcDataRevision,
  private val keep: Int,
  private val kept: List<RcDataUpdate>,
) {
  /** A new feed of [value], which keeps the last [keep] changes. */
  public constructor(
    source: String,
    format: RcDataFormat,
    value: RcDataNode,
    keep: Int = 256,
    feed: Long = Random.nextLong(),
  ) : this(source, format, value, RcDataRevision(feed, 0), keep, emptyList())

  /** This with [changes] made in order; throws [RcDataException] for one with no place. */
  public fun changed(changes: List<RcDataChange>): RcDataFeed {
    val to = revision.copy(revision = revision.revision + 1)
    val update = RcDataUpdate(source, format.id, to, revision.revision, changes)
    val value = value.with(changes, format)
    return RcDataFeed(source, format, value, to, keep, (kept + update).takeLast(keep))
  }

  public fun changed(vararg changes: RcDataChange): RcDataFeed = changed(changes.toList())

  /**
   * What brings a player that holds [held] up to date: the changes since, while they are kept and
   * not more than a player reads in one update, or else the whole value. Null when it is up to
   * date.
   */
  public fun since(held: RcDataRevision?): RcDataUpdate? {
    if (held == revision) return null
    val from = kept.indexOfFirst { it.from == held?.revision }
    if (held == null || held.feed != revision.feed || from < 0) return snapshot()
    val missed = kept.drop(from)
    if (missed.sumOf { it.changes.size.toLong() } > MaxChanges) return snapshot()
    val changes = missed.flatMap { it.changes }
    return RcDataUpdate(source, format.id, revision, held.revision, changes)
  }

  /** The whole value, for any player. */
  public fun snapshot(): RcDataUpdate =
    RcDataUpdate(
      source,
      format.id,
      revision,
      null,
      listOf(RcDataChange.Put(emptyList(), value.encode())),
    )
}

/** What a player tells the creator of this. */
@ExperimentalRcStructuredData
public fun RcDataEvent.toMessage(): RcDataMessage =
  when (this) {
    is RcDataEvent.Write -> RcDataMessage.Write(source, path, value)
    is RcDataEvent.Action -> RcDataMessage.Action(name, source, path)
  }

/** What a stream's player tells the creator of the data it shows. */
@ExperimentalRcStructuredData
public sealed interface RcDataMessage {
  /**
   * The revision it holds of each source: said first, and again when an [RcDataUpdate] was not one
   * for it. The creator sends what it lacks.
   */
  public data class Held(val revisions: Map<String, RcDataRevision>) : RcDataMessage

  /** The document wrote [value] at [path], and shows it. */
  public data class Write(
    val source: String,
    val path: List<RcDataStep>,
    val value: RcDataScalar,
  ) : RcDataMessage

  /** The document called the action [name] with the part at [path]. */
  public data class Action(
    val name: String,
    val source: String,
    val path: List<RcDataStep>,
  ) : RcDataMessage

  public fun encode(): ByteArray {
    val out = RcWireWriter()
    when (this) {
      is Held -> {
        out.writeU8(MESSAGE_HELD)
        out.writeInt(revisions.size)
        for ((source, held) in revisions) {
          out.writeUtf8(source)
          out.writeLong(held.feed)
          out.writeLong(held.revision)
        }
      }
      is Write -> {
        out.writeU8(MESSAGE_WRITE)
        out.writeUtf8(source)
        out.writeChange(RcDataChange.Set(path, value))
      }
      is Action -> {
        out.writeU8(MESSAGE_ACTION)
        out.writeUtf8(name)
        out.writeUtf8(source)
        out.writeSteps(path)
      }
    }
    return out.toByteArray()
  }

  public companion object {
    /** Reads what [encode] wrote; throws [IllegalArgumentException] for anything else. */
    public fun decode(bytes: ByteArray): RcDataMessage {
      val input = RcWireReader(bytes, RcWireLimits())
      val message =
        when (val kind = input.readU8("message")) {
          MESSAGE_HELD ->
            Held(
              List(input.readCount("sources", MaxSources)) {
                  val source = input.readUtf8("source")
                  source to RcDataRevision(input.readLong("feed"), input.readLong("revision"))
                }
                .toMap(),
            )
          MESSAGE_WRITE -> {
            val source = input.readUtf8("source")
            val change =
              input.readChange() as? RcDataChange.Set ?: input.fail("change", "Not a value")
            Write(source, change.path, change.value)
          }
          MESSAGE_ACTION ->
            Action(
              input.readUtf8("name"),
              input.readUtf8("source"),
              input.readSteps("path", MaxDataBytes),
            )
          else -> input.fail("message", "Unknown message $kind")
        }
      input.ensureExhausted()
      return message
    }
  }
}

private const val MaxSources = 1_000

private const val MESSAGE_HELD = 1
private const val MESSAGE_WRITE = 2
private const val MESSAGE_ACTION = 3

private const val MaxChanges = 100_000

private const val CHANGE_SET = 0
private const val CHANGE_PUT = 1
private const val CHANGE_MOVE = 2
private const val CHANGE_REMOVE = 3

private fun RcWireWriter.writeChange(change: RcDataChange) {
  when (change) {
    is RcDataChange.Set -> {
      writeU8(CHANGE_SET)
      writeSteps(change.path)
      writeU8(change.value.type.wire)
      when (val value = change.value) {
        is RcDataScalar.Text -> writeUtf8(value.value)
        is RcDataScalar.Integer -> writeInt(value.value)
        is RcDataScalar.Float -> writeInt(value.value.toRawBits())
        is RcDataScalar.Boolean -> writeBoolean(value.value)
      }
    }
    is RcDataChange.Put -> {
      writeU8(CHANGE_PUT)
      writeSteps(change.path)
      writeByteArray(change.bytes)
      writeBefore(change.before)
    }
    is RcDataChange.Move -> {
      writeU8(CHANGE_MOVE)
      writeSteps(change.path)
      writeBefore(change.before)
    }
    is RcDataChange.Remove -> {
      writeU8(CHANGE_REMOVE)
      writeSteps(change.path)
    }
  }
}

/** Its texts and keys are the data's own, so they may be as long as a value. */
private fun RcWireReader.readChange(): RcDataChange =
  when (val kind = readU8("change")) {
    CHANGE_SET ->
      RcDataChange.Set(
        readSteps("path", MaxDataBytes),
        when (val type = readType("valueType")) {
          RcDataType.Text -> RcDataScalar.Text(readUtf8("value", MaxDataBytes))
          RcDataType.Integer -> RcDataScalar.Integer(readInt("value"))
          RcDataType.Float -> RcDataScalar.Float(Float.fromBits(readInt("value")))
          RcDataType.Boolean -> RcDataScalar.Boolean(readBoolean("value"))
          else -> fail("valueType", "$type cannot be written")
        },
      )
    CHANGE_PUT ->
      RcDataChange.Put(
        readSteps("path", MaxDataBytes),
        readByteArray("value", MaxDataBytes),
        readBefore(),
      )
    CHANGE_MOVE -> RcDataChange.Move(readSteps("path", MaxDataBytes), readBefore())
    CHANGE_REMOVE -> RcDataChange.Remove(readSteps("path", MaxDataBytes))
    else -> fail("change", "Unknown change $kind")
  }

private fun RcWireWriter.writeBefore(before: String?) {
  writeBoolean(before != null)
  if (before != null) writeUtf8(before)
}

private fun RcWireReader.readBefore(): String? =
  if (readBoolean("hasBefore")) readUtf8("before", MaxDataBytes) else null
