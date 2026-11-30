package ee.schimke.composeai.rcplayer.compose

import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.core.SeekableTransitionState
import androidx.compose.animation.core.Transition
import androidx.compose.animation.core.TransitionState
import androidx.compose.animation.core.rememberTransition
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.time.Duration.Companion.milliseconds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/**
 * The [Transition] for a visibility change or an alternative switch, on its bounds' clock: frames,
 * or a host's [LocalRcAnimationClock], which seeks it so both hold and play in step (AndroidX
 * `AnimateMeasure.update`). [durationMillis] is the spec's length, known before Compose's own.
 */
@Composable
internal fun <S> rememberRcLayoutTransition(
  targetState: S,
  label: String,
  durationMillis: Int,
): Transition<S> {
  val hostClock = rememberUpdatedState(LocalRcAnimationClock.current)
  val specDurationMillis = rememberUpdatedState(durationMillis)
  val layoutTransition = remember { RcLayoutTransitionState(targetState) }
  val targetStartScope = rememberCoroutineScope()
  val transitionState =
    layoutTransition.transitionStateFor(
      targetState = targetState,
      onHostClock = hostClock.value != null,
    )
  // Before the Transition reads it, so the target's content composes in this frame.
  layoutTransition.startHostClockTarget(
    targetState = targetState,
    scope = targetStartScope,
    instant =
      durationMillis == 0 || targetStartScope.coroutineContext.durationScaleOrDefault() == 0f,
  )
  val transition = rememberTransition(transitionState = transitionState, label = label)
  val activity = LocalRcLayoutAnimationActivity.current
  RegisterLayoutAnimation(layoutTransition) { !layoutTransition.isIdle }
  if (layoutTransition.isIdle) return transition
  @OptIn(ExperimentalRcPlayerApi::class)
  val infiniteAnimationPolicy = LocalRcInfiniteAnimationPolicy.current ?: EmptyCoroutineContext
  LaunchedEffect(layoutTransition, transitionState, targetState) {
    val hold = RcLayoutAnimationHold(activity)
    activity?.onAnimationStarted()
    try {
      layoutTransition.play(
        transition = transition,
        targetState = targetState,
        specDurationMillis = { specDurationMillis.value },
        hostClock = { hostClock.value },
        infiniteAnimationPolicy = infiniteAnimationPolicy,
        hold = hold,
      )
    } finally {
      hold.set(held = false)
    }
  }
  return transition
}

/**
 * A [MutableTransitionState] played by Compose on frames, or under a host clock a
 * [SeekableTransitionState], kept until the clock is gone and its transition has ended. Composition
 * and frames use it on the main thread; its state is snapshot state, so a composition that is
 * abandoned leaves it as it was.
 */
private class RcLayoutTransitionState<S>(initialState: S) {
  private var frameClockState by mutableStateOf(MutableTransitionState(initialState))
  private var hostClockState by mutableStateOf<SeekableTransitionState<S>?>(null)

  /** Whether [hostClockState] was composed before this composition, so it can be seeked. */
  private var hostClockStateAttached = false

  /** The state the latest composition asked for. */
  private var requestedState by mutableStateOf(initialState)

  /** The time of the transition to [timedState]; a new target starts a new one. */
  private var transitionTime = RcTransitionTime()
  private var timedState = initialState

  val isIdle: Boolean
    get() =
      hostClockState?.let { it.currentState == requestedState && it.targetState == requestedState }
        ?: frameClockState.isIdle

  /**
   * The state to compose for [targetState]: a host clock's arrival swaps in a seekable state at the
   * frames transition's current state, and its removal swaps back once the transition is idle.
   */
  fun transitionStateFor(targetState: S, onHostClock: Boolean): TransitionState<S> {
    requestedState = targetState
    val seekable = hostClockState
    hostClockStateAttached = seekable != null
    when {
      onHostClock && seekable == null ->
        hostClockState = SeekableTransitionState(frameClockState.currentState)
      !onHostClock && seekable != null && isIdle -> {
        frameClockState = MutableTransitionState(targetState)
        hostClockState = null
        hostClockStateAttached = false
      }
    }
    if (hostClockState == null) frameClockState.targetState = targetState
    return hostClockState ?: frameClockState
  }

  /**
   * Starts [targetState] on an attached seekable in this composition, as Compose's own
   * `rememberTransition` does for a [MutableTransitionState] (`Transition.animateTo`); an [instant]
   * one lands there. The seek takes the idle seekable's lock without suspending; if it can't,
   * [play] starts it a frame later.
   */
  fun startHostClockTarget(targetState: S, scope: CoroutineScope, instant: Boolean) {
    val seekable = hostClockState ?: return
    if (!hostClockStateAttached || seekable.targetState == targetState) return
    scope.launch(start = CoroutineStart.UNDISPATCHED) {
      if (instant) seekable.snapTo(targetState) else seekable.restartTowards(targetState)
    }
  }

  /**
   * Times the transition to [targetState] until it ends: on frames only its first frame, from which
   * a host clock arriving mid-way carries it on; on a host clock, seeking [transition] to the time
   * on each frame that moves it on.
   */
  suspend fun play(
    transition: Transition<S>,
    targetState: S,
    specDurationMillis: () -> Int,
    hostClock: () -> RcAnimationClock?,
    infiniteAnimationPolicy: CoroutineContext,
    hold: RcLayoutAnimationHold,
  ) = coroutineScope {
    if (targetState != timedState) {
      transitionTime = RcTransitionTime()
      timedState = targetState
    }
    val time = transitionTime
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
    val seekable = hostClockState
    if (seekable == null) {
      if (!time.hasStarted) {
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
    if (seekable.targetState != targetState) seekable.restartTowards(targetState)
    firstFrame?.join()
    movedOn = time.hasStarted
    while (seekable.currentState != targetState) {
      if (movedOn) seekable.seekToTime(time = time, transition = transition, specDurationMillis())
      if (seekable.currentState == targetState) break
      val held =
        awaitFrameOrClockMove(
          time = time,
          held = hold.isHeld,
          hostClock = hostClock(),
          infiniteAnimationPolicy = infiniteAnimationPolicy,
          onFrame = onFrame,
        )
      hold.set(held = held)
    }
  }

  /**
   * Waits for the next frame, or, while [held] on [hostClock], for an infinite animation's frame or
   * a change of a clock in snapshot state, whichever comes first (a host may refuse the frames);
   * returns whether the transition is still held.
   */
  private suspend fun awaitFrameOrClockMove(
    time: RcTransitionTime,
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

/**
 * Restarts the transition towards [targetState] from the former target, as AndroidX restarts a
 * changed visibility (`AnimateMeasure.updateTarget`); seeking from mid-way would ease the old
 * values back on frames rather than on the host clock.
 */
private suspend fun <S> SeekableTransitionState<S>.restartTowards(targetState: S) {
  if (currentState != this.targetState) snapTo(this.targetState)
  seekTo(fraction = 0f, targetState = targetState)
}

/**
 * Seeks to [time]'s share of the transition: the longer of the spec and Compose's total, as Compose
 * registers some animations only at their first draw. A clock gone back before the start shows the
 * start; a time past the end ends it.
 */
private suspend fun <S> SeekableTransitionState<S>.seekToTime(
  time: RcTransitionTime,
  transition: Transition<S>,
  specDurationMillis: Int,
) {
  val specNanos = specDurationMillis.milliseconds.inWholeNanoseconds
  val totalNanos = maxOf(specNanos, transition.totalDurationNanos)
  val playNanos = time.elapsedMillis.toDouble().milliseconds.inWholeNanoseconds
  if (playNanos >= totalNanos) {
    snapTo(targetState)
  } else {
    val playedFraction = (playNanos.toDouble() / totalNanos).toFloat()
    seekTo(fraction = playedFraction.coerceIn(minimumValue = 0f, maximumValue = 1f))
  }
}
