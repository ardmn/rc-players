package ee.schimke.composeai.rcplayer.compose

import android.content.Context
import android.content.ContextWrapper
import android.os.Bundle
import android.widget.FrameLayout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.platform.ViewCompositionStrategy
import androidx.compose.ui.platform.createLifecycleAwareWindowRecomposer
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.findViewTreeLifecycleOwner
import androidx.lifecycle.setViewTreeLifecycleOwner
import androidx.savedstate.SavedStateRegistry
import androidx.savedstate.SavedStateRegistryController
import androidx.savedstate.SavedStateRegistryOwner
import androidx.savedstate.findViewTreeSavedStateRegistryOwner
import androidx.savedstate.setViewTreeSavedStateRegistryOwner
import ee.schimke.composeai.rcplayer.protocol.RcOperationProfiles
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent

/**
 * The player as an Android view, for a host that isn't a Compose app, as [RcComposePlayer] is for
 * one that is. The document fills the view.
 *
 * It needs nothing of the activity around it: one that isn't a `ComponentActivity`, such as
 * Flutter's, has none of the owners Compose looks for above a view, so this brings its own.
 */
@ExperimentalRcPlayerApi
public class RcComposePlayerView(
  context: Context,
  private val typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
) : FrameLayout(context) {
  private var prepared by mutableStateOf<RcPreparedDocument?>(null)
  private val values = mutableStateMapOf<String, RcNamedValue>()
  private val store = RcHostValueStore(values)
  private val compose = ComposeView(context)
  private var owner: HostlessOwner? = null

  /** The actions and messages of the document, on the main thread. */
  public var onEvent: (RcPlayerEvent) -> Unit = {}

  public var theme: RcPlayerTheme by mutableStateOf(RcPlayerTheme.System)

  /** The names the document declares, which [set] takes. */
  public val names: List<String>
    get() = store.declaredVariables.keys.sorted() // lint-ok: cost, once per document

  init {
    compose.setViewCompositionStrategy(ViewCompositionStrategy.DisposeOnDetachedFromWindow)
    compose.setContent {
      val document = prepared ?: return@setContent
      // Another document starts from the beginning.
      key(document) {
        RcComposePlayer(
          document,
          Modifier.fillMaxSize(),
          theme,
          namedValues = values,
          onEvent = { onEvent(it) },
          typefaces = typefaces,
        )
      }
    }
  }

  /**
   * Plays [bytes] from the start. Values set for names the new document also declares are kept.
   *
   * Throws, and then shows nothing, when the bytes are no document or hold an operation this player
   * doesn't draw; [lenient] plays the latter without it
   * ([RcComposeSupportReport.requireRenderable]).
   */
  public fun play(bytes: ByteArray, lenient: Boolean = false) {
    prepared = null
    val document =
      try {
        // The desktop profile: one Compose implementation draws the same operations on both. The
        // player's own image loader fetches images the document only names.
        decodeCmpDocument(bytes).also {
          it
            .composeSupportReport(
              RcOperationProfiles.CMP_DESKTOP_ALPHA18,
              availableFontFamilies = typefaces.families,
              allowExternalImagePlaceholders = true,
            )
            .requireRenderable(lenient)
        }
      } catch (e: Exception) {
        store.attach(emptyMap())
        throw e
      }
    store.attach(declaredVariables(document))
    prepared = RcPreparedDocument(document)
  }

  /** Sets a named value; false when the document declares no such name, or one of another type. */
  public fun set(name: String, value: RcNamedValue): Boolean = store.set(name, value)

  /** Goes back to the document's own value for [name]; false when it declares no such name. */
  public fun clear(name: String): Boolean = store.clear(name)

  override fun onAttachedToWindow() {
    super.onAttachedToWindow()
    if (
      findViewTreeLifecycleOwner() == null || findViewTreeSavedStateRegistryOwner() == null
    ) {
      val mine = HostlessOwner(context.lifecycleOwner()?.lifecycle)
      owner = mine
      setViewTreeLifecycleOwner(mine)
      setViewTreeSavedStateRegistryOwner(mine)
      // The window's shared recomposer looks for an owner at the top of the window, where there is
      // none.
      compose.setParentCompositionContext(
        createLifecycleAwareWindowRecomposer(lifecycle = mine.lifecycle)
      )
    }
    addView(compose, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT))
  }

  override fun onDetachedFromWindow() {
    removeView(compose)
    super.onDetachedFromWindow()
    owner?.let {
      it.end()
      owner = null
      compose.setParentCompositionContext(null)
      setViewTreeLifecycleOwner(null)
      setViewTreeSavedStateRegistryOwner(null)
    }
  }

  /** The view won't be shown again. */
  public fun dispose() {
    compose.disposeComposition()
    prepared = null
  }
}

private fun Context.lifecycleOwner(): LifecycleOwner? =
  generateSequence(this) { (it as? ContextWrapper)?.baseContext }
    .firstNotNullOfOrNull { it as? LifecycleOwner }

/** A lifecycle that follows [host]'s, or is resumed while there is none, and saves no state. */
private class HostlessOwner(private val host: Lifecycle?) : SavedStateRegistryOwner {
  private val registry = LifecycleRegistry(this)
  private val saved =
    SavedStateRegistryController.create(this).apply { performRestore(null as Bundle?) }
  private val follow = LifecycleEventObserver { _, event -> registry.handleLifecycleEvent(event) }

  override val lifecycle: Lifecycle
    get() = registry

  override val savedStateRegistry: SavedStateRegistry
    get() = saved.savedStateRegistry

  init {
    if (host != null) host.addObserver(follow)
    else registry.currentState = Lifecycle.State.RESUMED
  }

  fun end() {
    host?.removeObserver(follow)
    // One that never started has nothing to end, and may not jump to destroyed.
    if (registry.currentState != Lifecycle.State.INITIALIZED) {
      registry.currentState = Lifecycle.State.DESTROYED
    }
  }
}
