package ee.schimke.composeai.rcplayer.compose

import androidx.compose.animation.core.Easing
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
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
import androidx.compose.ui.unit.roundToIntSize
import androidx.compose.ui.unit.toOffset
import androidx.compose.ui.unit.toSize
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.runtime.RcAnimationProgress
import ee.schimke.composeai.rcplayer.runtime.RcAnimationTimeline
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.math.roundToInt
import kotlin.time.Duration.Companion.nanoseconds
import kotlin.time.DurationUnit
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * The layout animations a player has running: its components' bounds animations and visibility
 * transitions, each as a source that says whether it is still moving. A player that switched the
 * lookahead pass on for a host change keeps it on until every one is idle (see
 * `RcComposePlayerResolved`): what they actually do, whatever their specs, sequencing or the
 * platform's animation duration scale make of them.
 */
internal class RcLayoutAnimationActivity {
  private val sources = ArrayList<() -> Boolean>()

  /** Running bounds moves held by a host clock that stopped: they ask for no frames. */
  private var heldMoves by mutableIntStateOf(0)

  fun add(running: () -> Boolean) {
    sources += running
  }

  fun remove(running: () -> Boolean) {
    sources -= running
  }

  fun hold() {
    heldMoves += 1
  }

  fun release() {
    heldMoves -= 1
  }

  /** Whether nothing is moving. */
  val isIdle: Boolean
    get() = sources.none { it() }

  /** Whether everything still running is a held move, so nothing changes until a clock moves. */
  val isHeld: Boolean
    get() = heldMoves > 0 && sources.count { it() } == heldMoves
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
 * Moves a component's bounds to the lookahead's on [LocalRcAnimationClock], else on frames, with
 * the timing of androidx-main eea249910d72 (rewritten here, pinned by its oracles):
 * `compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/animation/AnimateMeasure.java`
 */
private class RcAnimateBoundsNode(var lookaheadScope: LookaheadScope, spec: RcAnimationSpec) :
  ApproachLayoutModifierNode, CompositionLocalConsumerModifierNode, Modifier.Node() {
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

  /** Whether [move] waits for a stopped host clock, counted as held by [activity]. */
  private var isHeld = false

  /** Whether this layout pass changed a target: measure and placement re-base the move once. */
  private var targetChangedThisPass = false

  /** Counts the frames that moved the move on: layout reads it, so each lays the component out. */
  private val moveFrames = mutableIntStateOf(0)
  private var frameLoop: Job? = null

  /** The frame time of the move's latest frame in ms; NaN before it, or after a refused frame. */
  private var lastFrameMillis = Double.NaN

  override fun onAttach() {
    activity = currentValueOf(LocalRcLayoutAnimationActivity)?.also { it.add(running) }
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

  /** The eased share of the way the move has made; 0 while nothing moves. */
  private fun moveProgress(): Float {
    val move = move ?: return 0f
    moveFrames.intValue
    return move.motionProgress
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
    if (move == null) {
      // It starts on its next frame: AndroidX lays a host change out a frame later.
      val timeline = specTimeline ?: RcMoveTimeline(spec).also { specTimeline = it }
      move = RcBoundsMove(timeline)
    }
    requestFrames()
  }

  private fun land() {
    move = null
    lastFrameMillis = Double.NaN
    sizeMotion.land()
    offsetMotion.land()
    targetChangedThisPass = false
    setHeld(false)
  }

  private fun setHeld(held: Boolean) {
    if (held == isHeld) return
    isHeld = held
    activity?.run { if (held) hold() else release() }
  }

  /**
   * Lays the component out on each frame that moves the move on. While a host clock stands still
   * the move holds and polls it on infinite-animation frames, which a host's policy may refuse;
   * [followHostClock] then resumes it from layout.
   */
  private fun requestFrames() {
    val wasHeld = isHeld
    setHeld(false)
    if (!wasHeld && frameLoop?.isActive == true) return
    frameLoop?.cancel()
    frameLoop = coroutineScope.launch {
      val infiniteAnimationPolicy =
        currentValueOf(LocalRcInfiniteAnimationPolicy) ?: EmptyCoroutineContext
      while (move != null) {
        val durationScale = coroutineContext.durationScaleOrDefault()
        val onFrame = { frameNanos: Long ->
          advanceMove(frameNanos = frameNanos, durationScale = durationScale)
        }
        if (isHeld) {
          withContext(infiniteAnimationPolicy) {
            withInfiniteFrameNanos(onRefused = { lastFrameMillis = Double.NaN }, onFrame = onFrame)
          }
        } else {
          withFrameNanos(onFrame)
        }
      }
    }
  }

  /** Moves the move on to the frame at [frameNanos]; holds it on a host clock that stood still. */
  private fun advanceMove(frameNanos: Long, durationScale: Float) {
    val move = move ?: return
    val frameMillis = frameNanos.nanoseconds.toDouble(DurationUnit.MILLISECONDS)
    val sinceLastFrameMillis = if (lastFrameMillis.isNaN()) 0.0 else frameMillis - lastFrameMillis
    lastFrameMillis = frameMillis
    val hostClock = currentValueOf(LocalRcAnimationClock)
    val movedOn =
      if (hostClock == null) {
        move.advance(
          nowMillis = frameMillis,
          onHostClock = false,
          durationScale = durationScale,
          sinceLastFrameMillis = sinceLastFrameMillis,
        )
      } else {
        move.advance(
          nowMillis = hostClock.millis(),
          onHostClock = true,
          durationScale = durationScale.onHostClock(),
          sinceLastFrameMillis = sinceLastFrameMillis,
        )
      }
    if (move.hasEnded) land() else setHeld(!movedOn && hostClock != null)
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
      hostMillis == null -> if (isHeld) requestFrames()
      // A move laid out first on this pass starts on its next frame.
      !move.hasStarted && targetChangedThisPass -> Unit
      move.hasStarted && !move.startedOnHostClock -> Unit
      move.advance(
        nowMillis = hostMillis,
        onHostClock = true,
        durationScale = coroutineScope.coroutineContext.durationScaleOrDefault().onHostClock(),
      ) -> if (move.hasEnded) land() else requestFrames()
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
  roundToIntSize().let { IntSize(it.width.coerceAtLeast(0), it.height.coerceAtLeast(0)) }

/** A host clock's time in ms: plain arithmetic, as a `Duration` turns a huge time into infinity. */
private fun RcAnimationClock.millis(): Double = seconds().toDouble() * MILLIS_PER_SECOND

/**
 * The context's [MotionDurationScale], as Compose's animations read it; one that is not a number or
 * below 0, which Compose refuses, times moves as the default does.
 */
private fun CoroutineContext.durationScaleOrDefault(): Float {
  val scaleFactor = this[MotionDurationScale]?.scaleFactor ?: return DEFAULT_DURATION_SCALE
  return if (scaleFactor >= 0f) scaleFactor else DEFAULT_DURATION_SCALE
}

private const val DEFAULT_DURATION_SCALE = 1f

/** A host clock's time is exact, except that a scale of 0 (animations off) lands a move at once. */
private fun Float.onHostClock(): Float = if (this == 0f) 0f else DEFAULT_DURATION_SCALE

/**
 * AndroidX `AnimateMeasure.update` and `isDone` for a move without a visibility change: motion and
 * visibility progress at an elapsed time, where a zero duration is done at once.
 */
private class RcMoveTimeline(spec: RcAnimationSpec) {
  private val timeline = RcAnimationTimeline(spec)
  private val motionIsInstant = spec.rcMotionDurationMillis() == 0
  private val visibilityIsInstant = !(spec.visibilityDurationMillis.value > 0f)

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
  /** When the move started, in ms on the clock it runs on; NaN until its first frame. */
  private var startMillis = Double.NaN
  /** Whether [startMillis] was read from a host's clock rather than the frame clock. */
  var startedOnHostClock = false
    private set

  /** Animation time since the start as of the latest frame, in ms; 0 until the first frame. */
  private var elapsedMillis = 0f
  private var progress = timeline.progressAt(elapsedMillis)

  val hasStarted: Boolean
    get() = !startMillis.isNaN()

  val hasEnded: Boolean
    get() = progress.isDone

  /** The eased share of the way the bounds have moved. */
  val motionProgress: Float
    get() = progress.motion

  /**
   * Moves on to [nowMillis], the first time starting the move; returns whether it started or moved.
   * A time that is not a number holds it. The two clocks share no time, so a move that changes
   * clock carries its elapsed time over, plus [sinceLastFrameMillis] on the new one.
   */
  fun advance(
    nowMillis: Double,
    onHostClock: Boolean,
    durationScale: Float,
    sinceLastFrameMillis: Double = 0.0,
  ): Boolean {
    if (!nowMillis.isFinite()) return false
    val starts = !hasStarted
    if (starts || onHostClock != startedOnHostClock) {
      val carriedMillis =
        if (starts) 0.0 else sinceLastFrameMillis + elapsedMillis.toDouble() * durationScale
      startMillis = nowMillis - carriedMillis
      startedOnHostClock = onHostClock
    }
    val elapsed =
      if (durationScale == 0f) Float.POSITIVE_INFINITY
      else ((nowMillis - startMillis) / durationScale).toFloat()
    if (!starts && elapsed == elapsedMillis) return false
    elapsedMillis = elapsed
    progress = timeline.progressAt(elapsed)
    return true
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
