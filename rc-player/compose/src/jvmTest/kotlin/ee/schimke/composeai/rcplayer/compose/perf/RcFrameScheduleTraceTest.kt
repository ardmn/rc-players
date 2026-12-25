package ee.schimke.composeai.rcplayer.compose.perf

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.compose.RcFrameScheduleTrace
import ee.schimke.composeai.rcplayer.trace.RcTrace
import ee.schimke.composeai.rcplayer.trace.RcTraceRecorder
import kotlin.test.assertEquals

val RcFrameScheduleTraceTest by testSuite {
  /** Two loops waiting at once: the counter is the earlier deadline, whichever was set last. */
  test("the next wake is the earliest outstanding deadline") {
    traced { recorder ->
      val trace = RcFrameScheduleTrace()
      trace.nextWake(RcFrameScheduleTrace.CLOCK_TICK, 2_000L)
      trace.nextWake(RcFrameScheduleTrace.WAKE_INTERVAL, 5_000L)
      trace.nextWake(RcFrameScheduleTrace.CLOCK_TICK, Long.MAX_VALUE)
      trace.nextWake(RcFrameScheduleTrace.WAKE_INTERVAL, Long.MAX_VALUE)
      assertEquals(
        listOf(2_000L, 5_000L, Long.MAX_VALUE),
        recorder
          .counterSamples()
          .filter { it.name == RcFrameScheduleTrace.NEXT_WAKE }
          .map { it.value },
      )
    }
  }

  /** Seen before the lookahead pass, applied after it: one event, stamped when it was seen. */
  test("a named value is stamped when first seen") {
    traced { recorder ->
      val trace = RcFrameScheduleTrace()
      trace.namedValueObserved()
      trace.namedValueObserved()
      trace.namedValueApplied()
      // Applied with nothing observed first (the direct path): the event comes with the wake.
      trace.namedValueApplied()
      val names = recorder.instants().map { it.name }
      assertEquals(
        listOf(
          RcFrameScheduleTrace.NAMED_VALUE_EVENT,
          "rc:wake/namedValue",
          RcFrameScheduleTrace.NAMED_VALUE_EVENT,
          "rc:wake/namedValue",
        ),
        names,
      )
    }
  }

  /** A change reverted before it was applied leaves the next one its own event. */
  test("an abandoned named value does not swallow the next") {
    traced { recorder ->
      val trace = RcFrameScheduleTrace()
      trace.namedValueObserved()
      trace.namedValueAbandoned()
      trace.namedValueObserved()
      trace.namedValueApplied()
      assertEquals(
        listOf(
          RcFrameScheduleTrace.NAMED_VALUE_EVENT,
          RcFrameScheduleTrace.NAMED_VALUE_EVENT,
          "rc:wake/namedValue",
        ),
        recorder.instants().map { it.name },
      )
    }
  }
}

private fun traced(block: (RcTraceRecorder) -> Unit) {
  val recorder = RcTraceRecorder(clock = { 0L })
  val previous = RcTrace.recorder
  RcTrace.recorder = recorder
  try {
    block(recorder)
  } finally {
    RcTrace.recorder = previous
  }
}
