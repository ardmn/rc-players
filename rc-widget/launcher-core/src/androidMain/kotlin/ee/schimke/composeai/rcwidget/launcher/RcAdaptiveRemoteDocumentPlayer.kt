@file:Suppress("RestrictedApi")

package ee.schimke.composeai.rcwidget.launcher

import android.graphics.Bitmap
import android.graphics.Canvas
import android.view.View
import android.view.ViewGroup
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.remote.core.CoreDocument
import androidx.compose.remote.core.Limits
import androidx.compose.remote.core.RemoteComposeBuffer
import androidx.compose.remote.player.core.RemoteDocument
import androidx.compose.remote.player.core.platform.BitmapLoader
import androidx.compose.remote.player.view.RemoteComposePlayer
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.viewinterop.AndroidView
import ee.schimke.composeai.rcplayer.edit.hardcodeLayoutSpacing
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import java.io.ByteArrayInputStream
import kotlin.math.min

/**
 * Wrap-content-friendly drop-in for [androidx.compose.remote.player.compose.RemoteDocumentPlayer].
 *
 * Works around an AndroidX `remote-player-compose` bug where pinning width but leaving height
 * unbounded fails to size the host slot to the document's intrinsic content height
 * (yschimke/homeassistant-remotecompose#153).
 *
 * Root cause: `RemoteComposeView.onMeasure` only invokes `CoreDocument.measure(...)` when its
 * `AndroidPaintContext` is non-null, and the paint context is constructed lazily on the first
 * `dispatchDraw` (`AndroidRemoteContext.useCanvas(canvas)`). The Compose-side
 * `RemoteDocumentPlayer` wraps the view in an `AndroidView` whose first `onMeasure` runs before the
 * first draw, so the View skips the document measure pass and reports the authored canvas size
 * instead of the intrinsic content size — the host slot ends up sized to the captured canvas.
 *
 * The fix here:
 * 1. Read the parent's max constraints via [BoxWithConstraints].
 * 2. Build a single [RemoteComposePlayer] view, warm it up with one off-screen `measure → layout →
 *    draw` cycle at the parent's max constraints. The draw populates the paint context.
 * 3. Re-measure the warmed-up view with the same specs; this time `onMeasure` runs the document's
 *    measure pass and reports the intrinsic content size.
 * 4. Pin a Compose `Box` to the resulting `(measuredWidth, measuredHeight)` and embed the same view
 *    via [AndroidView] inside. The view runs at EXACTLY constraints from the pinned `Box`, so the
 *    cached intrinsic measurement carries through.
 *
 * Single-View, no throwaway measurer — the same view we warm up is the one Compose displays. [seed]
 * writes the host's live values into the View before that warm-up draw, so its first frame shows
 * current data (a first frame shows current data). Re-warms only when [documentBytes] or the
 * parent's constraints change.
 *
 * **Pinned (EXACTLY) slots.** When the parent fixes *both* axes (`Modifier.size(...)`, or a
 * `fillMaxSize()` inside an already-sized box — a resize preview), the intrinsic measurement above
 * is the wrong model: a full-bleed `fillMaxSize()` document (the launcher widget surface) has *no*
 * intrinsic size, so steps 2–4 would collapse the slot to ~1px and render blank. Instead we play
 * the document at the parent's EXACT size — exactly as the launcher widget does — so it fills the
 * slot and its runtime size-breakpoints (see `RemoteSizeBreakpoint`) read the real canvas. The View
 * is rebuilt (and re-primed) whenever that size changes: a `RemoteComposePlayer` re-measured at a
 * new size after its first draw paints blank or only fills up to its first size, so re-using one
 * View across a resize is exactly the "widget goes blank once resized" bug. Decoded bytes are
 * cached by the caller, so a resize only rebuilds the View + prime, not the document.
 */
@Composable
public fun RcAdaptiveRemoteDocumentPlayer(
  documentBytes: ByteArray,
  modifier: Modifier = Modifier,
  bitmapLoader: BitmapLoader = BitmapLoader.UNSUPPORTED,
  init: (RemoteComposePlayer) -> Unit = {},
  seed: (RemoteComposePlayer) -> Unit = {},
  onNamedAction: (name: String, value: Any?) -> Unit = { _, _ -> },
  contentDescription: String? = null,
  onError: (Throwable) -> Unit = {},
  error: @Composable (Throwable) -> Unit = {},
) {
  val context = LocalContext.current
  // A document that throws while it decodes, warms up or measures is disabled, and [error] takes
  // its place until the bytes change.
  var failure by remember(documentBytes) { mutableStateOf<Throwable?>(null) }
  // The player is remembered across recompositions; its listener reads the latest callbacks.
  val latestOnNamedAction by rememberUpdatedState(onNamedAction)
  val latestOnError by rememberUpdatedState(onError)
  val fail: (Throwable) -> Unit = {
    failure = it
    latestOnError(it)
  } // Named host actions (an app's own taps) reach the document's action callbacks; numeric ones
  // (a launcher widget's) reach the View's id listener below. Both go to [onNamedAction].
  val namedActions = CoreDocument.ActionCallback { name, value ->
    runCatching { latestOnNamedAction(name, value) }.onFailure(fail)
  }

  failure?.let {
    Box(modifier) { error(it) }
    return
  }
  run {
    BoxWithConstraints(modifier) {
      val density = LocalDensity.current
      val maxWPx = constraints.maxWidth
      val maxHPx = constraints.maxHeight
      val preparedBytes =
        remember(documentBytes, density.density, density.fontScale) {
          prepareForViewPlayer(documentBytes, density.density, density.fontScale)
        }

      if (constraints.hasFixedWidth && constraints.hasFixedHeight) {
        // The parent pins the slot (EXACTLY on both axes) — the launcher
        // widget and the long-press resize preview, whose size is forced
        // from outside. Build the player for this exact size and rebuild
        // it whenever the size changes (key on width/height too).
        //
        // We deliberately do NOT re-use one primed View across resizes: a
        // `RemoteComposePlayer` that has been measured + drawn once paints
        // blank — or only fills up to its first size — when it is later
        // re-measured at a different size (its layout is cached at the
        // first draw and never rebuilt; with `FEATURE_PAINT_MEASURE = 1`
        // it doesn't even re-run the document measure). That is the
        // "widget goes blank / doesn't fill once resized" bug. Re-keying
        // on the size gives each slot a freshly primed View that fills it
        // and reflows its size-breakpoints; the caller caches the decoded
        // bytes, so only the View + prime is rebuilt per (discrete) size.
        val view =
          remember(preparedBytes, maxWPx, maxHPx) {
            runCatching {
                RemoteComposePlayer(context).apply {
                  setBitmapLoader(bitmapLoader)
                  setDocument(RemoteDocument(decode(preparedBytes, namedActions)))
                  // The live values before the first draw, so the View starts settled on them
                  // rather than tweening in from the document's baked ones a frame later.
                  seed(this)
                  // One off-screen draw warms the paint context so the first
                  // on-screen frame isn't blank; EXACTLY constraints size the
                  // View directly, so no intrinsic re-measure is needed.
                  primeFixed(this, maxWPx, maxHPx)
                  init(this)
                  addIdActionListener { id, value ->
                    runCatching { latestOnNamedAction(id.toString(), value) }.onFailure(fail)
                  }
                }
              }
              .onFailure(fail)
              .getOrNull()
          } ?: return@BoxWithConstraints
        view.contentDescription = contentDescription
        // Swap the embedded View when a resize produces a new instance.
        key(view) { AndroidView(factory = { view }, modifier = Modifier.fillMaxSize()) }
      } else {
        val view =
          remember(preparedBytes, maxWPx, maxHPx) {
            runCatching {
                RemoteComposePlayer(context).apply {
                  setBitmapLoader(bitmapLoader)
                  setDocument(RemoteDocument(decode(preparedBytes, namedActions)))
                  // The live values before the first draw, so the View starts settled on them
                  // rather than tweening in from the document's baked ones a frame later.
                  seed(this)
                  primeAndMeasure(this, maxWPx, maxHPx)
                  init(this)
                  // The View only exposes id-keyed action callbacks.
                  // A host decodes the payload value, so
                  // the id is surfaced as the name and the value
                  // passed through.
                  addIdActionListener { id, value ->
                    runCatching { latestOnNamedAction(id.toString(), value) }.onFailure(fail)
                  }
                }
              }
              .onFailure(fail)
              .getOrNull()
          } ?: return@BoxWithConstraints
        view.contentDescription = contentDescription
        val widthDp = with(density) { clampWarmupDimension(view.measuredWidth, maxWPx).toDp() }
        val heightDp = with(density) { clampWarmupDimension(view.measuredHeight, maxHPx).toDp() }
        Box(modifier = Modifier.size(widthDp, heightDp)) {
          // AndroidView's factory runs once per composition node. A new remembered player must
          // replace that node too, otherwise changed bytes keep painting the previous document.
          // Keep the same lifecycle as the fixed-slot path, including constraint-driven warmup.
          key(view) { AndroidView(factory = { view }, modifier = Modifier.fillMaxSize()) }
        }
      }
    }
  }
}

/**
 * Rewrites host-density layout spacing (`spacedBy(n.dp)`) into pixel literals for
 * [RemoteComposePlayer]: AndroidX's `CoreDocument` layout managers read `mSpacedBy` only as a
 * literal float, so a variable id leaks `NaN` into layout sizes and breaks downstream
 * `FloatExpression`s that read measured canvas dimensions. Documents without variable layout
 * spacing (or that fail to decode, left for [decode] to report) come back untouched.
 */
internal fun prepareForViewPlayer(
  bytes: ByteArray,
  density: Float,
  fontScale: Float = 1f,
): ByteArray {
  val decoded =
    runCatching { RcDocumentCodec.decode(bytes, RcWireLimits()) }.getOrNull() ?: return bytes
  val spaced = decoded.hardcodeLayoutSpacing(density, fontScale)
  return if (spaced === decoded) bytes else RcDocumentCodec.encode(spaced)
}

private fun decode(bytes: ByteArray, actions: CoreDocument.ActionCallback): CoreDocument {
  // The player rejects URL and file image operations at parse time unless opted in; a host that
  // plays one passes a BitmapLoader that resolves them.
  Limits.ENABLE_IMAGE_URLS = true
  Limits.ENABLE_IMAGE_FILES = true
  return CoreDocument().apply {
    initFromBuffer(RemoteComposeBuffer.fromInputStream(ByteArrayInputStream(bytes)))
    addActionCallback(actions)
  }
}

/**
 * Two-phase warmup:
 * - first `measure → layout → draw` populates the `AndroidPaintContext` (without it the document's
 *   measure pass is silently skipped);
 * - `forceLayout()` clears the cached measure result;
 * - second `measure` re-runs `onMeasure` with the same specs but a populated paint context, so the
 *   View reports the intrinsic content size instead of the authored canvas size.
 */
private const val MAX_WARMUP_DIMENSION_PX = 4096

private fun primeAndMeasure(view: RemoteComposePlayer, maxWPx: Int, maxHPx: Int) {
  val widthSpec = toMeasureSpec(maxWPx)
  val heightSpec = toMeasureSpec(maxHPx)
  view.measure(widthSpec, heightSpec)

  val measuredW = view.measuredWidth
  val measuredH = view.measuredHeight

  val warmupW = clampWarmupDimension(measuredW, maxWPx)
  val warmupH = clampWarmupDimension(measuredH, maxHPx)

  view.layout(0, 0, warmupW, warmupH)
  val warmupBmp = Bitmap.createBitmap(warmupW, warmupH, Bitmap.Config.ARGB_8888)
  view.draw(Canvas(warmupBmp))
  warmupBmp.recycle()
  // The initial draw can cache a partial layout at the full canvas height. Force a full
  // document measure as well as clearing the Android View measurement caches.
  view.document.document.invalidateMeasure()
  forceLayoutTree(view)
  view.measure(widthSpec, heightSpec)
}

private fun forceLayoutTree(view: View) {
  // RemoteComposePlayer is a FrameLayout. Clearing only its measurement cache leaves the inner
  // RemoteComposeView free to reuse its pre-paint measurement for identical MeasureSpecs.
  view.forceLayout()
  if (view is ViewGroup) {
    for (index in 0 until view.childCount) {
      forceLayoutTree(view.getChildAt(index))
    }
  }
}

/**
 * Single off-screen `measure → layout → draw` at an EXACTLY-sized slot, purely to populate the
 * `AndroidPaintContext` (the first on-screen frame would otherwise be blank). Unlike
 * [primeAndMeasure] there's no intrinsic re-measure: an EXACTLY constraint sizes the View directly,
 * and subsequent (e.g. animated) sizes are handled by the View re-measuring in place.
 */
private fun primeFixed(view: RemoteComposePlayer, wPx: Int, hPx: Int) {
  val w = wPx.coerceIn(1, MAX_WARMUP_DIMENSION_PX)
  val h = hPx.coerceIn(1, MAX_WARMUP_DIMENSION_PX)
  val widthSpec = View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY)
  val heightSpec = View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY)
  view.measure(widthSpec, heightSpec)
  view.layout(0, 0, w, h)
  val warmupBmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
  view.draw(Canvas(warmupBmp))
  warmupBmp.recycle()
}

/** The unattached snapshot player never receives the layout pass requested by its first draw. */
internal fun layoutSnapshot(view: RemoteComposePlayer, width: Int, height: Int) {
  val widthSpec = View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY)
  val heightSpec = View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY)
  primeFixed(view, width, height)
  view.document.document.invalidateMeasure()
  forceLayoutTree(view)
  view.measure(widthSpec, heightSpec)
  view.layout(0, 0, width, height)
}

private fun clampWarmupDimension(measuredPx: Int, constraintMaxPx: Int): Int {
  val boundedByConstraint =
    if (constraintMaxPx == Constraints.Infinity) {
      measuredPx
    } else {
      min(measuredPx, constraintMaxPx)
    }
  return boundedByConstraint.coerceIn(1, MAX_WARMUP_DIMENSION_PX)
}

private fun toMeasureSpec(maxPx: Int): Int =
  if (maxPx == Constraints.Infinity) {
    View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED)
  } else {
    View.MeasureSpec.makeMeasureSpec(maxPx, View.MeasureSpec.AT_MOST)
  }
