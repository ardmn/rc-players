package ee.schimke.composeai.rcreactive.compose

import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import ee.schimke.composeai.rcdata.RcDataChange
import ee.schimke.composeai.rcdata.RcDataEvent
import ee.schimke.composeai.rcdata.RcDataMessage
import ee.schimke.composeai.rcdata.RcDataPart
import ee.schimke.composeai.rcdata.RcDataParts
import ee.schimke.composeai.rcdata.RcDataScalar
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.RcDataType
import ee.schimke.composeai.rcdata.compose.RcDataExtension
import ee.schimke.composeai.rcdata.compose.RcDataHold
import ee.schimke.composeai.rcdata.compose.RcDataSources
import ee.schimke.composeai.rcdata.compose.dataScalar
import ee.schimke.composeai.rcdata.get
import ee.schimke.composeai.rcdata.toMessage
import ee.schimke.composeai.rcplayer.compose.RcExtensionConnection
import ee.schimke.composeai.rcplayer.compose.RcExtensionSession
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.runtime.RcExtensionValues
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcreactive.RcOptimisticUpdate
import ee.schimke.composeai.rcreactive.RcReactiveData
import ee.schimke.composeai.rcreactive.RcReactiveList
import ee.schimke.composeai.rcreactive.RcReactiveReply
import ee.schimke.composeai.rcreactive.RcReactiveRequest
import kotlin.random.Random

/** How a player of live data is doing. */
public data class RcReactiveStatus(
  /** The creator is there, and has its database. What shows may be old while this is false. */
  val connected: Boolean = false,
  /** How many mutations have no answer yet. They are kept while it is not connected. */
  val pending: Int = 0,
  /** Why the last mutation to be answered was refused, or blank with no reason; else null. */
  val refused: String? = null,
)

/**
 * The player's half: install [extensions] around the `RcStreamPlayer`, and keep this for as long as
 * the player may connect again.
 *
 * What the document writes to [sources] shows at once and stays, whatever comes meanwhile, until
 * the creator has answered and its outcome is here. A refused one goes back. The document's
 * optimistic updates ([RcOptimisticUpdate]) say themselves what to show meanwhile; any other action
 * writes nothing by itself, and [expect] says what it should be shown to have done, in its own
 * source. What was asked while there was no connection is sent with the next one.
 *
 * The creator has to have `RcReactiveFeeds`: nothing else answers.
 */
@Stable
public class RcReactivePlayer(
  public val sources: RcDataSources = RcDataSources(),
  private val client: Long = Random.nextLong(),
  private val expect: (RcDataEvent.Action) -> List<RcDataChange.Set> = { emptyList() },
) {
  private class Pending(
    val message: RcDataMessage,
    val holds: List<RcDataHold>,
    val unwind: (reason: String) -> Unit,
  )

  private val pending = LinkedHashMap<Long, Pending>()
  private var made = 0L

  /** The lists the creator last said it has, for what is asked while it is not there too. */
  private var lists = emptyList<RcReactiveList>()
  private var send: ((RcReactiveRequest) -> Unit)? = null

  /** Compose observes it. */
  public var status: RcReactiveStatus by mutableStateOf(RcReactiveStatus())
    private set

  public val extensions: List<RcPlayerExtension> =
    listOf(RcDataExtension(sources, tellsCreator = false, onEvent = ::mutate), Connection())

  private fun mutate(event: RcDataEvent) {
    val shown =
      when (event) {
        is RcDataEvent.Write -> listOf(RcDataChange.Set(event.path, event.value))
        is RcDataEvent.Action -> expect(event).map { it.keyed(event.source) }
      }
    mutate(event, shown)
  }

  /**
   * Asks for what [event] says, and shows [shown] of its source until there is an answer. When that
   * is a refusal, [unwind] is told why, with [shown] undone.
   */
  private fun mutate(
    event: RcDataEvent,
    shown: List<RcDataChange>,
    unwind: (reason: String) -> Unit = {},
  ) {
    // Before anything is shown, as that may move the row this is about.
    val message = event.toMessage().keyed()
    // By its key what is held stays with its row, though the whole list comes anew.
    val holds = shown.mapNotNull {
      sources.hold(event.source, it, by = keyed(event.source, it.path))
    }
    if (pending.size >= RcReactiveData.MAX_PENDING) {
      holds.forEach { it.release() }
      status = status.copy(refused = "Too many at once")
      unwind("Too many at once")
      return
    }
    val number = ++made
    pending[number] = Pending(message, holds, unwind)
    status = status.copy(pending = pending.size)
    ask(number)
  }

  /** This about rows by their keys: by the time it is sent another may be in the same place. */
  private fun RcDataMessage.keyed(): RcDataMessage =
    when (this) {
      is RcDataMessage.Action -> copy(path = keyed(source, path))
      is RcDataMessage.Write -> copy(path = keyed(source, path))
      is RcDataMessage.Held -> this
    }

  /** This about rows by their keys: a change made before it may move them. */
  private fun RcDataChange.keyed(source: String): RcDataChange = at(keyed(source, path))

  private fun RcDataChange.at(path: List<RcDataStep>): RcDataChange =
    when (this) {
      is RcDataChange.Set -> copy(path = path)
      is RcDataChange.Put -> RcDataChange.Put(path, bytes)
      else -> this
    }

  private fun keyed(source: String, path: List<RcDataStep>): List<RcDataStep> {
    val data = sources.data(source) ?: return path
    return path.fold(emptyList()) { before, step ->
      val by =
        lists
          .takeIf { step is RcDataStep.Index }
          ?.firstOrNull { it.source == source && it.list == before }
          ?.by
      val key = by?.let { data.get(before + step + it)?.scalar(RcDataType.Text) }
      before + if (key is RcDataScalar.Text) RcDataStep.Key(by, key.value) else step
    }
  }

  private fun ask(number: Long) {
    val message = pending.getValue(number).message
    send?.invoke(RcReactiveRequest.Mutate(number, pending.keys.first(), message))
  }

  private fun take(reply: RcReactiveReply) {
    when (reply) {
      is RcReactiveReply.Status -> {
        lists = reply.lists
        status = status.copy(connected = reply.live)
      }
      is RcReactiveReply.Answer -> {
        val answered = pending.remove(reply.number) ?: return
        val after = reply.revision.takeIf { reply.refused == null }
        answered.holds.forEach { it.release(after) }
        reply.refused?.let(answered.unwind)
        status = status.copy(pending = pending.size, refused = reply.refused)
      }
    }
  }

  /** A [change] for when an action is refused, at [by]; for the reason itself, [isReason]. */
  private class Unwind(
    private val change: RcDataChange,
    private val by: List<RcDataStep>,
    private val isReason: Boolean,
  ) {
    fun told(reason: String): RcDataChange =
      when {
        isReason -> RcDataChange.Set(by, RcDataScalar.Text(reason))
        change is RcDataChange.Put -> RcDataChange.Put(by, change.bytes)
        else -> RcDataChange.Set(by, (change as RcDataChange.Set).value)
      }
  }

  private inner class Session(document: RcDocument) : RcExtensionSession {
    private val parts = RcDataParts().also { document.operations.forEach(it::add) }

    override fun perform(operation: RcExtensionOperation, values: RcExtensionValues) {
      if (operation !is RcOptimisticUpdate) return
      val part = parts[operation.refId] ?: return
      // All are read before the first is shown, as one may be worked out from another.
      val shown =
        operation.changes.mapNotNull {
          change(operation, part, it, values)?.keyed(part.source)
        }
      // The host may answer when the rows have moved, or this document has given way to another.
      val unwind =
        operation.unwind.mapNotNull { unwound ->
          val change = change(operation, part, unwound, values) ?: return@mapNotNull null
          Unwind(change, keyed(part.source, change.path), isReason = unwound.valueId == null)
        }
      val held = part.node(sources.data(part.source))
      mutate(RcDataEvent.Action(operation.name, part.source, part.path, held), shown) { reason ->
        unwind.forEach { sources.write(part.source, it.told(reason)) }
      }
    }

    /** What [change] comes to now; null when it has nothing to change, or to change it to. */
    private fun change(
      operation: RcOptimisticUpdate,
      part: RcDataPart,
      change: RcOptimisticUpdate.Change,
      values: RcExtensionValues,
    ): RcDataChange? {
      val changed = parts[change.refId] ?: return null
      require(changed.source == part.source) {
        "\"${operation.name}\" is about \"${part.source}\", and can't change \"${changed.source}\""
      }
      val valueId = change.valueId ?: return RcDataChange.Set(changed.path, RcDataScalar.Text(""))
      return when (val type = change.type) {
        null -> parts[valueId]?.let { put(it, changed) }
        else -> RcDataChange.Set(changed.path, values.state.dataScalar(valueId, type))
      }
    }

    /** All that is in [from] at [to]; null when there is nothing in it, which changes nothing. */
    private fun put(from: RcDataPart, to: RcDataPart): RcDataChange.Put? {
      require(from.declaration.format == to.declaration.format) {
        "\"${from.source}\" is not in the format of \"${to.source}\""
      }
      val node = from.node(sources.data(from.source)) ?: return null
      return RcDataChange.Put(to.path, node.encode())
    }
  }

  private inner class Connection : RcPlayerExtension {
    override val wire: RcWireExtension
      get() = RcReactiveData

    override fun createSession(document: RcDocument, state: RcPlayerState): RcExtensionSession =
      Session(document)

    override fun connect(send: (payload: ByteArray) -> Unit): RcExtensionConnection {
      val tell = { request: RcReactiveRequest -> send(request.encode()) }
      this@RcReactivePlayer.send = tell
      tell(RcReactiveRequest.Hello(client))
      pending.keys.toList().forEach(::ask)
      return object : RcExtensionConnection {
        override fun receive(payload: ByteArray) {
          val reply =
            try {
              RcReactiveReply.decode(payload)
            } catch (_: IllegalArgumentException) {
              return
            }
          take(reply)
        }

        override fun close() {
          if (this@RcReactivePlayer.send !== tell) return
          this@RcReactivePlayer.send = null
          status = status.copy(connected = false)
        }
      }
    }
  }
}
