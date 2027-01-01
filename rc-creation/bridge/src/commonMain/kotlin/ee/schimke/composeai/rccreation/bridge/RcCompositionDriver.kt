package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.BroadcastFrameClock
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Recomposer
import ee.schimke.composeai.rccreation.common.CreationDisplayInfo
import ee.schimke.composeai.rccreation.common.Profile
import ee.schimke.composeai.rccreation.common.RemoteDocumentWriter
import ee.schimke.composeai.rccreation.compose.capture.RemoteCapturePlatform
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensity
import ee.schimke.composeai.rccreation.compose.capture.RemoteDocumentSession
import ee.schimke.composeai.rccreation.compose.capture.from
import ee.schimke.composeai.rccreation.compose.capture.wireValue
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rcplayer.editstream.RcCapturedChanges
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * A remote composition kept alive off the UI, for a host that renders it again as it changes: a
 * [RemoteDocumentSession] with a recomposer and a frame clock of its own, on [scope]'s dispatcher,
 * which must run one thing at a time.
 *
 * It holds what every such host needs and decides nothing else. When to [render], what to do with a
 * version, and what a failure means are the host's: a stream publishes a changeset and ends on a
 * failure, the embedded player keeps the last good document, a Wear widget renders when asked.
 *
 * Run [recompose] first, then [setContent]: content composed before the recomposer runs is composed
 * again as soon as it does, and rendered twice. The recomposer, and so the content's effects, are
 * children of [scope]: an effect that throws fails it.
 *
 * @param platform what a UI toolkit adds to the content, as for [rcDocumentStream].
 * @param keyed whether components keep the ids `LocalKeyedComponentIds` gives them. A render then
 *   copies the components that did not change, and says which did ([RcRenderedVersion.captured]).
 *   The content has to provide the local itself.
 * @param takeFrame asked before each frame the composition wants; false withholds it until the host
 *   calls [sendFrame]. By default every frame is answered at once, since remote content does not
 *   animate: on a UI's clock, the player's own frames would make the composition ask for more.
 */
@ExperimentalRcCreationApi
public class RcCompositionDriver(
  private val scope: CoroutineScope,
  private val display: RemoteCreationDisplayInfo,
  private val profile: Profile,
  platform: RemoteCapturePlatform = RemoteCapturePlatform.None,
  private val keyed: Boolean = false,
  remoteDensity: RemoteDensity = RemoteDensity.from(display),
  private val takeFrame: () -> Boolean = { true },
) {
  private var frameTime = 0L
  private val clock: BroadcastFrameClock = BroadcastFrameClock {
    scope.launch { if (takeFrame()) sendFrame() }
  }
  private val recomposer = Recomposer(scope.coroutineContext + clock)
  private val session =
    RemoteDocumentSession(
        display,
        recomposer,
        remoteDensity = remoteDensity,
        profile = profile,
        platform = platform,
      )
      .also { it.reuseUnchangedComponents = keyed }

  /** Called in the apply phase of every batch of changes ([RemoteDocumentSession]). */
  public var onChangesApplied: (() -> Unit)? by session::onChangesApplied

  /**
   * Called, on whichever thread applied it, when a state that only the last [render] read has
   * changed: nothing is composed for it, but what was rendered is stale.
   */
  public var onRenderInputsChanged: (() -> Unit)? by session::onRenderInputsChanged

  /** Whether a state the last [render] read has changed since. */
  public val renderInputsChanged: Boolean
    get() = session.renderInputsChanged

  /** What the recomposer is doing; at most [Recomposer.State.Idle] when nothing is pending. */
  public val state: StateFlow<Recomposer.State>
    get() = recomposer.currentState

  /** Whether no recomposition is pending. */
  public val isIdle: Boolean
    get() = state.value <= Recomposer.State.Idle

  /** Waits until no recomposition is pending. */
  public suspend fun awaitIdle() {
    state.first { it <= Recomposer.State.Idle }
  }

  /** Whether the composition is waiting for a frame `takeFrame` withheld. */
  public val hasFrameAwaiters: Boolean
    get() = clock.hasAwaiters

  /** Sends the composition a frame now. */
  public fun sendFrame() {
    frameTime += FRAME_NANOS
    clock.sendFrame(frameTime)
  }

  /** Recomposes until cancelled or [stop]ped, throwing what the content throws. */
  public suspend fun recompose() {
    withContext(clock) { recomposer.runRecomposeAndApplyChanges() }
  }

  /** Composes [content], replacing any before it. */
  public fun setContent(content: @Composable @RemoteComposable () -> Unit) {
    session.setContent(content)
  }

  /** The composition as it is now, as a document. */
  public fun render(): RcRenderedVersion {
    val writer =
      RemoteDocumentWriter(
        // TODO(upstream): a Dp display's header gets pixel dimensions, as AndroidX writes it; see
        // the fork's PROVENANCE.md, "Upstream follow-ups".
        CreationDisplayInfo(
          display.width,
          display.height,
          (display.density * 160f).toInt(),
          display.densityBehavior.wireValue,
        ),
        null,
        profile,
      )
    val bytes = session.render(writer).encodeToByteArray()
    return RcRenderedVersion(
      bytes,
      if (keyed) RcCapturedChanges(session.keyedComponentIds, session.changedComponentIds)
      else null,
    )
  }

  /** Stops recomposing; the composition stays as it is until [dispose]. */
  public fun stop() {
    recomposer.cancel()
  }

  /**
   * Tears the composition down. Neither callback is called again: disposal clears the tree, which
   * would otherwise be reported, and rendered, as any change is.
   */
  public fun dispose() {
    onChangesApplied = null
    session.dispose()
    recomposer.cancel()
  }

  private companion object {
    const val FRAME_NANOS = 16_666_667L
  }
}

/** One render of an [RcCompositionDriver]. */
@ExperimentalRcCreationApi
public class RcRenderedVersion(
  /** The encoded document. */
  public val bytes: ByteArray,
  /** What changed since the render before, for a changeset; null when components are not keyed. */
  public val captured: RcCapturedChanges?,
)
