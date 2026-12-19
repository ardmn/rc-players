package ee.schimke.composeai.rcplayer.trace

import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

class RcFrameStatsTest {
  @AfterTest
  fun clear() {
    RcTrace.recorder = null
    RcFrameStats.beginFrame()
  }

  @Test
  fun nothingListeningCountsNothing() {
    RcTrace.recorder = null
    RcFrameStats.beginFrame()
    assertNull(RcFrameStats.current)
    RcFrameStats.endFrame()
  }

  @Test
  fun aFrameEmitsItsCountsOnceAndStartsAgainFromZero() {
    val recorder = RcTraceRecorder(clock = { 0L })
    RcTrace.recorder = recorder

    RcFrameStats.beginFrame()
    val stats = assertNotNull(RcFrameStats.current)
    stats.opsExecuted += 3
    stats.namedValueWrites++
    RcFrameStats.endFrame()
    RcFrameStats.beginFrame()
    RcFrameStats.endFrame()

    assertEquals(listOf(3L, 0L), recorder.values(RcFrameStats.OPS_EXECUTED))
    assertEquals(listOf(1L, 0L), recorder.values(RcFrameStats.NAMED_VALUE_WRITES))
    assertEquals(listOf(0L, 0L), recorder.values(RcFrameStats.DRAW_COMMANDS))
  }

  @Test
  fun aLayoutSeenBeforeIsAHit() {
    RcTrace.recorder = RcTraceRecorder(clock = { 0L })
    RcFrameStats.beginFrame()
    val stats = assertNotNull(RcFrameStats.current)
    val label = Any()
    stats.textMeasured(label)
    stats.textMeasured(label)
    stats.textMeasured(Any())

    assertEquals(3, stats.textMeasures)
    assertEquals(2, stats.textMeasureMisses)
    RcFrameStats.endFrame()
  }

  private fun RcTraceRecorder.values(name: String): List<Long> =
    counterSamples().filter { it.name == name }.map { it.value }
}
