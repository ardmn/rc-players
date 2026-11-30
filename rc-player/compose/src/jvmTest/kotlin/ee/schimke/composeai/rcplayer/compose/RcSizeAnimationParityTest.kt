package ee.schimke.composeai.rcplayer.compose

import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * A component's size and position animate frame for frame as AndroidX remote-core animates them
 * (`AnimateMeasure`), on the document clock: each test plays one AndroidX oracle and compares every
 * frame.
 */
class RcSizeAnimationParityTest {
  @Test fun aWidthChangeAnimatesOverTheDefaultSpec() = assertMatchesOracle("width-step100")

  @Test fun aHeightChangeAnimates() = assertMatchesOracle("height-step100")

  @Test fun aSiblingMovedByTheChangeAnimatesItsPosition() = assertMatchesOracle("row-shift-step100")

  @Test
  fun aChangeMidAnimationRetargetsFromTheCurrentBoundsAndKeepsTheStartTime() =
    assertMatchesOracle("width-retarget-step100")

  @Test
  fun aFrozenDocumentClockHoldsEveryChangeAtItsOrigin() {
    // `width-disabled-step0` needs the one-frame lag for a component that never animates, which
    // this player does not have yet.
    for (oracle in listOf("width", "height", "row-shift", "width-retarget")) {
      assertMatchesOracle("$oracle-step0")
    }
  }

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

  private fun assertMatchesOracle(oracleName: String) {
    val oracle = RcSizeAnimationOracle.load(oracleName)

    val laidOut = playSizeAnimationOracle(oracle)

    assertEquals(
      emptyList(),
      sizeAnimationMismatches(oracle.expectedBounds, laidOut),
      oracleName,
    )
  }

  private companion object {
    /** In `width-step100` the box is between 0 and 16 px wide on frame 5. */
    const val MID_ANIMATION_FRAME = 5
  }
}
