package ee.schimke.composeai.rcconformance.engine

import kotlin.math.roundToLong

/**
 * Keeps the test clock's frames on the reference harness's clock across `advance_time` steps.
 *
 * The reference moves its clock (`RemoteContext.currentTime`) by exactly a step's `advance_millis`
 * and then paints, measures and paints again **at that time**: neither the paints after an advance
 * nor the repaint after a gesture move it (`ConformanceGoldGeneratorTest`,
 * `LeanOracleConformanceGoldGeneratorTest.executeTimelineStep`). This lane's paints can only draw
 * by running a frame of the test clock, and each frame moves every Compose animation the player
 * runs on it — layout bounds, enter, exit and presence transitions — by a sixtieth of a second.
 * Advancing the full `advance_millis` and then painting put those animations two frames ahead of
 * the gold after every step, and a few more where the test clock rounded the advance up to whole 16
 * ms frames: three steps after a click, a 400 ms fade had already finished at 300 ms.
 *
 * So the frames a step paints are counted against the time it advances: [advance] runs only the
 * frames that, with the paints still to come, bring the clock to the reference time since the
 * [anchor]. A paint that outruns the advance (a step shorter than its paints) is carried, and the
 * next advance runs that many fewer.
 *
 * The anchor is the last step that was not an advance — a gesture's repaint, above all. The
 * reference starts an animation at the time of the measure that sees the change. Here the step's
 * paint composes the change, and a Compose transition takes its start time from the frame after
 * that, the first its animation is handed. That frame is the reference's "now": the count starts
 * one frame early, so the first advance runs it as well as the reference's time since.
 *
 * What that cannot keep exact is an animation already running when a gesture lands: the gesture's
 * repaint and the start frame move it two frames the reference does not. No public test API
 * composes a change without a frame, so the lane times what a gesture starts — what nearly every
 * gold probes — and leaves those two frames on what it interrupts (`lean_vis_invisible_roundtrip`'s
 * two `vi8_ep` / `vi13_ep` checks at 2300, 1/18 ahead).
 */
internal class ReferenceFrames {
  private var referenceMillis = 0L
  private var framesRun = 0L

  /** Starts counting the reference's time from the frame after the one just painted. */
  fun anchor() {
    referenceMillis = 0L
    framesRun = -1L
  }

  /**
   * Moves the reference clock by [millis] and returns the frames to run before the step's
   * [paintFrames], so that the paints end on the reference time to the nearest frame.
   */
  fun advance(millis: Long, paintFrames: Int): Int {
    referenceMillis += millis.coerceAtLeast(0L)
    val target = (referenceMillis * FRAMES_PER_SECOND / MILLIS_PER_SECOND).roundToLong()
    val frames = (target - framesRun - paintFrames).coerceAtLeast(0L)
    framesRun += frames + paintFrames
    return frames.toInt()
  }

  private companion object {
    const val FRAMES_PER_SECOND = 60.0
    const val MILLIS_PER_SECOND = 1_000.0
  }
}
