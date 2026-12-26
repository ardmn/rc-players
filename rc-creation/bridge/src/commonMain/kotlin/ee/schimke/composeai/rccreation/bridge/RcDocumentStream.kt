package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.ProvidableCompositionLocal
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.runtime.staticCompositionLocalOf
import ee.schimke.composeai.rccreation.common.Profile
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.RemoteCapturePlatform
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.modifier.LocalKeyedComponentIds
import ee.schimke.composeai.rcplayer.editstream.RcCapturedChanges
import ee.schimke.composeai.rcplayer.editstream.RcStreamEvent
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamOptions
import ee.schimke.composeai.rcplayer.editstream.RcStreamSource
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.channels.ProducerScope
import kotlinx.coroutines.channels.ReceiveChannel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * [content] as an RC stream (docs/design/RC_STREAM.md): the messages a player needs to follow it as
 * its state changes. Collecting the flow composes [content] once and keeps it composed; the first
 * version goes out whole and every later one as a changeset from the version the player holds.
 *
 * [upstream] is what the player says back:
 * - `Hello` and `Resync` decide what the next message starts from;
 * - `Ack`s pace the stream: while a player has [RcStreamOptions.maxInFlight] versions it has not
 *   acknowledged, changes are only noted, and the next message covers all of them;
 * - a `Display` composes [content] again for that display;
 * - each `Event` (a host action the player reported) runs, on the composition's own thread, the
 *   handler the content declared for it through [LocalRcHostBridge] (`action(name) { … }`), or
 *   otherwise goes to [onPlayerEvent]: that is how a click in the player changes state here.
 *
 * Without an upstream, pass [oneWay]: the player recovers at keyframes instead.
 *
 * With [keyedComponentIds] (the default), components take their ids from their composition keys
 * (`LocalKeyedComponentIds`), so a component keeps its id from one version to the next wherever its
 * key does: key list items by identity (`key(item.id)`) and removing one is a skip of its
 * operations, not a rewrite of every component after it, and a player keeps each item's state.
 *
 * A player takes a version in place, recomposing only what reads a changed value, when the version
 * changes only value declarations. A text from state is one already (`"Count $n".rs`). A colour or
 * number from state is written as a literal into the operation that reads it unless it is declared:
 * read it through `DeclaredRemoteColor(argb)`, `DeclaredRemoteFloat(value)` or
 * `DeclaredRemoteInt(value)`, where it changes, and the stream sends a change of that state as a
 * change of the declaration alone.
 *
 * [platform] is what a UI toolkit adds to the content's composition: with
 * `:rc-creation-compose-ui`, `ComposeUiCapturePlatform` encodes its bitmaps and gives it
 * `LocalDensity`. Without one, content uses remote types alone, which is all a server on a target
 * without Compose UI has.
 *
 * The content runs as `RcEmbeddedPlayer`'s does (docs/design/RC_CREATION_BRIDGE.md): on a
 * recomposer, single thread and frame clock of its own, so it never waits on a UI frame.
 *
 * With [applyNotifications] (the default), snapshot writes made anywhere are noticed: the flow
 * sends apply notifications itself while it is collected. Turn it off where a UI already sends them
 * on its own thread (an app, a UI test): sending them here would run that UI's apply observers on
 * this flow's thread.
 */
@ExperimentalRcCreationApi
public fun rcDocumentStream(
  display: RemoteCreationDisplayInfo,
  upstream: Flow<RcStreamMessage.Upstream> = emptyFlow(),
  oneWay: Boolean = false,
  options: RcStreamOptions = RcStreamOptions(),
  profile: Profile = RcPlatformProfiles.ANDROIDX,
  platform: RemoteCapturePlatform = RemoteCapturePlatform.None,
  onPlayerEvent: (RcStreamEvent) -> Unit = {},
  keyedComponentIds: Boolean = true,
  applyNotifications: Boolean = true,
  content: @Composable @RemoteComposable () -> Unit,
): Flow<RcStreamMessage.Downstream> = flow {
  // A channelFlow that fails cancels its collector, which then loses the messages still in the
  // buffer, `End(error)` among them. So this one ends normally, and the error is thrown once the
  // collector has had everything.
  var failure: Throwable? = null
  val messages = channelFlow {
    try {
      streamDocument(
        display,
        upstream,
        oneWay,
        options,
        profile,
        platform,
        onPlayerEvent,
        keyedComponentIds,
        applyNotifications,
        content,
      )
    } catch (cancelled: CancellationException) {
      throw cancelled
    } catch (error: Throwable) {
      send(RcStreamMessage.End(RcStreamMessage.END_ERROR))
      failure = error
    }
  }
  emitAll(messages)
  failure?.let { throw it }
}

/** Composes the content and sends its messages until cancelled. Throws what the content throws. */
private suspend fun ProducerScope<RcStreamMessage.Downstream>.streamDocument(
  display: RemoteCreationDisplayInfo,
  upstream: Flow<RcStreamMessage.Upstream>,
  oneWay: Boolean,
  options: RcStreamOptions,
  profile: Profile,
  platform: RemoteCapturePlatform,
  onPlayerEvent: (RcStreamEvent) -> Unit,
  keyedComponentIds: Boolean,
  applyNotifications: Boolean,
  content: @Composable @RemoteComposable () -> Unit,
) {
  val thread = Dispatchers.Default.limitedParallelism(1)
  withContext(thread) {
    val source = RcStreamSource(options)
    val sender = source.connect(oneWay)
    // Each batch is made and sent under one lock, so messages leave in the order the sender
    // numbered them, and a full buffer suspends the composition rather than ending the stream.
    val outbound = Mutex()
    suspend fun sendAll(
      messages: () -> List<RcStreamMessage.Downstream>,
    ) = outbound.withLock { messages().forEach { send(it) } }
    sendAll { sender.start() }

    // Snapshot writes from outside a composition (a callback, another thread) reach the recomposer
    // only once applied; nothing else in a headless process sends the notification.
    val applies = Channel<Unit>(Channel.CONFLATED)
    val writes =
      if (applyNotifications) Snapshot.registerGlobalWriteObserver { applies.trySend(Unit) }
      else null
    if (applyNotifications) launch { for (apply in applies) Snapshot.sendApplyNotifications() }

    // What the player last asked for; every change, of size, density, font scale, theme or
    // locale, composes the content again for it.
    val displays = MutableStateFlow<RcStreamMessage.Display?>(null)
    val bridge = RcStreamBridge()
    if (!oneWay) {
      launch {
        upstream.collect { message ->
          when (message) {
            is RcStreamMessage.Display -> displays.value = message
            is RcStreamMessage.Event ->
              // A handler that throws is the content failing: the stream ends as it does then.
              if (!bridge.dispatch(message.event)) onPlayerEvent(message.event)
            else -> sendAll { sender.onUpstream(message) }
          }
        }
      }
    }

    try {
      displays.collectLatest { asked ->
        val current = asked?.toDisplayInfo(display) ?: display
        val shown = streamContent(asked, keyedComponentIds, bridge, content)
        compose(current, profile, platform, shown, keyedComponentIds) { bytes, captured ->
          sendAll { source.publish(bytes, captured)[sender].orEmpty() }
        }
      }
    } finally {
      writes?.dispose()
      applies.close()
      sender.close()
    }
  }
}

/**
 * Composes [content] for [display] and calls [publish] with each version it renders, until
 * cancelled. Renders are conflated: a version is rendered after a batch of changes is applied, or
 * when a state only a render reads changes, and a slow [publish] skips the versions in between.
 *
 * Each of [flushes] is completed once every change applied before it was sent has been composed,
 * rendered and published: what a creator waits on before it finishes the document.
 */
internal suspend fun compose(
  display: RemoteCreationDisplayInfo,
  profile: Profile,
  platform: RemoteCapturePlatform,
  content: @Composable @RemoteComposable () -> Unit,
  keyed: Boolean,
  flushes: ReceiveChannel<CompletableDeferred<Unit>>? = null,
  publish: suspend (ByteArray, RcCapturedChanges?) -> Unit,
): Unit = coroutineScope {
  // Everything here, the recomposer and so the content's effects included, is a child of this
  // scope: an effect that throws (a `LaunchedEffect`, a `produceState`) fails the scope, which
  // throws that error from here, as a composition or render that throws does. Built on the
  // caller's job instead, the effect would cancel the caller, and the caller would see only a
  // cancellation: a host would end its players' streams without `End(error)`, as if it had gone.
  val driver = RcCompositionDriver(this, display, profile, platform, keyed)
  val renders = Channel<Unit>(Channel.CONFLATED)
  driver.onChangesApplied = { renders.trySend(Unit) }
  driver.onRenderInputsChanged = { renders.trySend(Unit) }
  // Flushes waiting for the next render; only the render loop and the flush reader touch it, and
  // both run in this composition's scope, which a host keeps on one thread.
  val waiting = ArrayList<CompletableDeferred<Unit>>()
  try {
    if (flushes != null) {
      launch {
        for (flush in flushes) {
          // Changes made outside the composition reach it now, not at the next apply.
          Snapshot.sendApplyNotifications()
          waiting += flush
          renders.trySend(Unit)
        }
      }
    }
    launch {
      var last: ByteArray? = null
      for (render in renders) {
        driver.awaitIdle()
        val flushed = waiting.toList()
        waiting.clear()
        // Completed however the render ends, so whoever waits on a flush (`finish`) does not wait
        // for ever; a render that throws fails it with the error, so `finish` ends the stream
        // with END_ERROR, never END_DONE on the version before.
        try {
          // What Compose touched since the last render, which wrote the version last published
          // or the same bytes: the changeset from it compares only those components.
          val rendered = driver.render()
          val bytes = rendered.bytes
          if (last?.contentEquals(bytes) != true) publish(bytes, rendered.captured)
          last = bytes
          flushed.forEach { it.complete(Unit) }
        } catch (cancelled: CancellationException) {
          flushed.forEach { it.complete(Unit) }
          throw cancelled
        } catch (error: Throwable) {
          flushed.forEach { it.completeExceptionally(error) }
          throw error
        }
      }
    }
    // The recomposer runs before the content is set: content composed before it started was
    // composed again as soon as it did, and rendered twice. Started undispatched, it is running
    // before the content's launch, queued behind it on this one thread, sets the content.
    launch(start = CoroutineStart.UNDISPATCHED) { driver.recompose() }
    launch { driver.setContent(content) }
    awaitCancellation()
  } finally {
    waiting.forEach { it.complete(Unit) }
    renders.close()
    driver.dispose()
  }
}

/**
 * [content] as a stream composes it: with keyed component ids as asked, the display the player
 * asked for, if it has, as [LocalRcStreamDisplay], and [bridge] as [LocalRcHostBridge], so an
 * action's handler runs when a player reports it.
 */
internal fun streamContent(
  display: RcStreamMessage.Display?,
  keyedComponentIds: Boolean,
  bridge: RcStreamBridge,
  content: @Composable @RemoteComposable () -> Unit,
): @Composable @RemoteComposable () -> Unit = {
  CompositionLocalProvider(
    LocalKeyedComponentIds provides keyedComponentIds,
    LocalRcStreamDisplay provides display,
    LocalRcHostBridge provides bridge,
    content = content,
  )
}

/**
 * What the player this composition renders for asked for, with `Display`: its size, density, font
 * scale, theme and locale. Size, density and font scale already apply (the document is laid out for
 * them, and `LocalDensity`, with Compose UI's platform, is the player's); read this for what only
 * the content can apply, such as strings for [RcStreamMessage.Display.locale] or colours for
 * [RcStreamMessage.Display.dark]. Null until a player says, and outside a stream.
 */
@ExperimentalRcCreationApi
public val LocalRcStreamDisplay: ProvidableCompositionLocal<RcStreamMessage.Display?> =
  staticCompositionLocalOf {
    null
  }

/** The display a player asked for, keeping what it cannot say from [base]. */
internal fun RcStreamMessage.Display.toDisplayInfo(
  base: RemoteCreationDisplayInfo,
): RemoteCreationDisplayInfo =
  RemoteCreationDisplayInfo(
    width = widthPx.coerceAtLeast(1),
    height = heightPx.coerceAtLeast(1),
    densityDpi = (density * 160f).toInt().coerceAtLeast(1),
    fontScale = fontScale.takeIf { it > 0f } ?: 1f,
    isInspectionMode = base.isInspectionMode,
    densityBehavior = base.densityBehavior,
  )
