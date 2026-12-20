package ee.schimke.composeai.rcplayer.trace

import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertSame

class RcFrameStatsTest {
  @AfterTest
  fun clear() {
    RcTrace.recorder = null
    RcFrameStats.current = null
  }

  @Test
  fun aFrameEmitsItsCountsOnceAndStartsAgainFromZero() {
    val recorder = RcTraceRecorder(clock = { 0L })
    RcTrace.recorder = recorder
    val stats = RcFrameStats()

    stats.opsExecuted += 3
    stats.namedValueWrites++
    stats.endFrame()
    stats.endFrame()

    assertEquals(listOf(3L, 0L), recorder.values(RcFrameStats.OPS_EXECUTED))
    assertEquals(listOf(1L, 0L), recorder.values(RcFrameStats.NAMED_VALUE_WRITES))
    assertEquals(listOf(0L, 0L), recorder.values(RcFrameStats.DRAW_COMMANDS))
  }

  @Test
  fun nothingListeningEmitsNothing() {
    val stats = RcFrameStats()
    stats.opsExecuted++
    stats.endFrame()
    assertEquals(0, stats.opsExecuted)
  }

  /** A player drawn inside another's draw counts into its own stats, and the outer one resumes. */
  @Test
  fun countingNestsAndRestores() {
    val outer = RcFrameStats()
    val inner = RcFrameStats()
    RcFrameStats.counting(outer) {
      RcFrameStats.current!!.opsExecuted++
      RcFrameStats.counting(inner) { RcFrameStats.current!!.opsExecuted += 5 }
      assertSame(outer, RcFrameStats.current)
      RcFrameStats.current!!.opsExecuted++
    }
    assertNull(RcFrameStats.current)
    assertEquals(2, outer.opsExecuted)
    assertEquals(5, inner.opsExecuted)
  }

  @Test
  fun aLayoutSeenBeforeIsAHit() {
    val stats = RcFrameStats()
    val label = Any()
    stats.textMeasured(label)
    stats.textMeasured(label)
    stats.textMeasured(Any())

    assertEquals(3, stats.textMeasures)
    assertEquals(2, stats.textMeasureMisses)
  }

  /** A layout reused every frame stays a hit however many others come and go around it. */
  @Test
  fun aLayoutInUseOutlivesAnyNumberOfNewOnes() {
    val stats = RcFrameStats()
    val label = Any()
    stats.textMeasured(label)
    repeat(200) {
      stats.textMeasured(Any())
      stats.textMeasured(label)
    }

    assertEquals(401, stats.textMeasures)
    assertEquals(201, stats.textMeasureMisses)
  }

  private fun RcTraceRecorder.values(name: String): List<Long> =
    counterSamples().filter { it.name == name }.map { it.value }
}
