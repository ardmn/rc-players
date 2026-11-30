package ee.schimke.composeai.rcplayer.compose

import androidx.compose.animation.core.Easing
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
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
import androidx.compose.ui.unit.roundToIntSize
import androidx.compose.ui.unit.toOffset
import androidx.compose.ui.unit.toSize
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.runtime.RcAnimationProgress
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

  /** Running animations held by a host clock that stopped: nothing changes until it moves. */
  private var heldAnimations by mutableIntStateOf(0)

  /** Counts animations that started, so a watcher of [isHeld] sees a new one start. */
  private var startedAnimations by mutableIntStateOf(0)

  fun add(running: () -> Boolean) {
    sources += running
  }

  fun remove(running: () -> Boolean) {
    sources -= running
  }

  /** Reads the start counter, so a watcher of [isHeld] runs again when another animation starts. */
  private fun observeAnimationStarts() {
    startedAnimations
  }

  fun onAnimationStarted() {
    startedAnimations += 1
  }

  /** Only [RcLayoutAnimationHold] counts holds, so they stay balanced. */
  fun changeHeldCount(by: Int) {
    heldAnimations += by
  }

  /** Whether nothing is moving. */
  val isIdle: Boolean
    get() = sources.none { it() }

  /** Whether everything still running is held, so nothing changes until a clock moves. */
  val isHeld: Boolean
    get() {
      observeAnimationStarts()
      return heldAnimations > 0 && sources.count { it() } == heldAnimations
    }
}

/**
 * Whether one running animation waits for a stopped host clock, counted at most once by [activity];
 * the main thread sets it, from frames and layout.
 */
internal class RcLayoutAnimationHold(private val activity: RcLayoutAnimationActivity?) {
  var isHeld = false
    private set

  fun set(held: Boolean) {
    if (held == isHeld) return
    isHeld = held
    activity?.changeHeldCount(by = if (held) 1 else -1)
  }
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
  visibility: Int,
): Modifier =
  if (spec.isEnabled) {
    this.then(
      RcAnimateBoundsElement(lookaheadScope = lookaheadScope, spec = spec, visibility = visibility),
    )
  } else {
    this
  }

private data class RcAnimateBoundsElement(
  val lookaheadScope: LookaheadScope,
  val spec: RcAnimationSpec,
  /** The component's visibility, as [androidXVisibility] reads it; a change restarts a move. */
  val visibility: Int,
) : ModifierNodeElement<RcAnimateBoundsNode>() {
  override fun create(): RcAnimateBoundsNode =
    RcAnimateBoundsNode(lookaheadScope = lookaheadScope, spec = spec, visibility = visibility)

  override fun update(node: RcAnimateBoundsNode) {
    node.lookaheadScope = lookaheadScope
    node.spec = spec
    node.updateVisibility(visibility)
  }

  override fun InspectorInfo.inspectableProperties() {
    name = "animateRcBounds"
    properties["animationId"] = spec.animationId
  }
}

/**
 * Moves a component's bounds to the lookahead's on [LocalRcAnimationClock], else on frames, with
 * the timing of androidx-main eea249910d72 (rewritten here, pinned by its oracles):
 * `compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/animation/AnimateMeasure.java`
 */
private class RcAnimateBoundsNode(
  var lookaheadScope: LookaheadScope,
  spec: RcAnimationSpec,
  private var visibility: Int,
) : ApproachLayoutModifierNode, CompositionLocalConsumerModifierNode, Modifier.Node() {
  var spec: RcAnimationSpec = spec
    set(value) {
      // The next move uses it; a move under way keeps its timeline, as AndroidX's does.
      if (field != value) specTimeline = null
      field = value
    }

  /** [spec]'s timeline, built when the first move needs it: most components never move. */
  private var specTimeline: RcMoveTimeline? = null
  private val sizeMotion = RcBoundsMotion<Size>(::lerp)
  private val offsetMotion = RcBoundsMotion<Offset>(::lerp)

  /** The move under way; null while every bound is at its target. */
  private var move: RcBoundsMove? = null
  private val running: () -> Boolean = { move != null }
  private var activity: RcLayoutAnimationActivity? = null

  /** Whether [move] waits for a stopped host clock, counted by [activity]. */
  private var hold = RcLayoutAnimationHold(activity = null)

  /** Whether this layout pass changed a target: measure and placement re-base the move once. */
  private var targetChangedThisPass = false

  /** Counts the frames that moved the move on: layout reads it, so each lays the component out. */
  private val moveFrames = mutableIntStateOf(0)
  private var frameLoop: Job? = null

  override fun onAttach() {
    activity = currentValueOf(LocalRcLayoutAnimationActivity)?.also { it.add(running) }
    hold = RcLayoutAnimationHold(activity = activity)
  }

  override fun onDetach() {
    // The loop is cancelled with the node's scope; a node attached again shows its target rather
    // than a move with no frames.
    frameLoop = null
    land()
    activity?.remove(running)
    activity = null
  }

  override fun onReset() {
    // Reused for other content: its first layout has nothing to move from.
    land()
    sizeMotion.forget()
    offsetMotion.forget()
  }

  /**
   * As AndroidX `AnimateMeasure.updateTarget`, a visibility change restarts the move under way from
   * where its bounds are, over the whole spec.
   */
  fun updateVisibility(next: Int) {
    if (next == visibility) return
    visibility = next
    if (move == null) return
    val progress = moveProgress()
    sizeMotion.rebase(progress)
    offsetMotion.rebase(progress)
    startMove()
  }

  /** The eased share of the way the move has made; 0 while nothing moves. */
  private fun moveProgress(): Float {
    val move = move ?: return 0f
    relayOutOnEachMoveFrame()
    return move.motionProgress
  }

  /** Reads [moveFrames] in layout, so each frame that moves the move on lays it out again. */
  private fun relayOutOnEachMoveFrame() {
    moveFrames.intValue
  }

  private fun updateSize(target: IntSize): IntSize {
    retarget(sizeMotion, target.toSize())
    // Read only while the size moves: a position-only move places the component again unmeasured.
    if (!sizeMotion.isMoving) return target
    followHostClock()
    return sizeMotion.valueAt(moveProgress()).roundToNonNegativeIntSize()
  }

  private fun updateOffset(target: IntOffset): IntOffset {
    retarget(offsetMotion, target.toOffset())
    followHostClock()
    return offsetMotion.valueAt(moveProgress()).round()
  }

  /**
   * Sets [motion]'s target to [next]. As AndroidX `AnimateMeasure.updateTarget`, a change re-bases
   * every bound on where it is now and keeps the move's start; the first layout only sets it.
   */
  private fun <T : Any> retarget(motion: RcBoundsMotion<T>, next: T) {
    val previous = motion.target
    if (previous == next) return
    if (previous != null && !targetChangedThisPass) {
      val progress = moveProgress()
      sizeMotion.rebase(progress)
      offsetMotion.rebase(progress)
    }
    motion.target = next
    if (previous == null) return
    targetChangedThisPass = true
    if (move == null) startMove() else requestFrames()
  }

  /** A new move, started on its next frame: AndroidX lays a host change out a frame later. */
  private fun startMove() {
    val timeline = specTimeline ?: RcMoveTimeline(spec = spec).also { specTimeline = it }
    move = RcBoundsMove(timeline = timeline)
    requestFrames()
  }

  private fun land() {
    move = null
    sizeMotion.land()
    offsetMotion.land()
    targetChangedThisPass = false
    hold.set(held = false)
  }

  /**
   * Lays the component out on each frame that moves the move on. While a host clock stands still
   * the move holds and polls it on infinite-animation frames, which a host's policy may refuse;
   * [followHostClock] then resumes it from layout.
   */
  private fun requestFrames() {
    val wasHeld = hold.isHeld
    hold.set(held = false)
    if (!wasHeld && frameLoop?.isActive == true) return
    frameLoop?.cancel()
    frameLoop = coroutineScope.launch {
      val infiniteAnimationPolicy =
        currentValueOf(LocalRcInfiniteAnimationPolicy) ?: EmptyCoroutineContext
      while (true) {
        val move = move ?: break
        val durationScale = coroutineContext.durationScaleOrDefault()
        move.transitionTime.awaitFrame(
          held = hold.isHeld,
          infiniteAnimationPolicy = infiniteAnimationPolicy,
        ) { frameNanos ->
          advanceMove(frameNanos = frameNanos, durationScale = durationScale)
        }
      }
    }
  }

  /** Moves the move on to the frame at [frameNanos]; holds it on a host clock that stood still. */
  private fun advanceMove(frameNanos: Long, durationScale: Float) {
    val move = move ?: return
    val hadStarted = move.transitionTime.hasStarted
    val movedOn = move.advance {
      advanceToFrame(
        frameNanos = frameNanos,
        hostClock = currentValueOf(LocalRcAnimationClock),
        durationScale = durationScale,
      )
    }
    // A frame ends the layout pass that changed the target, whether or not it placed the component.
    targetChangedThisPass = false
    if (!hadStarted && move.transitionTime.hasStarted) activity?.onAnimationStarted()
    if (move.hasEnded) land() else hold.set(held = move.transitionTime.isHeld)
    if (movedOn) moveFrames.intValue += 1
  }

  /**
   * Moves the move on to the host clock's time, read in layout: a clock in snapshot state lays the
   * component out again when it moves, which resumes a held move. A clock swap lands on a frame.
   */
  private fun followHostClock() {
    val move = move ?: return
    // Read first, whatever happens next: the read is what lays the component out when it changes.
    val hostMillis = currentValueOf(LocalRcAnimationClock)?.millis()
    when {
      hostMillis == null -> if (hold.isHeld) requestFrames()
      // A move starts on its next frame, however often it is laid out before.
      !move.transitionTime.hasStarted -> Unit
      !move.transitionTime.startedOnHostClock -> Unit
      move.advance {
        advanceToHostClock(
          hostMillis = hostMillis,
          durationScale = coroutineScope.coroutineContext.durationScaleOrDefault(),
        )
      } -> if (move.hasEnded) land() else requestFrames()
    }
  }

  override fun isMeasurementApproachInProgress(lookaheadSize: IntSize): Boolean {
    updateSize(lookaheadSize)
    return move != null && sizeMotion.isMoving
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
      targetChangedThisPass = false
    }
  }
}

/**
 * Whole pixels, NaN-safe; an overshooting curve may take a size below zero, which can't be laid
 * out.
 */
private fun Size.roundToNonNegativeIntSize(): IntSize =
  roundToIntSize().let {
    IntSize(width = it.width.coerceAtLeast(0), height = it.height.coerceAtLeast(0))
  }

/**
 * AndroidX `AnimateMeasure.update` and `isDone` for a move without a visibility change: motion and
 * visibility progress at an elapsed time, where a zero duration is done at once.
 */
private class RcMoveTimeline(spec: RcAnimationSpec) {
  private val timeline = RcAnimationTimeline(spec)
  private val motionIsInstant = spec.rcMotionDurationMillis() == 0
  /** A duration that is 0, negative or not a number plays nothing. */
  private val visibilityIsInstant =
    spec.visibilityDurationMillis.value.let { it.isNaN() || it <= 0f }

  fun progressAt(elapsedMillis: Float): RcAnimationProgress {
    val progress = timeline.progress(elapsedMillis)
    return RcAnimationProgress(
      motion = if (motionIsInstant) 1f else progress.motion,
      visibility = if (visibilityIsInstant) 1f else progress.visibility,
    )
  }
}

/** One move of a component's bounds: AndroidX keeps one start time for x, y, width and height. */
private class RcBoundsMove(
  /** The timeline of the spec the move started with. */
  private val timeline: RcMoveTimeline,
) {
  val transitionTime = RcTransitionTime()
  private var progress = timeline.progressAt(transitionTime.elapsedMillis)

  val hasEnded: Boolean
    get() = progress.isDone

  /** The eased share of the way the bounds have moved. */
  val motionProgress: Float
    get() = progress.motion

  /** Moves [transitionTime] on with [step]; returns whether it started or moved. */
  inline fun advance(step: RcTransitionTime.() -> Boolean): Boolean {
    val movedOn = transitionTime.step()
    if (movedOn) progress = timeline.progressAt(transitionTime.elapsedMillis)
    return movedOn
  }
}

/**
 * A component's size or position: where it is going, and where the move under way took it from.
 * Values stay floats until they are placed.
 */
private class RcBoundsMotion<T : Any>(private val lerp: (T, T, Float) -> T) {
  /** Where the bound is going; null before the first layout, which has nothing to move from. */
  var target: T? = null
  /** Where the bound was when the move last re-based; null while it is not moving. */
  private var origin: T? = null

  /** Whether the bound is on its way from somewhere else to its target. */
  val isMoving: Boolean
    get() = origin != null && origin != target

  /** The bound [progress] of the way from its origin to its target. */
  fun valueAt(progress: Float): T {
    val to = requireNotNull(target)
    return origin?.let { lerp(it, to, progress) } ?: to
  }

  /** Moves from where the bound is at [progress] from now on. */
  fun rebase(progress: Float) {
    if (target != null) origin = valueAt(progress)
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
