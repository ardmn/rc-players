package ee.schimke.composeai.rcdata.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import ee.schimke.composeai.rcdata.ExperimentalRcStructuredData
import ee.schimke.composeai.rcdata.RcDataChange
import ee.schimke.composeai.rcdata.RcDataEvent
import ee.schimke.composeai.rcdata.RcDataException
import ee.schimke.composeai.rcdata.RcDataExpansion
import ee.schimke.composeai.rcdata.RcDataFormat
import ee.schimke.composeai.rcdata.RcDataHostAction
import ee.schimke.composeai.rcdata.RcDataMessage
import ee.schimke.composeai.rcdata.RcDataNode
import ee.schimke.composeai.rcdata.RcDataParts
import ee.schimke.composeai.rcdata.RcDataRevision
import ee.schimke.composeai.rcdata.RcDataScalar
import ee.schimke.composeai.rcdata.RcDataSource
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.RcDataType
import ee.schimke.composeai.rcdata.RcDataUpdate
import ee.schimke.composeai.rcdata.RcDataUpdateResult
import ee.schimke.composeai.rcdata.RcDataValue
import ee.schimke.composeai.rcdata.RcDataWrite
import ee.schimke.composeai.rcdata.RcJson
import ee.schimke.composeai.rcdata.RcProtobuf
import ee.schimke.composeai.rcdata.RcStructuredData
import ee.schimke.composeai.rcdata.RcXml
import ee.schimke.composeai.rcdata.get
import ee.schimke.composeai.rcdata.readOr
import ee.schimke.composeai.rcdata.set
import ee.schimke.composeai.rcdata.toMessage
import ee.schimke.composeai.rcdata.with
import ee.schimke.composeai.rcdata.withPart
import ee.schimke.composeai.rcdata.withPartOf
import ee.schimke.composeai.rcexpansion.RcExpansionRewriter
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcExtensionConnection
import ee.schimke.composeai.rcplayer.compose.RcExtensionSession
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtension
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcplayer.compose.RcPlayerTheme
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.runtime.RcDocumentRewriter
import ee.schimke.composeai.rcplayer.runtime.RcExtensionValues
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.concurrent.atomics.AtomicReference
import kotlin.concurrent.atomics.ExperimentalAtomicApi

/**
 * The host's data, by the name documents read it by. A document is not needed: a stream's versions
 * may declare sources as they go, and each reads what is here for it, or its own initial value.
 *
 * Compose observes it, so a player over it follows [update].
 */
@OptIn(ExperimentalAtomicApi::class)
@Stable
@ExperimentalRcStructuredData
public class RcDataSources(
  data: Map<String, ByteArray> = emptyMap(),
  private val formats: List<RcDataFormat> = Formats,
) {
  /** A source's value: a node, or the bytes of one until the format to read them in is known. */
  private class Held(
    val node: RcDataNode?,
    val bytes: ByteArray? = null,
    /** The document's initial value that a document's write made this from; null if a host's. */
    val writtenOver: ByteArray? = null,
    /** What the last [RcDataUpdate] made it; null when a host's whole value replaced that. */
    val revision: RcDataRevision? = null,
    /** What the host or its updates made it, before [writes]. */
    val given: RcDataNode? = node,
    /** What was written here since, in order, and shows over [given]. */
    val writes: List<LocalWrite> = emptyList(),
    /** The feeds that others replaced since: nothing more comes of them. */
    val former: Set<Long> = emptySet(),
  )

  /** A [change] made here; [hold] keeps it there when an update changes the same part. */
  private class LocalWrite(
    val change: RcDataChange,
    val hold: RcDataHold? = null,
    /** Steps from [path] to what is in a whole part, but was answered after it was written. */
    val answered: Set<List<RcDataStep>> = emptySet(),
    /** Which of the changes that [RcDataHold.again] works out this is. */
    val index: Int = 0,
  ) {
    val path: List<RcDataStep>
      get() = change.path

    fun at(path: List<RcDataStep>) =
      when (change) {
        is RcDataChange.Set -> LocalWrite(change.copy(path = path), hold, index = index)
        is RcDataChange.Put ->
          LocalWrite(RcDataChange.Put(path, change.bytes), hold, answered, index)
        else -> this
      }

    /** This with what it changes to worked out again, where it is. */
    fun of(change: RcDataChange) = LocalWrite(change, hold, answered, index).at(path)

    /** This without what it has at each of [paths] that is in it. */
    fun except(paths: Set<List<RcDataStep>>): LocalWrite {
      val inside =
        paths
          .filter { it.size > path.size && it.take(path.size) == path }
          .map { it.drop(path.size) }
      return if (inside.isEmpty()) this else LocalWrite(change, hold, answered + inside, index)
    }
  }

  private class Parsed(val format: String, val bytes: ByteArray, val node: RcDataNode?)

  private val held = mutableStateMapOf<String, Held>()

  /** Each source as the last document played declares it. */
  private val declared = mutableStateMapOf<String, RcDataSource>()

  /** What the bytes of each source last read as. The host may update on another thread. */
  private val parsed = AtomicReference<Map<String, Parsed>>(emptyMap())

  init {
    data.forEach { (source, value) -> update(source, value) }
  }

  /** The sources the document played reads: each one's name and its format's id. */
  public val sourceFormats: Map<String, String>
    get() = declared.mapValues { it.value.format }

  /**
   * The current value of [source], with the document's own writes; null while it has none, and for
   * a source no document has declared yet. Compose observes it.
   */
  public fun data(source: String): RcDataNode? = declared[source]?.let(::data)

  /** The current value of [source], which a document declares. */
  internal fun data(source: RcDataSource): RcDataNode? {
    val held = held[source.name]
    val current =
      held?.takeIf { it.writtenOver == null || it.writtenOver.contentEquals(source.initial) }
        ?: return parse(source, source.initial)
    return if (current.bytes == null) current.node else parse(source, current.bytes)
  }

  /**
   * Replaces the value of [source] by [bytes], in the format the document declares for it. Bytes
   * the format refuses throw [RcDataException] here once a document has declared the source, and
   * read as no value when it is declared later.
   */
  public fun update(source: String, bytes: ByteArray) {
    declared[source]?.let { declaration ->
      remember(source, Parsed(declaration.format, bytes, format(declaration)?.parse(bytes)))
    }
    held[source] = Held(null, bytes)
  }

  /** Replaces the value of [source] by [data], which may be a host's own kind of [RcDataNode]. */
  public fun update(source: String, data: RcDataNode?) {
    held[source] = Held(data)
  }

  /**
   * Takes [update], whichever way it came: over a stream, in a push message, from the app's own
   * connection. One that came another way already, or that changes before it are missing for,
   * changes nothing.
   *
   * What the document wrote itself stays until an update changes the same part, or until its [hold]
   * is released. Throws [RcDataException] for an update its source's value has no place for, and
   * one in a format that is not among these.
   */
  public fun apply(update: RcDataUpdate): RcDataUpdateResult {
    val name = update.source
    val result = update.against(held[name]?.revision)
    if (result != RcDataUpdateResult.Applied) return result
    val format =
      formats.firstOrNull { it.id == update.format }
        ?: throw RcDataException("No format \"${update.format}\" for \"$name\"")
    val whole = update.changes.firstOrNull() as? RcDataChange.Put
    val value =
      if (update.from == null) {
        if (whole == null || whole.path.isNotEmpty()) {
          throw RcDataException("An update for any revision puts the whole value first")
        }
        format.parse(whole.bytes).with(update.changes.drop(1), format)
      } else {
        // The document's own writes first, so a change of the same part is the one that shows, by
        // whatever path each names it, and one that moves a row takes them with it.
        val last = held.getValue(name)
        val written =
          last.writes
            .filter { it.hold == null }
            .fold(last.given) { node, write ->
              node?.withPart(write.change) ?: node
            }
        checkNotNull(written).with(update.changes, format)
      }
    val last = held[name]
    val replaced = last?.revision?.feed?.takeIf { it != update.to.feed }
    val former = last?.former.orEmpty() + listOfNotNull(replaced) - update.to.feed
    val all =
      last?.writes.orEmpty().map { write ->
        val path = last?.given?.keyed(write.path, update.changes) ?: write.path
        if (path == write.path) write else write.at(path)
      }
    val writes = all.without { hold ->
      // One that nothing holds is in the value now, or in none that is left. An answer of another
      // feed's is one that this feed is instead of.
      hold == null ||
        (replaced != null && hold.after.let { it != null && it.feed != update.to.feed }) ||
        hold.endsWith(update.to, former)
    }
    held[name] = shown(value, writes, update.to, former = former)
    return result
  }

  /**
   * Shows [value] at [path] of [source] over whatever updates make of it, until the hold is
   * released: a change that was asked for, while the answer is on its way. A write the document
   * just made there is the same one. Null when the source has no place for it.
   *
   * [by] is another path to the same part, one that names a row by its key where [path] has it by
   * its place: the value then stays with the row when a whole new value has it somewhere else.
   */
  public fun hold(
    source: String,
    path: List<RcDataStep>,
    value: RcDataScalar,
    by: List<RcDataStep> = path,
  ): RcDataHold? = hold(source, RcDataChange.Set(path, value), by)

  /** As the other [hold], for a [change] that sets a scalar or puts a whole part. */
  public fun hold(
    source: String,
    change: RcDataChange,
    by: List<RcDataStep> = change.path,
  ): RcDataHold? {
    require(change is RcDataChange.Set || change is RcDataChange.Put) { "$change can't be held" }
    val current = held[source]
    val hold = RcDataHold(this, source)
    val last = current?.writes?.lastOrNull()
    if (current != null && last != null && last.hold == null && last.change == change) {
      held[source] = current.with(current.writes.dropLast(1) + LocalWrite(change, hold).at(by))
      return hold
    }
    return hold.takeIf { show(source, change, LocalWrite(change, hold).at(by)) }
  }

  /**
   * As the other [hold], for [changes] made together that follow from the data: [again] works them
   * out from what they are made over, each time that is another value. They are in the order of
   * [changes], and one is null to stay as it is. [by] has the path of each, as in the other.
   *
   * That is wrong for data with the outcome in it already, where a count would go up twice. So say
   * with [RcDataHold.mayBeIn] from when it may be: from then on they stay as they last were.
   */
  public fun hold(
    source: String,
    changes: List<RcDataChange>,
    by: List<List<RcDataStep>> = changes.map { it.path },
    again: (RcDataNode) -> List<RcDataChange?>,
  ): RcDataHold? {
    val hold = RcDataHold(this, source, again)
    val shown = changes.mapIndexed { index, change ->
      require(change is RcDataChange.Set || change is RcDataChange.Put) { "$change can't be held" }
      show(source, change, LocalWrite(change, hold, index = index).at(by[index]))
    }
    return hold.takeIf { true in shown }
  }

  /** Shows [write], which is [change] by another path; false when there is no place for it. */
  private fun show(source: String, change: RcDataChange, write: LocalWrite): Boolean {
    val current = held[source]
    val declaration = declared[source]
    val base = current?.node ?: declaration?.let(::data)
    val next = base?.withPart(change) ?: return false
    if (current != null && current.bytes == null)
      held[source] = current.with(current.writes + write)
    else write(declaration ?: return false, write, next)
    return true
  }

  /** Works out again what [hold] shows. */
  internal fun showAgain(hold: RcDataHold) {
    val current = held[hold.source] ?: return
    if (current.writes.any { it.hold === hold }) held[hold.source] = current.with(current.writes)
  }

  /**
   * Makes [change], which sets a scalar or puts a whole part, as a write of the document's own: it
   * stays until an update changes the same part. False when [source] has no place for it.
   */
  public fun write(source: String, change: RcDataChange): Boolean {
    require(change is RcDataChange.Set || change is RcDataChange.Put) { "$change can't be written" }
    val current = held[source]
    val write = LocalWrite(change)
    val declaration = declared[source]
    val next = (current?.node ?: declaration?.let(::data))?.withPart(change) ?: return false
    if (current != null && current.bytes == null) {
      held[source] =
        current.with(current.writes.filter { it.hold != null || it.path != write.path } + write)
    } else write(declaration ?: return false, write, next)
    return true
  }

  internal fun release(hold: RcDataHold) {
    val current = held[hold.source] ?: return
    val after = hold.after
    val revision = current.revision
    if (after != null && (revision == null || !hold.endsWith(revision, current.former))) return
    // With no revision it was refused, or never made: an earlier one shows again.
    val writes =
      if (after == null) current.writes.filter { it.hold !== hold }
      else current.writes.without { it === hold }
    if (writes.size < current.writes.size) held[hold.source] = current.with(writes)
  }

  /**
   * These without those whose hold [ended], and without what each of them was written over: that is
   * older than what the value has now, whether its own answer is here or not. One it was written
   * inside of keeps the rest of what it wrote.
   */
  private fun List<LocalWrite>.without(ended: (RcDataHold?) -> Boolean): List<LocalWrite> {
    val gone = HashSet<List<RcDataStep>>()
    return asReversed()
      .mapNotNull { write ->
        if (ended(write.hold)) gone += write.path
        if (gone.any { it == write.path.take(it.size) }) null else write.except(gone)
      }
      .asReversed()
  }

  private fun Held.with(writes: List<LocalWrite>) =
    shown(given, writes, revision, writtenOver, former)

  /** [given] with [writes] made over it: one whose part has gone shows nowhere. */
  private fun shown(
    given: RcDataNode?,
    writes: List<LocalWrite>,
    revision: RcDataRevision?,
    writtenOver: ByteArray? = null,
    former: Set<Long> = emptySet(),
  ): Held {
    var node = given
    var hold: RcDataHold? = null
    var changes: List<RcDataChange?>? = null
    val made = writes.map { write ->
      if (write.hold !== hold) {
        hold = write.hold
        // Those made together all follow from what the first of them is made over.
        val again = hold?.again?.takeIf { hold?.mayRunOver(revision) == true }
        changes = node?.let { again?.invoke(it) }
      }
      val now = changes?.get(write.index)?.let(write::of) ?: write
      node = node?.let { over(it, now, given) }
      now
    }
    return Held(
      node,
      writtenOver = writtenOver,
      revision = revision,
      given = given,
      writes = made,
      former = former,
    )
  }

  /** [node] with [write] made over it, but for what was answered since, which is as in [given]. */
  private fun over(node: RcDataNode, write: LocalWrite, given: RcDataNode?): RcDataNode {
    val written = node.withPart(write.change) ?: return node
    if (given == null) return written
    return write.answered.fold(written) { all, steps ->
      all.withPartOf(given, write.path + steps)
    }
  }

  /** The revision held of each source that updates made. */
  public val revisions: Map<String, RcDataRevision>
    get() = buildMap { held.forEach { (name, value) -> value.revision?.let { put(name, it) } } }

  /** Takes [data], what [value] written at [path] made of [source]. */
  internal fun write(
    source: RcDataSource,
    path: List<RcDataStep>,
    value: RcDataScalar,
    data: RcDataNode,
  ): Unit = write(source, LocalWrite(RcDataChange.Set(path, value)), data)

  private fun write(source: RcDataSource, write: LocalWrite, data: RcDataNode) {
    val before = data(source)
    val current =
      held[source.name]?.takeIf {
        it.writtenOver == null || it.writtenOver.contentEquals(source.initial)
      }
    val fromInitial = current == null || current.writtenOver != null
    // Only the last one says anything, unless one is held.
    val earlier = current?.writes.orEmpty().filter { it.hold != null || it.path != write.path }
    held[source.name] =
      Held(
        data,
        writtenOver = source.initial.takeIf { fromInitial },
        revision = current?.revision,
        given = if (current == null || current.bytes != null) before else current.given,
        writes = earlier + write,
        former = current?.former.orEmpty(),
      )
  }

  /** Notes the sources [document] declares, and drops the writes made to values it changed. */
  internal fun declare(document: RcDocument) {
    val sources = document.operations.filterIsInstance<RcDataSource>().associateBy { it.name }
    for ((name, source) in sources) if (declared[name] != source) declared[name] = source
    for (name in declared.keys.toList()) if (name !in sources) declared.remove(name)
    for ((name, value) in held.entries.toList()) {
      val writtenOver = value.writtenOver ?: continue
      if (!writtenOver.contentEquals(sources[name]?.initial)) held.remove(name)
    }
  }

  internal fun format(source: RcDataSource): RcDataFormat? = formats.firstOrNull {
    it.id == source.format
  }

  private fun parse(source: RcDataSource, bytes: ByteArray): RcDataNode? {
    val last = parsed.load()[source.name]
    if (last != null && last.format == source.format && last.bytes.contentEquals(bytes)) {
      return last.node
    }
    val node =
      try {
        if (bytes.isEmpty()) null else format(source)?.parse(bytes)
      } catch (_: RcDataException) {
        null
      }
    remember(source.name, Parsed(source.format, bytes, node))
    return node
  }

  private fun remember(source: String, value: Parsed) {
    while (true) {
      val last = parsed.load()
      if (parsed.compareAndSet(last, last + (source to value))) return
    }
  }

  public companion object {
    /** The formats a document's sources may be in unless it is given others. */
    public val Formats: List<RcDataFormat> = listOf(RcJson, RcProtobuf, RcXml)
  }
}

/** What [RcDataSources.hold] shows. To be used where the sources are: on the main thread. */
@ExperimentalRcStructuredData
public class RcDataHold
internal constructor(
  private val sources: RcDataSources,
  internal val source: String,
  /** Works out the changes from what they are made over; null when they stay as they are. */
  internal val again: ((RcDataNode) -> List<RcDataChange?>)? = null,
) {
  internal var after: RcDataRevision? = null
    private set

  /** Whether data may have the outcome in it, and up to where it is known not to. */
  private var asked = false
  private var without: RcDataRevision? = null

  /**
   * From now on the data may have the outcome in it already, all but what is at the revision
   * [without] or before it. Null when that isn't known of any.
   */
  public fun mayBeIn(without: RcDataRevision?) {
    asked = true
    this.without = without
    if (without != null) sources.showAgain(this)
  }

  internal fun mayRunOver(revision: RcDataRevision?): Boolean =
    !asked ||
      without.let {
        it != null && it.feed == revision?.feed && revision.revision <= it.revision
      }

  /**
   * Shows what updates made of the data again, at once, or with the update that brings it to the
   * revision [after]: the one that has the answer in it, so nothing older shows in between. Once
   * another feed has taken the place of that revision's, as when the creator started again, the
   * data is that feed's and this ends too.
   */
  public fun release(after: RcDataRevision? = null) {
    this.after = after
    sources.release(this)
  }

  internal fun endsWith(revision: RcDataRevision, former: Set<Long>): Boolean = after.let {
    it != null &&
      (it.feed in former || it.feed == revision.feed && it.revision <= revision.revision)
  }
}

/**
 * [path] with the elements it has by their places by their keys instead, in the lists that
 * [changes] know the elements of by key: those may move them.
 */
private fun RcDataNode.keyed(
  path: List<RcDataStep>,
  changes: List<RcDataChange>,
): List<RcDataStep> {
  val keyed = path.toMutableList()
  for ((at, step) in path.withIndex()) {
    if (step !is RcDataStep.Index) continue
    val list = keyed.subList(0, at).toList()
    val by =
      changes.firstNotNullOfOrNull { change ->
        (change.path.getOrNull(at) as? RcDataStep.Key)?.by?.takeIf {
          change.path.subList(0, at) == list
        }
      } ?: continue
    val key = get(list + step + by)?.scalar(RcDataType.Text) as? RcDataScalar.Text ?: continue
    keyed[at] = RcDataStep.Key(by, key.value)
  }
  return keyed
}

/**
 * A document that uses `RcStructuredData`'s operations, and the data it shows. Hand it to
 * [RcDataPlayer] and call [update] with each new value: everything the document reads from it
 * changes, and what it does not keeps its state.
 */
@Stable
@ExperimentalRcStructuredData
public class RcDataDocument(
  bytes: ByteArray,
  data: Map<String, ByteArray> = emptyMap(),
  formats: List<RcDataFormat> = RcDataSources.Formats,
) {
  internal val document: RcDocument =
    RcDocumentCodec.decode(bytes, RcWireExtensions(RcStructuredData))

  public val sources: RcDataSources = RcDataSources(formats = formats)

  init {
    val declared = document.operations.filterIsInstance<RcDataSource>()
    for ((name, same) in declared.groupBy { it.name }) {
      if (same.distinctBy { it.format }.size > 1) {
        throw RcDataException("The source \"$name\" is declared in two formats")
      }
      val format =
        sources.format(same[0])
          ?: throw RcDataException("No format \"${same[0].format}\" for \"$name\"")
      if (same[0].initial.isNotEmpty()) format.parse(same[0].initial)
    }
    sources.declare(document)
    data.forEach { (source, value) -> update(source, value) }
  }

  /** The sources the document reads: each one's name and its format's id. */
  public val sourceFormats: Map<String, String>
    get() = sources.sourceFormats

  /** [RcDataSources.data] of [source]. */
  public fun data(source: String): RcDataNode? = sources.data(source)

  /** [RcDataSources.update] of [source]. */
  public fun update(source: String, bytes: ByteArray): Unit = sources.update(source, bytes)

  /** [RcDataSources.update] of [source]. */
  public fun update(source: String, data: RcDataNode?): Unit = sources.update(source, data)
}

/**
 * The player's half of structured data, over the host's [data]: any player given it in its
 * [RcPlayerExtensions], a stream's included, makes the document follow the data as [RcDataPlayer]
 * does. [onEvent] hears what the document did with the data.
 *
 * Over a stream it takes the creator's [RcDataUpdate]s, tells it which revisions [data] holds, and
 * what the document did with the data. The same updates may come another way too
 * ([RcDataSources.apply]). Players that share one tell the creator of the last that connected.
 *
 * With [tellsCreator] false only [onEvent] hears what the document did: for one that has its own
 * way to the creator.
 */
@ExperimentalRcStructuredData
public class RcDataExtension(
  private val data: RcDataSources,
  private val tellsCreator: Boolean = true,
  private val onEvent: (RcDataEvent) -> Unit = {},
) : RcPlayerExtension {
  override val wire: RcWireExtension
    get() = RcStructuredData

  override fun createRewriter(extensions: RcWireExtensions): RcDocumentRewriter {
    val expanding = RcExpansionRewriter(wire.id, extensions) { RcDataExpansion(data::data) }
    return object : RcDocumentRewriter by expanding {
      override fun played(document: RcDocument) = data.declare(document)
    }
  }

  override fun createSession(document: RcDocument, state: RcPlayerState): RcExtensionSession =
    RcDataSession(document, data) { event ->
      if (tellsCreator) creator?.invoke(event.toMessage())
      onEvent(event)
    }

  /** Tells the creator of the stream this last connected to. */
  private var creator: ((RcDataMessage) -> Unit)? = null

  override fun connect(send: (payload: ByteArray) -> Unit): RcExtensionConnection {
    val tell = { message: RcDataMessage -> send(message.encode()) }
    creator = tell
    tell(RcDataMessage.Held(data.revisions))
    return object : RcExtensionConnection {
      override fun receive(payload: ByteArray) {
        val update =
          try {
            RcDataUpdate.decode(payload)
          } catch (_: IllegalArgumentException) {
            return
          }
        val lacking =
          try {
            if (data.apply(update) == RcDataUpdateResult.Missing) data.revisions else null
          } catch (_: RcDataException) {
            // The value held is not the one it changes: the whole one is, unless this was it.
            if (update.from == null) null else data.revisions - update.source
          }
        lacking?.let { tell(RcDataMessage.Held(it)) }
      }

      override fun close() {
        if (creator === tell) creator = null
      }
    }
  }
}

/** The document's value [id] as an action writes it into a part of [type]. */
@ExperimentalRcStructuredData
public fun RcPlayerState.dataScalar(id: Int, type: RcDataType): RcDataScalar =
  when (type) {
    RcDataType.Text -> RcDataScalar.Text(currentText(id).orEmpty())
    RcDataType.Float -> RcDataScalar.Float(float(id) ?: 0f)
    RcDataType.Boolean -> RcDataScalar.Boolean((integer(id) ?: 0) != 0)
    else -> RcDataScalar.Integer(integer(id) ?: 0)
  }

/** Sets the value [operation] declares to what [part], the part of the data it reads, has. */
@ExperimentalRcStructuredData
public fun RcExtensionValues.setData(operation: RcDataValue, part: RcDataNode?) {
  val value = part.readOr(operation.fallback, operation.type)
  when (operation.type) {
    RcDataType.Text -> setText(operation.id, (value as? RcDataScalar.Text)?.value.orEmpty())
    RcDataType.Float -> setFloat(operation.id, (value as? RcDataScalar.Float)?.value ?: 0f)
    else ->
      setInteger(
        operation.id,
        when (value) {
          is RcDataScalar.Integer -> value.value
          is RcDataScalar.Boolean -> if (value.value) 1 else 0
          else -> 0
        },
      )
  }
}

private class RcDataSession(
  document: RcDocument,
  private val data: RcDataSources,
  private val onEvent: (RcDataEvent) -> Unit,
) : RcExtensionSession {
  private val parts = RcDataParts().also { document.operations.forEach(it::add) }

  override fun evaluate(operation: RcExtensionOperation, values: RcExtensionValues) {
    if (operation !is RcDataValue) return
    val part = parts[operation.refId]
    values.setData(operation, part?.node(data.data(part.declaration)))
  }

  override fun perform(operation: RcExtensionOperation, values: RcExtensionValues) {
    when (operation) {
      is RcDataWrite -> {
        val part = parts[operation.refId] ?: return
        val value = values.state.dataScalar(operation.valueId, operation.type)
        // Null where the element it is in has gone.
        val next = data.data(part.declaration)?.set(part.path, value) ?: return
        data.write(part.declaration, part.path, value, next)
        onEvent(RcDataEvent.Write(part.source, part.path, value, next))
      }
      is RcDataHostAction -> {
        val part = parts[operation.refId] ?: return
        val held = part.node(data.data(part.declaration))
        onEvent(RcDataEvent.Action(operation.name, part.source, part.path, held))
      }
      else -> Unit
    }
  }
}

/**
 * Plays [document]: [RcComposePlayer] with an [RcDataExtension] over its data. This is the opt-in.
 *
 * [onDataEvent] hears what the document did with its data: a value it wrote, which is already in
 * [RcDataDocument.data], or a part of the data it called the host with. [onEvent] hears every other
 * event.
 */
@Composable
@ExperimentalRcStructuredData
public fun RcDataPlayer(
  document: RcDataDocument,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  onEvent: (RcPlayerEvent) -> Unit = {},
  onDataEvent: (RcDataEvent) -> Unit = {},
) {
  val latestOnDataEvent by rememberUpdatedState(onDataEvent)
  val extensions =
    remember(document) {
      RcPlayerExtensions(RcDataExtension(document.sources) { latestOnDataEvent(it) })
    }
  RcComposePlayer(document.document, extensions, modifier, theme, onEvent = onEvent)
}
