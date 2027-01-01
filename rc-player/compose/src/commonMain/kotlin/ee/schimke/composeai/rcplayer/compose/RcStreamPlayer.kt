package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.SnapshotStateMap
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.intl.Locale
import androidx.compose.ui.unit.IntSize
import ee.schimke.composeai.rcplayer.editstream.RcStreamEvent
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.editstream.RcStreamValue
import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcTheme
import ee.schimke.composeai.rcplayer.runtime.RcHostActionValue
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.withContext

/**
 * Plays an RC stream (docs/design/RC_STREAM.md): the creator's [downstream] messages in, and what
 * this player says back through [onUpstream] — its `Hello`, its `Display` (this player's size,
 * density, font scale, theme and locale), an `Ack` once each version has been drawn, a `Resync`
 * whenever it cannot continue, and an `Event` for each host action the document reports.
 *
 * Replay runs off the main thread. Each version is shown as [RcComposePlayer] shows an
 * [RcLiveDocument]: what the versions share is carried from one to the next. Until the first
 * version arrives nothing is drawn, at whatever size [modifier] gives.
 *
 * [features] says what this player can apply: by default changesets that move ids.
 *
 * [receiver] holds the version shown, and says which in its `Hello` when the stream starts, so the
 * creator sends only what that version lacks: nothing, or one changeset. By default it lives as
 * long as this call does. Hoist it, into a `ViewModel` say, and a player recreated with its
 * activity shows the version it held at once and resumes from it, rather than being sent the whole
 * document again. A hoisted receiver already holds its [features]; one receiver serves one player
 * at a time.
 *
 * [onUpstream] is called on the main thread; hand each message to the transport.
 *
 * [onEnd] is called when the creator ends the stream for good (`End`, with its reason): the last
 * version stays on screen, and the stream cannot be resumed, so the transport need not reconnect.
 */
@Composable
@ExperimentalRcPlayerApi
public fun RcStreamPlayer(
  downstream: Flow<RcStreamMessage.Downstream>,
  onUpstream: (RcStreamMessage.Upstream) -> Unit,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  namedValues: SnapshotStateMap<String, RcNamedValue> = rememberRcNamedValues(),
  onEvent: (RcPlayerEvent) -> Unit = {},
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  systemColors: (name: String) -> Color? = rememberRcPlatformSystemColors(),
  customComponents: RcCustomComponentRegistry = RcCustomComponentRegistry.Empty,
  features: Int = RcStreamMessage.FEATURE_REMAP,
  receiver: RcStreamReceiver =
    rememberRcStreamReceiver(downstream, features, RcPlayerExtensions.None),
  onEnd: (reason: Int) -> Unit = {},
) {
  RcStreamPlayer(
    downstream,
    onUpstream,
    RcVersionTransition.None,
    modifier,
    theme,
    namedValues,
    onEvent,
    typefaces,
    systemColors,
    customComponents,
    features,
    receiver,
    onEnd,
  )
}

/**
 * Plays an RC stream as above, moving between versions that change the document's structure by
 * [transition] (see [RcVersionTransition]): each recomposition the creator streams animates in,
 * whichever way its state went.
 */
@Composable
@ExperimentalRcPlayerApi
public fun RcStreamPlayer(
  downstream: Flow<RcStreamMessage.Downstream>,
  onUpstream: (RcStreamMessage.Upstream) -> Unit,
  transition: RcVersionTransition,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  namedValues: SnapshotStateMap<String, RcNamedValue> = rememberRcNamedValues(),
  onEvent: (RcPlayerEvent) -> Unit = {},
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  systemColors: (name: String) -> Color? = rememberRcPlatformSystemColors(),
  customComponents: RcCustomComponentRegistry = RcCustomComponentRegistry.Empty,
  features: Int = RcStreamMessage.FEATURE_REMAP,
  receiver: RcStreamReceiver =
    rememberRcStreamReceiver(downstream, features, RcPlayerExtensions.None),
  onEnd: (reason: Int) -> Unit = {},
) {
  RcStreamPlayer(
    downstream,
    onUpstream,
    RcPlayerExtensions.None,
    modifier,
    theme,
    namedValues,
    onEvent,
    typefaces,
    systemColors,
    customComponents,
    features,
    receiver,
    onEnd,
    transition,
  )
}

/**
 * Plays an RC stream as above, whose documents may use the operations of [extensions]. A [receiver]
 * of your own is made with their [RcPlayerExtensions.wire].
 */
@Composable
@ExperimentalRcPlayerApi
@ExperimentalRcWireExtension
public fun RcStreamPlayer(
  downstream: Flow<RcStreamMessage.Downstream>,
  onUpstream: (RcStreamMessage.Upstream) -> Unit,
  extensions: RcPlayerExtensions,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  namedValues: SnapshotStateMap<String, RcNamedValue> = rememberRcNamedValues(),
  onEvent: (RcPlayerEvent) -> Unit = {},
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  systemColors: (name: String) -> Color? = rememberRcPlatformSystemColors(),
  customComponents: RcCustomComponentRegistry = RcCustomComponentRegistry.Empty,
  features: Int = RcStreamMessage.FEATURE_REMAP,
  receiver: RcStreamReceiver = rememberRcStreamReceiver(downstream, features, extensions),
  onEnd: (reason: Int) -> Unit = {},
  transition: RcVersionTransition = RcVersionTransition.None,
) {
  // What a hoisted receiver already holds is shown at once: when it holds the newest version the
  // creator sends nothing more, and the player would otherwise stay blank.
  var document by
    remember(downstream, receiver) {
      mutableStateOf(receiver.current?.let { RcLiveDocument(it) })
    }
  val upstream by rememberUpdatedState(onUpstream)
  val events by rememberUpdatedState(onEvent)
  val ended by rememberUpdatedState(onEnd)
  val installed by rememberUpdatedState(extensions)

  var size by remember { mutableStateOf(IntSize.Zero) }
  val density = LocalDensity.current
  val dark = theme.resolve() == RcTheme.DARK
  val display =
    if (size == IntSize.Zero) null
    else
      RcStreamMessage.Display(
        size.width,
        size.height,
        density.density,
        density.fontScale,
        dark,
        Locale.current.toLanguageTag(),
      )
  // Bumped on every Start, so the creator hears the display again after each Hello.
  var greetings by remember(downstream) { mutableStateOf(0) }
  LaunchedEffect(display, greetings) { if (display != null && greetings > 0) upstream(display) }

  LaunchedEffect(downstream, receiver) {
    val connections = RcExtensionConnections { upstream(it) }
    try {
      downstream.collect { message ->
        val update = withContext(Dispatchers.Default) { receiver.receive(message) }
        if (message is RcStreamMessage.Start) connections.start(installed, message.oneWay)
        update.upstream.forEach { upstream(it) }
        if (message is RcStreamMessage.Start) connections.connect()
        if (message is RcStreamMessage.ToExtension) connections.receive(message)
        if (message is RcStreamMessage.Start) greetings++
        if (update.ended) ended(update.endReason)
        val version = update.version ?: return@collect
        val live = document
        if (live == null) document = RcLiveDocument(version) else live.show(version, update.remap)
        // Acknowledged once drawn: the frame that composes it, then the one after.
        withFrameNanos {}
        withFrameNanos {}
        receiver.ack(update)?.let { upstream(it) }
      }
    } finally {
      connections.close()
    }
  }

  val playerModifier = modifier.onSizeChanged { size = it }
  val live = document
  if (live == null) {
    Box(playerModifier)
    return
  }
  RcComposePlayer(
    live,
    extensions,
    playerModifier,
    theme,
    namedValues,
    onEvent = { event ->
      event.toStreamEvent()?.let { upstream(RcStreamMessage.Event(it)) }
      events(event)
    },
    typefaces,
    systemColors,
    customComponents,
    transition,
  )
}

/** What the player's extensions and their halves at the creator say to each other. */
@OptIn(ExperimentalRcWireExtension::class)
private class RcExtensionConnections(private val upstream: (RcStreamMessage.Upstream) -> Unit) {
  private var extensions = RcPlayerExtensions.None
  private var oneWay = false
  private var connections = emptyMap<String, RcExtensionConnection>()

  /** Says which extensions there are: before the player's `Hello`, which is what is answered. */
  fun start(extensions: RcPlayerExtensions, oneWay: Boolean) {
    close()
    this.extensions = extensions
    this.oneWay = oneWay
    val versions = extensions.extensions.associate { it.wire.id to it.wire.version }
    if (!oneWay && versions.isNotEmpty()) upstream(RcStreamMessage.Extensions(versions))
  }

  fun connect() {
    connections = buildMap {
      for (extension in extensions.extensions) {
        val id = extension.wire.id
        extension
          .connect { payload -> if (!oneWay) upstream(RcStreamMessage.FromExtension(id, payload)) }
          ?.let { put(id, it) }
      }
    }
  }

  fun receive(message: RcStreamMessage.ToExtension) {
    connections[message.id]?.receive(message.payload)
  }

  fun close() {
    connections.values.forEach { it.close() }
    connections = emptyMap()
  }
}

/** A receiver for [downstream] that reads the operations of [extensions]. */
@Composable
private fun rememberRcStreamReceiver(
  downstream: Flow<RcStreamMessage.Downstream>,
  features: Int,
  extensions: RcPlayerExtensions,
): RcStreamReceiver =
  remember(downstream, features, extensions) { RcStreamReceiver(extensions.wire, features) }

private fun RcPlayerEvent.toStreamEvent(): RcStreamEvent? =
  when (this) {
    is RcPlayerEvent.HostAction -> RcStreamEvent.HostAction(actionId)
    is RcPlayerEvent.HostActionMetadata -> RcStreamEvent.HostActionMetadata(actionId, metadata)
    is RcPlayerEvent.HostNamedAction -> RcStreamEvent.HostNamedAction(name, value.toStreamValue())
    is RcPlayerEvent.DebugMessage -> null
    is RcPlayerEvent.PlaybackFailure -> null
  }

private fun RcHostActionValue.toStreamValue(): RcStreamValue =
  when (this) {
    RcHostActionValue.None -> RcStreamValue.None
    is RcHostActionValue.FloatValue -> RcStreamValue.FloatValue(value)
    is RcHostActionValue.IntegerValue -> RcStreamValue.IntegerValue(value)
    is RcHostActionValue.TextValue -> RcStreamValue.TextValue(value)
    is RcHostActionValue.FloatListValue -> RcStreamValue.FloatListValue(value.toFloatArray())
  }
