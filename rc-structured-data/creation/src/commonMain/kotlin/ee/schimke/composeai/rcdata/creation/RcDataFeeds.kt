package ee.schimke.composeai.rcdata.creation

import ee.schimke.composeai.rccreation.bridge.ExperimentalRcCreationApi
import ee.schimke.composeai.rccreation.bridge.RcFlattenedDocument
import ee.schimke.composeai.rccreation.bridge.RcStreamExtension
import ee.schimke.composeai.rccreation.bridge.RcStreamFlattener
import ee.schimke.composeai.rcdata.ExperimentalRcStructuredData
import ee.schimke.composeai.rcdata.RcDataChange
import ee.schimke.composeai.rcdata.RcDataEvent
import ee.schimke.composeai.rcdata.RcDataException
import ee.schimke.composeai.rcdata.RcDataFeed
import ee.schimke.composeai.rcdata.RcDataFlattener
import ee.schimke.composeai.rcdata.RcDataMessage
import ee.schimke.composeai.rcdata.RcDataNode
import ee.schimke.composeai.rcdata.RcDataRevision
import ee.schimke.composeai.rcdata.RcDataScalar
import ee.schimke.composeai.rcdata.RcDataSource
import ee.schimke.composeai.rcdata.RcDataUpdate
import ee.schimke.composeai.rcdata.RcJson
import ee.schimke.composeai.rcdata.RcProtobuf
import ee.schimke.composeai.rcdata.RcStructuredData
import ee.schimke.composeai.rcdata.RcXml
import ee.schimke.composeai.rcdata.get
import ee.schimke.composeai.rcdata.rcDataMessage
import ee.schimke.composeai.rcdata.set
import ee.schimke.composeai.rcplayer.editstream.RcStreamEvent
import ee.schimke.composeai.rcplayer.editstream.RcStreamValue
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge

/**
 * The data of a streamed document, on the creator's side: give it to `rcDocumentHost` among its
 * extensions, and [change] it as the source it follows changes.
 *
 * A player that reads the structured data operations is sent the document once and then each change
 * of the data, on its own. Any other player is sent the document with the data written in
 * ([RcDataFlattener]). [change] also returns the change as an update, to send another way too: a
 * player takes whichever comes first.
 *
 * [onEvent] hears what a player's document did with the data, whichever of the two it was sent. A
 * write is only asked for: `change(event.source, RcDataChange.Set(event.path, event.value))` makes
 * it, once the app has decided that this player may. A [RcDataException] from there is dropped, as
 * the part may have gone since. It is called on any thread.
 */
@OptIn(ExperimentalRcCreationApi::class)
@ExperimentalRcStructuredData
public class RcDataFeeds(
  feeds: List<RcDataFeed>,
  private val onEvent: (RcDataEvent) -> Unit = {},
) : RcStreamExtension {
  private val feeds = MutableStateFlow(feeds.associateBy { it.source })

  override val wire: RcWireExtension
    get() = RcStructuredData

  /** The feed of [source] as it is now, or null for a source not among these. */
  public operator fun get(source: String): RcDataFeed? = feeds.value[source]

  /**
   * Makes [changes] to [source], all at once and in order, and returns the update that has a player
   * make them. Throws [ee.schimke.composeai.rcdata.RcDataException], and changes nothing, if there
   * is no place for one of them.
   */
  public fun change(source: String, changes: List<RcDataChange>): RcDataUpdate {
    while (true) {
      val before = feeds.value
      val feed = requireNotNull(before[source]) { "No feed of \"$source\"" }
      val changed = feed.changed(changes)
      if (feeds.compareAndSet(before, before + (source to changed))) {
        return checkNotNull(changed.since(feed.revision))
      }
    }
  }

  public fun change(source: String, vararg changes: RcDataChange): RcDataUpdate =
    change(source, changes.toList())

  override fun createFlattener(extensions: RcWireExtensions): RcStreamFlattener =
    object : RcStreamFlattener {
      /** What the sources without a feed start with, as the newest document declares them. */
      private var initial = HashMap<RcDataSource, RcDataNode?>()
      private var lastInitial = initial
      private val flattener = RcDataFlattener(extensions) { source -> value(source) }

      override val changes: Flow<*>
        get() = feeds

      override fun flatten(
        document: RcDocument,
        moved: ((Int) -> Int)?,
      ): RcFlattenedDocument {
        lastInitial = initial
        initial = HashMap()
        val flat = flattener.flatten(document, moved)
        lastInitial = initial
        return RcFlattenedDocument(flat, flattener.movedIds)
      }

      /** The feed's value, or without one what the document itself starts with. */
      private fun value(source: RcDataSource): RcDataNode? {
        feeds.value[source.name]?.let {
          return it.value
        }
        return initial.getOrPut(source) { lastInitial[source] ?: parse(source) }
      }

      private fun parse(source: RcDataSource): RcDataNode? {
        val format = Formats.firstOrNull { it.id == source.format }
        return try {
          if (source.initial.isEmpty()) null else format?.parse(source.initial)
        } catch (_: RcDataException) {
          // As a player shows it.
          null
        }
      }
    }

  override fun connect(player: Flow<ByteArray>?): Flow<ByteArray> = flow {
    var held: Map<String, RcDataRevision>? = if (player == null) emptyMap() else null
    val messages: Flow<ByteArray?> = merge(player ?: emptyFlow(), feeds.map { null })
    messages.collect { payload ->
      if (payload != null) {
        when (val message = decode(payload)) {
          is RcDataMessage.Held -> held = message.revisions
          null -> Unit
          else -> report(message)
        }
      }
      val known = held ?: return@collect
      val now = feeds.value
      for (feed in now.values) feed.since(known[feed.source])?.let { emit(it.encode()) }
      held = now.mapValues { it.value.revision }
    }
  }

  override fun onEvent(event: RcStreamEvent): Boolean {
    if (event !is RcStreamEvent.HostNamedAction) return false
    val value =
      when (val value = event.value) {
        is RcStreamValue.TextValue -> RcDataScalar.Text(value.value)
        is RcStreamValue.IntegerValue -> RcDataScalar.Integer(value.value)
        is RcStreamValue.FloatValue -> RcDataScalar.Float(value.value)
        else -> return false
      }
    val message = rcDataMessage(event.name, value, feeds.value.keys) ?: return false
    report(message)
    return true
  }

  private fun decode(payload: ByteArray): RcDataMessage? =
    try {
      RcDataMessage.decode(payload)
    } catch (_: IllegalArgumentException) {
      null
    }

  private fun report(message: RcDataMessage) {
    try {
      handOn(message)
    } catch (_: RcDataException) {
      // Another change took away the part it was about.
    }
  }

  /** Hands [message] to the app, unless it is about data that is not there. */
  private fun handOn(message: RcDataMessage) {
    when (message) {
      is RcDataMessage.Held -> Unit
      is RcDataMessage.Action -> {
        val data = feeds.value[message.source]?.value ?: return
        val part = data.get(message.path)
        onEvent(RcDataEvent.Action(message.name, message.source, message.path, part))
      }
      is RcDataMessage.Write -> {
        val data = feeds.value[message.source]?.value ?: return
        val next = data.set(message.path, message.value) ?: return
        onEvent(RcDataEvent.Write(message.source, message.path, message.value, next))
      }
    }
  }
}

private val Formats = listOf(RcJson, RcProtobuf, RcXml)
