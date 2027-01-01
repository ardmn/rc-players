@file:Suppress("RestrictedApi", "RestrictedApiAndroidX")

package ee.schimke.composeai.rcwidget.wear.live

import android.graphics.Bitmap
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Recomposer
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.glance.wear.core.WearWidgetParams
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.compose.LocalLifecycleOwner
import ee.schimke.composeai.rccreation.bridge.ExperimentalRcCreationApi
import ee.schimke.composeai.rccreation.bridge.RcCompositionDriver
import ee.schimke.composeai.rccreation.compose.capture.ComposeUiCapturePlatform
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensity
import ee.schimke.composeai.rccreation.compose.modifier.LocalKeyedComponentIds
import ee.schimke.composeai.rcplayer.editstream.RcCapturedChanges
import ee.schimke.composeai.rcwidget.creation.RcCaptureProfiles
import ee.schimke.composeai.rcwidget.creation.RcWearTemplateContainer
import java.io.ByteArrayOutputStream
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.time.Duration

/**
 * One widget instance's retained composition, on the runtime's single thread.
 *
 * The content is composed once, inside the host-framed Wear container (`RcWearTemplateContainer`),
 * and kept: a change recomposes what read it, and [render] re-records the retained tree, copying
 * the keyed components that did not change. Each render is a template whose frame the watch's
 * values are written into (`RcWearWidgetTemplate.instantiate`), exactly as `rc-widget-wear`'s own
 * templates are.
 *
 * It runs only while warm. [park] stops sending frames and moves its lifecycle to `CREATED`, so
 * `collectAsStateWithLifecycle` collectors stop; changes made while parked wait for the next wake.
 */
@OptIn(ExperimentalRcCreationApi::class)
internal class RcWearLiveSession(
  val params: WearWidgetParams,
  private val widget: RcLiveWearWidget,
  private val scope: CoroutineScope,
  private val frameBudget: Int,
) : LifecycleOwner {
  private val registry = LifecycleRegistry.createUnsafe(this)
  override val lifecycle: Lifecycle
    get() = registry

  val readiness = RcWidgetReadiness()

  /** Bumped (on the runtime thread) whenever the tree or a render input changed. */
  var changes: Long = 0
    private set

  /** [changes] as of the last [render]. */
  private var renderedChanges: Long = -1

  /** Whether the frame budget ran out this wake: the content did not go idle on its own. */
  private val starved = MutableStateFlow(false)

  // Frames left before the content counts as never going idle. Refilled whenever the recomposer is
  // idle while warm, so the budget bounds a run of frames, not a session's life.
  private var framesLeft = 0
  private var isWarm = false
  private val driver =
    RcCompositionDriver(
      scope,
      CANVAS,
      RcCaptureProfiles.androidXExperimentalWrap,
      platform = ComposeUiCapturePlatform(::encodePng),
      keyed = true,
      remoteDensity = RemoteDensity.Host,
      takeFrame = ::takeFrame,
    )
  private var runner: Job? = null

  /** Called on the runtime thread after a change is applied: the owner decides whether to render. */
  var onChanged: (() -> Unit)? = null

  val isClean: Boolean
    get() = renderedChanges == changes && !driver.renderInputsChanged

  /** No recomposition is pending: a change made while parked shows here before it is applied. */
  val isIdle: Boolean
    get() = driver.isIdle

  private var refills: Job? = null

  init {
    driver.onChangesApplied = { changed() }
    driver.onRenderInputsChanged = { scope.launch { changed() } }
  }

  private fun changed() {
    changes++
    onChanged?.invoke()
  }

  /** Starts composing. The recomposer runs before the content is set, as `rcDocumentStream`'s. */
  suspend fun start() {
    runner = scope.launch { driver.recompose() }
    refills = scope.launch {
      driver.state.collect { state ->
        if (state <= Recomposer.State.Idle && isWarm) framesLeft = frameBudget
      }
    }
    setLifecycle(Lifecycle.State.CREATED)
    warm()
    driver.setContent {
      CompositionLocalProvider(
        LocalKeyedComponentIds provides true,
        LocalLifecycleOwner provides this,
        LocalRcWidgetReadiness provides readiness,
      ) {
        RcWearTemplateContainer(background = widget.background) { widget.Content(params) }
      }
    }
  }

  // Waking and parking each hop to the main thread for the lifecycle, so they could interleave: a
  // park finishing after a wake would cancel the wake's holds. One at a time, in the order asked.
  private val transitions = Mutex()

  /** Lets the composition run: frames flow and lifecycle collectors start. */
  suspend fun warm() =
    transitions.withLock {
      isWarm = true
      framesLeft = frameBudget
      starved.value = false
      // Before collectors restart, so each one's first value is waited for.
      readiness.wake()
      setLifecycle(Lifecycle.State.RESUMED)
      if (driver.hasFrameAwaiters && takeFrame()) driver.sendFrame()
    }

  /**
   * Stops the composition doing anything until the next [warm]. Not cancellable: a park cut short
   * (its caller's request went away) would leave collectors running with nothing left to stop them.
   */
  suspend fun park() =
    withContext(NonCancellable) {
      transitions.withLock {
        isWarm = false
        framesLeft = 0
        setLifecycle(Lifecycle.State.CREATED)
        readiness.park()
      }
    }

  /** Whether collectors are stopped: the lifecycle has reached `CREATED`. */
  val isParked: Boolean
    get() = registry.currentState == Lifecycle.State.CREATED

  /** Whether the budget allows another frame, taking it if so. */
  private fun takeFrame(): Boolean {
    if (framesLeft <= 0) {
      if (driver.hasFrameAwaiters) starved.value = true
      return false
    }
    framesLeft--
    return true
  }

  /**
   * Waits until nothing holds the first frame and the composition is idle (or starved), up to
   * [budget]. True when it settled, false when the budget ran out first.
   */
  suspend fun settle(budget: Duration): Boolean =
    withTimeoutOrNull(budget) {
      combine(driver.state, readiness.holds, starved) { state, holds, starved ->
          holds <= 0 && (state <= Recomposer.State.Idle || starved)
        }
        .first { it }
    } != null

  /** The retained tree as a template document, and what changed since the last render. */
  fun render(): Rendered {
    val seen = changes
    val rendered = driver.render()
    renderedChanges = seen
    return Rendered(
      rendered.bytes,
      checkNotNull(rendered.captured) { "The driver is keyed" },
      settled = readiness.holds.value <= 0,
    )
  }

  /**
   * Tears the session down. Not cancellable: a caller cancelled midway (a request that went away)
   * would otherwise leave the composition, its recomposer and its collectors running, unreachable.
   */
  suspend fun dispose() =
    withContext(NonCancellable) {
      // Tearing the content down applies changes too; nothing should render a session going away.
      onChanged = null
      setLifecycle(Lifecycle.State.DESTROYED)
      driver.dispose()
      runner?.cancel()
      refills?.cancel()
    }

  // Lifecycle observers (`repeatOnLifecycle`) are added on the main thread, so the registry is only
  // ever touched there.
  private suspend fun setLifecycle(state: Lifecycle.State) =
    withContext(Dispatchers.Main.immediate) {
      val current = registry.currentState
      when {
        current == Lifecycle.State.DESTROYED -> Unit
        // Disposed before its start reached CREATED: the registry can't go straight there.
        current == Lifecycle.State.INITIALIZED && state == Lifecycle.State.DESTROYED -> {
          registry.currentState = Lifecycle.State.CREATED
          registry.currentState = state
        }
        else -> registry.currentState = state
      }
    }

  class Rendered(val template: ByteArray, val captured: RcCapturedChanges, val settled: Boolean)

  companion object {
    /** `RcWearWidgetTemplate`'s capture canvas: instantiating replaces it with the widget's. */
    val CANVAS: RemoteCreationDisplayInfo = RemoteCreationDisplayInfo(200, 112, 160)

    private fun encodePng(image: ImageBitmap): ByteArray? =
      runCatching {
          ByteArrayOutputStream()
            .also { image.asAndroidBitmap().compress(Bitmap.CompressFormat.PNG, 100, it) }
            .toByteArray()
        }
        .getOrNull()
  }
}
