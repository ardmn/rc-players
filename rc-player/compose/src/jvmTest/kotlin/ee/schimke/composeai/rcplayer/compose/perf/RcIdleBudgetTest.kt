package ee.schimke.composeai.rcplayer.compose.perf

import ee.schimke.composeai.rcplayer.compose.RcFrameScheduleTrace
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.trace.RcFrameReason
import ee.schimke.composeai.rcplayer.trace.RcFrameStats
import ee.schimke.composeai.rcplayer.trace.RcTrace
import ee.schimke.composeai.rcplayer.trace.RcTraceCategory
import ee.schimke.composeai.rcplayer.trace.rcTrace
import java.io.File
import java.lang.management.ManagementFactory
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * P0 idle budgets (`docs/design/RC_IDLE_BENCHMARKS.md` §4), checked exactly on virtual time.
 *
 * Where the player already meets the budget, the test asserts the budget. Where it does not yet,
 * the test pins today's **baseline** and says what the target is: a fix that improves it fails the
 * test on purpose, and the fix updates the number — so every change to idle behaviour shows up as a
 * reviewed diff, in the direction it moved.
 *
 * Each run also writes its timeline to `build/rc-idle/<name>.json` (Chrome trace format), which
 * `ui.perfetto.dev` opens.
 */
class RcIdleBudgetTest {
  @Test
  fun aStaticFaceIsQuietAfterItsFirstFrame() {
    val run =
      record("static", RcIdleHarness.run(RcIdleFixtures.staticFace, durationMillis = 60_000))

    assertEquals(RcFrameReason.FIRST, run.frames.first().reason)
    assertEquals(0, run.framesIn(100, 60_000).size, run.summary(100))
    assertEquals(0, run.wakesIn(100, 60_000).size, run.summary(100))
  }

  @Test
  fun aSecondsFaceWakesOncePerSecondOnTheBoundary() {
    val run =
      record("seconds", RcIdleHarness.run(RcIdleFixtures.secondsFace, durationMillis = 30_000))
    val boundaries = run.boundaries(1_000).drop(1)

    for (boundary in boundaries.dropLast(1)) {
      val wakes = run.wakesIn(boundary, boundary + 1_000)
      assertEquals(
        listOf("rc:wake/secondTick"),
        wakes.map { it.name },
        "one tick in the second from $boundary: ${run.summary(boundary, boundary + 1_000)}",
      )
    }
    // Every frame draws the second it shows, within 20 ms of that second starting.
    for (frame in run.framesIn(boundaries.first(), run.durationMillis)) {
      assertTrue(
        frame.epochMillis % 1_000 < 20,
        "frame ${frame.frameId} drew at ${frame.epochMillis}",
      )
      assertEquals(RcFrameReason.SECOND_TICK, frame.reason)
    }
    // One frame per tick: the tick's invalidation lands in the frame the tick asked for.
    assertEquals(
      1.0,
      run.framesIn(boundaries.first(), boundaries.last()).size / (boundaries.size - 1.0),
      run.summary(boundaries.first(), boundaries.last()),
    )
  }

  /**
   * The single frame a tick draws shows that tick's second: the bar is as wide as the second, in
   * the canvas face (which reads the clock in draw) and in a layout tree (which reads it in
   * composition).
   */
  @Test
  fun eachTickDrawsItsOwnSecondInOneFrame() {
    for ((name, inLayout) in listOf("canvas" to false, "layout" to true)) {
      val run =
        RcIdleHarness.run(RcIdleFixtures.secondOfMinuteBar(inLayout), durationMillis = 10_000)
      val first = run.boundaries(1_000).first()
      val ticks = run.renders.indices.filter { run.renders[it] >= first }

      assertEquals(
        run.boundaries(1_000).size,
        ticks.size,
        "$name: one render per tick: ${run.summary()}",
      )
      for (index in ticks) {
        val second = (run.startEpochMillis + run.renders[index]) / 1_000 % 60
        assertEquals(
          second.toInt(),
          run.barWidths[index],
          "$name: render at ${run.renders[index]} ms shows second $second",
        )
      }
    }
  }

  /**
   * A face that asks to be woken ([RcWakeIn]) draws once per wake, on the interval it asked for:
   * the wake's invalidation lands in the frame the wake asked for, and re-arming the next wake from
   * that draw recomposes nothing.
   */
  @Test
  fun aWakeInFaceDrawsOncePerWakeOnItsInterval() {
    val run = record("wakeIn", RcIdleHarness.run(RcIdleFixtures.wakeInFace, durationMillis = 9_000))
    val wakes = run.wakesIn(100, run.durationMillis)

    assertEquals(4, wakes.size, run.summary(0))
    assertEquals(
      listOf(RcFrameReason.FIRST),
      run.framesIn(0, 100).map { it.reason },
      run.summary(0),
    )
    val frames = run.framesIn(100, run.durationMillis)
    assertEquals(
      listOf(2_000L, 4_000L, 6_000L, 8_000L),
      frames.map { it.epochMillis - run.startEpochMillis },
      run.summary(0),
    )
    assertTrue(frames.all { it.reason == RcFrameReason.WAKE_INTERVAL }, run.summary(0))
  }

  /**
   * A draw that asks for the next frame ([RcImpulseProcess]) gets exactly that frame: one per vsync
   * while the impulse runs, the first on the vsync after the first draw, then quiet.
   */
  @Test
  fun anImpulseDrawsEachRequestedFrameOnce() {
    val run =
      record("impulse", RcIdleHarness.run(RcIdleFixtures.impulseFace, durationMillis = 3_000))
    val frames = run.framesIn(0, run.durationMillis)
    val times = frames.map { it.epochMillis - run.startEpochMillis }

    assertEquals(RcFrameReason.FIRST, frames.first().reason)
    assertEquals(RcIdleHarness.VSYNC_MILLIS, times[1], run.summary(0))
    assertEquals(times.size, times.toSet().size, "one frame per vsync: $times")
    assertTrue(frames.drop(1).all { it.reason == RcFrameReason.NEXT_FRAME }, run.summary(0))
    assertEquals(0, run.framesIn(1_200, run.durationMillis).size, run.summary(1_200))
  }

  /**
   * A face that reads only minutes and hours (HH:MM, the ambient shape) wakes once a minute, on the
   * minute, and draws that minute in one frame.
   */
  @Test
  fun aMinutesFaceTicksOnceAMinuteOnTheBoundary() {
    val run =
      record("minutes", RcIdleHarness.run(RcIdleFixtures.minutesFace, durationMillis = 185_000))
    val minutes = run.boundaries(60_000)

    for (minute in minutes.dropLast(1)) {
      val window = run.summary(minute, minute + 60_000)
      assertEquals(
        listOf("rc:wake/minuteTick"),
        run.wakesIn(minute, minute + 60_000).map { it.name },
        window,
      )
      val frames = run.framesIn(minute, minute + 60_000)
      assertEquals(1, frames.size, window)
      assertEquals(RcFrameReason.MINUTE_TICK, frames.single().reason)
      assertTrue(frames.single().epochMillis % 60_000 < 20, window)
    }
    // Nothing between the first frame and the first minute: no per-second ticks on the way.
    assertEquals(0, run.wakesIn(100, minutes.first()).size, run.summary(0, minutes.first()))
    assertEquals(listOf(0L, 1L), run.counterValues(RcFrameScheduleTrace.CLOCK_READS))
  }

  /** A face that shows a date and no time ticks once a minute too, to catch midnight. */
  @Test
  fun aDateFaceTicksOnceAMinute() {
    val run = RcIdleHarness.run(RcIdleFixtures.dateFace, durationMillis = 125_000)
    val minute = run.boundaries(60_000).first()

    assertEquals(
      listOf("rc:wake/minuteTick"),
      run.wakesIn(minute, minute + 60_000).map { it.name },
      run.summary(minute, minute + 60_000),
    )
  }

  /** A face showing seconds and minutes ticks every second: the faster read wins. */
  @Test
  fun aFaceReadingSecondsAndMinutesTicksEverySecond() {
    val run = RcIdleHarness.run(RcIdleFixtures.secondsAndMinutesFace, durationMillis = 5_000)
    val second = run.boundaries(1_000).first()

    assertEquals(4, run.wakesIn(second, second + 4_000).size, run.summary(second, second + 4_000))
    assertTrue(run.wakesIn(0, run.durationMillis).all { it.name == "rc:wake/secondTick" })
  }

  @Test
  fun aContinuousFaceDrawsEveryVsync() {
    val run =
      record("continuous", RcIdleHarness.run(RcIdleFixtures.continuousFace, durationMillis = 3_000))
    val window = run.framesIn(1_000, 3_000)

    val vsyncs =
      (0L..run.durationMillis step RcIdleHarness.VSYNC_MILLIS).count { it in 1_000 until 3_000 }
    assertEquals(vsyncs, window.size, run.summary(1_000, 3_000))
    assertTrue(window.all { it.reason == RcFrameReason.CONTINUOUS }, run.summary(1_000, 3_000))
    assertEquals(listOf(0L, 3L), run.counterValues(RcFrameScheduleTrace.CLOCK_READS))
  }

  @Test
  fun aComplicationUpdateDrawsOnceAndGoesQuiet() {
    val name = RcIdleFixtures.COMPLICATION_NAME
    val run =
      record(
        "complication",
        RcIdleHarness.run(
          RcIdleFixtures.complicationFace,
          durationMillis = 10_000,
          initialValues = mapOf(name to RcNamedValue.FloatValue(10f)),
          steps = listOf(RcIdleHarness.Step(2_000) { it[name] = RcNamedValue.FloatValue(40f) }),
        ),
      )

    val event = run.instants.single { it.name == RcFrameScheduleTrace.NAMED_VALUE_EVENT }
    val eventMillis = event.startNanos / 1_000_000
    assertEquals(2_000, eventMillis)
    val after = run.framesIn(eventMillis, run.durationMillis)
    assertEquals(listOf(RcFrameReason.NAMED_VALUE), after.map { it.reason }, run.summary(0))
    // Settled within one vsync of the value landing, and quiet for the rest of the run.
    assertTrue(run.frameMillis(after.last()) - eventMillis <= RcIdleHarness.VSYNC_MILLIS)
    assertEquals(0, run.framesIn(eventMillis + 100, run.durationMillis).size, run.summary(0))
    assertEquals(
      0,
      run.framesIn(100, eventMillis).size,
      "quiet before the update: ${run.summary(0)}",
    )
  }

  @Test
  fun noScheduledWakeComesBeforeTheWakeThePlayerDeclared() {
    val run = RcIdleHarness.run(RcIdleFixtures.secondsFace, durationMillis = 10_000)
    val declared = run.counters.filter { it.name == RcFrameScheduleTrace.NEXT_WAKE }
    val ticks = run.instants.filter { it.name == "rc:wake/secondTick" }
    assertTrue(ticks.size >= 9, run.summary())
    for (tick in ticks) {
      val promise = declared.last { it.timeNanos < tick.startNanos }
      val wokeAt = run.startEpochMillis + tick.startNanos / 1_000_000
      assertTrue(wokeAt >= promise.value, "woke at $wokeAt before the declared ${promise.value}")
    }
  }

  @Test
  fun theDisabledPathAllocatesNothing() {
    // RC_IDLE_BENCHMARKS.md §2.5: with nothing listening, the instrumentation costs a gate check
    // and
    // allocates nothing — the cost every player user pays.
    RcTrace.recorder = null
    val trace = RcFrameScheduleTrace()
    fun exercise(times: Int) {
      repeat(times) { i ->
        trace.wake(RcFrameReason.SECOND_TICK)
        trace.cause(RcFrameReason.SECOND_TICK)
        trace.namedValueObserved()
        trace.namedValueApplied()
        trace.frame(i.toLong())
        trace.clockReads(i and 1)
        trace.nextWake(RcFrameScheduleTrace.CLOCK_TICK, i.toLong())
        RcTrace.counter(RcTraceCategory.FRAME, "rc:opsExecuted", i.toLong())
        // The counting sites: a static read and a branch never taken, around the root's draw.
        RcFrameStats.counting(trace.workStats()) {
          val stats = RcFrameStats.current
          if (stats != null) stats.opsExecuted++
        }
        trace.endFrame()
        rcTrace(RcTraceCategory.FRAME, "rc:drawRoot") { i }
      }
    }
    val threads = ManagementFactory.getThreadMXBean() as com.sun.management.ThreadMXBean
    val id = @Suppress("DEPRECATION") Thread.currentThread().id
    fun allocatedBy(times: Int): Long {
      val before = threads.getThreadAllocatedBytes(id)
      exercise(times)
      return threads.getThreadAllocatedBytes(id) - before
    }
    allocatedBy(200_000) // warm up, so the measured passes run compiled code
    // The counter read itself costs a few hundred bytes, whatever is measured; what must hold is
    // that nothing scales with the frames: ten times the frames, no more bytes than that overhead.
    val small = allocatedBy(10_000)
    val large = allocatedBy(100_000)
    assertTrue(large < 1_024, "100k disabled frames allocated $large bytes")
    assertTrue(large - small < 1_024, "allocation grew with frames: $small -> $large bytes")
  }

  private fun record(name: String, run: RcIdleRun): RcIdleRun {
    File("build/rc-idle").apply { mkdirs() }.resolve("$name.json").writeText(run.chromeTrace)
    println("rc-idle $name: ${run.summary()}")
    return run
  }
}
