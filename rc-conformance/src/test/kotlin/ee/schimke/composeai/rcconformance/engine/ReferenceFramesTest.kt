package ee.schimke.composeai.rcconformance.engine

import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * The frames an `advance_time` step runs, counted against the reference clock rather than added to
 * it. The step's paints, and a gesture's, run at the time the clock has reached and are not
 * counted: `lean_vis_invisible_roundtrip` clicks at 1000 ms and probes a 600 ms exit at 1100, 1150,
 * 1200, 1300, then clicks again at 1800, 2000 and 2200 while the enters those start are running.
 */
class ReferenceFramesTest {

  @Test
  fun anAdvanceRunsTheFramesOfItsTimeAndNoMore() {
    val frames = ReferenceFrames()
    frames.anchor() // the first paint: the frame after it is the reference's now
    val run = listOf(100L, 50L, 50L, 100L, 100L).map { frames.advance(it) }
    // 400 ms is 24 frames, and the first runs the frame the first paint's changes start on.
    assertEquals(listOf(7, 3, 3, 6, 6), run)
    assertEquals(25, run.sum())
  }

  @Test
  fun aGestureDoesNotStartTheCountAgain() {
    val frames = ReferenceFrames()
    frames.anchor(painted = true)
    // An enter a click starts at 2000 ms, probed at 2300 through a second click at 2200: without an
    // anchor at 2200 the run from 2000 is 300 ms, 18 frames, whatever lands in between.
    val run = listOf(100L, 50L, 50L, /* click */ 100L).map { frames.advance(it) }
    assertEquals(18, run.sum())
  }

  @Test
  fun shortAdvancesRoundOverTheRunNotEachStep() {
    val frames = ReferenceFrames()
    frames.anchor(painted = true)
    // 10 ms rounds to one frame and 20 ms more to two: 30 ms is 1.8 frames, not 1 + 1.
    assertEquals(1, frames.advance(10L))
    assertEquals(1, frames.advance(20L))
    // 5 ms more is 2.1 frames: nothing to run.
    assertEquals(0, frames.advance(5L))
  }

  @Test
  fun aStepThatPaintsWithFramesOfItsOwnStartsTheCountAgain() {
    val frames = ReferenceFrames()
    frames.anchor(painted = true)
    assertEquals(2, frames.advance(32L))
    frames.anchor() // a resize: its frame composes, the next is the reference's now
    assertEquals(7, frames.advance(100L))
    frames.anchor(painted = true) // a long press, painted at the time it reached
    assertEquals(6, frames.advance(100L))
  }

  @Test
  fun aGestureRepaintedBeforeTheFirstAdvanceRunsTheStartFrame() {
    val frames = ReferenceFrames()
    frames.anchor() // a paint: the frame after it is still owed
    frames.paintedAtSameTime() // a click repainted at that time hands it over
    assertEquals(6, frames.advance(100L))
  }

  @Test
  fun aGestureLaterInARunKeepsTheRoundingCarriedSoFar() {
    val frames = ReferenceFrames()
    frames.anchor(painted = true)
    assertEquals(1, frames.advance(10L))
    frames.paintedAtSameTime()
    // 30 ms is 1.8 frames: the second still runs.
    assertEquals(1, frames.advance(20L))
  }
}
