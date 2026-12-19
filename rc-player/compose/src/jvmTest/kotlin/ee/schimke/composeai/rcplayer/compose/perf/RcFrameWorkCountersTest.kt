package ee.schimke.composeai.rcplayer.compose.perf

import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.trace.RcFrameStats
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * The per-frame work counters of `docs/design/RC_IDLE_BENCHMARKS.md` §2.2, on virtual time: one
 * sample of each per drawn frame, holding exactly the work the fixture documents ask for.
 */
class RcFrameWorkCountersTest {
  @Test
  fun eachFrameEmitsOneSampleOfEachCounter() {
    val run = RcIdleHarness.run(RcIdleFixtures.secondsFace, durationMillis = 5_000)

    for (name in COUNTERS) {
      assertEquals(run.frames.size, run.counterValues(name).size, "$name: ${run.summary()}")
    }
  }

  @Test
  fun aBarWalksItsTwoOperationsAndDrawsOnce() {
    val run = RcIdleHarness.run(RcIdleFixtures.secondsFace, durationMillis = 5_000)

    // A paint and a rect, every frame; the rect is the only draw command, with nothing evaluated.
    assertEquals(setOf(2L), run.counterValues(RcFrameStats.OPS_EXECUTED).toSet())
    assertEquals(setOf(1L), run.counterValues(RcFrameStats.DRAW_COMMANDS).toSet())
    assertEquals(setOf(0L), run.counterValues(RcFrameStats.EXPRS_EVALUATED).toSet())
    assertEquals(setOf(0L), run.counterValues(RcFrameStats.OFFSCREEN_ALLOCS).toSet())
  }

  @Test
  fun aLabelledFaceEvaluatesItsExpressionAndReusesItsTextLayout() {
    val run = RcIdleHarness.run(RcIdleFixtures.labelledSecondsFace, durationMillis = 5_000)
    val measures = run.counterValues(RcFrameStats.TEXT_MEASURES)
    val misses = run.counterValues(RcFrameStats.TEXT_MEASURE_MISSES)

    val exprs = run.counterValues(RcFrameStats.EXPRS_EVALUATED)

    // The width is evaluated once per second it shows: by the tick's frame, while the second
    // frame each tick draws (the BASELINE in RcIdleBudgetTest) reuses it — but still walks all
    // five operations, issues both draws and asks for the label's layout again.
    assertEquals(List(exprs.size) { if (it % 2 == 0) 1L else 0L }, exprs, run.summary())
    assertEquals(setOf(5L), run.counterValues(RcFrameStats.OPS_EXECUTED).toSet())
    assertEquals(setOf(2L), run.counterValues(RcFrameStats.DRAW_COMMANDS).toSet())
    assertEquals(setOf(1L), measures.toSet())
    // The label never changes: laid out once, and every later frame reuses the layout.
    assertEquals(1L, misses.first())
    assertEquals(setOf(0L), misses.drop(1).toSet(), "misses per frame: $misses")
  }

  /** Two players in one scene each report their own work, never the other's or the sum. */
  @Test
  fun playersSharingASceneCountTheirOwnWork() {
    val run =
      RcIdleHarness.run(
        RcIdleFixtures.secondsFace,
        durationMillis = 5_000,
        height = 20,
        alongside = RcIdleFixtures.labelledSecondsFace,
      )
    val ops = run.counterValues(RcFrameStats.OPS_EXECUTED)

    assertEquals(setOf(2L, 5L), ops.toSet(), "ops per sample: $ops")
    assertEquals(ops.count { it == 2L }, ops.count { it == 5L }, "ops per sample: $ops")
  }

  @Test
  fun aComplicationUpdateIsOneNamedValueWrite() {
    val name = RcIdleFixtures.COMPLICATION_NAME
    val run =
      RcIdleHarness.run(
        RcIdleFixtures.complicationFace,
        durationMillis = 5_000,
        initialValues = mapOf(name to RcNamedValue.FloatValue(10f)),
        steps = listOf(RcIdleHarness.Step(2_000) { it[name] = RcNamedValue.FloatValue(40f) }),
      )
    val writes =
      run.counters.filter { it.name == RcFrameStats.NAMED_VALUE_WRITES && it.timeNanos >= 2e9 }

    assertEquals(listOf(1L), writes.map { it.value }, run.summary())
  }

  private companion object {
    val COUNTERS =
      listOf(
        RcFrameStats.OPS_EXECUTED,
        RcFrameStats.EXPRS_EVALUATED,
        RcFrameStats.DRAW_COMMANDS,
        RcFrameStats.TEXT_MEASURES,
        RcFrameStats.TEXT_MEASURE_MISSES,
        RcFrameStats.BITMAP_UPLOADS,
        RcFrameStats.OFFSCREEN_ALLOCS,
        RcFrameStats.NAMED_VALUE_WRITES,
      )
  }
}
