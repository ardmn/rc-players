package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.MutableLongState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.platform.InfiniteAnimationPolicy
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEffect
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import ee.schimke.composeai.rcplayer.trace.RcFrameReason
import kotlin.coroutines.CoroutineContext
import kotlin.math.ceil
import kotlin.time.ComparableTimeMark
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.DurationUnit
import kotlin.time.TimeSource
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.withContext

/**
 * A draw's requests for a later frame: [RcPlayerEffect.WakeIn] and [RcPlayerEffect.NextFrame]. Read
 * only by the loops that schedule it, never by composition: held in snapshot state, a request made
 * while drawing recomposed the player and drew the frame a second time.
 */
internal class RcFrameRequests(private val wakeClock: TimeSource.WithComparableMarks) {
  val wakes: MutableStateFlow<RcWakeRequest?> = MutableStateFlow(null)
  val nextFrames: Channel<Unit> = Channel(Channel.CONFLATED)

  /** Asks for a frame in [seconds]; only an earlier deadline replaces a pending one. */
  fun wakeIn(seconds: Float) {
    if (seconds.isNaN()) return
    val millis =
      if (!seconds.isFinite()) Int.MAX_VALUE.toLong()
      else (seconds * 1_000f).toLong().coerceIn(0L, Int.MAX_VALUE.toLong())
    val deadline = wakeClock.markNow() + millis.milliseconds
    val current = wakes.value
    if (current == null || deadline < current.deadline) wakes.value = RcWakeRequest(deadline)
  }

  fun nextFrame() {
    nextFrames.trySend(Unit)
  }
}

/**
 * One [RcPlayerEffect.WakeIn] the player will honour. Compared by identity, so a draw that asks
 * again for the same interval is a new request even if the loop never saw the one before end.
 */
internal class RcWakeRequest(val deadline: ComparableTimeMark)

/**
 * A monotonic clock for relative waits, driven by the coroutine scheduler in virtual-time tests.
 */
internal interface RcWakeClockProvider {
  val wakeClock: TimeSource.WithComparableMarks
}

/**
 * The time a document has reached, and how often what it draws reads the clock. It outlives the
 * player state: a stream's next version carries on from here.
 *
 * @param frameNanos the time of the last frame, from the first one: composition and draw read it.
 */
internal class RcFrameClock(
  private val frameNanos: MutableLongState,
  val trace: RcFrameScheduleTrace,
  private val timeSource: () -> RcTimeSource,
) {
  /**
   * What the document's reads of the clock ask of the player: nothing, a frame each minute, a frame
   * each second, or a frame on every vsync for as long as it is shown (as opposed to a float tween
   * or spring, which needs frames only while it is moving). The state records every clock read as
   * the player evaluates the document, so this is what the document does rather than what it might:
   * a `remote-m3` indeterminate progress sweeps over `CONTINUOUS_SEC` with no animation attached
   * (#4264), a digital watch face reads only whole seconds, which AndroidX sleeps to the next
   * second and so does this, and an HH:MM face reads only minutes and hours, which change on the
   * minute.
   *
   * It rises with any read, and falls once the document stops reading: [RcFrameScheduler]'s loops
   * lower it after [QUIET_FRAMES_BEFORE_IDLE] frames, or [QUIET_TICKS_BEFORE_IDLE] ticks, in which
   * nothing drawn read the clock at that rate. An animation that has ended (a "live" badge that is
   * gone) then stops asking for frames, and a branch that shows again reads the clock again and
   * raises it.
   *
   * The loops follow it through `snapshotFlow`; composition never reads it. The first draw raises
   * it from none, and a composition that read it would then recompose the player and draw the same
   * frame again before the first tick.
   */
  var clockReads: Int by mutableIntStateOf(CLOCK_READS_NONE)

  /** Bumped to restart the float animation loop once it has stopped. */
  var floatAnimationWake: Int by mutableIntStateOf(0)

  /** Read and written on the composition's thread only: effects, composition and draw. */
  var floatAnimationRunning: Boolean = false

  private var originNanos = Long.MIN_VALUE

  // The latest frame time any loop was handed, un-rebased, so a restarted animation loop can tell
  // how long the player sat idle.
  private var lastNanos = Long.MIN_VALUE

  /**
   * The wall clock as of the last frame the player was granted, as Compose samples time once per
   * frame: every pass over the document reads this one value, rather than the clock again. A pass
   * that is not a frame (a host value landing, a component's geometry) then moves nothing the clock
   * drives, and a document held by its animation policy (`LocalRcInfiniteAnimationPolicy`), which
   * is granted no frames, stays exactly where it is.
   */
  var epochMillis: Long = nowMillis()
    private set

  fun nowMillis(): Long = timeSource().currentTimeMillis()

  /** Takes the frame at [nanos]. */
  fun record(nanos: Long) {
    if (originNanos == Long.MIN_VALUE) originNanos = nanos
    lastNanos = nanos
    epochMillis = nowMillis()
    frameNanos.longValue = nanos - originNanos
  }

  /** Carries on at [nanos] from the last frame taken, as if no time had passed since. */
  fun resumeAt(nanos: Long) {
    if (lastNanos != Long.MIN_VALUE) originNanos += nanos - lastNanos
  }

  suspend fun traceClockReads() {
    snapshotFlow { clockReads }.collect(trace::clockReads)
  }
}

/**
 * Decides when a player wakes for its document, for one player [state]: every frame, while a float
 * animation moves, on the second or minute, on the next frame, or after a delay. Each `run`
 * function is one loop, for an effect to run until the player leaves or this is replaced.
 *
 * @param hostDrivesClock whether a host drives the animation clock itself
 *   (`LocalRcAnimationClock`). It owns time then, so a document that declares any animation keeps
 *   redrawing for it: the player cannot tell from its own state when such a host will next move the
 *   clock.
 */
internal class RcFrameScheduler(
  private val clock: RcFrameClock,
  private val state: RcPlayerState,
  private val hostDrivesClock: Boolean,
  private val declaresFloatAnimation: Boolean,
  private val invalidate: () -> Unit,
) {
  private val trace = clock.trace

  /** What the reads since the state last forgot them ask for. */
  private fun recentClockReads(): Int =
    when {
      state.readContinuousClockRecently -> CLOCK_READS_CONTINUOUS
      state.readSecondsClockRecently -> CLOCK_READS_EVERY_SECOND
      state.readClockRecently -> CLOCK_READS_EVERY_MINUTE
      else -> CLOCK_READS_NONE
    }

  private fun readsContinuousClock(): Boolean = clock.clockReads == CLOCK_READS_CONTINUOUS

  // An implicit graphics-layer tween needs no document frames: it runs on Compose's own frame clock
  // and updates only its layer (see `applyGraphicsLayer`).
  private fun needsContinuousFrames(): Boolean =
    readsContinuousClock() || (hostDrivesClock && declaresFloatAnimation)

  /** The period of the clock tick the reads ask for, or 0 for none. */
  private fun tickMillis(): Long =
    when (clock.clockReads) {
      CLOCK_READS_EVERY_SECOND -> MILLIS_PER_SECOND
      CLOCK_READS_EVERY_MINUTE -> MILLIS_PER_MINUTE
      else -> 0L
    }

  /**
   * Takes in what evaluating the document asked for: a faster clock, or frames for an animation
   * whose target moved. Called after composition and after the root draw, so it reads snapshot
   * state unobserved: a draw that read the clock's level would be drawn again by the write that
   * raises it, at the same frame time.
   */
  fun noteWork() {
    val reads = recentClockReads()
    if (reads > Snapshot.withoutReadObservation { clock.clockReads }) clock.clockReads = reads
    if (
      declaresFloatAnimation &&
        !Snapshot.withoutReadObservation { needsContinuousFrames() } &&
        !clock.floatAnimationRunning &&
        state.hasActiveFloatAnimations
    ) {
      clock.floatAnimationWake += 1
    }
  }

  /**
   * A frame every frame, while the document needs it. That is an infinite animation, and asked for
   * as one (see [withInfiniteFrameNanos]): a host's `InfiniteAnimationPolicy` may pause or refuse
   * it. A Compose UI test with `autoAdvance` refuses it, so a continuously animating document lets
   * the test go idle instead of keeping `setContent`'s wait for idle busy forever.
   */
  suspend fun runContinuousFrames(infinite: CoroutineContext) {
    snapshotFlow { needsContinuousFrames() }
      .collectLatest { needs ->
        if (!needs) return@collectLatest
        withContext(infinite) {
          state.forgetRecentClockReads()
          var quietFrames = 0
          val onFrame: (Long) -> Unit = { nanos ->
            trace.wake(RcFrameReason.CONTINUOUS)
            clock.record(nanos)
          }
          while (true) {
            withInfiniteFrameNanos(onFrame)
            // A host that drives the clock keeps every frame; see [hostDrivesClock].
            if (hostDrivesClock || !readsContinuousClock()) continue
            // Between two frame callbacks the player composed, laid out and drew a whole frame.
            if (state.readContinuousClockRecently) {
              quietFrames = 0
              state.forgetRecentClockReads()
            } else if (++quietFrames >= QUIET_FRAMES_BEFORE_IDLE) {
              clock.clockReads = recentClockReads()
              state.forgetRecentClockReads()
            }
          }
        }
      }
  }

  /**
   * Float tweens and springs get frames only while one is moving, as AndroidX's `FloatExpression`
   * requests a repaint only until its animation settles. Looping for as long as the document merely
   * *declared* one kept every such document — every `remote-m3` button carries a press spring —
   * scheduling frames forever: a static still never let a Compose test idle, and a capture paid for
   * a recomposition per vsync.
   *
   * The loop runs one frame after each (re)start and stops at the first frame on which no animation
   * is running. Whatever moves a target later — an action, a host value, a clock tick —
   * re-evaluates the expression during composition or draw, and [noteWork] restarts the loop from
   * there, through [RcFrameClock.floatAnimationWake].
   */
  suspend fun runFloatAnimations() {
    if (!declaresFloatAnimation) return
    // Restarted when continuous frames stop, as a key change did, and stopped when they start.
    snapshotFlow { needsContinuousFrames() }
      .collectLatest { continuous ->
        if (continuous) return@collectLatest
        clock.floatAnimationRunning = true
        try {
          var first = true
          while (true) {
            withFrameNanos { nanos ->
              trace.wake(RcFrameReason.FLOAT_ANIMATION)
              // The target moved while the loop was asleep, so it was stamped with the last frame
              // time the player had — possibly seconds ago. Resume the animation clock from there
              // instead of jumping it across the idle gap, or a tween would start already finished.
              // Nothing else reads this clock while the document is idle: a document that reads it
              // directly needs continuous frames and never sleeps.
              if (first && clock.floatAnimationWake > 0) clock.resumeAt(nanos)
              clock.record(nanos)
            }
            first = false
            if (!state.hasActiveFloatAnimations) break
          }
        } finally {
          clock.floatAnimationRunning = false
        }
      }
  }

  /** A frame on each second or minute, while what is drawn reads the clock at that rate. */
  suspend fun runClockTicks(infinite: CoroutineContext) {
    snapshotFlow { if (needsContinuousFrames()) 0L else tickMillis() }
      .collectLatest { tickMillis ->
        if (tickMillis > 0L) withContext(infinite) { tick(tickMillis) }
      }
  }

  private suspend fun tick(tickMillis: Long) {
    // The tick's own level of reads, and what it reports: a second or a minute.
    val everySecond = tickMillis == MILLIS_PER_SECOND
    val tickReads = if (everySecond) CLOCK_READS_EVERY_SECOND else CLOCK_READS_EVERY_MINUTE
    val reason = if (everySecond) RcFrameReason.SECOND_TICK else RcFrameReason.MINUTE_TICK
    state.forgetRecentClockReads()
    var quietTicks = 0
    try {
      while (true) {
        val now = clock.nowMillis()
        val untilNextTick = tickMillis - now.mod(tickMillis)
        trace.nextWake(RcFrameScheduleTrace.CLOCK_TICK, now + untilNextTick)
        delay(untilNextTick)
        // Before the early exit below: a tick that stops the loop still woke the CPU.
        trace.wake(reason)
        // What the last ticks drew: a clock nothing shown reads at this rate any more needs slower
        // ticks (a face that stopped showing seconds), or none.
        val reads = recentClockReads()
        if (reads >= tickReads) {
          quietTicks = 0
          state.forgetRecentClockReads()
        } else if (++quietTicks >= QUIET_TICKS_BEFORE_IDLE) {
          clock.clockReads = reads
          break
        }
        // A tick a second or a minute, forever: infinite too. The invalidation is written inside
        // the frame's own callback, so this frame's composition and draw apply it: written after
        // the frame returned, it asked for a second frame that drew the same tick again.
        withInfiniteFrameNanos { nanos ->
          clock.record(nanos)
          invalidate()
        }
      }
    } finally {
      // Stopped or cancelled: this loop no longer means to wake.
      trace.nextWake(RcFrameScheduleTrace.CLOCK_TICK, Long.MAX_VALUE)
    }
  }

  /** The frame after each [RcFrameRequests.nextFrame]. */
  suspend fun runNextFrames(requests: RcFrameRequests) {
    for (request in requests.nextFrames) {
      // Invalidated inside the frame's callback, as the seconds tick is: this frame draws it.
      withFrameNanos { nanos ->
        trace.wake(RcFrameReason.NEXT_FRAME)
        clock.record(nanos)
        invalidate()
      }
    }
  }

  /** A frame at each [RcFrameRequests.wakeIn]'s deadline. */
  suspend fun runWakes(requests: RcFrameRequests) {
    requests.wakes.collectLatest { request ->
      val deadline = request?.deadline ?: return@collectLatest
      // Count time already spent dispatching.
      val delayMillis = ceil((-deadline.elapsedNow()).toDouble(DurationUnit.MILLISECONDS)).toLong()
      if (delayMillis > 0L) {
        trace.nextWake(RcFrameScheduleTrace.WAKE_INTERVAL, clock.nowMillis() + delayMillis)
        try {
          delay(delayMillis)
        } finally {
          trace.nextWake(RcFrameScheduleTrace.WAKE_INTERVAL, Long.MAX_VALUE)
        }
      }
      trace.wake(RcFrameReason.WAKE_INTERVAL)
      // Invalidated inside the frame's callback, as the seconds tick is: this frame draws the wake,
      // and that draw's [RcPlayerEffect.WakeIn] arms the next one. Written after the frame
      // returned, the invalidation asked for a second frame at the same time.
      withFrameNanos { nanos ->
        clock.record(nanos)
        requests.wakes.value = null
        invalidate()
      }
    }
  }
}

private const val CLOCK_READS_NONE = 0
private const val CLOCK_READS_EVERY_MINUTE = 1
private const val CLOCK_READS_EVERY_SECOND = 2
private const val CLOCK_READS_CONTINUOUS = 3

private const val MILLIS_PER_SECOND = 1_000L
private const val MILLIS_PER_MINUTE = 60_000L

/** Frames without a continuous clock read before a document stops asking for every frame. */
private const val QUIET_FRAMES_BEFORE_IDLE = 3

/**
 * Ticks without a clock read at the tick's rate before a document stops asking for one a second (it
 * drops to a minute) or a minute (to none).
 */
private const val QUIET_TICKS_BEFORE_IDLE = 2

/**
 * A frame for one of the player's never-ending loops, asked for as an infinite animation: through
 * the context's `InfiniteAnimationPolicy` when there is one, as `withInfiniteAnimationFrameNanos`
 * does.
 *
 * A policy may refuse a frame by throwing `CancellationException` (a Compose UI test does while its
 * clock advances on its own). That refusal is not the loop's own cancellation, and treating it as
 * one would end the loop for good, leaving the document frozen even once the policy allows frames
 * again. So a refused frame is asked for again a little later, and only a real cancellation of the
 * calling coroutine ends the loop.
 */
private suspend fun withInfiniteFrameNanos(onFrame: (Long) -> Unit) {
  while (true) {
    val policy =
      currentCoroutineContext()[InfiniteAnimationPolicy] ?: return withFrameNanos(onFrame)
    try {
      return policy.onInfiniteOperation { withFrameNanos(onFrame) }
    } catch (refused: CancellationException) {
      currentCoroutineContext().ensureActive()
      delay(REFUSED_FRAME_RETRY_MILLIS)
    }
  }
}

/** How long a refused infinite-animation frame waits before it is asked for again. */
private const val REFUSED_FRAME_RETRY_MILLIS = 100L
