package ee.schimke.composeai.rcreactive.creation

import ee.schimke.composeai.rccreation.bridge.RcStreamExtension
import ee.schimke.composeai.rccreation.bridge.RcStreamFlattener
import ee.schimke.composeai.rcdata.RcDataEvent
import ee.schimke.composeai.rcdata.RcDataException
import ee.schimke.composeai.rcdata.RcDataFeed
import ee.schimke.composeai.rcdata.RcDataScalar
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.RcDataType
import ee.schimke.composeai.rcdata.creation.RcDataFeeds
import ee.schimke.composeai.rcdata.get
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcreactive.ExperimentalRcReactiveData
import ee.schimke.composeai.rcreactive.RcReactiveData
import ee.schimke.composeai.rcreactive.RcReactiveList
import ee.schimke.composeai.rcreactive.RcReactiveReply
import ee.schimke.composeai.rcreactive.RcReactiveRequest
import ee.schimke.composeai.rcreactive.RcRow
import ee.schimke.composeai.rcreactive.rcRowChanges
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.async
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * What a player's document did, to be made in the database. A player that has to send it again,
 * having lost its connection, is given the first answer; only a creator that started again since,
 * or that over a thousand others left after it, can be given one twice. [client] and [number] then
 * tell that it is the same, where a database is to keep them; they are null from a player without
 * [RcReactiveData], which never sends one twice.
 */
@ExperimentalRcReactiveData
public class RcMutation(
  public val event: RcDataEvent,
  public val client: Long?,
  public val number: Long?,
)

/** Thrown by a mutation that is not to be made; [message] is told to the player that asked. */
@ExperimentalRcReactiveData
public class RcMutationRefused(override val message: String) : Exception(message)

/**
 * A database's live queries as the data of a streamed document, on the creator's side: each of
 * [feeds] is one query the app follows, by its name. Give [extensions] to `rcDocumentHost`.
 *
 * [mutate] makes what a player asked for, or throws [RcMutationRefused]; any other failure is told
 * as one with no reason. It returns once the feed the mutation came from has the outcome in it, so
 * a player can go from what it showed meanwhile to that without a step back. Mutations are begun in
 * the order each player asked, and run beside each other: one that has to wait for another takes a
 * `Mutex` before it first suspends. They run in [scope], so a player that goes doesn't end them.
 *
 * [live] says whether the database is reached; players are told.
 */
@ExperimentalRcReactiveData
public class RcReactiveFeeds(
  feeds: List<RcDataFeed>,
  private val scope: CoroutineScope,
  private val live: StateFlow<Boolean> = MutableStateFlow(true),
  private val mutate: suspend (RcMutation) -> Unit,
) {
  public val data: RcDataFeeds = RcDataFeeds(feeds) { event -> make(event, null, null) }

  /** The lists there are, told to players. */
  private val lists = MutableStateFlow(emptyList<RcReactiveList>())

  /** The mutations first: what they make of an operation for a player is one of the data's. */
  public val extensions: List<RcStreamExtension> = listOf(Mutations(), data)

  /**
   * The list at [list] of [source], whose elements have their keys at [by], for a query to say what
   * is in it. Nothing else may change it.
   */
  public fun list(source: String, list: List<RcDataStep>, by: RcDataStep): RcLiveList {
    lists.update { (it + RcReactiveList(source, list, by)).distinct() }
    return RcLiveList(data, source, list, by)
  }

  /** Starts [event]'s mutation before it returns, so the order they are asked in is kept. */
  private fun make(
    event: RcDataEvent,
    client: Long?,
    number: Long?,
  ): Deferred<RcReactiveReply.Answer> =
    scope.async(start = CoroutineStart.UNDISPATCHED) {
      val refused =
        try {
          mutate(RcMutation(event, client, number))
          null
        } catch (refusal: RcMutationRefused) {
          refusal.message.take(MAX_REASON)
        } catch (_: Exception) {
          // One that ran out of its own time is answered; one whose scope ended is not.
          ensureActive()
          // The reason may be about the server: it is not the player's to know.
          ""
        }
      RcReactiveReply.Answer(number ?: 0, refused, data[event.source]?.revision)
    }

  /** A mutation's answer; one that was not refused at once has [taken] too. */
  private class Asked(
    val answer: Deferred<RcReactiveReply.Answer>,
    val taken: RcReactiveReply.Taken? = null,
  )

  /** The answers one client has asked for and may not have. */
  private class Client(val id: Long) {
    val lock = Mutex()
    val answers = LinkedHashMap<Long, Asked>()
    var last = 0L
    var connections = 0
  }

  private inner class Mutations : RcStreamExtension {
    private val lock = Mutex()
    private val clients = LinkedHashMap<Long, Client>()

    override val wire: RcWireExtension
      get() = RcReactiveData

    override fun createFlattener(extensions: RcWireExtensions): RcStreamFlattener =
      OptimisticUpdateFlattener()

    override fun connect(player: Flow<ByteArray>?): Flow<ByteArray> {
      if (player == null) return emptyFlow()
      return flow {
        coroutineScope {
          // Each is handed on by the time it is said to be, before what is sent after it.
          val replies = Channel<Reply>()
          suspend fun tell(reply: RcReactiveReply) {
            val told = Reply(reply)
            replies.send(told)
            told.sent.await()
          }
          launch { combine(live, lists, RcReactiveReply::Status).collect { tell(it) } }
          launch {
            var client: Client? = null
            try {
              player.collect { payload ->
                when (val request = read(payload)) {
                  is RcReactiveRequest.Hello -> if (client == null) client = arrive(request.client)
                  is RcReactiveRequest.Mutate -> {
                    val asked = ask(client ?: return@collect, request, ::tell)
                    launch { tell(asked.answer.await()) }
                  }
                  null -> Unit
                }
              }
            } finally {
              client?.let { withContext(NonCancellable) { lock.withLock { it.connections-- } } }
            }
          }
          for (reply in replies) {
            emit(reply.reply.encode())
            reply.sent.complete(Unit)
          }
        }
      }
    }

    private suspend fun arrive(id: Long): Client = lock.withLock {
      // Last in line to be forgotten.
      val client = clients.remove(id) ?: Client(id)
      client.connections++
      clients[id] = client
      val gone = clients.entries.iterator()
      while (clients.size > MAX_CLIENTS && gone.hasNext()) {
        if (gone.next().value.connections == 0) gone.remove()
      }
      client
    }

    /**
     * Begins what [request] asks for, once [tell] has told the player: the data it changes goes to
     * the player after that. A player that goes meanwhile has asked all the same.
     */
    private suspend fun ask(
      client: Client,
      request: RcReactiveRequest.Mutate,
      tell: suspend (RcReactiveReply) -> Unit,
    ): Asked =
      client.lock.withLock {
        val number = request.number
        client.answers.keys.filter { it < request.waiting }.forEach(client.answers::remove)
        client.answers[number]?.let { asked ->
          asked.taken?.let { tell(it) }
          return asked
        }
        val event =
          try {
            data.event(request.message)
          } catch (_: RcDataException) {
            null
          }
        val refused =
          when {
            // It was answered, or its place in line was given up.
            number <= client.last -> refuse(number, "")
            // Answers are kept too, for as long as an earlier one is waited for.
            client.answers.size >= MAX_ANSWERS ||
              client.answers.values.count { it.answer.isActive } >= RcReactiveData.MAX_PENDING ->
              refuse(number, "Too many at once")
            event == null -> refuse(number, "It is not there any more")
            else -> null
          }
        fun keep(asked: Asked): Asked {
          client.last = maxOf(client.last, number)
          // One that finds no room was refused, and is refused again by its number.
          if (client.answers.size < MAX_ANSWERS) client.answers[number] = asked
          return asked
        }
        if (refused != null || event == null) return keep(refused ?: refuse(number, ""))
        val taken = RcReactiveReply.Taken(number, data[event.source]?.revision)
        try {
          tell(taken)
        } catch (gone: CancellationException) {
          keep(Asked(make(event, client.id, number), taken))
          throw gone
        }
        keep(Asked(make(event, client.id, number), taken))
      }

    private fun refuse(number: Long, reason: String) =
      Asked(CompletableDeferred(RcReactiveReply.Answer(number, reason, null)))

    private fun read(payload: ByteArray): RcReactiveRequest? =
      try {
        RcReactiveRequest.decode(payload)
      } catch (_: IllegalArgumentException) {
        null
      }
  }
}

/** What a player is told, and whether it was handed on. */
private class Reply(val reply: RcReactiveReply) {
  val sent = CompletableDeferred<Unit>()
}

/** A query's rows in a source: [RcReactiveFeeds.list]. Not for two threads at once. */
@ExperimentalRcReactiveData
public class RcLiveList
internal constructor(
  private val data: RcDataFeeds,
  private val source: String,
  private val list: List<RcDataStep>,
  private val by: RcDataStep,
) {
  private var last: List<RcRow>? = null

  /**
   * Shows [rows], the whole result in its order. Players are sent what changed since the last one,
   * and the source's feed has it when this returns. A row that is the same instance as before is
   * known to be the same without a look.
   */
  public fun show(rows: List<RcRow>) {
    val changes = rcRowChanges(list, by, last ?: held(), rows, feed().format)
    if (changes.isNotEmpty()) data.change(source, changes)
    last = rows
  }

  private fun feed() = requireNotNull(data[source]) { "No feed of \"$source\"" }

  /** What the feed started with. */
  private fun held(): List<RcRow> {
    return feed().value.get(list)?.elements.orEmpty().map { element ->
      val key = element.child(by)?.scalar(RcDataType.Text) as? RcDataScalar.Text
      RcRow(key?.value ?: throw RcDataException("A row has no key"), element.encode())
    }
  }
}

/** How many clients that are not connected any more are remembered, with those that are. */
private const val MAX_CLIENTS = 1_024

/** How many mutations a client is told of again, or waits for, at most. */
private const val MAX_ANSWERS = 4_096

private const val MAX_REASON = 1_000
