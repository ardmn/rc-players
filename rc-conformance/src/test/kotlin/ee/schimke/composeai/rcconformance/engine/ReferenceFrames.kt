package ee.schimke.composeai.rcconformance.engine

import kotlin.math.roundToLong

/**
 * Keeps the test clock's frames on the reference harness's clock across `advance_time` steps.
 *
 * The reference moves its clock (`RemoteContext.currentTime`) by exactly a step's `advance_millis`
 * and then paints, measures and paints again **at that time**: neither the paints after an advance
 * nor the repaint after a gesture move it (`ConformanceGoldGeneratorTest`,
 * `LeanOracleConformanceGoldGeneratorTest.executeTimelineStep`). This lane runs those paints as
 * frames at the clock's current time (`CmpSession.paintAtSameTime`), so only an advance moves the
 * clock, and [advance] returns the frames that bring it to the reference time since the [anchor],
 * to the nearest frame.
 *
 * The count is one run from the anchor, not a sum of rounded steps: a run of 10 ms and 20 ms steps
 * is two frames at 30 ms, not one for each. A gesture does not anchor: it is painted at the
 * reference's "now" and starts what it starts there, so everything already running keeps counting
 * on the same run. Anchoring at each gesture dropped the rounding left over from the run before,
 * and an animation a gesture interrupted drifted by up to half a frame for every gesture it lived
 * through (`lean_custom_visibility_reversal` clicks twenty times through a 600 ms exit).
 *
 * The anchor is a step that paints with frames of its own — a document's first paint, a resize, a
 * long press held past its timeout. The reference starts an animation at the time of the measure
 * that sees the change. Such a step's frame composes the change, and a Compose transition takes its
 * start time from the frame after that, the first its animation is handed. That frame is the
 * reference's "now": unless the step has already painted it ([anchor]'s `painted`), the count
 * starts one frame early, so the first advance runs it as well as the reference's time since. A
 * gesture repainted before that advance runs the frame itself ([paintedAtSameTime]).
 */
internal class ReferenceFrames {
  private var referenceMillis = 0L
  private var framesRun = 0L

  /**
   * Starts counting the reference's time from the frame after the one just painted, or, when the
   * step has [painted] the reference's "now" as well, from the frame just painted.
   */
  fun anchor(painted: Boolean = false) {
    referenceMillis = 0L
    framesRun = if (painted) 0L else -1L
  }

  /**
   * A gesture painted at the reference's "now" without moving the clock. Its frame hands what is
   * waiting for its first frame — what the anchoring step composed as well as what the gesture
   * starts — that frame at the current time, so a start frame still owed from the [anchor] is
   * consumed. Later in a run, the rounding carried from earlier advances is kept.
   */
  fun paintedAtSameTime() {
    if (framesRun < 0L) framesRun = 0L
  }

  /**
   * Moves the reference clock by [millis] and returns the frames that bring the test clock to it.
   */
  fun advance(millis: Long): Int {
    referenceMillis += millis.coerceAtLeast(0L)
    val target = (referenceMillis * FRAMES_PER_SECOND / MILLIS_PER_SECOND).roundToLong()
    val frames = (target - framesRun).coerceAtLeast(0L)
    framesRun += frames
    return frames.toInt()
  }

  private companion object {
    const val FRAMES_PER_SECOND = 60.0
    const val MILLIS_PER_SECOND = 1_000.0
  }
}
