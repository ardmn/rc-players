package ee.schimke.composeai.rcplayer.compose.perf

import ee.schimke.composeai.rcplayer.compose.RcFrameScheduleTrace
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.trace.RcFrameReason
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

/** Plays every fixture budget ([RcIdleBudgets]), and checks the DSL reports what it should. */
class RcPerfBudgetTest {
  @Test fun static() = RcIdleBudgets.static.assertMet()

  @Test fun digitalSeconds() = RcIdleBudgets.digitalSeconds(inLayout = false).assertMet()

  @Test fun digitalSecondsInALayout() = RcIdleBudgets.digitalSeconds(inLayout = true).assertMet()

  @Test fun digitalMinutes() = RcIdleBudgets.digitalMinutes.assertMet()

  @Test fun continuous() = RcIdleBudgets.continuous.assertMet()

  @Test fun complicationUpdate() = RcIdleBudgets.complication.assertMet()

  @Test fun wakeIn() = RcIdleBudgets.wakeIn.assertMet()

  @Test
  fun aShorterIntervalOnlyReplacesAnEarlierRequestIfItExpiresFirst() {
    // The first wake is due at 10 s. At 8.992 s, a 5 s request must keep it, a 0.5 s one advances
    // it.
    for ((seconds, expected) in listOf(5f to 10000L, 0.5f to 9492L)) {
      val run =
        RcIdleHarness.run(
          RcIdleFixtures.dynamicWake,
          durationMillis = 10500,
          steps =
            listOf(
              RcIdleHarness.Step(8992) {
                it[RcIdleFixtures.COMPLICATION_NAME] = RcNamedValue.FloatValue(seconds)
              },
            ),
        )
      val wake = run.wakesIn(9000, 10500).first { it.name == "rc:wake/wakeInterval" }
      assertEquals(expected, wake.startNanos / 1_000_000L, run.summary())
    }
  }

  @Test fun impulse() = RcIdleBudgets.impulse.assertMet()

  /** A budget the run breaks names every rule it broke, not just the first. */
  /**
   * A wake that lands between vsyncs draws on the next one, after the player has cleared its
   * declared deadline: the frame is held to the deadline its wake answered, not the cleared one.
   */
  @Test
  fun aWakeBetweenVsyncsIsHeldToTheDeadlineItAnswered() {
    rcPerfBudget("wake-every-second", RcIdleFixtures.wakeEverySecondFace) {
        scenario("interactive", duration = 5.seconds) { nextWakeHonoured() }
      }
      .assertMet()
  }

  @Test
  fun aBrokenBudgetListsEveryViolation() {
    val violations =
      rcPerfBudget("wrong", RcIdleFixtures.secondOfMinuteBar(inLayout = false)) {
          scenario("too strict", duration = 5.seconds) {
            frames { exactly(1).perMinute() }
            quiet { after(100.milliseconds) }
            wakeReasons { only(RcFrameReason.MINUTE_TICK) }
          }
        }
        .check()
    val messages = violations.map { it.message }

    assertTrue(messages.any { it.startsWith("not quiet in 100..5000ms") }, "$messages")
    assertTrue(messages.any { it.startsWith("wake reasons [secondTick]") }, "$messages")
    // Five seconds hold no whole minute, so the minute cadence has no window to fail.
    assertEquals(2, violations.size, "$messages")
  }

  /** A wake before the deadline the player declared fails `nextWakeHonoured`, frame or not. */
  @Test
  fun aWakeBeforeItsDeclaredDeadlineIsReported() {
    val run = RcIdleHarness.run(RcIdleFixtures.secondOfMinuteBar(false), durationMillis = 3_000)
    // The same run, with every declaration moved 10 ms later than the player made it.
    val late =
      RcIdleRun(
        run.startEpochMillis,
        run.durationMillis,
        run.renders,
        run.barWidths,
        run.damage,
        run.frames,
        run.instants,
        run.counters.map {
          if (it.name == RcFrameScheduleTrace.NEXT_WAKE) {
            it.copy(value = it.value + 10)
          } else it
        },
        run.spans,
        run.chromeTrace,
      )
    val budget =
      RcPerfBudget.ScenarioBuilder(
          "early",
          RcIdleFixtures.secondOfMinuteBar(false),
          3_000,
          run.startEpochMillis,
        )
        .apply { nextWakeHonoured() }
        .build()
    val messages = budget.assertions.flatMap { it(late) }

    assertTrue(messages.any { it.startsWith("rc:wake/secondTick at") }, "$messages")
    assertTrue(messages.any { it.startsWith("secondTick frame at") }, "$messages")
    assertTrue(budget.assertions.flatMap { it(run) }.isEmpty())
  }

  /**
   * Every frame of an impulse that draws nothing new is wasted: the cadence is what the document
   * asked for, and only the pixels say it showed nothing.
   */
  @Test
  fun anImpulseThatDrawsNothingNewWastesEveryFrameAfterTheFirst() {
    val run = RcIdleHarness.run(RcIdleFixtures.impulseFace, durationMillis = 3_000)

    assertEquals(run.renders.drop(1), run.wastedRenders, run.summary())
    assertTrue(run.wastedRenders.size > 50, run.summary())
  }

  /** A face showing its second changes a bar one pixel wide each tick: a sixtieth of the screen. */
  @Test
  fun aSecondsTickDamagesOnlyTheChangedColumn() {
    val run = RcIdleHarness.run(RcIdleFixtures.secondOfMinuteBar(false), durationMillis = 5_000)

    assertEquals(1.0, run.damage.first())
    assertEquals(setOf(1.0 / 60), run.damage.drop(1).toSet(), run.summary())
  }
}
