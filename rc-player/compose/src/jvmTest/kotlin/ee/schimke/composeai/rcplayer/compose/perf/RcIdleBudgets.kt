package ee.schimke.composeai.rcplayer.compose.perf

import ee.schimke.composeai.rcplayer.trace.RcFrameReason
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds

/**
 * The idle budget of each P0 fixture (`docs/design/RC_IDLE_BENCHMARKS.md` §4 and §6), in the budget
 * DSL. `RcPerfBudgetTest` plays every one; a scheduling change that breaks one fails `check` with
 * each violation listed.
 */
internal object RcIdleBudgets {
  val static =
    rcPerfBudget("static", RcIdleFixtures.staticFace) {
      scenario("interactive", duration = 60.seconds) {
        quiet { after(100.milliseconds) }
        wastedFrames { max(0) }
      }
    }

  fun digitalSeconds(inLayout: Boolean) =
    rcPerfBudget(
      if (inLayout) "digital-seconds-layout" else "digital-seconds",
      RcIdleFixtures.secondOfMinuteBar(inLayout),
    ) {
      scenario("interactive", duration = 30.seconds) {
        frames { exactly(1).perSecond().aligned(within = 20.milliseconds) }
        wakeReasons { only(RcFrameReason.SECOND_TICK) }
        quiet { betweenTicks() }
        nextWakeHonoured()
        wastedFrames { max(0) }
        // A tick moves the bar's end by one column; only the wrap from second 59 to 0 redraws it
        // all.
        damageArea { p95(1.0 / 60) }
      }
    }

  val digitalMinutes =
    rcPerfBudget("digital-minutes", RcIdleFixtures.minuteOfHourBar) {
      scenario("interactive", duration = 185.seconds) {
        frames { exactly(1).perMinute().aligned(within = 20.milliseconds) }
        wakeReasons { only(RcFrameReason.MINUTE_TICK) }
        quiet { betweenTicks(period = 1.minutes) }
        nextWakeHonoured()
        wastedFrames { max(0) }
      }
      scenario("ambient", start = "12:00:30", duration = 5.minutes) {
        frames { atMost(1).perMinute().aligned() }
        quiet { betweenTicks(period = 1.minutes) }
        wakeReasons { none(RcFrameReason.CONTINUOUS, RcFrameReason.FLOAT_ANIMATION) }
        wastedFrames { max(0) }
      }
    }

  val continuous =
    rcPerfBudget("continuous-sweep", RcIdleFixtures.sweepingBar) {
      scenario("interactive", duration = 3.seconds) {
        // 1000 / 16: 62 or 63 vsyncs fall in each second.
        frames { between(62, 63).perSecond() }
        wakeReasons { only(RcFrameReason.CONTINUOUS) }
        wastedFrames { max(0) }
      }
    }

  val complication =
    rcPerfBudget("complication-update", RcIdleFixtures.complicationFace) {
      scenario("value lands", duration = 10.seconds) {
        initialValue(RcIdleFixtures.COMPLICATION_NAME, 10f)
        setNamedValue(RcIdleFixtures.COMPLICATION_NAME, 40f, at = 2.seconds)
        quiet { between(100.milliseconds, 2.seconds) }
        afterEvent {
          settlesWithin(RcIdleHarness.VSYNC_MILLIS.milliseconds)
          framesAtMost(1)
        }
        quiet { after(2_100.milliseconds) }
        wakeReasons { only(RcFrameReason.NAMED_VALUE) }
        wastedFrames { max(0) }
      }
    }

  val wakeIn =
    rcPerfBudget("wake-in", RcIdleFixtures.wakeInFace) {
      scenario("interactive", duration = 9.seconds) {
        frames { exactly(1).every(2.seconds) }
        wakeReasons { only(RcFrameReason.WAKE_INTERVAL) }
        nextWakeHonoured()
        // The face asks to be woken but draws the same thing every time: a document that wastes
        // its wakes, which the pixels show and the cadence alone cannot.
        wastedFrames { exactly(4) }
      }
    }

  val impulse =
    rcPerfBudget("impulse", RcIdleFixtures.impulseFace) {
      scenario("one second", duration = 3.seconds) {
        wakeReasons { only(RcFrameReason.NEXT_FRAME) }
        quiet { after(1_200.milliseconds) }
      }
    }

  val all: List<RcPerfBudget> =
    listOf(
      static,
      digitalSeconds(inLayout = false),
      digitalSeconds(inLayout = true),
      digitalMinutes,
      continuous,
      complication,
      wakeIn,
      impulse,
    )
}
