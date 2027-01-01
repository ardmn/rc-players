package ee.schimke.composeai.rcreactive.compose

import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import ee.schimke.composeai.rcdata.RcDataChange
import ee.schimke.composeai.rcdata.RcDataEvent
import ee.schimke.composeai.rcdata.RcDataMessage
import ee.schimke.composeai.rcdata.RcDataNode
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
import ee.schimke.composeai.rcreactive.ExperimentalRcReactiveData
import ee.schimke.composeai.rcreactive.RcOptimisticUpdate
import ee.schimke.composeai.rcreactive.RcReactiveData
import ee.schimke.composeai.rcreactive.RcReactiveList
import ee.schimke.composeai.rcreactive.RcReactiveReply
import ee.schimke.composeai.rcreactive.RcReactiveRequest
import kotlin.random.Random

/** How a player of live data is doing. */
@ExperimentalRcReactiveData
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
 * optimistic updates ([RcOptimisticUpdate]) say themselves what to show meanwhile, and are made
 * again over what others change until the creator takes them; any other action writes nothing by
 * itself, and [expect] says what it should be shown to have done, in its own source. What was asked
 * while there was no connection is sent with the next one.
 *
 * The creator has to have `RcReactiveFeeds`: nothing else answers.
 */
@ExperimentalRcReactiveData
@Stable
public class RcReactivePlayer(
  public val sources: RcDataSources = RcDataSources(),
  private val client: Long = Random.nextLong(),
  private val expect: (RcDataEvent.Action) -> List<RcDataChange.Set> = { emptyList() },
) {
  private class Pending(
    val message: RcDataMessage,
    val source: String,
    val holds: List<RcDataHold>,
    val unwind: (reason: String) -> Unit,
  ) {
    /** Whether an earlier connection was asked, so that it may have been made already. */
    var askedBefore = false
    var asked = false
    /** The feed that was held when it was first asked for. */
    var feed: Long? = null
  }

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
   * is a refusal, [unwind] is told why, with [shown] undone. [again] works out [shown] from other
   * data, where it follows from it.
   */
  private fun mutate(
    event: RcDataEvent,
    shown: List<RcDataChange>,
    again: ((RcDataNode) -> List<RcDataChange?>)? = null,
    unwind: (reason: String) -> Unit = {},
  ) {
    // Before anything is shown, as that may move the row this is about.
    val message = event.toMessage().keyed()
    // By its key what is held stays with its row, though the whole list comes anew.
    val by = shown.map { keyed(event.source, it.path) }
    val holds =
      if (again != null) listOfNotNull(sources.hold(event.source, shown, by, again))
      else shown.zip(by).mapNotNull { (change, path) -> sources.hold(event.source, change, path) }
    if (pending.size >= RcReactiveData.MAX_PENDING) {
      holds.forEach { it.release() }
      status = status.copy(refused = "Too many at once")
      unwind("Too many at once")
      return
    }
    val number = ++made
    pending[number] = Pending(message, event.source, holds, unwind)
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
    val send = send ?: return
    val asked = pending.getValue(number)
    if (!asked.asked) asked.feed = sources.revisions[asked.source]?.feed
    asked.asked = true
    send(RcReactiveRequest.Mutate(number, pending.keys.first(), asked.message))
  }

  /** What was asked for may be made by now, and the word of it lost with the connection. */
  private fun disconnected() {
    for (asked in pending.values) {
      if (!asked.asked) continue
      asked.askedBefore = true
      asked.holds.forEach { it.mayBeIn(null) }
    }
  }

  private fun take(reply: RcReactiveReply) {
    when (reply) {
      is RcReactiveReply.Status -> {
        lists = reply.lists
        status = status.copy(connected = reply.live)
      }
      is RcReactiveReply.Taken -> {
        val taken = pending[reply.number] ?: return
        // A creator that started again doesn't know what the last one made.
        val known = !taken.askedBefore || taken.feed == reply.revision?.feed
        taken.holds.forEach { it.mayBeIn(reply.revision.takeIf { known }) }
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
    private val workings = RcWorkings(document, parts)

    override fun perform(operation: RcExtensionOperation, values: RcExtensionValues) {
      if (operation !is RcOptimisticUpdate) return
      val part = parts[operation.refId] ?: return
      // All are read before the first is shown, as one may be worked out from another.
      val made =
        operation.changes.mapNotNull { change ->
          change(operation, part, change, values)?.let {
            it.keyed(part.source) to again(part.source, change, it, values)
          }
        }
      val shown = made.map { it.first }
      // The host may answer when the rows have moved, or this document has given way to another.
      val unwind =
        operation.unwind.mapNotNull { unwound ->
          val change = change(operation, part, unwound, values) ?: return@mapNotNull null
          Unwind(change, keyed(part.source, change.path), isReason = unwound.valueId == null)
        }
      val held = part.node(sources.data(part.source))
      mutate(
        RcDataEvent.Action(operation.name, part.source, part.path, held),
        shown,
        again = { data -> made.map { (_, again) -> again?.invoke(data) } },
      ) { reason ->
        unwind.forEach { sources.write(part.source, it.told(reason)) }
      }
    }

    /** How [made], which is [change] now, follows from the data; null when it doesn't. */
    private fun again(
      source: String,
      change: RcOptimisticUpdate.Change,
      made: RcDataChange,
      values: RcExtensionValues,
    ): ((RcDataNode) -> RcDataChange?)? {
      val valueId = change.valueId ?: return null
      val type = change.type
      if (type == null) {
        val from = parts[valueId]?.takeIf { it.source == source } ?: return null
        val path = keyed(source, from.path)
        return { data -> data.get(path)?.let { RcDataChange.Put(made.path, it.encode()) } }
      }
      val value =
        workings.of(valueId, type, source, sources.data(source), values.state) {
          keyed(source, it)
        } ?: return null
      return { data -> RcDataChange.Set(made.path, value(data)) }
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
      disconnected()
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
          disconnected()
          status = status.copy(connected = false)
        }
      }
    }
  }
}
