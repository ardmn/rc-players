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
import ee.schimke.composeai.rcdata.RcDataType
import ee.schimke.composeai.rcdata.RcDataUpdate
import ee.schimke.composeai.rcdata.RcDataUpdateResult
import ee.schimke.composeai.rcdata.RcDataValue
import ee.schimke.composeai.rcdata.RcDataWrite
import ee.schimke.composeai.rcdata.RcJson
import ee.schimke.composeai.rcdata.RcProtobuf
import ee.schimke.composeai.rcdata.RcStructuredData
import ee.schimke.composeai.rcdata.RcXml
import ee.schimke.composeai.rcdata.readOr
import ee.schimke.composeai.rcdata.set
import ee.schimke.composeai.rcdata.with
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
  )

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
   * What the document wrote itself stays until an update changes the same part. Throws
   * [RcDataException] for an update its source's value has no place for, and one in a format that
   * is not among these.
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
        checkNotNull(held.getValue(name).node).with(update.changes, format)
      }
    held[name] = Held(value, revision = update.to)
    return result
  }

  /** The revision held of each source that updates made. */
  public val revisions: Map<String, RcDataRevision>
    get() = buildMap { held.forEach { (name, value) -> value.revision?.let { put(name, it) } } }

  /** Takes [data], what a document's write made of [source]. */
  internal fun write(source: RcDataSource, data: RcDataNode) {
    val current = held[source.name]
    val fromInitial = current == null || current.writtenOver != null
    held[source.name] =
      Held(
        data,
        writtenOver = source.initial.takeIf { fromInitial },
        revision = current?.revision,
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
 */
@ExperimentalRcStructuredData
public class RcDataExtension(
  private val data: RcDataSources,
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
      creator?.invoke(
        when (event) {
          is RcDataEvent.Write -> RcDataMessage.Write(event.source, event.path, event.value)
          is RcDataEvent.Action -> RcDataMessage.Action(event.name, event.source, event.path)
        },
      )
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

private class RcDataSession(
  document: RcDocument,
  private val data: RcDataSources,
  private val onEvent: (RcDataEvent) -> Unit,
) : RcExtensionSession {
  private val parts = RcDataParts().also { document.operations.forEach(it::add) }

  override fun evaluate(operation: RcExtensionOperation, values: RcExtensionValues) {
    if (operation !is RcDataValue) return
    val part = parts[operation.refId]
    val value = part?.node(data.data(part.declaration)).readOr(operation.fallback, operation.type)
    when (operation.type) {
      RcDataType.Text ->
        values.setText(operation.id, (value as? RcDataScalar.Text)?.value.orEmpty())
      RcDataType.Float -> values.setFloat(operation.id, (value as? RcDataScalar.Float)?.value ?: 0f)
      else ->
        values.setInteger(
          operation.id,
          when (value) {
            is RcDataScalar.Integer -> value.value
            is RcDataScalar.Boolean -> if (value.value) 1 else 0
            else -> 0
          },
        )
    }
  }

  override fun perform(operation: RcExtensionOperation, values: RcExtensionValues) {
    when (operation) {
      is RcDataWrite -> {
        val part = parts[operation.refId] ?: return
        val state = values.state
        val id = operation.valueId
        val value =
          when (operation.type) {
            RcDataType.Text -> RcDataScalar.Text(state.currentText(id).orEmpty())
            RcDataType.Float -> RcDataScalar.Float(state.float(id) ?: 0f)
            RcDataType.Boolean -> RcDataScalar.Boolean((state.integer(id) ?: 0) != 0)
            else -> RcDataScalar.Integer(state.integer(id) ?: 0)
          }
        // Null where the element it is in has gone.
        val next = data.data(part.declaration)?.set(part.path, value) ?: return
        data.write(part.declaration, next)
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
