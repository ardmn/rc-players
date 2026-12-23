package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.runtime.RcTapAndroidxDifferentialTest.Companion.START_MILLIS
import kotlin.test.Test

/**
 * The per-pointer scenarios of [RcTapAndroidxDifferentialTest]: several fingers, each on its own
 * path, played on AndroidX's real `PointerInputRouter` and on [RcPointerRouter].
 */
class RcTapAndroidxPointerDifferentialTest {
  private val differential = RcTapAndroidxDifferentialTest()

  private fun firedAt() = differential.firedAt()

  private fun forBothWakeModes(check: (deliverWakes: Boolean) -> Unit) =
    differential.forBothWakeModes(check)

  private fun assertBothRoutersRun(
    sequence: Sequence,
    expected: List<OracleClick>,
    deliverWakes: Boolean,
  ) = differential.assertBothRoutersRun(sequence, expected, deliverWakes)

  /** A tap of the second finger at ([INSIDE_X], [INSIDE_Y]) whose down is at [downAt]. */
  private fun tapOfSecondFinger(downAt: Long): List<PointerStep> =
    listOf(
      PointerStep(
        RcAndroidxClickOracle.DOWN,
        downAt,
        INSIDE_X,
        INSIDE_Y,
        pointer = SECOND_FINGER,
      ),
      PointerStep(
        RcAndroidxClickOracle.UP,
        downAt + TAP_HOLD_MILLIS,
        INSIDE_X,
        INSIDE_Y,
        pointer = SECOND_FINGER,
      ),
    )

  @Test
  fun aDoubleInsertedWhileALongIsHeldLosesItsFirstTapWhenTheLongFires() {
    // The LONG fires on the held path of finger A, which the inserted DOUBLE is on, so the path
    // forgets its first tap.
    val sequence =
      Sequence(
        seed = -1,
        root = document(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long"))),
        steps =
          listOf(
            PointerStep(RcAndroidxClickOracle.DOWN, START_MILLIS, INSIDE_X, INSIDE_Y),
            InsertModifierStep(
              START_MILLIS + TAP_HOLD_MILLIS,
              "box",
              1,
              modifier(RcClickActionType.DOUBLE, "double"),
            ),
          ) +
            tapOfSecondFinger(START_MILLIS + FIRST_TAP_OF_B_MILLIS) +
            tapOfSecondFinger(firedAt()) +
            PointerStep(
              RcAndroidxClickOracle.UP,
              START_MILLIS + LONG_HOLD_MILLIS,
              INSIDE_X,
              INSIDE_Y,
            ),
      )

    forBothWakeModes {
      assertBothRoutersRun(sequence, listOf(OracleClick("box", "long")), deliverWakes = it)
    }
  }

  @Test
  fun aDoubleInsertedWhileALongIsHeldStaysOnItsPathAfterTheFingerGoesDownOnAnotherBox() {
    // HitPathTracker.java:168-181,307-309 keeps both paths of finger A until its up.
    val sequence =
      Sequence(
        seed = -1,
        root =
          document(
            node("box", boxFrame(), modifier(RcClickActionType.LONG, "long")),
            node("plainBox", boxFrame(left = SECOND_BOX_LEFT_PX)),
          ),
        steps =
          listOf(
            PointerStep(RcAndroidxClickOracle.DOWN, START_MILLIS, INSIDE_X, INSIDE_Y),
            PointerStep(
              RcAndroidxClickOracle.DOWN,
              START_MILLIS + 1,
              SECOND_BOX_LEFT_PX + INSIDE_X,
              INSIDE_Y,
            ),
            InsertModifierStep(
              START_MILLIS + TAP_HOLD_MILLIS,
              "box",
              1,
              modifier(RcClickActionType.DOUBLE, "double"),
            ),
          ) +
            tapOfSecondFinger(START_MILLIS + FIRST_TAP_OF_B_MILLIS) +
            tapOfSecondFinger(firedAt()) +
            PointerStep(
              RcAndroidxClickOracle.UP,
              START_MILLIS + LONG_HOLD_MILLIS,
              SECOND_BOX_LEFT_PX + INSIDE_X,
              INSIDE_Y,
            ),
      )

    forBothWakeModes {
      assertBothRoutersRun(sequence, listOf(OracleClick("box", "long")), deliverWakes = it)
    }
  }

  @Test
  fun aMoveInsideAPressedSingleCancelsItWhenAConsumerSitsOnItAfterTheFingerWentDownElsewhere() {
    // HitPathTracker.java:168-181,307-309 keeps the left path after the repeated down on the right,
    // so the consumer on the left still consumes the move and cancels the SINGLE.
    val left =
      node("left", boxFrame(), modifier(RcClickActionType.SINGLE, "single"))
        .copy(consumerPosition = 0)
    val right = node("right", boxFrame(left = SECOND_BOX_LEFT_PX))
    val sequence =
      Sequence(
        seed = -1,
        root = document(left, right),
        steps =
          listOf(
            PointerStep(RcAndroidxClickOracle.DOWN, START_MILLIS, INSIDE_X, INSIDE_Y),
            PointerStep(
              RcAndroidxClickOracle.DOWN,
              START_MILLIS + 1,
              SECOND_BOX_LEFT_PX + INSIDE_X,
              INSIDE_Y,
            ),
            PointerStep(RcAndroidxClickOracle.MOVE, START_MILLIS + 2, INSIDE_X, INSIDE_Y),
            PointerStep(
              RcAndroidxClickOracle.UP,
              START_MILLIS + TAP_HOLD_MILLIS,
              INSIDE_X,
              INSIDE_Y,
            ),
          ),
      )

    forBothWakeModes { assertBothRoutersRun(sequence, emptyList(), deliverWakes = it) }
  }

  @Test
  fun aCancelledSecondPressOfBAfterALongOfAKeepsTheFirstTapOfBsDouble() {
    // A fired LONG forgets first taps on its own finger's path only: A's LONG keeps the first tap
    // of B's DOUBLE (row M5).
    val boxB = boxFrame(left = SECOND_BOX_LEFT_PX)
    val secondBoxX = SECOND_BOX_LEFT_PX + INSIDE_X
    val sequence =
      Sequence(
        seed = -1,
        root =
          document(
            node("a", boxFrame(), modifier(RcClickActionType.LONG, "aLong")),
            node(
              "b",
              boxB,
              modifier(RcClickActionType.SINGLE, "bSingle", boxB),
              modifier(RcClickActionType.DOUBLE, "bDouble", boxB),
            ),
          ),
        steps =
          listOf(
            PointerStep(RcAndroidxClickOracle.DOWN, START_MILLIS, INSIDE_X, INSIDE_Y),
            PointerStep(
              RcAndroidxClickOracle.DOWN,
              START_MILLIS + FIRST_TAP_OF_B_MILLIS,
              secondBoxX,
              INSIDE_Y,
              pointer = SECOND_FINGER,
            ),
            PointerStep(
              RcAndroidxClickOracle.UP,
              START_MILLIS + FIRST_TAP_OF_B_MILLIS + TAP_HOLD_MILLIS,
              secondBoxX,
              INSIDE_Y,
              pointer = SECOND_FINGER,
            ),
            PointerStep(
              RcAndroidxClickOracle.DOWN,
              firedAt() - TAP_HOLD_MILLIS,
              secondBoxX,
              INSIDE_Y,
              pointer = SECOND_FINGER,
            ),
            PointerStep(
              RcAndroidxClickOracle.CANCEL,
              firedAt(),
              secondBoxX,
              INSIDE_Y,
              pointer = SECOND_FINGER,
            ),
            PointerStep(
              RcAndroidxClickOracle.DOWN,
              firedAt() + TAP_HOLD_MILLIS,
              secondBoxX,
              INSIDE_Y,
              pointer = SECOND_FINGER,
            ),
            PointerStep(
              RcAndroidxClickOracle.UP,
              firedAt() + 2 * TAP_HOLD_MILLIS,
              secondBoxX,
              INSIDE_Y,
              pointer = SECOND_FINGER,
            ),
          ),
      )

    forBothWakeModes {
      assertBothRoutersRun(
        sequence,
        listOf(
          OracleClick("b", "bSingle"),
          OracleClick("a", "aLong"),
          OracleClick("b", "bDouble"),
        ),
        deliverWakes = it,
      )
    }
  }

  private companion object {
    const val SECOND_FINGER = 1

    /** B's first tap ends well before A's long press is due and inside the double-tap timeout. */
    const val FIRST_TAP_OF_B_MILLIS = 200L
  }
}
