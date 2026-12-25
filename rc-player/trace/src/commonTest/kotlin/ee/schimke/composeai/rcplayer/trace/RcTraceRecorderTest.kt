package ee.schimke.composeai.rcplayer.trace

import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.aroundEachTest
import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

val RcTraceRecorderTest by
  testSuite(
    testConfig =
      TestConfig.aroundEachTest { action ->
        try {
          action()
        } finally {
          RcTrace.recorder = null
        }
      },
  ) {
    test("no recorder and no platform tracer opens no span") {
      // The disabled path is the one that runs in production, so it is the one worth pinning: it
      // must
      // allocate nothing and hand back nothing to close.
      assertNull(RcTrace.begin(RcTraceCategory.DOCUMENT, "decode"))
      RcTrace.end(null)
    }

    test("recorder collects spans per name") {
      val recorder = RcTraceRecorder()
      RcTrace.recorder = recorder

      repeat(3) { rcTrace(RcTraceCategory.FRAME, "draw") {} }
      rcTrace(RcTraceCategory.DOCUMENT, "decode") {}

      val summary = recorder.summary().associateBy { it.name }
      assertEquals(3, summary.getValue("draw").count)
      assertEquals(RcTraceCategory.FRAME, summary.getValue("draw").category)
      assertEquals(1, summary.getValue("decode").count)
      assertEquals(4, recorder.events().size)
    }

    test("span is closed when the block throws") {
      val recorder = RcTraceRecorder()
      RcTrace.recorder = recorder

      runCatching { rcTrace(RcTraceCategory.INPUT, "click") { error("boom") } }

      assertEquals(1, recorder.summary().single().count)
    }

    test("summary is ordered by total time descending") {
      val recorder = RcTraceRecorder()
      // Feed the recorder directly so the ordering assertion does not depend on real elapsed
      // time.
      recorder.record(RcTraceCategory.FRAME, "cheap", startNanos = 0, endNanos = 10)
      recorder.record(RcTraceCategory.FRAME, "expensive", startNanos = 0, endNanos = 100)
      recorder.record(RcTraceCategory.FRAME, "cheap", startNanos = 0, endNanos = 10)

      assertEquals(listOf("expensive", "cheap"), recorder.summary().map { it.name })
      val cheap = recorder.summary().last()
      assertEquals(20, cheap.totalNanos)
      assertEquals(10, cheap.meanNanos)
      assertEquals(10, cheap.maxNanos)
    }

    test("percentiles use nearest rank so they are observed durations") {
      val sorted = (1L..100L).toList()
      assertEquals(51L, sorted.percentile(50))
      assertEquals(96L, sorted.percentile(95))
      assertEquals(100L, sorted.percentile(100))
      assertEquals(1L, sorted.percentile(0))
    }

    test("events beyond the cap are counted but not retained") {
      val recorder = RcTraceRecorder(maxEvents = 2)
      repeat(5) { recorder.record(RcTraceCategory.FRAME, "draw", startNanos = 0, endNanos = 5) }

      assertEquals(2, recorder.events().size)
      assertEquals(3, recorder.droppedEvents)
      assertEquals(5, recorder.summary().single().count)
    }

    test("chrome trace json carries every retained span") {
      val recorder = RcTraceRecorder()
      recorder.record(RcTraceCategory.DOCUMENT, "decode", startNanos = 1_000, endNanos = 3_000)
      recorder.recordInstant(RcTraceCategory.INPUT, "click")

      val json = recorder.toChromeTraceJson(processName = "rc-player \"desktop\"")
      assertTrue(json.startsWith("{\"displayTimeUnit\":\"ms\""), json)
      assertTrue(json.contains("\\\"desktop\\\""), json)
      assertTrue(
        json.contains("\"name\":\"decode\",\"cat\":\"rc-player.document\",\"ph\":\"X\""),
        json,
      )
      assertTrue(json.contains("\"ts\":1.0,\"dur\":2.0"), json)
      assertTrue(json.contains("\"name\":\"click\""), json)
    }

    test("reset clears everything") {
      val recorder = RcTraceRecorder(maxEvents = 1)
      repeat(3) { recorder.record(RcTraceCategory.FRAME, "draw", startNanos = 0, endNanos = 1) }
      recorder.recordCounter(RcTraceCategory.DOCUMENT, "operations", 42)
      recorder.reset()

      assertTrue(recorder.events().isEmpty())
      assertTrue(recorder.summary().isEmpty())
      assertTrue(recorder.counters().isEmpty())
      assertEquals(0, recorder.droppedEvents)
    }

    test("counters keep the last sampled value") {
      val recorder = RcTraceRecorder()
      RcTrace.recorder = recorder

      RcTrace.counter(RcTraceCategory.DOCUMENT, "operations", 12)
      RcTrace.counter(RcTraceCategory.DOCUMENT, "operations", 34)

      assertEquals(mapOf("operations" to 34L), recorder.counters())
    }

    test("installed recorder makes spans enabled") {
      RcTrace.recorder = RcTraceRecorder()
      assertTrue(RcTrace.isEnabled(RcTraceCategory.FRAME))
      assertNotNull(RcTrace.begin(RcTraceCategory.FRAME, "draw"))
    }

    test("nothing is recorded without a listener") {
      // With no recorder and no platform tracer, every entry point is a no-op behind the one
      // gate.
      RcTrace.frame(RcFrameReason.SECOND_TICK, epochMillis = 1_000L, frameId = 1L)
      RcTrace.instant(RcTraceCategory.FRAME, RcFrameReason.wakeName(RcFrameReason.SECOND_TICK))
      RcTrace.counter(RcTraceCategory.FRAME, "rc:clockReads", 1L)
      var ran = false
      rcTrace(RcTraceCategory.FRAME, "draw") { ran = true }
      assertTrue(ran, "a disabled span still runs its block")

      val recorder = RcTraceRecorder()
      RcTrace.recorder = recorder
      assertTrue(recorder.frames().isEmpty())
      assertTrue(recorder.instants().isEmpty())
      assertTrue(recorder.counterSamples().isEmpty())
    }

    test("an injected clock stamps every kind of event") {
      var now = 0L
      val recorder = RcTraceRecorder(clock = { now })
      RcTrace.recorder = recorder

      now = 1_000L
      RcTrace.instant(RcTraceCategory.FRAME, "rc:wake/secondTick")
      now = 2_000L
      RcTrace.frame(RcFrameReason.SECOND_TICK, epochMillis = 60_000L, frameId = 7L)
      now = 3_000L
      RcTrace.counter(RcTraceCategory.FRAME, "rc:clockReads", 1L)
      now = 4_000L
      rcTrace(RcTraceCategory.FRAME, "draw") { now = 4_500L }

      assertEquals(1_000L, recorder.instants().single().startNanos)
      assertEquals(
        RcTraceFrame(
          timeNanos = 2_000L,
          reason = "secondTick",
          epochMillis = 60_000L,
          frameId = 7L,
        ),
        recorder.frames().single(),
      )
      assertEquals(3_000L, recorder.counterSamples().single().timeNanos)
      assertEquals(4_000L, recorder.events().single().startNanos)
      assertEquals(500L, recorder.events().single().durationNanos)
    }

    test("counters keep every sample") {
      var now = 0L
      val recorder = RcTraceRecorder(clock = { now })
      RcTrace.recorder = recorder

      RcTrace.counter(RcTraceCategory.FRAME, "rc:nextWakeEpochMillis", 1_000L)
      now = 10L
      RcTrace.counter(RcTraceCategory.FRAME, "rc:nextWakeEpochMillis", 2_000L)

      assertEquals(listOf(1_000L, 2_000L), recorder.counterSamples().map { it.value })
      assertEquals(listOf(0L, 10L), recorder.counterSamples().map { it.timeNanos })
    }

    test("chrome trace carries frames and counters") {
      val recorder = RcTraceRecorder(clock = { 1_000L })
      RcTrace.recorder = recorder
      RcTrace.frame(RcFrameReason.NAMED_VALUE, epochMillis = 5L, frameId = 3L)
      RcTrace.counter(RcTraceCategory.FRAME, "rc:clockReads", 2L)

      val json = recorder.toChromeTraceJson("test")
      assertTrue(
        "\"args\":{\"reason\":\"namedValue\",\"epochMillis\":5,\"frameId\":3}" in json,
        json,
      )
      assertTrue("\"ph\":\"C\"" in json && "\"args\":{\"value\":2}" in json, json)
    }

    test("every reason has a precomputed wake name") {
      listOf(
          RcFrameReason.FIRST,
          RcFrameReason.CONTINUOUS,
          RcFrameReason.FLOAT_ANIMATION,
          RcFrameReason.SECOND_TICK,
          RcFrameReason.WAKE_INTERVAL,
          RcFrameReason.NEXT_FRAME,
          RcFrameReason.NAMED_VALUE,
          RcFrameReason.REPAINT,
          RcFrameReason.EXTERNAL,
        )
        .forEach { assertEquals("rc:wake/$it", RcFrameReason.wakeName(it)) }
    }
  }
