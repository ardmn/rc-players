package ee.schimke.composeai.rcplayer.compose

import androidx.compose.animation.core.Easing
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.lerp
import androidx.compose.ui.layout.ApproachLayoutModifierNode
import androidx.compose.ui.layout.ApproachMeasureScope
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.LookaheadScope
import androidx.compose.ui.layout.Measurable
import androidx.compose.ui.layout.MeasureResult
import androidx.compose.ui.layout.Placeable
import androidx.compose.ui.node.CompositionLocalConsumerModifierNode
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.node.currentValueOf
import androidx.compose.ui.platform.InspectorInfo
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.round
import androidx.compose.ui.unit.toOffset
import androidx.compose.ui.unit.toSize
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.runtime.RcAnimationTimeline
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.math.roundToInt
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/**
 * The layout animations a player has running: its components' bounds animations and visibility
 * transitions, each as a source that says whether it is still moving. A player that switched the
 * lookahead pass on for a host change keeps it on until every one is idle (see
 * `RcComposePlayerResolved`): what they actually do, whatever their specs, sequencing or the
 * platform's animation duration scale make of them.
 */
internal class RcLayoutAnimationActivity {
  private val sources = ArrayList<() -> Boolean>()

  fun add(running: () -> Boolean) {
    sources += running
  }

  fun remove(running: () -> Boolean) {
    sources -= running
  }

  /** Whether nothing is moving. */
  val isIdle: Boolean
    get() = sources.none { it() }
}

internal val LocalRcLayoutAnimationActivity =
  staticCompositionLocalOf<RcLayoutAnimationActivity?> { null }

/**
 * Tells the player's [RcLayoutAnimationActivity] whether this animation is [running], for as long
 * as it is composed: what a composable animation (a visibility transition, an alternative's
 * cross-fade, a layer's tween) does to keep the lookahead pass on until it ends.
 */
@Composable
internal fun RegisterLayoutAnimation(key: Any, running: () -> Boolean) {
  val activity = LocalRcLayoutAnimationActivity.current ?: return
  DisposableEffect(activity, key) {
    activity.add(running)
    onDispose { activity.remove(running) }
  }
}

/** Animates measured x/y/width/height toward the Lookahead result like AndroidX AnimateMeasure. */
internal fun Modifier.animateRcBounds(
  lookaheadScope: LookaheadScope,
  spec: RcAnimationSpec,
): Modifier = if (!spec.isEnabled) this else this.then(RcAnimateBoundsElement(lookaheadScope, spec))

private data class RcAnimateBoundsElement(
  val lookaheadScope: LookaheadScope,
  val spec: RcAnimationSpec,
) : ModifierNodeElement<RcAnimateBoundsNode>() {
  override fun create(): RcAnimateBoundsNode = RcAnimateBoundsNode(lookaheadScope, spec)

  override fun update(node: RcAnimateBoundsNode) {
    node.lookaheadScope = lookaheadScope
    node.spec = spec
  }

  override fun InspectorInfo.inspectableProperties() {
    name = "animateRcBounds"
    properties["animationId"] = spec.animationId
  }
}

/**
 * Moves a component's bounds to the lookahead's like AndroidX `AnimateMeasure`, on the document
 * clock ([LocalRcAnimationClock]) when the host sets one, else on the frame clock.
 */
// A move starts a frame after its target changed: AndroidX lays a host change out a frame later.
private class RcAnimateBoundsNode(var lookaheadScope: LookaheadScope, spec: RcAnimationSpec) :
  ApproachLayoutModifierNode, CompositionLocalConsumerModifierNode, Modifier.Node() {
  var spec: RcAnimationSpec = spec
    set(value) {
      if (field != value) curve = RcMotionCurve(value)
      field = value
    }

  private var curve = RcMotionCurve(spec)
  private val sizeMotion = RcBoundsMotion<Size>(::lerp)
  private val offsetMotion = RcBoundsMotion<Offset>(::lerp)
  private val running: () -> Boolean = { sizeMotion.isMoving || offsetMotion.isMoving }
  private var activity: RcLayoutAnimationActivity? = null

  /**
   * The animation clock's time on the latest frame, in ms, written each frame while a bound moves:
   * measure and placement read it, so each frame lays the component out again. NaN while idle.
   */
  private val frameMillis = mutableDoubleStateOf(Double.NaN)
  // Held, so a layout doesn't allocate a lambda per component; read only while a bound moves.
  private val readFrameMillis: () -> Double = { frameMillis.doubleValue }
  private var frames: Job? = null

  override fun onAttach() {
    activity = currentValueOf(LocalRcLayoutAnimationActivity)?.also { it.add(running) }
  }

  override fun onDetach() {
    activity?.remove(running)
    activity = null
    // The node's coroutine scope is cancelled on detach, and the loop with it.
    frames = null
  }

  /** The animation clock at the frame [frameNanos]: the document clock, else the frame time. */
  private fun clockMillis(frameNanos: Long): Double {
    val documentClock = currentValueOf(LocalRcAnimationClock)
    return documentClock?.let { it.seconds() * MILLIS_PER_SECOND } ?: (frameNanos / NANOS_PER_MILLI)
  }

  private fun updateSize(target: IntSize): IntSize {
    val size = sizeMotion.update(target.toSize(), curve, readFrameMillis)
    requestFrames()
    return size.roundToNonNegativeIntSize()
  }

  private fun updateOffset(target: IntOffset): IntOffset {
    val offset = offsetMotion.update(target.toOffset(), curve, readFrameMillis)
    requestFrames()
    return offset.round()
  }

  /** Lays the component out on every frame until both bounds have arrived. */
  private fun requestFrames() {
    if (!running() || frames?.isActive == true) return
    // On a host clock a move ends only when that clock moves on, maybe never (a preview held at
    // one time): those frames are an infinite animation, under the player's policy.
    val policy = currentValueOf(LocalRcInfiniteAnimationPolicy) ?: EmptyCoroutineContext
    frames =
      coroutineScope.launch(policy) {
        val onFrame: (Long) -> Unit = { nanos ->
          val millis = clockMillis(nanos)
          sizeMotion.startIfWaiting(millis)
          offsetMotion.startIfWaiting(millis)
          frameMillis.doubleValue = millis
        }
        try {
          while (running()) {
            if (currentValueOf(LocalRcAnimationClock) == null) withFrameNanos(onFrame)
            else withInfiniteFrameNanos(onFrame)
          }
        } finally {
          // A later move must not read this stale time.
          frameMillis.doubleValue = Double.NaN
        }
      }
  }

  override fun isMeasurementApproachInProgress(lookaheadSize: IntSize): Boolean {
    updateSize(lookaheadSize)
    return sizeMotion.isMoving
  }

  override fun Placeable.PlacementScope.isPlacementApproachInProgress(
    lookaheadCoordinates: LayoutCoordinates,
  ): Boolean {
    updateOffset(targetInParent(lookaheadCoordinates))
    return offsetMotion.isMoving
  }

  /**
   * Where the lookahead pass puts this component within its parent.
   *
   * Within the parent, not the scope: AndroidX animates a component's own x/y, which a parent's
   * move or scroll does not change. Measured across the scope instead, scrolling a column read as
   * every child moving, and each eased back toward where it had been.
   */
  private fun Placeable.PlacementScope.targetInParent(coordinates: LayoutCoordinates): IntOffset =
    with(lookaheadScope) {
      val parent = coordinates.parentLayoutCoordinates ?: lookaheadScopeCoordinates
      parent.localLookaheadPositionOf(coordinates).round()
    }

  override fun ApproachMeasureScope.approachMeasure(
    measurable: Measurable,
    constraints: Constraints,
  ): MeasureResult {
    val animatedSize = updateSize(lookaheadSize)
    val placeable = measurable.measure(Constraints.fixed(animatedSize.width, animatedSize.height))
    return layout(placeable.width, placeable.height) {
      val coordinates = coordinates
      if (coordinates == null) {
        placeable.place(0, 0)
      } else {
        val animatedOffset = updateOffset(targetInParent(coordinates))
        val parent = coordinates.parentLayoutCoordinates
        val placementOffset =
          if (parent != null) parent.localPositionOf(coordinates, Offset.Zero).round()
          else
            with(lookaheadScope) {
              lookaheadScopeCoordinates.localPositionOf(coordinates, Offset.Zero).round()
            }
        val delta = animatedOffset - placementOffset
        placeable.place(delta.x, delta.y)
      }
    }
  }
}

/** A spec's motion duration and curve, built once per spec rather than per frame. */
private class RcMotionCurve(spec: RcAnimationSpec) {
  val durationMillis: Float = spec.rcMotionDurationMillis().toFloat()
  private val easing = spec.rcMotionEasing()

  /** AndroidX `AnimateMeasure.update`: the eased share of the way at [elapsedMillis], 0 to 1. */
  fun progress(elapsedMillis: Float): Float =
    if (durationMillis <= 0f) 1f
    // Clamped here too: a custom spline curve extrapolates past its ends.
    else easing.transform((elapsedMillis / durationMillis).coerceIn(0f, 1f))
}

/**
 * A component's size or position moving from an origin to a target by AndroidX `AnimateMeasure`'s
 * progress = easing(clamp(elapsed / duration, 0, 1)); values stay floats until they are placed.
 */
private class RcBoundsMotion<T : Any>(private val lerp: (T, T, Float) -> T) {
  /** Where the bound is going; null before the first layout, which has nothing to move from. */
  private var target: T? = null
  private var origin: T? = null

  /** When the move started, in ms on the animation's clock; NaN while waiting for a frame time. */
  private var startMillis = Double.NaN

  /** Whether the bound has not reached its target yet. */
  var isMoving: Boolean = false
    private set

  /**
   * Sets the target to [next] and returns the bound at [nowMillis]. Mid-move it keeps the start and
   * moves on from the current value, as AndroidX `AnimateMeasure.updateTarget` does.
   */
  fun update(next: T, curve: RcMotionCurve, nowMillis: () -> Double): T {
    val current = target ?: return next.also { target = it }
    if (next != current) {
      origin = if (isMoving) valueAt(nowMillis(), curve) else current
      if (!isMoving) startMillis = Double.NaN
      target = next
      isMoving = true
    }
    if (!isMoving) return next
    val now = nowMillis()
    isMoving = elapsedMillis(now) < curve.durationMillis
    return if (isMoving) valueAt(now, curve) else next
  }

  /** Starts, at [frameMillis], a move that is waiting for its first frame. */
  fun startIfWaiting(frameMillis: Double) {
    if (isMoving && startMillis.isNaN()) startMillis = frameMillis
  }

  /** Time since the move started; 0 while it waits for its first frame. */
  private fun elapsedMillis(nowMillis: Double): Float =
    if (startMillis.isNaN() || nowMillis.isNaN()) 0f else (nowMillis - startMillis).toFloat()

  /** The bound on the way from origin to target at [nowMillis]. */
  private fun valueAt(nowMillis: Double, curve: RcMotionCurve): T {
    val to = requireNotNull(target)
    val from = origin ?: return to
    return lerp(from, to, curve.progress(elapsedMillis(nowMillis)))
  }
}

/**
 * Rounds to whole pixels; an overshooting curve may take a size below zero, which can't be laid
 * out.
 */
private fun Size.roundToNonNegativeIntSize(): IntSize =
  IntSize(width.roundToInt().coerceAtLeast(0), height.roundToInt().coerceAtLeast(0))

/** The spec's motion duration in whole milliseconds, or 0 when it is unset or not a finite time. */
internal fun RcAnimationSpec.rcMotionDurationMillis(): Int =
  motionDurationMillis.value.takeIf { it.isFinite() && it > 0f }?.roundToInt() ?: 0

/**
 * The spec's motion curve as a Compose [Easing], by sampling the same [RcAnimationTimeline] the
 * player evaluates every other animated value with — so a bounds animation, a shared-element morph
 * and a document-driven float all follow one curve.
 */
internal fun RcAnimationSpec.rcMotionEasing(): Easing {
  val duration = rcMotionDurationMillis().toFloat()
  val timeline = RcAnimationTimeline(this)
  return Easing { fraction -> timeline.progress(fraction * duration).motion }
}

private const val MILLIS_PER_SECOND = 1_000.0
private const val NANOS_PER_MILLI = 1_000_000.0
