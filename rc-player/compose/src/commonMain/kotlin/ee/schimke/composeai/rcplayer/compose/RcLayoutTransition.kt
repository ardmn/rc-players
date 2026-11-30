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
  val durationScale = targetStartScope.coroutineContext.durationScaleOrDefault()
  val transitionState =
    layoutTransition.transitionStateFor(
      targetState = targetState,
      hostClock = hostClock.value,
      durationScale = durationScale,
    )
  val instant = durationMillis == 0 || durationScale == 0f
  // Before the Transition reads it, so the target's content composes in this frame.
  layoutTransition.startHostClockTarget(
    targetState = targetState,
    scope = targetStartScope,
    instant = instant,
  )
  val transition = rememberTransition(transitionState = transitionState, label = label)
  layoutTransition.startArrivedHostClockState(
    targetState = targetState,
    transition = transition,
    scope = targetStartScope,
    instant = instant,
    specDurationMillis = durationMillis,
  )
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
 * Frames' [MutableTransitionState], or a host clock's [SeekableTransitionState] until its
 * transition ends; main thread only, in snapshot state so an abandoned composition leaves it as it
 * was.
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

  /** Whether [transitionTime] has started timing the transition to [targetState]. */
  private fun isTiming(targetState: S) = timedState == targetState && transitionTime.hasStarted

  val isIdle: Boolean
    get() =
      hostClockState?.let { it.currentState == requestedState && it.targetState == requestedState }
        ?: frameClockState.isIdle

  /**
   * The state to compose for [targetState]: [hostClock]'s arrival swaps in a seekable state and
   * carries the frames' time onto the clock, as the bounds do in layout (a repeat carries nothing,
   * so an abandoned composition is harmless); its removal swaps back once the transition is idle.
   */
  fun transitionStateFor(
    targetState: S,
    hostClock: RcAnimationClock?,
    durationScale: Float,
  ): TransitionState<S> {
    requestedState = targetState
    val seekable = hostClockState
    hostClockStateAttached = seekable != null
    when {
      hostClock != null && seekable == null -> {
        hostClockState = SeekableTransitionState(frameClockState.currentState)
        if (isTiming(targetState)) {
          transitionTime.advanceToHostClock(
            hostMillis = hostClock.millis(),
            durationScale = durationScale,
          )
        }
      }
      hostClock == null && seekable != null && isIdle -> {
        frameClockState = MutableTransitionState(targetState)
        hostClockState = null
        hostClockStateAttached = false
      }
    }
    if (hostClockState == null) frameClockState.targetState = targetState
    return hostClockState ?: frameClockState
  }

  /**
   * Starts [targetState] in this composition, as `Transition.animateTo` does for a
   * [MutableTransitionState]; an [instant] one lands. If the seek must wait, [play] starts it.
   */
  fun startHostClockTarget(targetState: S, scope: CoroutineScope, instant: Boolean) {
    val seekable = hostClockState ?: return
    if (!hostClockStateAttached || seekable.targetState == targetState) return
    scope.launch(start = CoroutineStart.UNDISPATCHED) {
      if (instant) land(seekable = seekable, targetState = targetState)
      else seekable.restartTowards(targetState)
    }
  }

  /**
   * Starts the seekable state a clock arriving mid-way swapped in at the time it carried, in the
   * composition that attaches it to [transition], so no frame shows the transition elsewhere.
   */
  fun startArrivedHostClockState(
    targetState: S,
    transition: Transition<S>,
    scope: CoroutineScope,
    instant: Boolean,
    specDurationMillis: Int,
  ) {
    val seekable = hostClockState ?: return
    if (hostClockStateAttached || seekable.targetState == targetState) return
    val carried = isTiming(targetState)
    scope.launch(start = CoroutineStart.UNDISPATCHED) {
      when {
        instant -> land(seekable = seekable, targetState = targetState)
        carried ->
          seekable.seekToTime(
            time = transitionTime,
            transition = transition,
            specDurationMillis = specDurationMillis,
            targetState = targetState,
          )
        else -> seekable.restartTowards(targetState)
      }
    }
  }

  /** Times a new transition, to [targetState], from its first frame. */
  private fun restartTiming(targetState: S) {
    transitionTime = RcTransitionTime()
    timedState = targetState
  }

  /** Ends at [targetState] at once; a later change times itself from its own start. */
  private suspend fun land(seekable: SeekableTransitionState<S>, targetState: S) {
    seekable.snapTo(targetState)
    restartTiming(targetState)
  }

  /**
   * Times the transition to [targetState] until it ends: on frames, following each frame so a host
   * clock arriving mid-way carries it on; on a host clock, seeking [transition] to the time on each
   * frame that moves it on.
   */
  suspend fun play(
    transition: Transition<S>,
    targetState: S,
    specDurationMillis: () -> Int,
    hostClock: () -> RcAnimationClock?,
    infiniteAnimationPolicy: CoroutineContext,
    hold: RcLayoutAnimationHold,
  ) = coroutineScope {
    if (targetState != timedState) restartTiming(targetState)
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
      do {
        time.awaitFrame(
          held = false,
          infiniteAnimationPolicy = infiniteAnimationPolicy,
          onFrame = onFrame,
        )
      } while (!frameClockState.isIdle)
      return@coroutineScope
    }
    if (durationScale == 0f || specDurationMillis() == 0) {
      // Animations off, or nothing to play: straight to the target, as on frames. Seeking first
      // and ending before the target's first draw leaves the animations Compose creates in draw
      // at their start.
      land(seekable = seekable, targetState = targetState)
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
 * Seeks to [time]'s share of the transition towards [targetState]: the longer of the spec and
 * Compose's total, as Compose registers some animations only at their first draw. A clock gone back
 * before the start shows the start; a time past the end ends it.
 */
private suspend fun <S> SeekableTransitionState<S>.seekToTime(
  time: RcTransitionTime,
  transition: Transition<S>,
  specDurationMillis: Int,
  targetState: S = this.targetState,
) {
  val specNanos = specDurationMillis.milliseconds.inWholeNanoseconds
  val totalNanos = maxOf(specNanos, transition.totalDurationNanos)
  val playNanos = time.elapsedMillis.toDouble().milliseconds.inWholeNanoseconds
  if (playNanos >= totalNanos) {
    snapTo(targetState)
  } else {
    val playedFraction = (playNanos.toDouble() / totalNanos).toFloat()
    seekTo(
      fraction = playedFraction.coerceIn(minimumValue = 0f, maximumValue = 1f),
      targetState = targetState,
    )
  }
}
