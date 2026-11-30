package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.runtime.RcTimeSnapshot
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import java.io.File
import java.time.Instant
import java.time.ZoneOffset
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

class RcNativeAnimationSnapshotTest {
  @Test
  fun clockDrivenProgressProducesDifferentNativeFrames() {
    val bytes =
      File("src/jvmTest/resources/rc-fixtures/IndeterminateCircularProgress-400x400.rc").readBytes()
    // The indicator sweeps on `CONTINUOUS_SEC`, the wall clock, not on the frame time: with the
    // system clock the two frames are identical whenever both land in the same millisecond. The
    // clock moves with the frame time here, so the frames differ by the half second they claim.
    val clock = ManualClock()
    val session = RcNativeSnapshotSession(bytes, clock)

    clock.nowMillis = EPOCH_MILLIS + 250
    val first = session.snapshot(0.25f)
    clock.nowMillis = EPOCH_MILLIS + 750
    val second = session.snapshot(0.75f)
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

  private fun RcNativeNodeSnapshot.flatten(): List<RcNativeNodeSnapshot> =
    listOf(this) + children.flatMap { it.flatten() }

  /** A wall clock that reads [nowMillis] in UTC, so the frames do not depend on the machine. */
  private class ManualClock : RcTimeSource {
    var nowMillis: Long = EPOCH_MILLIS

    override fun currentTimeMillis(): Long = nowMillis

    override fun snapshot(epochMillis: Long): RcTimeSnapshot {
      val utc = Instant.ofEpochMilli(epochMillis).atZone(ZoneOffset.UTC)
      return RcTimeSnapshot(
        epochMillis = epochMillis,
        year = utc.year,
        month = utc.monthValue,
        dayOfMonth = utc.dayOfMonth,
        dayOfYear = utc.dayOfYear,
        hour = utc.hour,
        minute = utc.minute,
        second = utc.second,
        isoDayOfWeek = utc.dayOfWeek.value,
      )
    }
  }

  private companion object {
    /** 2026-08-19T16:30:45Z, on a whole second so both frames fall within the same second. */
    const val EPOCH_MILLIS = 1_787_157_045_000L
  }
}
