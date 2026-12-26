package ee.schimke.composeai.rccreation.livesample

import ee.schimke.composeai.rccreation.bridge.RcDocumentHost
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.firstOrNull
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.isActive
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * The documents a server composes from a reactive source, by key (a path, a room, a user): each
 * asked for [whole], as a file, or as a [stream] of what changes. Both read one [RcDocumentHost]
 * per key, so any number of players cost one composition and one subscription to the source.
 *
 * [open] starts the document of a key, or returns null when there is none. It runs when the key is
 * first asked for, in a scope that lasts as long as the document: subscribe to the source there,
 * wait for its first rows ([LiveRows.awaitLoaded]), and return `rcDocumentHost(…) { … }`.
 *
 * ```
 * val documents = LiveDocuments<String>(scope) { room ->
 *   val sessions = LiveRows<Int, Session>()
 *   launch { database.sessions(room).collect { sessions.replace(it) } }
 *   sessions.awaitLoaded()
 *   rcDocumentHost(display) { SessionsScreen(sessions.rows) }
 * }
 * ```
 *
 * **Lifetime.** A document is kept for [lingerMillis] after nobody follows it, then its scope is
 * cancelled, which ends its subscription too. The next request opens it again.
 *
 * **Failure.** When [open] throws, so does the request. When something it started throws (the
 * source's connection is lost), the document stops, [onFailure] is told, and its streams complete
 * without `End`, so a player reconnects and the document is opened again. When the content throws,
 * its players get `End(error)`, and the next request opens it again.
 */
class LiveDocuments<K : Any>(
  scope: CoroutineScope,
  private val lingerMillis: Long = 60_000,
  private val onFailure: (key: K, error: Throwable) -> Unit = { _, _ -> },
  private val open: suspend CoroutineScope.(key: K) -> RcDocumentHost?,
) {
  private val context = scope.coroutineContext + SupervisorJob(scope.coroutineContext[Job])
  private val evictions = CoroutineScope(context)
  private val lock = Mutex()

  /** The documents a new request may join. Used under [lock], as an [Entry]'s fields are. */
  private val entries = HashMap<K, Entry>()

  private inner class Entry(val key: K) {
    val scope =
      CoroutineScope(
        context +
          Job(context[Job]) +
          CoroutineExceptionHandler { _, error -> onFailure(key, error) },
      )
    /** Whether the content threw. Set by whoever follows the document, on any thread. */
    val failed = MutableStateFlow(false)

    // [open] gets the entry's scope, not this coroutine's, which would wait for all it starts.
    val host: Deferred<RcDocumentHost?> = scope.async {
      // Followed for as long as it is kept, so that content which throws with no player is noticed.
      scope.open(key)?.also { host -> scope.launch { follow(host).collect {} } }
    }
    var users = 0
    var lingering: Job? = null

    /** [RcDocumentHost.connect], noting that the content threw before a player is told. */
    fun follow(
      host: RcDocumentHost,
      upstream: Flow<RcStreamMessage.Upstream> = emptyFlow(),
      oneWay: Boolean = true,
      display: RcStreamMessage.Display? = null,
    ): Flow<RcStreamMessage.Downstream> =
      host.connect(upstream, oneWay, display).onEach {
        if (it is RcStreamMessage.End && it.reason == RcStreamMessage.END_ERROR) failed.value = true
      }
  }

  /**
   * The document of [key] as it is now, for [display] (or the host's own), or null when there is
   * none. Throws when it could not be opened or its content failed.
   */
  suspend fun whole(key: K, display: RcStreamMessage.Display? = null): ByteArray? =
    use(key) { host ->
      if (host == null) return@use null
      val receiver = RcStreamReceiver()
      follow(host, display = display).firstOrNull {
        receiver.receive(it).version != null
      }
      checkNotNull(receiver.current) { "The document of $key stopped before it was rendered" }.bytes
    }

  /**
   * One player's stream of the document of [key], as [RcDocumentHost.connect] gives it. When there
   * is none, the stream is `End(gone)` alone.
   */
  fun stream(
    key: K,
    upstream: Flow<RcStreamMessage.Upstream> = emptyFlow(),
    oneWay: Boolean = false,
    display: RcStreamMessage.Display? = null,
  ): Flow<RcStreamMessage.Downstream> = flow {
    use(key) { host ->
      if (host == null) emit(RcStreamMessage.End(RcStreamMessage.END_GONE))
      else emitAll(follow(host, upstream, oneWay, display))
    }
  }

  /** The keys whose documents are kept now, those that linger included. */
  suspend fun composed(): Set<K> = lock.withLock {
    entries.keys.toSet()
  }

  private suspend fun <T> use(key: K, block: suspend Entry.(RcDocumentHost?) -> T): T {
    while (true) {
      var opened = false
      val entry = lock.withLock {
        val entry =
          entries[key]?.takeIf { it.scope.isActive }
            ?: Entry(key).also {
              entries[key] = it
              opened = true
            }
        entry.lingering?.cancel()
        entry.users++
        entry
      }
      try {
        val host = entry.await()
        // Content that threw: a request that finds it later opens the document again.
        if (host != null && !opened && entry.failed.value) {
          lock.withLock { if (entries[key] === entry) entries.remove(key) }
          continue
        }
        return entry.block(host)
      } finally {
        withContext(NonCancellable) { release(entry) }
      }
    }
  }

  /** The entry's host; a stopped document is an error here, not this caller's own cancellation. */
  private suspend fun Entry.await(): RcDocumentHost? =
    try {
      host.await()
    } catch (cancelled: CancellationException) {
      currentCoroutineContext().ensureActive()
      throw IllegalStateException("The document of $key could not be opened", cancelled)
    }

  private suspend fun release(entry: Entry) {
    lock.withLock {
      if (--entry.users > 0) return
      val kept = entries[entry.key] === entry && entry.scope.isActive && entry.found()
      if (!kept) drop(entry)
      else
        entry.lingering =
          // Not the entry's own scope, so that one whose source fails while it lingers goes too.
          evictions.launch {
            withTimeoutOrNull(lingerMillis) { entry.scope.coroutineContext.job.join() }
            lock.withLock { if (entry.users == 0) drop(entry) }
          }
    }
  }

  /** Whether [open] returned a document; one still opening, its requests all gone, did not. */
  private suspend fun Entry.found(): Boolean =
    host.isCompleted && runCatching { host.await() }.getOrNull() != null

  private fun drop(entry: Entry) {
    if (entries[entry.key] === entry) entries.remove(entry.key)
    entry.scope.cancel()
  }
}
