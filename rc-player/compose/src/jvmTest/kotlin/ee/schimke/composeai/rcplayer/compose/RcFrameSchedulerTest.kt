package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.mutableLongStateOf
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TestTimeSource

/** The parts of [RcFrameScheduler] that need no player: its clock and its requests. */
val RcFrameSchedulerTest by testSuite {
  testFixture {
    object {
      val time = TestTimeSource()

      val requests = RcFrameRequests(time)
    }
  } asContextForEach
    {
      test("only an earlier deadline replaces a pending wake") {
        requests.wakeIn(2f)
        val pending = assertNotNull(requests.wakes.value)
        assertEquals((-2).seconds, pending.deadline.elapsedNow())

        requests.wakeIn(3f)
        assertSame(pending, requests.wakes.value)

        requests.wakeIn(0.5f)
        assertEquals((-500).milliseconds, requests.wakes.value?.deadline?.elapsedNow())
      }

      test("a wake that is no time is ignored and a negative one is now") {
        requests.wakeIn(Float.NaN)
        assertNull(requests.wakes.value)

        requests.wakeIn(-1f)
        assertEquals(0.seconds, requests.wakes.value?.deadline?.elapsedNow())
      }

      test("a resumed clock does not count the time it sat idle") {
        val frame = mutableLongStateOf(0L)
        var now = 1_000L
        val clock =
          RcFrameClock(frame, RcFrameScheduleTrace()) {
            object : RcTimeSource by RcTimeSource.System {
              override fun currentTimeMillis(): Long = now
            }
          }
        // Before any frame there is nothing to resume from.
        clock.resumeAt(5L)
        clock.record(100L)
        assertEquals(0L, frame.longValue)
        clock.record(130L)
        assertEquals(30L, frame.longValue)

        now = 9_000L
        clock.resumeAt(5_000L)
        clock.record(5_000L)
        assertEquals(30L, frame.longValue)
        assertEquals(9_000L, clock.epochMillis)
        clock.record(5_016L)
        assertEquals(46L, frame.longValue)
      }
    }
}
