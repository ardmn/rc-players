package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.IntState
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Canvas as GraphicsCanvas
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Paint
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import ee.schimke.composeai.rcplayer.trace.RcFrameStats

/** Resource ceilings for document-scoped mutable bitmap render targets. */
internal data class RcOffscreenTargetLimits(
  val maxTargets: Int = 64,
  val maxPixels: Long = 16_777_216L,
) {
  init {
    require(maxTargets >= 0)
    require(maxPixels >= 0)
  }
}

/**
 * Owns mutable offscreen images and canvases for one document's entire lifetime.
 *
 * Two kinds of target live here. A declared bitmap (`BitmapData` with a fixed size) gets one
 * mutable copy on its first `DrawToBitmap`, reused for the rest of the document ([canvasFor]). A
 * component offscreen buffer (remote-core alpha22's `ENCODING_COMPONENT_OFFSCREEN_BUFFER`, named in
 * [componentBuffers]) has no size of its own: it is sized to a component every time it is drawn
 * into ([componentBuffer]), so its binding changes whenever that component's size does.
 *
 * Component buffers follow core's `BitmapData.OffscreenBitmapPool` scoping: a custom visibility
 * function runs inside a scope ([pushScope] / [popScope]), so a nested component animating with the
 * same function — and the same bitmap id — gets a buffer of its own while it runs, and the outer
 * binding comes back afterwards. A buffer a scope gave up is kept for reuse rather than freed.
 */
internal class RcOffscreenTargetPool(
  private val limits: RcOffscreenTargetLimits = RcOffscreenTargetLimits(),
  /** The document's component offscreen buffers, by bitmap id. */
  val componentBuffers: Map<Int, RcBitmapData> = emptyMap(),
  private val drawOperationLimit: IntState? = null,
) {
  private val targets = mutableMapOf<Int, Target>()
  private val bindings = mutableMapOf<Int, Binding>()
  private val spare = mutableListOf<Target>()
  private val scopes = ArrayList<Scope>()
  private var componentAllocations = 0
  private var allocatedPixels = 0L

  // The player shares this pool between its canvases. DrawContent can call another canvas before
  // the current draw returns; only those nested draws share its count.
  private var drawDepth = 0
  private var drawGeneration = 0L
  private var remainingDrawOperations = DEFAULT_MAXIMUM_DRAW_OPERATIONS
  private var drawFailed = false

  fun enterDraw() {
    if (drawDepth++ == 0) {
      drawGeneration++
      if (drawOperationLimit != null) remainingDrawOperations = drawOperationLimit.intValue
    }
  }

  fun leaveDraw(failed: Boolean) {
    if (failed) drawFailed = true
    if (--drawDepth != 0) return
    remainingDrawOperations = DEFAULT_MAXIMUM_DRAW_OPERATIONS
    if (drawFailed) invalidateTouchedCanvases()
    drawFailed = false
  }

  private fun invalidateTouchedCanvases() {
    // Visit only buffers the pool still owns so paint cannot keep evicted bitmaps alive.
    // A touched wrapper may hold an interrupted transform; the bitmap keeps its pixels.
    fun invalidate(target: Target) {
      if (target.lastDrawGeneration == drawGeneration) target.invalidateCanvas()
    }
    targets.values.forEach(::invalidate)
    bindings.values.forEach { invalidate(it.target) }
    spare.forEach(::invalidate)
    for (scope in scopes) {
      for ((_, binding) in scope.saved) invalidate(binding.target)
    }
  }

  fun countDrawOperation() {
    val remaining = remainingDrawOperations
    if (remaining == 0) throw RcDrawOperationLimitExceeded()
    remainingDrawOperations = remaining - 1
  }

  val allocationCount: Int
    get() = targets.size + componentAllocations

  fun canvasFor(
    bitmapId: Int,
    source: ImageBitmap,
    images: MutableMap<Int, ImageBitmap>,
  ): Canvas {
    targets[bitmapId]?.let {
      return canvasForDraw(it)
    }
    reserve(source.width, source.height)
    val mutableImage = ImageBitmap(source.width, source.height)
    countAllocation()
    val canvas = GraphicsCanvas(mutableImage)
    canvas.drawImage(source, Offset.Zero, Paint())
    val target = Target(mutableImage, canvas)
    targets[bitmapId] = target
    allocatedPixels += source.width.toLong() * source.height.toLong()
    images[bitmapId] = mutableImage
    return canvasForDraw(target)
  }

  fun canvasForDraw(target: Target): Canvas {
    if (drawDepth > 0) target.lastDrawGeneration = drawGeneration
    return target.canvas
  }

  /** The buffer component offscreen bitmap [bitmapId] is bound to now, if it has been sized. */
  fun boundComponentBuffer(bitmapId: Int): Target? = bindings[bitmapId]?.target

  /**
   * Binds component offscreen bitmap [bitmapId] to a [width] x [height] buffer and publishes it in
   * [images], as core's `BitmapData.ensureOffscreenBitmap` does each time the bitmap is drawn into.
   *
   * The current buffer is kept when it already has that size and belongs to the running scope.
   * Otherwise one of that size is taken from the spares or allocated; the one it replaces goes back
   * to the spares, or — when an outer scope bound it — is restored when this scope ends.
   */
  fun componentBuffer(
    bitmapId: Int,
    width: Int,
    height: Int,
    images: MutableMap<Int, ImageBitmap>,
  ): Target {
    val current = bindings[bitmapId]
    val scope = scopes.lastOrNull()
    val owned = current != null && current.scope === scope
    if (current != null && owned && current.target.matches(width, height)) {
      images[bitmapId] = current.target.image
      return current.target
    }
    if (current != null) {
      if (owned) {
        scope?.acquired?.remove(bitmapId to current.target)
        release(current.target)
      } else {
        requireNotNull(scope).saved += bitmapId to current
      }
    }
    val target = acquire(width, height)
    bindings[bitmapId] = Binding(target, scope)
    scope?.acquired?.add(bitmapId to target)
    images[bitmapId] = target.image
    return target
  }

  /** Opens a component-buffer scope: core's `BitmapData.pushOffscreenScope`. */
  fun pushScope() {
    scopes += Scope()
  }

  /**
   * Closes the innermost scope: its buffers go back to the spares, and the bindings it displaced
   * are restored — core's `BitmapData.popOffscreenScope`. A bitmap the scope bound and nothing
   * outside it did is unbound, so a later draw of it outside the scope draws nothing rather than a
   * buffer another scope may have reused.
   */
  fun popScope(images: MutableMap<Int, ImageBitmap>) {
    val scope = scopes.removeLastOrNull() ?: return
    for ((bitmapId, target) in scope.acquired) {
      if (bindings[bitmapId]?.target === target) {
        bindings.remove(bitmapId)
        if (images[bitmapId] === target.image) images.remove(bitmapId)
      }
      release(target)
    }
    for ((bitmapId, binding) in scope.saved.asReversed()) {
      bindings[bitmapId] = binding
      images[bitmapId] = binding.target.image
    }
  }

  /** Drops native canvas/image references when the owning document leaves composition. */
  fun dispose() {
    targets.clear()
    bindings.clear()
    spare.clear()
    scopes.clear()
    componentAllocations = 0
    allocatedPixels = 0L
  }

  private fun countAllocation() {
    val stats = RcFrameStats.current
    if (stats != null) stats.offscreenAllocs++
  }

  private fun acquire(width: Int, height: Int): Target {
    val index = spare.indexOfFirst { it.matches(width, height) }
    if (index >= 0) return spare.removeAt(index)
    // Spares are only a cache: give them up before refusing a buffer the document needs now.
    while (spare.isNotEmpty() && !fits(width, height)) drop(spare.removeAt(0))
    reserve(width, height)
    val image = ImageBitmap(width, height)
    countAllocation()
    componentAllocations++
    allocatedPixels += width.toLong() * height.toLong()
    return Target(image, GraphicsCanvas(image))
  }

  private fun release(target: Target) {
    if (target in spare) return
    spare += target
    if (spare.size > MAX_SPARE_BUFFERS) drop(spare.removeAt(0))
  }

  private fun drop(target: Target) {
    componentAllocations--
    allocatedPixels -= target.image.width.toLong() * target.image.height.toLong()
  }

  private fun fits(width: Int, height: Int): Boolean =
    allocationCount < limits.maxTargets &&
      width.toLong() * height.toLong() <= limits.maxPixels - allocatedPixels

  private fun reserve(width: Int, height: Int) {
    require(allocationCount < limits.maxTargets) {
      "DrawToBitmap exceeds ${limits.maxTargets} mutable targets"
    }
    val pixels = width.toLong() * height.toLong()
    require(pixels <= limits.maxPixels - allocatedPixels) {
      "DrawToBitmap exceeds ${limits.maxPixels} aggregate mutable pixels"
    }
  }

  class Target(val image: ImageBitmap, canvas: Canvas) {
    private var cachedCanvas: Canvas? = canvas
    internal var lastDrawGeneration = 0L

    val canvas: Canvas
      get() = cachedCanvas ?: GraphicsCanvas(image).also { cachedCanvas = it }

    fun invalidateCanvas() {
      cachedCanvas = null
    }

    fun matches(width: Int, height: Int): Boolean = image.width == width && image.height == height
  }

  private class Binding(val target: Target, val scope: Scope?)

  private class Scope {
    val acquired = mutableListOf<Pair<Int, Target>>()
    val saved = mutableListOf<Pair<Int, Binding>>()
  }

  private companion object {
    /** Core's `Limits.MAX_BITMAP_POOL_SIZE`. */
    const val MAX_SPARE_BUFFERS = 8
  }
}

/**
 * A frame asked for more drawing operations than the player's budget. Thrown from deep in the
 * operation stream to unwind it, and caught where a canvas starts drawing: the rest of that frame
 * is left undrawn and the host hears of it as [RcPlayerEvent.PlaybackFailure], rather than the
 * exception failing the app's draw (AndroidX's player throws "Too many operations executed" out of
 * the frame).
 */
internal class RcDrawOperationLimitExceeded : RuntimeException(DRAW_OPERATION_LIMIT_MESSAGE)

internal const val DRAW_OPERATION_LIMIT_MESSAGE = "Too many operations executed"
