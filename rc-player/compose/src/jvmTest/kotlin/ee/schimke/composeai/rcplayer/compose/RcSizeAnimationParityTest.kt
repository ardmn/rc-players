package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.geometry.Rect
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** Component bounds animate frame for frame as AndroidX remote-core's `AnimateMeasure` does. */
class RcSizeAnimationParityTest {
  @Test
  fun aWidthChangeAnimatesOverTheDefaultSpec() = assertMatchesOracle(oracleName = "width-step100")

  @Test fun aHeightChangeAnimates() = assertMatchesOracle(oracleName = "height-step100")

  @Test
  fun aSiblingMovedByTheChangeAnimatesItsPosition() =
    assertMatchesOracle(oracleName = "row-shift-step100")

  @Test
  fun aChangeMidAnimationRetargetsFromTheCurrentBoundsAndKeepsTheStartTime() =
    assertMatchesOracle(oracleName = "width-retarget-step100")

  @Test
  fun aFrozenDocumentClockHoldsAWidthChangeAtItsOrigin() =
    assertMatchesOracle(oracleName = "width-step0")

  @Test
  fun aFrozenDocumentClockHoldsAHeightChangeAtItsOrigin() =
    assertMatchesOracle(oracleName = "height-step0")

  @Test
  fun aFrozenDocumentClockHoldsAMovedSiblingAtItsOrigin() =
    assertMatchesOracle(oracleName = "row-shift-step0")

  @Test
  fun aFrozenDocumentClockHoldsARetargetedChangeAtItsOrigin() =
    assertMatchesOracle(oracleName = "width-retarget-step0")

  @Test
  fun theClockGoingBackMidAnimationSnapsToTheOriginAndReplays() =
    assertMatchesOracle(oracleName = "clock-back-mid-clock")

  @Test
  fun aChangeAfterTheClockWentBackAnimatesOnTheNewClock() =
    assertMatchesOracle(oracleName = "clock-back-after-end-clock")

  @Test
  fun theClockJumpingPastTheEndMidAnimationLandsInOneFrame() =
    assertMatchesOracle(oracleName = "clock-jump-mid-clock")

  @Test
  fun theClockJumpingWhileIdleChangesNothing() =
    assertMatchesOracle(oracleName = "clock-jump-idle-clock")

  @Test
  fun aDensityChangeBetweenFramesAnimatesToTheNewSize() =
    assertMatchesOracle(oracleName = "density-between-step100")

  @Test
  fun aDensityChangeMidAnimationRetargetsAndKeepsTheStartTime() =
    assertMatchesOracle(oracleName = "density-mid-step100")

  /**
   * A host recomposition rebuilds the animated component's modifiers; the move goes on as it was.
   */
  @Test
  fun aHostRecompositionMidAnimationDoesNotRestartIt() {
    val oracle = RcSizeAnimationOracle.load("width-step100")

    val laidOut =
      playSizeAnimationOracle(oracle = oracle, hostRecompositionFrame = MID_ANIMATION_FRAME)

    assertEquals(
      expected = emptyList(),
      actual = sizeAnimationMismatches(expected = oracle.expectedBounds, actual = laidOut),
    )
  }

  @Test
  fun withoutAHostClockAChangeAnimatesOnTheFrameClock() =
    // The scene's frames are the oracle's 100 ms apart, so the frame clock reads its clock.
    assertMatchesOracle(oracleName = "width-step100", hostClock = RcOracleHostClock.None)

  @Test
  fun theDurationScaleStretchesAChangeOnTheFrameClock() =
    // Twice as slow, on frames twice as far apart: the oracle's bounds on every frame.
    assertMatchesOracle(
      oracleName = "width-step100",
      hostClock = RcOracleHostClock.None,
      frameIntervalMillis = RC_ORACLE_FRAME_INTERVAL_MILLIS * SLOWED_DURATION_SCALE.toLong(),
      coroutineContext = motionDurationScale(SLOWED_DURATION_SCALE),
    )

  @Test
  fun theDurationScaleLeavesAHostClockAlone() =
    assertMatchesOracle(
      oracleName = "width-step100",
      coroutineContext = motionDurationScale(SLOWED_DURATION_SCALE),
    )

  @Test
  fun aDurationScaleOfZeroLandsEveryChangeAsAndroidXWithAnimationsOff() {
    val animationsOff = RcSizeAnimationOracle.load("width-step100-contextAnimOff")

    val laidOut =
      playSizeAnimationOracle(
        oracle = RcSizeAnimationOracle.load("width-step100"),
        hostClock = RcOracleHostClock.None,
        coroutineContext = motionDurationScale(0f),
      )

    assertEquals(
      expected = emptyList(),
      actual = sizeAnimationMismatches(expected = animationsOff.expectedBounds, actual = laidOut),
    )
  }

  /**
   * Pins a player-defined rule, as AndroidX's clock is always a number: a host clock that is not a
   * number has no time yet, so a move starts on the first frame whose clock is one.
   */
  @Test
  fun aHostClockThatIsNotANumberHoldsAChangeUntilItIsOne() {
    val oracle = RcSizeAnimationOracle.load("row-shift-step100")

    val laidOut =
      playSizeAnimationOracle(
        oracle = oracle,
        hostClock = { frame, clockMillis ->
          if (frame < NUMERIC_CLOCK_FRAME) Double.NaN else clockMillis.toDouble()
        },
      )

    // The move starts on the first frame with a time, so it runs that many frames late.
    val framesLate = NUMERIC_CLOCK_FRAME - ROW_SHIFT_MOVE_START_FRAME
    val late = oracle.delayedFrom(firstLateFrame = 1, framesLate = framesLate)
    assertEquals(
      expected = emptyList(),
      actual = sizeAnimationMismatches(expected = late, actual = laidOut),
    )
  }

  @Test
  fun theLargestHostClockHoldsAChangeAsAnyFrozenClockDoes() {
    val frozenClock = RcSizeAnimationOracle.load("width-step0")

    val laidOut =
      playSizeAnimationOracle(
        oracle = frozenClock,
        hostClock = { _, _ -> LARGEST_HOST_CLOCK_MILLIS },
      )

    assertEquals(
      expected = emptyList(),
      actual = sizeAnimationMismatches(expected = frozenClock.expectedBounds, actual = laidOut),
    )
  }

  @Test
  fun theLargestHostClockMidAnimationLandsInOneFrame() {
    val oracle = RcSizeAnimationOracle.load("clock-jump-mid-clock")

    val laidOut =
      playSizeAnimationOracle(
        oracle = oracle,
        hostClock = { frame, clockMillis ->
          if (frame < CLOCK_JUMP_FRAME) clockMillis.toDouble() else LARGEST_HOST_CLOCK_MILLIS
        },
      )

    assertEquals(
      expected = emptyList(),
      actual = sizeAnimationMismatches(expected = oracle.expectedBounds, actual = laidOut),
    )
  }

  /**
   * Pins a player-defined rule, as AndroidX has no clock swap: a swap carries the elapsed time
   * over, and the frame that composes the swap moves nothing.
   */
  @Test
  fun aHostClockRemovedMidAnimationCarriesTheMoveOnOnFrames() {
    val oracle = RcSizeAnimationOracle.load("row-shift-step100")

    val laidOut =
      playSizeAnimationOracle(
        oracle = oracle,
        hostClock = { frame, clockMillis ->
          if (frame < CLOCK_SWAP_FRAME) clockMillis + HOST_CLOCK_LEAD_MILLIS else null
        },
      )

    // The clock is read once more on the frame it goes, at the time the host last set: that frame
    // holds, and frames carry the move on from there.
    assertEquals(
      expected = emptyList(),
      actual =
        sizeAnimationMismatches(
          expected = oracle.delayedFrom(firstLateFrame = CLOCK_SWAP_FRAME, framesLate = 1),
          actual = laidOut,
        ),
    )
  }

  /**
   * Pins a player-defined rule, as AndroidX has no clock swap: a swap carries the elapsed time
   * over, so a host clock read from the swap's frame on times the rest of the move as the oracle's
   * does.
   */
  @Test
  fun aHostClockProvidedMidAnimationCarriesTheMoveOnOnIt() =
    assertMatchesOracle(
      oracleName = "row-shift-step100",
      hostClock = { frame, clockMillis ->
        if (frame < CLOCK_SWAP_FRAME) null else clockMillis - HOST_CLOCK_LEAD_MILLIS
      },
    )

  @Test
  fun aDurationScaleOfZeroLandsEveryChangeOnAHostClockToo() {
    val animationsOff = RcSizeAnimationOracle.load("width-step100-contextAnimOff")

    val laidOut =
      playSizeAnimationOracle(
        oracle = RcSizeAnimationOracle.load("width-step100"),
        coroutineContext = motionDurationScale(0f),
      )

    assertEquals(
      expected = emptyList(),
      actual = sizeAnimationMismatches(expected = animationsOff.expectedBounds, actual = laidOut),
    )
  }

  @Test
  fun anAnticipatingCurveNeverMakesASizeNegative() {
    val oracle = RcSizeAnimationOracle.load("width-step100")
    val growing = oracle.documentBytesWithMotionEasing(RcAndroidxEasing.CUBIC_ANTICIPATE)

    val widths =
      playSizeAnimationOracle(oracle = oracle, documentBytes = growing).map { it.widths() }

    assertTrue(actual = widths.flatten().all { it >= 0f }, message = "$widths")
    assertEquals(expected = oracle.expectedBounds.last().widths(), actual = widths.last())
  }

  @Test
  fun anOvershootingCurveNeverMakesASizeNegative() {
    val oracle = RcSizeAnimationOracle.load("width-step100")
    val shrinking = oracle.documentBytesWithMotionEasing(RcAndroidxEasing.CUBIC_OVERSHOOT)

    val widths =
      playSizeAnimationOracle(
          oracle = oracle,
          documentBytes = shrinking,
          hostValueWrites =
            oracle.hostValueWrites.mapValues { (frame, width) ->
              if (frame == oracle.hostValueWrites.keys.max()) 0f else width
            },
        )
        .map { it.widths() }

    assertTrue(actual = widths.flatten().all { it >= 0f }, message = "$widths")
    assertEquals(expected = listOf(0f), actual = widths.last())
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
        oracle = oracle,
        hostClock = hostClock,
        frameIntervalMillis = frameIntervalMillis,
        coroutineContext = coroutineContext,
      )

    assertEquals(
      expected = emptyList(),
      actual = sizeAnimationMismatches(expected = oracle.expectedBounds, actual = laidOut),
      message = oracleName,
    )
  }

  /**
   * The oracle's frames, with every one from [firstLateFrame] on showing the bounds of [framesLate]
   * frames before it (frame 1's when there are none).
   */
  private fun RcSizeAnimationOracle.delayedFrom(firstLateFrame: Int, framesLate: Int) =
    (1..expectedBounds.size).map { frame ->
      val isLate = frame >= firstLateFrame
      val shownFrame = if (isLate) maxOf(frame - framesLate, 1) else frame
      boundsOnFrame(shownFrame)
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
