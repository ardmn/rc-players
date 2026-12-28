package ee.schimke.composeai.rcreactive.compose

import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import ee.schimke.composeai.rcdata.RcDataChange
import ee.schimke.composeai.rcdata.RcDataEvent
import ee.schimke.composeai.rcdata.RcDataMessage
import ee.schimke.composeai.rcdata.RcDataScalar
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.RcDataType
import ee.schimke.composeai.rcdata.compose.RcDataExtension
import ee.schimke.composeai.rcdata.compose.RcDataHold
import ee.schimke.composeai.rcdata.compose.RcDataSources
import ee.schimke.composeai.rcdata.get
import ee.schimke.composeai.rcdata.toMessage
import ee.schimke.composeai.rcplayer.compose.RcExtensionConnection
import ee.schimke.composeai.rcplayer.compose.RcExtensionSession
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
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
 * the creator has answered and its outcome is here. A refused one goes back. An action writes
 * nothing by itself: [expect] says what it should be shown to have done meanwhile, in its own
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
  private class Pending(val message: RcDataMessage, val holds: List<RcDataHold>)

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
        is RcDataEvent.Action -> expect(event)
      }
    // By its key what is held stays with its row, though the whole list comes anew.
    val holds = shown.mapNotNull {
      sources.hold(event.source, it.path, it.value, by = keyed(event.source, it.path))
    }
    if (pending.size >= RcReactiveData.MAX_PENDING) {
      holds.forEach { it.release() }
      status = status.copy(refused = "Too many at once")
      return
    }
    val number = ++made
    pending[number] = Pending(event.toMessage().keyed(), holds)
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
        status = status.copy(pending = pending.size, refused = reply.refused)
      }
    }
  }

  private inner class Connection : RcPlayerExtension {
    override val wire: RcWireExtension
      get() = RcReactiveData

    /** A document has nothing of this extension in it. */
    override fun createSession(document: RcDocument, state: RcPlayerState): RcExtensionSession =
      object : RcExtensionSession {}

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
