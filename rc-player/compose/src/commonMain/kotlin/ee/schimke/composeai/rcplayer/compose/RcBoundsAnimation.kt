package ee.schimke.composeai.rcplayer.compose

import androidx.compose.animation.core.Easing
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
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
import kotlin.time.Duration.Companion.nanoseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.DurationUnit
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
 * Moves a component's bounds to the lookahead's as AndroidX `AnimateMeasure` does, on the host's
 * [LocalRcAnimationClock] when it sets one, else on the frame clock. A move starts on the first
 * frame after its target changed, since AndroidX lays a host change out a frame later.
 *
 * So that a document animates as it does on AndroidX, the timing rules (one start for x, y, width
 * and height; a retarget moves on from the current bounds and keeps the start) follow
 * `compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/animation/AnimateMeasure.java`
 * at androidx-main eea249910d72, rewritten in our own words for Compose's approach layout; the
 * AndroidX oracles in `RcSizeAnimationParityTest` pin them.
 */
private class RcAnimateBoundsNode(var lookaheadScope: LookaheadScope, spec: RcAnimationSpec) :
  ApproachLayoutModifierNode, CompositionLocalConsumerModifierNode, Modifier.Node() {
  var spec: RcAnimationSpec = spec
    set(value) {
      // The next move uses it; a move under way keeps its curve, as AndroidX's does.
      if (field != value) specCurve = null
      field = value
    }

  /** [spec]'s curve, built when the first move needs it: most components never move. */
  private var specCurve: RcMotionCurve? = null
  private val sizeMotion = RcBoundsMotion<Size>(::lerp)
  private val offsetMotion = RcBoundsMotion<Offset>(::lerp)

  /** The move under way; null while every bound is at its target. */
  private var move: RcBoundsMove? = null
  private val running: () -> Boolean = { move != null }
  private var activity: RcLayoutAnimationActivity? = null

  /** Counts the frames of a move: layout reads it, so each frame lays the component out again. */
  private val moveFrames = mutableIntStateOf(0)
  private var frameLoop: Job? = null

  override fun onAttach() {
    activity = currentValueOf(LocalRcLayoutAnimationActivity)?.also { it.add(running) }
  }

  override fun onDetach() {
    activity?.remove(running)
    activity = null
    // The loop is cancelled with the node's scope; a node attached again shows its target rather
    // than a move with no frames.
    frameLoop = null
    land()
  }

  override fun onReset() {
    // Reused for other content: its first layout has nothing to move from.
    sizeMotion.forget()
    offsetMotion.forget()
  }

  /** The eased share of the move made by the latest frame; 0 while nothing moves. */
  private fun moveProgress(): Float {
    val move = move ?: return 0f
    moveFrames.intValue
    return move.progress()
  }

  private fun updateSize(target: IntSize): IntSize {
    val progress = moveProgress()
    if (sizeMotion.retarget(target.toSize(), progress)) startMove()
    return sizeMotion.valueAt(moveProgress()).roundToNonNegativeIntSize()
  }

  private fun updateOffset(target: IntOffset): IntOffset {
    val progress = moveProgress()
    if (offsetMotion.retarget(target.toOffset(), progress)) startMove()
    return offsetMotion.valueAt(moveProgress()).round()
  }

  private fun startMove() {
    if (move != null) return
    val curve = specCurve ?: RcMotionCurve(spec).also { specCurve = it }
    move = RcBoundsMove(curve)
    requestFrames()
  }

  private fun land() {
    move = null
    sizeMotion.land()
    offsetMotion.land()
  }

  /**
   * Lays the component out on every frame until the move ends. On a host clock the move ends only
   * when that clock moves on, maybe never (a preview held at one time), so those frames are an
   * infinite animation, asked for under the player's [LocalRcInfiniteAnimationPolicy].
   */
  private fun requestFrames() {
    if (frameLoop?.isActive == true) return
    val policy = currentValueOf(LocalRcInfiniteAnimationPolicy) ?: EmptyCoroutineContext
    frameLoop =
      coroutineScope.launch(policy) {
        val durationScale = coroutineContext[MotionDurationScale]?.scaleFactor ?: 1f
        val onFrame: (Long) -> Unit = { frameNanos -> advanceMove(frameNanos, durationScale) }
        while (move != null) {
          if (currentValueOf(LocalRcAnimationClock) == null) withFrameNanos(onFrame)
          else withInfiniteFrameNanos(onFrame)
        }
      }
  }

  /**
   * Moves the move on to the frame at [frameNanos], and lands it once its time is up, whether or
   * not the component is still laid out. The frame clock's time is stretched by [durationScale] as
   * Compose's own animations are (0 lands at once); a host's clock is followed exactly.
   */
  private fun advanceMove(frameNanos: Long, durationScale: Float) {
    val move = move ?: return
    val hostClock = currentValueOf(LocalRcAnimationClock)
    val hostSeconds = hostClock?.seconds()
    // A host time that is not a number holds the move where it is.
    if (hostSeconds?.isFinite() == false) return
    val nowMillis =
      if (hostSeconds == null) frameNanos.nanoseconds.toDouble(DurationUnit.MILLISECONDS)
      else hostSeconds.toDouble().seconds.toDouble(DurationUnit.MILLISECONDS)
    move.advance(
      nowMillis,
      onHostClock = hostSeconds != null,
      durationScale = if (hostSeconds == null) durationScale else 1f,
    )
    if (move.hasEnded) land()
    moveFrames.intValue += 1
  }

  override fun isMeasurementApproachInProgress(lookaheadSize: IntSize): Boolean {
    updateSize(lookaheadSize)
    return move != null
  }

  override fun Placeable.PlacementScope.isPlacementApproachInProgress(
    lookaheadCoordinates: LayoutCoordinates,
  ): Boolean {
    updateOffset(targetInParent(lookaheadCoordinates))
    return move != null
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

  /** AndroidX `AnimateMeasure.update`: the eased share of the way at [elapsedMillis]. */
  fun progress(elapsedMillis: Float): Float =
    if (durationMillis <= 0f) 1f
    // Clamped here too: a custom spline curve extrapolates past its ends.
    else easing.transform((elapsedMillis / durationMillis).coerceIn(0f, 1f))
}

/**
 * One move of a component's bounds: AndroidX keeps one start time and one curve for x, y, width and
 * height, and progress = easing(clamp(elapsed / duration, 0, 1)).
 */
private class RcBoundsMove(
  /** The curve of the spec the move started with. */
  private val curve: RcMotionCurve,
) {
  /** When the move started, in ms on the clock it runs on; NaN until its first frame. */
  private var startMillis = Double.NaN
  /** Whether [startMillis] was read from a host's clock rather than the frame clock. */
  private var startedOnHostClock = false
  /** Animation time since the start as of the latest frame, in ms; 0 until the first frame. */
  private var elapsedMillis = 0f

  val hasEnded: Boolean
    get() = elapsedMillis >= curve.durationMillis

  fun progress(): Float = curve.progress(elapsedMillis)

  /**
   * Moves on to the frame at [nowMillis]; the first frame starts the move. A move whose start was
   * read on the other kind of clock (a host started or stopped setting one) lands: no time on this
   * clock says how far it got.
   */
  fun advance(nowMillis: Double, onHostClock: Boolean, durationScale: Float) {
    if (startMillis.isNaN()) {
      startMillis = nowMillis
      startedOnHostClock = onHostClock
    }
    elapsedMillis =
      when {
        onHostClock != startedOnHostClock || durationScale == 0f -> Float.POSITIVE_INFINITY
        else -> ((nowMillis - startMillis) / durationScale).toFloat()
      }
  }
}

/**
 * A component's size or position: where it is going, and where the move under way took it from.
 * Values stay floats until they are placed.
 */
private class RcBoundsMotion<T : Any>(private val lerp: (T, T, Float) -> T) {
  /** Where the bound is going; null before the first layout, which has nothing to move from. */
  private var target: T? = null
  /**
   * Where the bound was when its target last changed during a move; null while it is not moving.
   */
  private var origin: T? = null

  /** The bound [progress] of the way from its origin to its target. */
  fun valueAt(progress: Float): T {
    val to = requireNotNull(target)
    return origin?.let { lerp(it, to, progress) } ?: to
  }

  /**
   * Sets the target to [next], from where the bound is at [progress], as AndroidX
   * `AnimateMeasure.updateTarget` does; returns whether the target changed. The first layout only
   * sets it.
   */
  fun retarget(next: T, progress: Float): Boolean {
    val current = target
    if (current == next) return false
    origin = current?.let { valueAt(progress) }
    target = next
    return current != null
  }

  /** Ends the move at the target. */
  fun land() {
    origin = null
  }

  /** Forgets the bound, as if before its first layout. */
  fun forget() {
    target = null
    origin = null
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
