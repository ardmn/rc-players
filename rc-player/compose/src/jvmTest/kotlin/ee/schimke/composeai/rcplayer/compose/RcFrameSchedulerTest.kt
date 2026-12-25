package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.mutableLongStateOf
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TestTimeSource

/** The parts of [RcFrameScheduler] that need no player: its clock and its requests. */
class RcFrameSchedulerTest {
  private val time = TestTimeSource()
  private val requests = RcFrameRequests(time)

  @Test
  fun onlyAnEarlierDeadlineReplacesAPendingWake() {
    requests.wakeIn(2f)
    val pending = assertNotNull(requests.wakes.value)
    assertEquals((-2).seconds, pending.deadline.elapsedNow())

    requests.wakeIn(3f)
    assertSame(pending, requests.wakes.value)

    requests.wakeIn(0.5f)
    assertEquals((-500).milliseconds, requests.wakes.value?.deadline?.elapsedNow())
  }

  @Test
  fun aWakeThatIsNoTimeIsIgnoredAndANegativeOneIsNow() {
    requests.wakeIn(Float.NaN)
    assertNull(requests.wakes.value)

    requests.wakeIn(-1f)
    assertEquals(0.seconds, requests.wakes.value?.deadline?.elapsedNow())
  }

  @Test
  fun aResumedClockDoesNotCountTheTimeItSatIdle() {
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
