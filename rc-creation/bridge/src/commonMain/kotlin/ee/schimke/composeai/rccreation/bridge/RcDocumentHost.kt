package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.runtime.snapshots.Snapshot
import ee.schimke.composeai.rccreation.common.Profile
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.RemoteCapturePlatform
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rcplayer.editstream.RcCapturedChanges
import ee.schimke.composeai.rcplayer.editstream.RcChangeset
import ee.schimke.composeai.rcplayer.editstream.RcDocumentIndexer
import ee.schimke.composeai.rcplayer.editstream.RcStreamEvent
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamOptions
import ee.schimke.composeai.rcplayer.editstream.RcStreamSender
import ee.schimke.composeai.rcplayer.editstream.RcStreamSource
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import kotlin.coroutines.cancellation.CancellationException
import kotlin.random.Random
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.channels.ReceiveChannel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * One live document that players come and go from (docs/design/RC_STREAM.md, "Gaps and closing"):
 * the content stays composed in the scope [rcDocumentHost] was called on whether or not a player is
 * connected, and each version it renders is kept, as a small changeset from the one before, while
 * [RcStreamOptions.ringSize] and [RcStreamOptions.historyBytes] allow.
 *
 * Each [connect] is one player's stream of messages. A player that comes back after a gap with the
 * version it held gets one changeset from it to the newest, however many versions were made while
 * it was away; one whose version is no longer kept gets a whole document. A player that reads
 * slowly skips versions rather than queueing them.
 *
 * **Actions.** Content that declares an action through [LocalRcHostBridge] (`action(name) { … }`)
 * has its handler called when a player reports it, on the composition's thread; any other event
 * goes to `onPlayerEvent`.
 *
 * **Displays.** A player's `Display` (size, density, font scale, theme, locale) is rendered for:
 * the content is composed once per distinct display players ask for, up to `maxDisplays` besides
 * the host's own, each read by its players as [LocalRcStreamDisplay]. A player whose display
 * changes moves to the composition for the new one within the same stream, and gets a changeset
 * from the version it holds to that composition's newest. A composition no player is on any more is
 * stopped, except the host's own; its versions are kept, for `maxDisplays` displays, so a player
 * that comes back to it, or reconnects holding one of them, still gets a changeset. A player asking
 * for a display past the limit stays where it is.
 *
 * **Extensions.** Content may use a vendor's operations. For each [RcStreamExtension] the host is
 * given, a player that says it reads that extension, at the version the host has or a later one, is
 * sent them, and the two halves of the extension can talk ([RcStreamExtension.connect]). Any other
 * player is sent the same content flattened, as documents of their own made from each version.
 * [RcExtensionForm.Flattened] has every player sent that.
 *
 * **Restarts.** [save] what a restarted creator needs, and pass it to [rcDocumentHost] as `resume`:
 * the new host is the same stream, holding the versions the old one kept, so a player that
 * reconnects is sent a changeset from what it holds, or nothing when the restarted content renders
 * what it showed. The content's own state is the creator's to restore.
 *
 * [close] ends the document for good: every connected player gets `End` and its flow completes, and
 * a player connecting later gets `Start` and `End` at once. When the scope is cancelled instead
 * (the server going away), each flow completes without `End`: a player may reconnect, and finds a
 * new stream or none.
 */
@ExperimentalRcCreationApi
public class RcDocumentHost
internal constructor(
  scope: CoroutineScope,
  private val thread: CoroutineDispatcher,
  internal val options: RcStreamOptions,
  private val maxDisplays: Int,
  private val onPlayerEvent: (RcStreamEvent) -> Unit,
  extensions: List<RcStreamExtension>,
  private val extensionForm: RcExtensionForm,
  /** A saved host's sources, its own display's first ([RcDocumentHostSaved]). */
  resumed: List<Pair<RcStreamMessage.Display?, RcStreamSource>>,
  private val render:
    suspend (
      RcStreamMessage.Display?,
      RcStreamBridge,
      flushes: ReceiveChannel<CompletableDeferred<Unit>>,
      publish: (ByteArray, RcCapturedChanges?) -> Unit,
    ) -> Unit,
) {
  /** The stream every player of this document follows, whatever display it is rendered for. */
  public val stream: Long =
    resumed.firstOrNull()?.second?.stream ?: Random.nextLong().let { if (it == 0L) 1L else it }

  /** Every composition's parent: cancelled, the document is gone. */
  internal val job: Job = Job(scope.coroutineContext[Job])
  private val scope = CoroutineScope(scope.coroutineContext + job + thread)

  /** Why the document was closed, or null while it is open. Used on [thread]. */
  private var closed: Int? = null

  private val extensions = extensions.associateBy { it.wire.id }
  private val flattenable =
    extensions
      .filter { it.createFlattener(options.extensions) != null }
      .associate { it.wire.id to it.wire.version }

  /** The extensions to flatten for a player that reads [versions] of those it has. */
  private fun flattenedFor(versions: Map<String, Int>): Set<String> =
    flattenable
      .filter { (id, version) ->
        extensionForm == RcExtensionForm.Flattened || (versions[id] ?: 0) < version
      }
      .keys

  /**
   * [flattenedFor], for a player that connects now. One that comes to a closed document is told of
   * its end at once, before an extension could send it anything, so it gets all of it flattened.
   */
  private fun flattenedNow(versions: Map<String, Int>): Set<String> =
    if (closed == null) flattenedFor(versions) else flattenable.keys

  /** What a player is sent: the content for [display], without the operations of [flattened]. */
  private data class Shown(
    val display: RcStreamMessage.Display?,
    val flattened: Set<String> = emptySet(),
  )

  /** Makes the versions of a [Shown] that flattens, each from one of the composition's. */
  private inner class Flattening(ids: Set<String>) {
    private val flatteners = ids.map {
      checkNotNull(extensions.getValue(it).createFlattener(options.extensions))
    }
    val changes: Flow<*> = merge(*flatteners.map { it.changes }.toTypedArray())

    /** Encodes only the operations a flattener did not keep from the last version. */
    private val indexer = RcDocumentIndexer(options.extensions)
    private var last: RcWireIndex? = null

    /** [version], flattened, and what is known to have changed since the last one. */
    fun flatten(
      version: RcWireIndex,
      captured: RcCapturedChanges?,
    ): Pair<RcWireIndex, RcCapturedChanges?> {
      val before = last
      var moved: ((Int) -> Int)? =
        when {
          before == null -> null
          before === version || captured?.stableIds == true -> { id ->
            id
          }
          else -> RcChangeset.remapOf(RcChangeset.derive(before, version))::map
        }
      var document = version.document()
      var stable = true
      for (flattener in flatteners) {
        val flat = flattener.flatten(document, moved)
        document = flat.document
        stable = stable && flat.moved.all { (from, to) -> from == to }
        // The next one is given this one's documents, whose ids are no longer the content's.
        moved = moved?.let { { id -> flat.moved[id] ?: id } }
      }
      last = version
      // The ids are kept by what they are of, and a remap worked out from two versions could take
      // a row that moved for the one whose place it took.
      val changes = if (stable) RcCapturedChanges(emptySet(), emptySet()) else null
      return indexer.index(document) to changes
    }
  }

  /**
   * The content composed for one display, the host's own is `null`'s, or one of those [flattening]
   * some of its operations, which composes nothing. Used on [thread].
   */
  private inner class Variant(
    val shown: Shown,
    val source: RcStreamSource = RcStreamSource(options, stream),
    val flattening: Flattening? = null,
  ) {
    val display: RcStreamMessage.Display?
      get() = shown.display

    init {
      source.elsewhere = { hash -> versionElsewhere(source, hash) }
    }

    /** Per player on this display, the signal that it may have something to send. */
    val wakes = HashMap<RcStreamSender, Channel<Unit>>()
    /** The handlers of the actions this composition declares, for its players' events. */
    val bridge = RcStreamBridge()
    /** [finish]'s requests for this composition to render what it was last told. */
    val flushes = Channel<CompletableDeferred<Unit>>(Channel.UNLIMITED)
    /** A stop scheduled since its last long-poll ended, cancelled by the next. */
    var lingering: Job? = null
    /**
     * Started once this is in [variants]: content that throws at once ends the document through
     * that map, and a player of a composition it did not find there would wait for ever.
     */
    val composing: Job =
      scope.launch(start = CoroutineStart.LAZY) {
        try {
          if (flattening == null) {
            render(display, bridge, flushes) { bytes, captured -> publish(bytes, captured) }
          } else {
            flattening.changes.collect { flatten(null) }
          }
        } catch (cancelled: CancellationException) {
          throw cancelled
        } catch (error: Throwable) {
          end(RcStreamMessage.END_ERROR)
        }
      }

    init {
      // A composition that stopped renders nothing more: whoever waits on it waits no longer.
      composing.invokeOnCompletion {
        flushes.close()
        while (true) flushes.tryReceive().getOrNull()?.complete(Unit) ?: break
      }
    }

    fun publish(document: ByteArray, captured: RcCapturedChanges?) {
      if (source.closed != null) return
      if (!source.update(RcWireIndex.of(document, options.extensions), captured)) return
      wake()
      flattened().forEach { it.flatten(captured) }
    }

    /** The variants that flatten this one. */
    fun flattened(): List<Variant> =
      if (flattening != null) emptyList()
      else variants.values.filter { it.flattening != null && it.display == display }

    /** Makes the newest version of what this flattens; [captured] is what that changed. */
    fun flatten(captured: RcCapturedChanges?) {
      if (flattening == null || source.closed != null) return
      val version = variants[Shown(display)]?.source?.latest ?: return
      val (document, changes) = flattening.flatten(version, captured)
      if (source.update(document, changes)) wake()
    }

    private fun wake() = wakes.values.forEach { it.trySend(Unit) }
  }

  private val variants = LinkedHashMap<Shown, Variant>()

  /**
   * The versions of displays no composition is on now (stopped, or saved before a restart), the
   * least recently left first: a player that comes back to one, or reconnects holding one of its
   * versions, gets a changeset. At most `maxDisplays`. Used on [thread].
   */
  private val idle = LinkedHashMap<Shown, Idle>()

  /** [flattening] is kept with its versions, whose ids it knows the meaning of. */
  private class Idle(val source: RcStreamSource, val flattening: Flattening? = null)

  init {
    val own = Variant(Shown(null), resumed.firstOrNull()?.second ?: RcStreamSource(options, stream))
    variants[own.shown] = own
    own.composing.start()
    for ((display, source) in resumed.drop(1)) if (display != null)
      keepIdle(Shown(display), Idle(source))
  }

  private fun keepIdle(shown: Shown, left: Idle) {
    idle.remove(shown)
    idle[shown] = left
    // The host's own display is not one of them: only what was flattened for it is ever here.
    while (idle.keys.mapNotNull { it.display }.distinct().size > maxDisplays) {
      idle.remove(idle.keys.first())
    }
  }

  /** The version [hash] from any display's source but [asking]. */
  private fun versionElsewhere(asking: RcStreamSource, hash: Long): RcWireIndex? {
    for (variant in variants.values) {
      if (variant.source !== asking)
        variant.source.version(hash)?.let {
          return it
        }
    }
    for (left in idle.values) left.source.version(hash)?.let {
      return it
    }
    return null
  }

  /**
   * One player's messages, starting with `Start`. [upstream] is what that player says back; a
   * [oneWay] player says nothing, and gets keyframes instead. [display] is what the player renders
   * at, when it is known before its first `Display` (a WebSocket's query parameters), and
   * [extensions] the version it reads of each extension, when that is known before it says so: the
   * only way a [oneWay] player is sent an extension's operations.
   */
  public fun connect(
    upstream: Flow<RcStreamMessage.Upstream> = emptyFlow(),
    oneWay: Boolean = false,
    display: RcStreamMessage.Display? = null,
    extensions: Map<String, Int> = emptyMap(),
  ): Flow<RcStreamMessage.Downstream> = channelFlow {
    val wake = Channel<Unit>(Channel.CONFLATED)
    val outbound = Mutex()
    // Made and sent under one lock, so messages leave in the order the sender numbered them.
    // False once the stream has ended: nothing follows `End`, whichever of the player's upstream
    // and the document's changes reached it first.
    var ended = false
    suspend fun deliver(messages: () -> List<RcStreamMessage.Downstream>): Boolean =
      outbound.withLock {
        if (ended) return@withLock false
        val batch = withContext(thread) { messages() }
        for (message in batch) {
          send(message)
          if (message is RcStreamMessage.End) {
            ended = true
            break
          }
        }
        !ended
      }
    var flattened: Set<String>
    var on: Variant
    var sender: RcStreamSender
    withContext(thread) {
      flattened = flattenedNow(extensions)
      on = variantFor(Shown(display, flattened), current = null)
      sender = on.source.connect(oneWay).also { on.wakes[it] = wake }
    }
    // Moves this player to the composition for [asked], if there is or may be one.
    fun move(asked: Shown): List<RcStreamMessage.Downstream> {
      val next = variantFor(asked, current = on)
      if (next === on) return emptyList()
      on.wakes.remove(sender)
      val left = on
      sender = next.source.adopt(sender)
      next.wakes[sender] = wake
      on = next
      left(left, linger = false)
      return sender.pending()
    }
    try {
      coroutineScope {
        // The document gone without an end (its scope cancelled): this player's stream stops too.
        val gone = launch {
          job.join()
          wake.close()
        }
        val started = CompletableDeferred<Unit>()
        // Sends the player's half of an extension what the other says, until the stream ends.
        suspend fun talk(extension: RcStreamExtension, player: Flow<ByteArray>?) {
          started.await()
          try {
            extension.connect(player).collect { payload ->
              deliver { listOf(RcStreamMessage.ToExtension(extension.wire.id, payload)) }
            }
          } catch (cancelled: CancellationException) {
            throw cancelled
          } catch (error: Throwable) {
            close(RcStreamMessage.END_ERROR)
          }
        }
        val reader = launch {
          val halves = this@RcDocumentHost.extensions
          if (oneWay) {
            for ((id, extension) in halves) {
              if (id in extensions && id !in flattened) launch { talk(extension, null) }
            }
            return@launch
          }
          val said = HashMap<String, Channel<ByteArray>>()
          val talks = HashMap<String, Job>()
          upstream.collect { message ->
            when (message) {
              is RcStreamMessage.Event -> dispatch(on, message.event)
              is RcStreamMessage.Display -> deliver { move(Shown(message, flattened)) }
              is RcStreamMessage.Extensions -> {
                flattened = withContext(thread) { flattenedNow(message.versions) }
                // What it no longer reads has nothing more to say, or to be told.
                for (id in flattened) {
                  talks.remove(id)?.cancelAndJoin()
                  said.remove(id)
                }
                deliver { move(on.shown.copy(flattened = flattened)) }
              }
              is RcStreamMessage.FromExtension -> {
                val extension = halves[message.id]
                if (extension != null && message.id !in flattened) {
                  val player =
                    said.getOrPut(message.id) {
                      Channel<ByteArray>(Channel.BUFFERED).also { player ->
                        talks[message.id] = launch {
                          talk(extension, player.receiveAsFlow())
                          // It listens no longer: nothing waits for it to.
                          player.cancel()
                        }
                      }
                    }
                  try {
                    player.send(message.payload)
                  } catch (_: CancellationException) {
                    currentCoroutineContext().ensureActive()
                  }
                }
              }
              else -> deliver { sender.onUpstream(message) }
            }
          }
          said.values.forEach { it.close() }
        }
        if (deliver { sender.start() }) {
          started.complete(Unit)
          for (signal in wake) if (!deliver { sender.pending() }) break
        }
        // Between batches: the reader may be sending the one that ends the stream.
        outbound.withLock { reader.cancel() }
        gone.cancel()
      }
    } finally {
      withContext(NonCancellable + thread) {
        on.wakes.remove(sender)
        sender.close()
        left(on, linger = false)
      }
    }
  }

  /**
   * One long-poll: what to send a player that holds [held] of [stream] (0 for none), waiting up to
   * [timeoutMillis] for a version it does not hold. Every answer starts with `Start`; one with
   * nothing after it means nothing changed, and the player polls again with the same [held]. A
   * player holding the newest version of a finished document gets `End`.
   *
   * Each poll is a `Hello` and an `Ack` at once, so a polling player needs no state here between
   * polls. Its display's composition outlives each poll by [lingerMillis], for its next poll.
   *
   * [extensions] is the version the player reads of each extension. What an extension's halves say
   * to each other is not in the answers: such a player's updates have to reach it another way. A
   * finished document it gets flattened, as from [connect].
   */
  public suspend fun next(
    held: Long,
    stream: Long = this.stream,
    display: RcStreamMessage.Display? = null,
    features: Int = RcStreamMessage.FEATURE_REMAP,
    timeoutMillis: Long = 25_000,
    lingerMillis: Long = 60_000,
    extensions: Map<String, Int> = emptyMap(),
  ): List<RcStreamMessage.Downstream> {
    val wake = Channel<Unit>(Channel.CONFLATED)
    lateinit var on: Variant
    lateinit var sender: RcStreamSender
    val first =
      withContext(thread) {
        on = variantFor(Shown(display, flattenedNow(extensions)), current = null)
        on.lingering?.cancel()
        sender = on.source.connect()
        on.wakes[sender] = wake
        sender.start(RcStreamMessage.Hello(stream, held, features))
      }
    try {
      if (first.size > 1) return first
      return withTimeoutOrNull(timeoutMillis) {
        for (signal in wake) {
          val more = withContext(thread) { sender.pending() }
          if (more.isNotEmpty()) return@withTimeoutOrNull first + more
        }
        null
      } ?: first
    } finally {
      withContext(NonCancellable + thread) {
        on.wakes.remove(sender)
        sender.close()
        left(on, linger = true, lingerMillis)
      }
    }
  }

  /**
   * A player's [event], sent apart from its stream (a long-polling player posts it): handled by the
   * composition for [display] as one arriving on a connection would be.
   */
  public suspend fun event(event: RcStreamEvent, display: RcStreamMessage.Display? = null) {
    dispatch(withContext(thread) { variants[Shown(display)] ?: own() }, event)
  }

  /**
   * Runs [event]'s action handler in [variant]'s composition, or [onPlayerEvent]. A handler that
   * throws is the content failing, as an effect that throws is: the document ends with `End(error)`
   * for every player, not just the one whose tap ran it.
   */
  private suspend fun dispatch(variant: Variant, event: RcStreamEvent) {
    val failed =
      withContext(thread) {
        try {
          // Its handlers are where its content is composed.
          val composed = variants[Shown(variant.display)] ?: variant
          if (!composed.bridge.dispatch(event) && extensions.values.none { it.onEvent(event) }) {
            onPlayerEvent(event)
          }
          false
        } catch (cancelled: CancellationException) {
          throw cancelled
        } catch (error: Throwable) {
          true
        }
      }
    if (failed) close(RcStreamMessage.END_ERROR)
  }

  /** [variant] lost a player: stopped once none is left, unless it is the host's own. */
  private fun left(variant: Variant, linger: Boolean, lingerMillis: Long = 0) {
    // A closed document composes nothing more: each display keeps its final version (and `End`)
    // for the players that come to it later, rather than falling back to the host's own.
    if (variant.inUse() || variant.shown == Shown(null) || closed != null) return
    if (!linger) {
      stop(variant)
      return
    }
    variant.lingering?.cancel()
    variant.lingering = scope.launch {
      delay(lingerMillis)
      if (!variant.inUse() && variants[variant.shown] === variant) stop(variant)
    }
  }

  private fun Variant.inUse(): Boolean = wakes.isNotEmpty() || flattened().isNotEmpty()

  private fun own(): Variant = variants.getValue(Shown(null))

  /**
   * What makes [shown], started if need be. Its display is the one of [current], or the host's own,
   * when a new one would pass the limit or the document is closed.
   */
  private fun variantFor(shown: Shown, current: Variant?): Variant {
    val composed =
      variants[Shown(shown.display)]
        ?: compose(shown.display)
        ?: variants[Shown(current?.display)]
        ?: own()
    if (shown.flattened.isEmpty()) return composed
    val wanted = Shown(composed.display, shown.flattened)
    return variants[wanted]
      ?: idle.remove(wanted).let { left ->
        val flattening = left?.flattening ?: Flattening(wanted.flattened)
        val source = left?.source ?: RcStreamSource(options, stream)
        val variant = Variant(wanted, source, flattening)
        variants[wanted] = variant
        val reason = closed
        if (reason == null) {
          variant.composing.start()
        } else {
          // Nothing runs any more: the final version is made here, for a player that comes late.
          val made = runCatching { variant.flatten(null) }.isSuccess
          source.end(if (made) reason else RcStreamMessage.END_ERROR)
        }
        variant
      }
  }

  private fun compose(display: RcStreamMessage.Display?): Variant? {
    val composed = variants.values.count { it.flattening == null }
    if (closed != null || display == null || composed > maxDisplays) return null
    val shown = Shown(display)
    val source = idle.remove(shown)?.source ?: RcStreamSource(options, stream)
    return Variant(shown, source).also {
      variants[shown] = it
      it.composing.start()
    }
  }

  private fun stop(variant: Variant) {
    variants.remove(variant.shown)
    variant.composing.cancel()
    keepIdle(variant.shown, Idle(variant.source, variant.flattening))
    // The composition it was made from may have been there for it alone.
    if (variant.flattening != null) {
      variants[Shown(variant.display)]
        ?.takeIf { it.lingering?.isActive != true }
        ?.let { left(it, linger = false) }
    }
  }

  /** How many versions of the host's own display are kept, the newest included. */
  public suspend fun keptVersions(): Int = withContext(thread) { own().source.keptVersions }

  /**
   * What a restarted creator passes as `resume` to [rcDocumentHost] to continue this document's
   * stream: its id and the versions kept for each display, the host's own and up to `maxDisplays`
   * others (those being composed for, then those left most recently). Players that come back to the
   * restarted creator get a changeset from the version they hold, whichever display it was made
   * for; one whose version was not kept gets a whole document. Throws if the document is closed.
   *
   * Flattened documents are made anew: a player of one gets a whole document from the restarted
   * creator, and what it held in the copies an extension made may not stay.
   *
   * A version rendered after the save is not in it, and a player may already hold it: stop the host
   * first (cancel its scope), then save.
   */
  public suspend fun save(): ByteArray =
    withContext(thread) {
      val own = own().source
      val others =
        (variants.values.map { it.shown to it.source } +
            idle.entries.reversed().map { it.key to it.value.source })
          .mapNotNull { (shown, source) ->
            shown.display?.takeIf { shown.flattened.isEmpty() }?.let { it to source }
          }
          .distinctBy { it.first }
          .take(maxDisplays)
      RcDocumentHostSaved.write(listOf(null to own) + others)
    }

  /**
   * The newest version rendered for [display] (null: the host's own), or null when it is not
   * composed for that display or has not rendered yet. For a server that also answers a plain
   * request for the document, and for checking what a player shows. It has the operations of the
   * extensions as the content made them.
   */
  public suspend fun latest(display: RcStreamMessage.Display? = null): ByteArray? =
    withContext(thread) { variants[Shown(display)]?.source?.latest?.bytes }

  /** How many displays the content is composed for, the host's own included. */
  public suspend fun displays(): Int =
    withContext(thread) { variants.values.count { it.flattening == null } }

  /**
   * Keeps the newest version only: a player that comes back with any other gets a whole document.
   * For a document nobody has followed for a long time.
   */
  public suspend fun forgetHistory() {
    withContext(thread) {
      variants.values.forEach { it.source.forgetHistory() }
      idle.values.forEach { it.source.forgetHistory() }
    }
  }

  /**
   * Finishes the document: waits until every composition has rendered what its state says now, then
   * closes it with `End(done)`. Every player is sent that final version, if it does not hold it,
   * before `End`; one that connects afterwards gets it and `End` at once, with the operations of
   * extensions flattened, as they can send it nothing more. This does not wait for what an
   * extension has yet to send the players that are connected. For content whose last change was
   * just made, such as a chat reply the model finished writing: [close] alone may end the stream
   * before that change is rendered.
   */
  public suspend fun finish() {
    val flushed =
      withContext(thread) {
        if (closed != null) return@withContext emptyList()
        variants.values
          .filter { it.flattening == null }
          .map { variant ->
            CompletableDeferred<Unit>().also {
              if (variant.flushes.trySend(it).isFailure) it.complete(Unit)
            }
          }
      }
    // A render that failed ends the document with END_ERROR, whichever of this and the
    // composition's own handler gets there first: never END_DONE on the version before it.
    val reason =
      try {
        flushed.awaitAll()
        withContext(thread) { variants.values.forEach { it.flatten(null) } }
        RcStreamMessage.END_DONE
      } catch (cancelled: CancellationException) {
        throw cancelled
      } catch (error: Throwable) {
        RcStreamMessage.END_ERROR
      }
    close(reason)
  }

  /**
   * Ends the document for good with [reason] (`RcStreamMessage.END_DONE` …): it stops composing,
   * every connected player gets `End`, and a player that connects later is told at once. With
   * `END_DONE` the newest version rendered is final: each player is sent it first, if it does not
   * hold it, and so is a later one. Call it from outside the content; [finish] first renders what
   * was changed last.
   */
  public suspend fun close(reason: Int = RcStreamMessage.END_DONE) {
    withContext(thread) { end(reason) }
    job.cancel()
  }

  private fun end(reason: Int) {
    if (closed != null) return
    closed = reason
    for (variant in variants.values) {
      variant.source.end(reason)
      variant.wakes.values.forEach { it.trySend(Unit) }
    }
  }
}

/**
 * Starts [content] as a live document in this scope, for players to [RcDocumentHost.connect] to and
 * leave as they like; see [RcDocumentHost]. The parameters are [rcDocumentStream]'s; [display] is
 * the host's own, which players get until they say what they render at, and [maxDisplays] is how
 * many more the content is composed for at once.
 *
 * [extensions] are the creator's halves of the vendors' extensions the content uses, whose
 * operations [options] names too, and [extensionForm] says which players are sent those. Operations
 * of an extension that is not among them are sent to every player.
 */
@ExperimentalRcCreationApi
public fun CoroutineScope.rcDocumentHost(
  display: RemoteCreationDisplayInfo,
  options: RcStreamOptions = RcStreamOptions(),
  profile: Profile = RcPlatformProfiles.ANDROIDX,
  platform: RemoteCapturePlatform = RemoteCapturePlatform.None,
  onPlayerEvent: (RcStreamEvent) -> Unit = {},
  keyedComponentIds: Boolean = true,
  maxDisplays: Int = 4,
  resume: ByteArray? = null,
  applyNotifications: Boolean = true,
  extensions: List<RcStreamExtension> = emptyList(),
  extensionForm: RcExtensionForm = RcExtensionForm.Negotiated,
  content: @Composable @RemoteComposable () -> Unit,
): RcDocumentHost {
  val resumed = resume?.let { RcDocumentHostSaved.read(it, options) }.orEmpty()
  val thread = Dispatchers.Default.limitedParallelism(1)
  val host =
    RcDocumentHost(
      this,
      thread,
      options,
      maxDisplays,
      onPlayerEvent,
      extensions,
      extensionForm,
      resumed,
    ) { asked, bridge, flushes, publish ->
      val shown = streamContent(asked, keyedComponentIds, bridge, content)
      compose(
        asked?.toDisplayInfo(display) ?: display,
        profile,
        platform,
        shown,
        keyedComponentIds,
        flushes,
      ) { bytes, captured ->
        publish(bytes, captured)
      }
    }
  // As in rcDocumentStream: writes from outside the composition reach it once applied.
  if (applyNotifications)
    launch(host.job + thread) {
      val applies = Channel<Unit>(Channel.CONFLATED)
      val writes = Snapshot.registerGlobalWriteObserver { applies.trySend(Unit) }
      try {
        for (apply in applies) Snapshot.sendApplyNotifications()
      } finally {
        writes.dispose()
      }
    }
  return host
}
