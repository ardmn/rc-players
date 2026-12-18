package ee.schimke.composeai.rcconformance.engine

import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * The frames an `advance_time` step runs, counted against the reference clock rather than added to
 * it: `lean_vis_invisible_roundtrip` clicks at 1000 ms and probes a 400 ms fade at 1100, 1150,
 * 1200, 1300 and 1400, each step painting two frames.
 */
class ReferenceFramesTest {

  @Test
  fun theFramesAStepPaintsComeOutOfItsAdvance() {
    val frames = ReferenceFrames()
    frames.anchor() // the click's repaint
    val run = mutableListOf<Int>()
    var total = -1 // the frame the fade starts on
    for (millis in listOf(100L, 50L, 50L, 100L, 100L)) {
      val advance = frames.advance(millis, paintFrames = 2)
      run += advance
      total += advance + 2
    }
    assertEquals(listOf(5, 1, 1, 4, 4), run)
    // 400 ms after the frame the fade starts on: it ends on the step that probes 1400, not before.
    assertEquals(24, total)
  }

  @Test
  fun paintsThatOutrunAnAdvanceAreCarriedToTheNext() {
    val frames = ReferenceFrames()
    frames.anchor()
    // 16 ms is one frame and the start another; the two paints are both: nothing to advance.
    assertEquals(0, frames.advance(16L, paintFrames = 2))
    // Then 100 ms more: seven frames to 116 ms, eight with the start, two of them painted.
    assertEquals(4, frames.advance(100L, paintFrames = 2))
  }

  @Test
  fun aStepOtherThanAnAdvanceStartsTheCountAgain() {
    val frames = ReferenceFrames()
    frames.anchor()
    assertEquals(0, frames.advance(32L, paintFrames = 3))
    frames.anchor() // a click: the frame after its repaint is the reference's now
    assertEquals(5, frames.advance(100L, paintFrames = 2))
  }

  @Test
  fun anAdvanceThatIsNotAWholeFrameRoundsToTheNearestOverTheRun() {
    val frames = ReferenceFrames()
    frames.anchor()
    // 10 ms rounds to one frame, 30 ms to two: 1.8 frames. Each with the start frame.
    assertEquals(1, frames.advance(10L, paintFrames = 1))
    assertEquals(1, frames.advance(20L, paintFrames = 0))
  }
}
