package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.runtime.RcTimeSnapshot
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.seconds

class RcNativeAnimationSnapshotTest {
  @Test
  fun clockDrivenProgressProducesDifferentNativeFrames() {
    val bytes =
      File("src/jvmTest/resources/rc-fixtures/IndeterminateCircularProgress-400x400.rc").readBytes()
    // The indicator sweeps on `CONTINUOUS_SEC`, the wall clock; on the system clock two frames in
    // the same millisecond are identical, so the clock here follows the frame time.
    val clock = FrameClock()
    val session = RcNativeSnapshotSession(bytes, clock)

    val first = session.snapshot(clock.at(FIRST_FRAME_SECONDS))
    val second = session.snapshot(clock.at(SECOND_FRAME_SECONDS))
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

  /** A wall clock that stands at the frame time last passed to [at], like AndroidX's FakeClock. */
  private class FrameClock : RcTimeSource {
    private var nowMillis = EPOCH_MILLIS

    fun at(frameSeconds: Float): Float {
      nowMillis = EPOCH_MILLIS + frameSeconds.toDouble().seconds.inWholeMilliseconds
      return frameSeconds
    }

    override fun currentTimeMillis(): Long = nowMillis

    override fun snapshot(epochMillis: Long): RcTimeSnapshot =
      RcTimeSource.System.snapshot(epochMillis)
  }

  private companion object {
    /** A whole second, so both frames fall within one second of the clock. */
    const val EPOCH_MILLIS = 1_787_157_045_000L

    /** Two frames half a second apart, both inside the clock's first second. */
    const val FIRST_FRAME_SECONDS = 0.25f
    const val SECOND_FRAME_SECONDS = 0.75f
  }
}
