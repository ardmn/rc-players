package ee.schimke.composeai.rcplayer.xrsample

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

val RcDeformationTrackerTest by testSuite {
  test("a rigid mesh is never deforming") {
    val tracker = RcDeformationTracker()
    repeat(10) { assertFalse(tracker.observe("-1/0", 1L)) }
    assertFalse(tracker.isDeforming("-1/0"))
  }

  test("a single rebuild is not deforming") {
    // A primitive whose parameters change once (a host value set, say) is rebuilt and kept.
    val tracker = RcDeformationTracker()
    val reported = listOf(1L, 1L, 2L, 2L, 2L).map { tracker.observe("-1/0", it) }
    assertEquals(List(5) { false }, reported)
    assertFalse(tracker.isDeforming("-1/0"))
  }

  test("two changes running make a deforming mesh and it stays one") {
    val tracker = RcDeformationTracker()
    val reported = listOf(1L, 2L, 3L, 4L, 4L, 4L).map { tracker.observe("-1/1", it) }
    // Reported once, on the frame it becomes deforming; it then stays with the player.
    assertEquals(listOf(false, false, true, false, false, false), reported)
    assertTrue(tracker.isDeforming("-1/1"))
    assertFalse(tracker.isDeforming("-1/0"))
  }

  test("every later frame of a deforming mesh is still deforming") {
    // The host consults isDeforming on every frame, not only observe's one-time report.
    val tracker = RcDeformationTracker()
    for (version in 1L..10L) {
      tracker.observe("-1/1", version)
      if (version >= 3) assertTrue(tracker.isDeforming("-1/1"), "frame $version")
    }
  }

  test("repaints at the same animation time still count as deforming") {
    // Each version painted twice: the clock ticks every other repaint.
    val tracker = RcDeformationTracker()
    for (version in listOf(1L, 1L, 2L, 2L, 3L, 3L)) tracker.observe("-1/1", version)
    assertTrue(tracker.isDeforming("-1/1"))
  }

  test("rebuilds far apart are not deforming") {
    val tracker = RcDeformationTracker()
    for (version in listOf(1L) + List(20) { 2L } + List(20) { 3L }) tracker.observe("-1/0", version)
    assertFalse(tracker.isDeforming("-1/0"))
  }
}
