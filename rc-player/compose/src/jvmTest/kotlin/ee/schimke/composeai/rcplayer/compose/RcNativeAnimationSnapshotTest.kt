package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.runtime.RcTimeSnapshot
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import java.io.File
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.seconds

class RcNativeAnimationSnapshotTest {
  @Test
  fun clockDrivenProgressProducesDifferentNativeFrames() {
    // The indicator sweeps on `CONTINUOUS_SEC`, the wall clock; on the system clock two frames in
    // the same millisecond are identical, so the clock here follows the frame time.
    val clock = FrameLockedWallClock()
    val session = progressSession(clock)

    fun frameAt(frameSeconds: Float): RcNativeDocumentSnapshot {
      clock.moveTo(frameSeconds)
      return session.snapshot(timeSeconds = frameSeconds)
    }

    val first = frameAt(FIRST_FRAME_SECONDS)
    val second = frameAt(SECOND_FRAME_SECONDS)
    val firstCommands = first.root.flatten().flatMap { it.commands }
    val secondCommands = second.root.flatten().flatMap { it.commands }
    val canvas = first.root.flatten().single { it.kind == RcNativeNodeSnapshot.CANVAS }
    assertEquals(72f, canvas.widthValue)
    assertEquals(72f, canvas.heightValue)
    assertTrue(canvas.commands.filter { it.kind == RcNativeDrawCommand.ARC }.all { it.third > 60f })
    assertTrue(first.needsContinuousFrames)
    assertTrue(
      firstCommands.isNotEmpty(),
      "native frame is empty; diagnostics=${first.diagnostics}",
    )
    assertTrue(
      firstCommands
        .flatMap { listOf(it.first, it.second, it.third, it.fourth, it.fifth, it.sixth) }
        .all(Float::isFinite),
      "component geometry must settle before animated draw commands are exported",
    )
    assertNotEquals(
      firstCommands.map { listOf(it.first, it.second, it.third, it.fourth, it.fifth, it.sixth) },
      secondCommands.map { listOf(it.first, it.second, it.third, it.fourth, it.fifth, it.sixth) },
      "clock-driven native frames must evolve",
    )
  }

  @Test
  fun aSessionReadsItsClockOnEveryFrame() {
    val clock = FrameLockedWallClock()
    val session = progressSession(clock)
    val readsAfterLoad = clock.readCount

    session.snapshot(timeSeconds = FIRST_FRAME_SECONDS)
    val readsAfterFirstFrame = clock.readCount
    session.snapshot(timeSeconds = SECOND_FRAME_SECONDS)

    assertTrue(readsAfterFirstFrame > readsAfterLoad, "the first frame must read the clock")
    assertTrue(clock.readCount > readsAfterFirstFrame, "the second frame must read the clock")
  }

  private fun progressSession(clock: RcTimeSource): RcNativeSnapshotSession =
    RcNativeSnapshotSession(bytes = File(PROGRESS_FIXTURE).readBytes(), timeSource = clock)

  private fun RcNativeNodeSnapshot.flatten(): List<RcNativeNodeSnapshot> =
    listOf(this) + children.flatMap { it.flatten() }

  /** A wall clock that stands where [moveTo] last put it, so it moves only with the frame time. */
  private class FrameLockedWallClock : RcTimeSource {
    private var nowMillis = START_EPOCH_MILLIS

    /** How often the session asked for the time, to prove it reads this clock. */
    var readCount = 0
      private set

    /** Sets the clock to the instant of the frame at [frameSeconds]. */
    fun moveTo(frameSeconds: Float) {
      nowMillis = START_EPOCH_MILLIS + frameSeconds.toDouble().seconds.inWholeMilliseconds
    }

    override fun currentTimeMillis(): Long = nowMillis.also { readCount++ }

    override fun snapshot(epochMillis: Long): RcTimeSnapshot =
      RcTimeSource.System.snapshot(epochMillis)
  }

  private companion object {
    const val PROGRESS_FIXTURE =
      "src/jvmTest/resources/rc-fixtures/IndeterminateCircularProgress-400x400.rc"

    /**
     * 45 s past a whole minute in every zone (offsets are whole minutes): frames within 15 s of it
     * cross neither a minute nor the hour wrap of `CONTINUOUS_SEC`.
     */
    val START_EPOCH_MILLIS = Instant.parse("2026-08-19T16:30:45Z").toEpochMilli()

    // Two frames half a second apart.
    const val FIRST_FRAME_SECONDS = 0.25f
    const val SECOND_FRAME_SECONDS = 0.75f
  }
}
