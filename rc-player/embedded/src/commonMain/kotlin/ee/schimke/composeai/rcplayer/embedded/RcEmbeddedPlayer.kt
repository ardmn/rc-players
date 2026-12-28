package ee.schimke.composeai.rcplayer.embedded

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Recomposer
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ImageBitmap
import ee.schimke.composeai.rccreation.bridge.ExperimentalRcCreationApi
import ee.schimke.composeai.rccreation.bridge.LocalRcHostBridge
import ee.schimke.composeai.rccreation.bridge.RcCompositionDriver
import ee.schimke.composeai.rccreation.common.Profile
import ee.schimke.composeai.rccreation.common.RcProfiles
import ee.schimke.composeai.rccreation.compose.capture.ComposeUiCapturePlatform
import ee.schimke.composeai.rccreation.compose.capture.Profile
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcLiveDocument
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcplayer.compose.RcPlayerTheme
import ee.schimke.composeai.rcplayer.compose.RcTypefaceLoader
import ee.schimke.composeai.rcplayer.compose.rememberRcNamedValues
import ee.schimke.composeai.rcplayer.editstream.RcChangeset
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Plays `@RemoteComposable` [content] in the same process, without capture.
 *
 * The remote content is composed once and kept alive. An edit recomposes only what changed in the
 * retained remote tree, and the tree is re-rendered into a document after each applied batch.
 * Structure and data take two different routes:
 * - **Structure**: an edit to what the remote content reads goes through that recompose-and-render,
 *   and the player gets the next version of its document ([RcLiveDocument]). What the player holds
 *   (a value an action set, an animation under way, scroll) carries over wherever the edit left its
 *   declaration alone. To start afresh, for another design say, call this under a different
 *   [androidx.compose.runtime.key].
 * - **Data**: values, actions and host UI declared through [LocalRcHostBridge] (an [RcLiveBridge]
 *   here) skip it. A changed value reaches the player's named values without a new document.
 *
 * The remote content runs on its own [Recomposer], dispatcher and frame clock, not as a child of
 * this composition, as the one-shot capture does. A design that throws while composing or rendering
 * is reported through [onFailure], and the last good document stays on screen. The host composition
 * never sees the exception.
 *
 * @param key what [content] describes; an editor passes its document. The remote content recomposes
 *   whenever it changes, and a failed session is replaced by a fresh one. It has to be explicit: a
 *   composable lambda keeps its identity across recompositions and updates its body in place, and
 *   that update does not reach a composition on another recomposer and thread.
 *
 * The document is built by the common byte writer and decoded, and each later one reaches the
 * player as the changeset from the one before ([RcChangeset]). Decode measured 10–30 µs against
 * 0.3–0.5 ms for the recompose-and-render it follows, so a typed writer would remove an encoder
 * rather than a cost.
 *
 * @param encodePng carries bitmaps inline as PNG, as `captureCommonRemoteDocument` does; each
 *   bitmap is encoded once per session rather than once per render.
 * @param onDocument told each time the structure produced a new document.
 * @param onRendered told each time the latest [content] has been composed and any document it
 *   produced handed to the player, including when it changed nothing: the point at which the player
 *   shows what [content] describes.
 */
@OptIn(ExperimentalRcPlayerApi::class)
@ExperimentalRcCreationApi
@Composable
public fun RcEmbeddedPlayer(
  display: RemoteCreationDisplayInfo,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  encodePng: ((ImageBitmap) -> ByteArray?)? = null,
  onEvent: (RcPlayerEvent) -> Unit = {},
  onDocument: (RcDocument) -> Unit = {},
  onRendered: () -> Unit = {},
  onFailure: (Throwable) -> Unit = {},
  key: Any? = null,
  content: @Composable @RemoteComposable () -> Unit,
) {
  RcEmbeddedPlayer(
    display,
    RcPlayerExtensions.None,
    modifier,
    theme,
    typefaces,
    encodePng,
    onEvent,
    onDocument,
    onRendered,
    onFailure,
    key,
    content,
  )
}

/**
 * As above, for [content] that may write the operations of [extensions], and plays them with these.
 */
@ExperimentalRcCreationApi
@ExperimentalRcPlayerApi
@ExperimentalRcWireExtension
@Composable
public fun RcEmbeddedPlayer(
  display: RemoteCreationDisplayInfo,
  extensions: RcPlayerExtensions,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  encodePng: ((ImageBitmap) -> ByteArray?)? = null,
  onEvent: (RcPlayerEvent) -> Unit = {},
  onDocument: (RcDocument) -> Unit = {},
  onRendered: () -> Unit = {},
  onFailure: (Throwable) -> Unit = {},
  key: Any? = null,
  content: @Composable @RemoteComposable () -> Unit,
) {
  // Key and content in one state, so the remote composition always sees a matching pair. As two
  // states it could compose one edit's content against the previous edit's key, and pin a failure
  // to the wrong key.
  val currentInput by rememberUpdatedState(remember(key, content) { Input(key, content) })
  val currentOnDocument by rememberUpdatedState(onDocument)
  val currentOnRendered by rememberUpdatedState(onRendered)
  val currentOnFailure by rememberUpdatedState(onFailure)
  val wire = extensions.wire
  var document by remember(display, wire) { mutableStateOf<RcLiveDocument?>(null) }
  // A healthy session follows content changes through recomposition. A failed one is dead, and is
  // replaced (a new generation) once the key moves on from the one it failed at.
  var generation by remember { mutableIntStateOf(0) }
  // Each session declares into a bridge of its own. The player plays through the bridge of the
  // session whose document is up, so a replacement session (after a failure, or for a new display)
  // takes over only once it has rendered; until then the last good document keeps its values,
  // handlers and host content.
  val bridge = remember(display, encodePng, generation, wire) { RcLiveBridge() }
  var shownBridge by remember { mutableStateOf<RcLiveBridge?>(null) }
  var failedAt by remember { mutableStateOf<FailedAt?>(null) }
  failedAt?.let { failure ->
    if (failure.key != key) {
      SideEffect {
        failedAt = null
        generation++
      }
    }
  }

  LaunchedEffect(display, encodePng, generation, wire) {
    // What the session reports is applied back here, on the host's dispatcher.
    val host = this
    // A session that replaces a failed one continues the last good document, still on screen.
    val playing = document?.bytes
    fun report(block: () -> Unit) {
      host.launch { block() }
    }
    // The remote content runs off the host entirely, as the one-shot capture does: on a dispatcher
    // and frame clock of its own. On the host's clock, every snapshot change (the player's own
    // frame time included) made the remote recomposer ask for a frame, which advanced the player,
    // which changed a snapshot again: a frame loop that never idled. The remote content never
    // animates, so its clock just answers at once.
    withContext(Dispatchers.Default.limitedParallelism(1)) {
      // The player in this process is rc-players' own, which reads AndroidX's operations and the
      // experimental ones (a custom component for an input, a mesh, a pattern).
      val driver =
        RcCompositionDriver(
          this,
          display,
          // A vendor's operations too, once the host installs an extension that reads some.
          if (wire.opcodes.any(RcExtendedOpcode::isExtended))
            RcEmbeddedPlayerProfile.withVendorExtensions()
          else RcEmbeddedPlayerProfile,
          ComposeUiCapturePlatform(encodePng),
        )
      // The version the player holds once every report so far has run: they run in order, and
      // those of a session this one replaced were cancelled with it.
      var last = playing?.let { RcWireIndex.of(it, wire) }
      var renderedOnce = false
      // The key the session last composed, on the session's own thread. A failure belongs to it,
      // not to whatever key the host holds by the time the report reaches it: if the host has
      // moved to another key meanwhile, pinning the failure there would leave the dead session up.
      var composedKey: Any? = null
      // Whether the latest render failed. Sticky until one succeeds: an apply that changes no node
      // renders nothing, and the content it composed is still the content that failed to render.
      var renderFailed = false
      fun fail(error: Throwable) {
        val failedKey = composedKey
        report {
          if (failedAt == null) failedAt = FailedAt(failedKey)
          currentOnFailure(error)
        }
      }
      fun renderNow() {
        try {
          val next = RcWireIndex.of(driver.render().bytes, wire)
          val nextDocument = next.document()
          val previous = last
          // Structural equality: a recomposition that changed nothing the document records (a
          // bridged value re-declared, say) leaves the player's document, and its state, alone. A
          // session's first document is always reported: the player moves to its bridge with it.
          val changed = !renderedOnce || nextDocument != previous?.document()
          val changeset =
            if (changed && previous != null) RcChangeset.derive(previous, next) else null
          if (changed) last = next
          renderedOnce = true
          renderFailed = false
          bridge.rendered()
          if (changed) {
            report {
              val live = document
              if (live == null || changeset == null) document = RcLiveDocument(next.bytes, wire)
              else live.advance(changeset, next)
              shownBridge = bridge
              currentOnDocument(nextDocument)
            }
          }
        } catch (cancelled: CancellationException) {
          throw cancelled
        } catch (error: Throwable) {
          // Throwable, not Exception: a design's `TODO()` throws an Error, and it is as much the
          // design's failure as any other.
          renderFailed = true
          bridge.renderFailed()
          fail(error)
        }
      }
      driver.onChangesApplied = ::renderNow
      // A state read only while rendering (in a `RemoteCanvas` draw lambda, say) applies nothing
      // when it changes. It is re-rendered once the recomposer is idle: a change that composition
      // reads too is rendered by its apply, which leaves nothing to render here.
      val renderRequests = Channel<Unit>(Channel.CONFLATED)
      driver.onRenderInputsChanged = { renderRequests.trySend(Unit) }
      launch {
        for (request in renderRequests) {
          driver.awaitIdle()
          if (driver.renderInputsChanged) renderNow()
        }
      }
      try {
        // The recomposer runs before the content is set: content composed before it started was
        // composed again as soon as it did, and rendered twice.
        var initialFailure: Throwable? = null
        launch {
          try {
            driver.setContent {
              // Read here, not inside the provider, so this scope (and its SideEffect) recomposes
              // with every new key or content.
              val input = currentInput
              composedKey = input.key
              val content = input.content
              CompositionLocalProvider(LocalRcHostBridge provides bridge) { content() }
              // After the latest content is composed and applied, so after any render it caused.
              // A recomposition that changes no node renders nothing, and is reported all the same.
              SideEffect { if (!renderFailed) report { currentOnRendered() } }
            }
          } catch (cancelled: CancellationException) {
            throw cancelled
          } catch (error: Throwable) {
            initialFailure = error
            driver.stop()
          }
        }
        try {
          driver.recompose()
        } catch (cancelled: CancellationException) {
          // Cancelled for the content's own failure, which is reported below; otherwise the
          // session is being torn down.
          if (initialFailure == null) throw cancelled
        }
        initialFailure?.let { throw it }
      } catch (cancelled: CancellationException) {
        throw cancelled
      } catch (error: Throwable) {
        fail(error)
        // Held until the next key replaces this generation, rather than disposed at once.
        awaitCancellation()
      } finally {
        // The bridge may still be the one the last good document plays through, until a
        // replacement session renders. Frozen, disposal leaves its declarations where they are.
        bridge.freeze()
        renderRequests.close()
        driver.dispose()
      }
    }
  }

  val namedValues = rememberRcNamedValues()
  val played = shownBridge ?: bridge
  LaunchedEffect(played, namedValues) {
    // The map holds the bridge's values and nothing else, so it mirrors each snapshot exactly: a
    // name no longer declared stops overriding the document, which then plays its own default.
    snapshotFlow { played.namedValues() }
      .collect { current ->
        (namedValues.keys - current.keys).forEach(namedValues::remove)
        namedValues.putAll(current)
      }
  }

  // One lambda for as long as the bridge is the same, reading the host's latest callback: with the
  // registry also cached, a host recomposing for its own reasons hands the player only arguments it
  // already has, and the player skips.
  val currentOnEvent by rememberUpdatedState(onEvent)
  val dispatch =
    remember(played) {
      { event: RcPlayerEvent -> if (!played.dispatch(event)) currentOnEvent(event) }
    }

  val current = document ?: return
  RcComposePlayer(
    current,
    extensions,
    modifier = modifier,
    theme = theme,
    namedValues = namedValues,
    onEvent = dispatch,
    typefaces = typefaces,
    customComponents = played.customComponents(),
  )
}

/**
 * Moves to [next] by [changeset]. The changeset is checked against the document it makes; one that
 * does not make [next] costs the player its state, never the edit.
 */
@OptIn(ExperimentalRcPlayerApi::class)
private fun RcLiveDocument.advance(changeset: ByteArray, next: RcWireIndex) {
  try {
    applyChangeset(changeset)
  } catch (_: RuntimeException) {
    replace(next.bytes)
  }
}

private class FailedAt(val key: Any?)

private class Input(val key: Any?, val content: @Composable @RemoteComposable () -> Unit)

/**
 * The profile [RcEmbeddedPlayer] captures its content under: what the player in this process, which
 * is rc-players' own, reads. AndroidX's profile with its experimental operations (a custom
 * component for an input, a 2D mesh, a pattern, a flow row). A one-shot capture of the same content
 * under this profile is the document the embedded player plays.
 */
@ExperimentalRcCreationApi
public val RcEmbeddedPlayerProfile: Profile =
  Profile(profileFlags = RcProfiles.PROFILE_ANDROIDX or RcProfiles.PROFILE_EXPERIMENTAL)
