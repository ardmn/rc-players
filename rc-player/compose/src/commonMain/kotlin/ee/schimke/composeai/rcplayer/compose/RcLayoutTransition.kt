package ee.schimke.composeai.rcplayer.compose

import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.core.SeekableTransitionState
import androidx.compose.animation.core.Transition
import androidx.compose.animation.core.TransitionState
import androidx.compose.animation.core.rememberTransition
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.snapshotFlow
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.time.Duration.Companion.milliseconds
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/**
 * The [Transition] of a layout transition Compose animates (a component's visibility, a switch
 * between a `StateLayout`'s alternatives), on the clock its bounds moves run on: Compose plays it
 * on frames, and under a host's [LocalRcAnimationClock] it is sought to the host's time, so a still
 * clock holds it with the bounds and a moving one plays both in step, as AndroidX times them from
 * one start (`AnimateMeasure.update`). The time follows [RcTransitionTime]'s rule.
 *
 * [durationMillis] is how long the spec plays the transition to [targetState]; it ends then, or
 * when Compose's own animations of it end, whichever is later. Compose learns of some of them only
 * as they first draw, so its total alone would end a transition before it has begun.
 */
@Composable
internal fun <S> rememberRcLayoutTransition(
  targetState: S,
  label: String,
  durationMillis: Int,
): Transition<S> {
  val hostClock = rememberUpdatedState(LocalRcAnimationClock.current)
  val specDurationMillis = rememberUpdatedState(durationMillis)
  val state = remember { RcLayoutTransitionState(targetState) }
  val transitionState =
    state.transitionStateFor(targetState = targetState, onHostClock = hostClock.value != null)
  val transition = rememberTransition(transitionState = transitionState, label = label)
  val activity = LocalRcLayoutAnimationActivity.current
  RegisterLayoutAnimation(state) { !state.isIdle }
  @OptIn(ExperimentalRcPlayerApi::class)
  val infiniteAnimationPolicy = LocalRcInfiniteAnimationPolicy.current ?: EmptyCoroutineContext
  LaunchedEffect(state, transitionState, targetState) {
    try {
      state.play(
        transition = transition,
        targetState = targetState,
        specDurationMillis = { specDurationMillis.value },
        hostClock = { hostClock.value },
        infiniteAnimationPolicy = infiniteAnimationPolicy,
        activity = activity,
      )
    } finally {
      state.setHeld(held = false, activity = activity)
    }
  }
  return transition
}

/**
 * Which [TransitionState] a layout transition runs on, and its time on the animation clock.
 *
 * Without a host clock it is a [MutableTransitionState] that Compose plays on frames, as Compose's
 * own `AnimatedVisibility` and `AnimatedContent` do. A host clock swaps in a
 * [SeekableTransitionState], which stays until the clock is gone and the transition it was playing
 * has ended. The swap keeps the content's composition: the Transition is new, its groups are not.
 */
private class RcLayoutTransitionState<S>(initialState: S) {
  private var onFrames = MutableTransitionState(initialState)
  private var seekable: SeekableTransitionState<S>? = null

  /** The state the latest composition asked for. */
  private var requestedState = initialState

  /** The transition being timed, and the state it goes to; a new target starts a new one. */
  private var time = RcTransitionTime()
  private var timedState = initialState

  /** Whether the transition waits for a stopped host clock, counted as held by the activity. */
  private var isHeld = false

  val isIdle: Boolean
    get() =
      seekable?.let { it.currentState == requestedState && it.targetState == requestedState }
        ?: onFrames.isIdle

  /** The state to compose for [targetState]; swaps between clocks as the class says. */
  fun transitionStateFor(targetState: S, onHostClock: Boolean): TransitionState<S> {
    requestedState = targetState
    val current = seekable
    when {
      onHostClock && current == null -> seekable = SeekableTransitionState(onFrames.currentState)
      !onHostClock && current != null && isIdle -> {
        onFrames = MutableTransitionState(targetState)
        seekable = null
      }
    }
    if (seekable == null) onFrames.targetState = targetState
    return seekable ?: onFrames
  }

  fun setHeld(held: Boolean, activity: RcLayoutAnimationActivity?) {
    if (held == isHeld) return
    isHeld = held
    activity?.run { if (held) hold() else release() }
  }

  /**
   * Times the transition to [targetState] until it ends: on frames only for a host clock that may
   * arrive mid-way, else seeking [transition] to the time on each frame that moves it on.
   */
  suspend fun play(
    transition: Transition<S>,
    targetState: S,
    specDurationMillis: () -> Int,
    hostClock: () -> RcAnimationClock?,
    infiniteAnimationPolicy: CoroutineContext,
    activity: RcLayoutAnimationActivity?,
  ) = coroutineScope {
    if (targetState != timedState) {
      time = RcTransitionTime()
      timedState = targetState
    }
    val time = time
    val durationScale = coroutineContext.durationScaleOrDefault()
    var movedOn = false
    val onFrame = { frameNanos: Long ->
      movedOn =
        time.advanceToFrame(
          frameNanos = frameNanos,
          hostClock = hostClock(),
          durationScale = durationScale,
        )
    }
    val seekable = seekable
    if (seekable == null) {
      while (!onFrames.isIdle) {
        time.awaitFrame(
          held = false,
          infiniteAnimationPolicy = infiniteAnimationPolicy,
          onFrame = onFrame,
        )
      }
      return@coroutineScope
    }
    if (durationScale == 0f || specDurationMillis() == 0) {
      // Animations off, or nothing to play: straight to the target, as on frames. Seeking first
      // and ending before the target's first draw leaves the animations Compose creates in draw
      // at their start.
      seekable.snapTo(targetState)
      return@coroutineScope
    }
    // Started on the first frame after the change, as the bounds are, while the target composes.
    val firstFrame =
      if (time.hasStarted) null
      else
        launch {
          time.awaitFrame(
            held = false,
            infiniteAnimationPolicy = infiniteAnimationPolicy,
            onFrame = onFrame,
          )
        }
    if (seekable.targetState != targetState) {
      // AndroidX restarts a changed visibility from the former target (`updateTarget`), and
      // seeking from mid-way would ease the old values back on frames rather than on this clock.
      seekable.snapTo(seekable.targetState)
      seekable.seekTo(fraction = 0f, targetState = targetState)
    }
    firstFrame?.join()
    movedOn = time.hasStarted
    var held = false
    while (seekable.currentState != targetState) {
      if (movedOn) {
        val specNanos = specDurationMillis().milliseconds.inWholeNanoseconds
        val totalNanos = maxOf(specNanos, transition.totalDurationNanos)
        val playNanos = time.elapsedMillis.toDouble().milliseconds.inWholeNanoseconds
        if (playNanos >= totalNanos) {
          seekable.snapTo(targetState)
        } else {
          seekable.seekTo(fraction = (playNanos.toDouble() / totalNanos).toFloat())
        }
      }
      if (seekable.currentState == targetState) break
      held =
        awaitFrameOrClockMove(
          held = held,
          hostClock = hostClock(),
          infiniteAnimationPolicy = infiniteAnimationPolicy,
          onFrame = onFrame,
        )
      setHeld(held = held, activity = activity)
    }
  }

  /**
   * Waits for the next frame, or, while [held] on [hostClock], for an infinite animation's frame or
   * a change of a clock in snapshot state, whichever comes first (a host may refuse the frames);
   * returns whether the transition is still held.
   */
  private suspend fun awaitFrameOrClockMove(
    held: Boolean,
    hostClock: RcAnimationClock?,
    infiniteAnimationPolicy: CoroutineContext,
    onFrame: (Long) -> Unit,
  ): Boolean {
    if (!held || hostClock == null) {
      time.awaitFrame(
        held = false,
        infiniteAnimationPolicy = infiniteAnimationPolicy,
        onFrame = onFrame,
      )
      return time.isHeld
    }
    var clockMoved = false
    coroutineScope {
      val frame = launch {
        time.awaitFrame(
          held = true,
          infiniteAnimationPolicy = infiniteAnimationPolicy,
          onFrame = onFrame,
        )
      }
      val clockWatch = launch {
        snapshotFlow { hostClock.millis() }.drop(1).first()
        clockMoved = true
        frame.cancel()
      }
      frame.join()
      clockWatch.cancel()
    }
    return !clockMoved && time.isHeld
  }
}
