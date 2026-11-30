package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.geometry.Rect
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** Component bounds animate frame for frame as AndroidX remote-core's `AnimateMeasure` does. */
class RcSizeAnimationParityTest {
  @Test fun aWidthChangeAnimatesOverTheDefaultSpec() = assertMatchesOracle("width-step100")

  @Test fun aHeightChangeAnimates() = assertMatchesOracle("height-step100")

  @Test fun aSiblingMovedByTheChangeAnimatesItsPosition() = assertMatchesOracle("row-shift-step100")

  @Test
  fun aChangeMidAnimationRetargetsFromTheCurrentBoundsAndKeepsTheStartTime() =
    assertMatchesOracle("width-retarget-step100")

  @Test fun aFrozenDocumentClockHoldsAWidthChangeAtItsOrigin() = assertMatchesOracle("width-step0")

  @Test
  fun aFrozenDocumentClockHoldsAHeightChangeAtItsOrigin() = assertMatchesOracle("height-step0")

  @Test
  fun aFrozenDocumentClockHoldsAMovedSiblingAtItsOrigin() = assertMatchesOracle("row-shift-step0")

  @Test
  fun aFrozenDocumentClockHoldsARetargetedChangeAtItsOrigin() =
    assertMatchesOracle("width-retarget-step0")

  @Test
  fun theClockGoingBackMidAnimationSnapsToTheOriginAndReplays() =
    assertMatchesOracle("clock-back-mid-clock")

  @Test
  fun aChangeAfterTheClockWentBackAnimatesOnTheNewClock() =
    assertMatchesOracle("clock-back-after-end-clock")

  @Test
  fun theClockJumpingPastTheEndMidAnimationLandsInOneFrame() =
    assertMatchesOracle("clock-jump-mid-clock")

  @Test fun theClockJumpingWhileIdleChangesNothing() = assertMatchesOracle("clock-jump-idle-clock")

  @Test
  fun aDensityChangeBetweenFramesAnimatesToTheNewSize() =
    assertMatchesOracle("density-between-step100")

  @Test
  fun aDensityChangeMidAnimationRetargetsAndKeepsTheStartTime() =
    assertMatchesOracle("density-mid-step100")

  @Test
  fun aHostRecompositionMidAnimationDoesNotRestartIt() {
    val oracle = RcSizeAnimationOracle.load("width-step100")

    val laidOut = playSizeAnimationOracle(oracle, hostRecompositionFrame = MID_ANIMATION_FRAME)

    assertEquals(emptyList(), sizeAnimationMismatches(oracle.expectedBounds, laidOut))
  }

  @Test
  fun withoutAHostClockAChangeAnimatesOnTheFrameClock() =
    // The scene's frames are the oracle's 100 ms apart, so the frame clock reads its clock.
    assertMatchesOracle("width-step100", hostClock = RcOracleHostClock.None)

  @Test
  fun theDurationScaleStretchesAChangeOnTheFrameClock() =
    // Twice as slow, on frames twice as far apart: the oracle's bounds on every frame.
    assertMatchesOracle(
      "width-step100",
      hostClock = RcOracleHostClock.None,
      frameIntervalMillis = RC_ORACLE_FRAME_INTERVAL_MILLIS * SLOWED_DURATION_SCALE.toLong(),
      coroutineContext = motionDurationScale(SLOWED_DURATION_SCALE),
    )

  @Test
  fun theDurationScaleLeavesAHostClockAlone() =
    assertMatchesOracle(
      "width-step100",
      coroutineContext = motionDurationScale(SLOWED_DURATION_SCALE),
    )

  @Test
  fun aDurationScaleOfZeroLandsEveryChangeAsAndroidXWithAnimationsOff() {
    val animationsOff = RcSizeAnimationOracle.load("width-step100-contextAnimOff")

    val laidOut =
      playSizeAnimationOracle(
        RcSizeAnimationOracle.load("width-step100"),
        hostClock = RcOracleHostClock.None,
        coroutineContext = motionDurationScale(0f),
      )

    assertEquals(emptyList(), sizeAnimationMismatches(animationsOff.expectedBounds, laidOut))
  }

  @Test
  fun aHostClockThatIsNotANumberHoldsAChangeUntilItIsOne() {
    val oracle = RcSizeAnimationOracle.load("row-shift-step100")

    val laidOut =
      playSizeAnimationOracle(
        oracle,
        hostClock = { frame, clockMillis ->
          if (frame < NUMERIC_CLOCK_FRAME) Double.NaN else clockMillis.toDouble()
        },
      )

    // The move starts on the first frame with a time, so it runs that many frames late.
    val framesLate = NUMERIC_CLOCK_FRAME - ROW_SHIFT_MOVE_START_FRAME
    val late = oracle.delayedFrom(frame = 1, frames = framesLate)
    assertEquals(emptyList(), sizeAnimationMismatches(late, laidOut))
  }

  @Test
  fun theLargestHostClockHoldsAChangeAsAnyFrozenClockDoes() {
    val frozenClock = RcSizeAnimationOracle.load("width-step0")

    val laidOut =
      playSizeAnimationOracle(frozenClock, hostClock = { _, _ -> LARGEST_HOST_CLOCK_MILLIS })

    assertEquals(emptyList(), sizeAnimationMismatches(frozenClock.expectedBounds, laidOut))
  }

  @Test
  fun theLargestHostClockMidAnimationLandsInOneFrame() {
    val oracle = RcSizeAnimationOracle.load("clock-jump-mid-clock")

    val laidOut =
      playSizeAnimationOracle(
        oracle,
        hostClock = { frame, clockMillis ->
          if (frame < CLOCK_JUMP_FRAME) clockMillis.toDouble() else LARGEST_HOST_CLOCK_MILLIS
        },
      )

    assertEquals(emptyList(), sizeAnimationMismatches(oracle.expectedBounds, laidOut))
  }

  @Test
  fun aHostClockRemovedMidAnimationCarriesTheMoveOnOnFrames() {
    val oracle = RcSizeAnimationOracle.load("row-shift-step100")

    val laidOut =
      playSizeAnimationOracle(
        oracle,
        hostClock = { frame, clockMillis ->
          if (frame < CLOCK_SWAP_FRAME) clockMillis + HOST_CLOCK_LEAD_MILLIS else null
        },
      )

    // The clock is read once more on the frame it goes, at the time the host last set: that frame
    // holds, and frames carry the move on from there.
    assertEquals(
      emptyList(),
      sizeAnimationMismatches(oracle.delayedFrom(frame = CLOCK_SWAP_FRAME, frames = 1), laidOut),
    )
  }

  @Test
  fun aHostClockProvidedMidAnimationCarriesTheMoveOnOnIt() =
    assertMatchesOracle(
      "row-shift-step100",
      hostClock = { frame, clockMillis ->
        if (frame < CLOCK_SWAP_FRAME) null else clockMillis - HOST_CLOCK_LEAD_MILLIS
      },
    )

  @Test
  fun aDurationScaleOfZeroLandsEveryChangeOnAHostClockToo() {
    val animationsOff = RcSizeAnimationOracle.load("width-step100-contextAnimOff")

    val laidOut =
      playSizeAnimationOracle(
        RcSizeAnimationOracle.load("width-step100"),
        coroutineContext = motionDurationScale(0f),
      )

    assertEquals(emptyList(), sizeAnimationMismatches(animationsOff.expectedBounds, laidOut))
  }

  @Test
  fun anAnticipatingCurveNeverMakesASizeNegative() {
    val oracle = RcSizeAnimationOracle.load("width-step100")
    val growing = oracle.documentBytesWithMotionEasing(RcAndroidxEasing.CUBIC_ANTICIPATE)

    val widths = playSizeAnimationOracle(oracle, documentBytes = growing).map { it.widths() }

    assertTrue(widths.flatten().all { it >= 0f }, "$widths")
    assertEquals(oracle.expectedBounds.last().widths(), widths.last())
  }

  @Test
  fun anOvershootingCurveNeverMakesASizeNegative() {
    val oracle = RcSizeAnimationOracle.load("width-step100")
    val shrinking = oracle.documentBytesWithMotionEasing(RcAndroidxEasing.CUBIC_OVERSHOOT)

    val widths =
      playSizeAnimationOracle(
          oracle,
          documentBytes = shrinking,
          hostValueWrites =
            oracle.hostValueWrites.mapValues { (frame, width) ->
              if (frame == oracle.hostValueWrites.keys.max()) 0f else width
            },
        )
        .map { it.widths() }

    assertTrue(widths.flatten().all { it >= 0f }, "$widths")
    assertEquals(listOf(0f), widths.last())
  }

  private fun assertMatchesOracle(
    oracleName: String,
    hostClock: RcOracleHostClock = RcOracleHostClock.Oracle,
    frameIntervalMillis: Long = RC_ORACLE_FRAME_INTERVAL_MILLIS,
    coroutineContext: CoroutineContext = EmptyCoroutineContext,
  ) {
    val oracle = RcSizeAnimationOracle.load(oracleName)

    val laidOut =
      playSizeAnimationOracle(
        oracle,
        hostClock = hostClock,
        frameIntervalMillis = frameIntervalMillis,
        coroutineContext = coroutineContext,
      )

    assertEquals(
      emptyList(),
      sizeAnimationMismatches(oracle.expectedBounds, laidOut),
      oracleName,
    )
  }

  /** The oracle's frames, with every one from [frame] on shown [frames] frames late. */
  private fun RcSizeAnimationOracle.delayedFrom(frame: Int, frames: Int) =
    expectedBounds.indices.map { index ->
      expectedBounds[if (index + 1 < frame) index else (index - frames).coerceAtLeast(0)]
    }

  private fun Map<Int, Rect>.widths() = values.map { it.width }

  private companion object {
    /** In `width-step100` the box is between 0 and 16 px wide on frame 5. */
    const val MID_ANIMATION_FRAME = 5

    /**
     * In `row-shift-step100` the sibling moves from frame 3 to 6. A frame's callbacks run before it
     * composes the swap, so the other clock times the move from the frame after.
     */
    const val CLOCK_SWAP_FRAME = 4

    /** In `row-shift-step100` the move starts on frame 3, the frame after the host's write. */
    const val ROW_SHIFT_MOVE_START_FRAME = 3

    /** Mid-way through `row-shift-step100`'s move: the first frame the host clock is a number. */
    const val NUMERIC_CLOCK_FRAME = 5

    /** Far from the frame clock, so a move timed across the two clocks shows. */
    const val HOST_CLOCK_LEAD_MILLIS = 10_000.0

    /** Android's "animator duration scale" 2x. */
    const val SLOWED_DURATION_SCALE = 2f

    /** In `clock-jump-mid-clock` the clock jumps past the move's end on frame 5. */
    const val CLOCK_JUMP_FRAME = 5

    /** The largest time a host clock can read: `Float.MAX_VALUE` seconds. */
    const val LARGEST_HOST_CLOCK_MILLIS = Float.MAX_VALUE.toDouble() * MILLIS_PER_SECOND
  }
}
