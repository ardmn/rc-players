package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.MotionDurationScale
import kotlin.coroutines.CoroutineContext
import kotlin.time.Duration.Companion.nanoseconds
import kotlin.time.DurationUnit
import kotlinx.coroutines.withContext

/**
 * How long one layout transition (a bounds move, a visibility change, a switch between
 * alternatives) has run, on the document's animation clock: a host's [LocalRcAnimationClock] when
 * it sets one, else frames. AndroidX times them all from one start (`AnimateMeasure.update`), so
 * they share this rule:
 * - the transition starts on the first frame after its change, at that frame's clock time;
 * - a host clock that is not a number, or stands still, holds it ([isHeld]);
 * - the two clocks share no time, so a transition that changes clock carries its elapsed time over,
 *   plus the frame interval since its previous frame;
 * - on frames it is scaled by [MotionDurationScale]; on a host clock it is exact, except that a
 *   scale of 0 (animations off) ends it at once.
 */
internal class RcTransitionTime {
  /** When the transition started, in ms on the clock it runs on; NaN until its first frame. */
  private var startMillis = Double.NaN

  /** Whether [startMillis] was read from a host's clock rather than the frame clock. */
  var startedOnHostClock = false
    private set

  /** Animation time since the start as of the latest frame, in ms; 0 until the first frame. */
  var elapsedMillis = 0f
    private set

  /** The frame time of the latest frame in ms; NaN before it, or after a refused frame. */
  private var lastFrameMillis = Double.NaN

  /** Whether the latest frame found a host clock that did not move the transition on. */
  var isHeld = false
    private set

  val hasStarted: Boolean
    get() = !startMillis.isNaN()

  /**
   * Moves on to the frame at [frameNanos] on [hostClock], or on the frame time without one; returns
   * whether it started or moved.
   */
  fun advanceToFrame(
    frameNanos: Long,
    hostClock: RcAnimationClock?,
    durationScale: Float,
  ): Boolean {
    val frameMillis = frameNanos.nanoseconds.toDouble(DurationUnit.MILLISECONDS)
    val sinceLastFrameMillis = if (lastFrameMillis.isNaN()) 0.0 else frameMillis - lastFrameMillis
    lastFrameMillis = frameMillis
    val movedOn =
      if (hostClock == null) {
        advance(
          nowMillis = frameMillis,
          onHostClock = false,
          durationScale = durationScale,
          sinceLastFrameMillis = sinceLastFrameMillis,
        )
      } else {
        advanceToHostClock(
          hostMillis = hostClock.millis(),
          durationScale = durationScale,
          sinceLastFrameMillis = sinceLastFrameMillis,
        )
      }
    isHeld = !movedOn && hostClock != null
    return movedOn
  }

  /** Moves on to [hostMillis], a host clock's time read outside a frame (in layout). */
  fun advanceToHostClock(
    hostMillis: Double,
    durationScale: Float,
    sinceLastFrameMillis: Double = 0.0,
  ): Boolean =
    advance(
      nowMillis = hostMillis,
      onHostClock = true,
      durationScale = durationScale.onHostClock(),
      sinceLastFrameMillis = sinceLastFrameMillis,
    )

  /**
   * Waits for the next frame and passes it to [onFrame]. A [held] transition's frame is an infinite
   * animation's, under [infiniteAnimationPolicy], which a host may refuse: the transition then
   * waits for its clock to be read elsewhere (layout, a snapshot), and the refused gap carries 0.
   */
  suspend fun awaitFrame(
    held: Boolean,
    infiniteAnimationPolicy: CoroutineContext,
    onFrame: (Long) -> Unit,
  ) {
    if (held) {
      withContext(infiniteAnimationPolicy) {
        withInfiniteFrameNanos(onRefused = { lastFrameMillis = Double.NaN }, onFrame = onFrame)
      }
    } else {
      withFrameNanos(onFrame)
    }
  }

  private fun advance(
    nowMillis: Double,
    onHostClock: Boolean,
    durationScale: Float,
    sinceLastFrameMillis: Double,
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
    return true
  }
}

/** A host clock's time in ms: plain arithmetic, as a `Duration` turns a huge time into infinity. */
internal fun RcAnimationClock.millis(): Double = seconds().toDouble() * MILLIS_PER_SECOND

/**
 * The context's [MotionDurationScale], as Compose's animations read it; one that is not a number or
 * below 0, which Compose refuses, times transitions as the default does.
 */
internal fun CoroutineContext.durationScaleOrDefault(): Float {
  val scaleFactor = this[MotionDurationScale]?.scaleFactor ?: return DEFAULT_DURATION_SCALE
  return if (scaleFactor >= 0f) scaleFactor else DEFAULT_DURATION_SCALE
}

private const val DEFAULT_DURATION_SCALE = 1f

/** A host clock's time is exact, except that a scale of 0 (animations off) ends at once. */
private fun Float.onHostClock(): Float = if (this == 0f) 0f else DEFAULT_DURATION_SCALE
