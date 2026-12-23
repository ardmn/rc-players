package ee.schimke.composeai.rcplayer.runtime

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * The state of one click modifier, from `MultiClickModifierOperation2.java` and
 * `ClickModifierOperation2.java` at AndroidX 6640f95471fa. Line numbers are from the first.
 */
class RcClickMachineTest {
  private val downPoint = RcLocalPoint(x = INSIDE_X, y = INSIDE_Y)
  private val t0 = PLAYER_UPTIME_MILLIS

  // DOUBLE pairing: inclusive timeout (:398), strict distance from the last up (:399, :512-517).

  @Test
  fun aDownOneMillisecondInsideTheDoubleTapTimeoutIsASecondTap() {
    val machine = machineOf(RcClickActionType.DOUBLE)
    machine.tap(t0)

    val consumes =
      machine.onDown(
        t0 + TAP_HOLD_MILLIS + DOUBLE_TAP_TIMEOUT_MILLIS - 1,
        downPoint,
        false,
        pointer = 0,
      )

    assertTrue(consumes)
  }

  @Test
  fun aDownExactlyAtTheDoubleTapTimeoutIsASecondTap() {
    val machine = machineOf(RcClickActionType.DOUBLE)
    machine.tap(t0)

    val consumes =
      machine.onDown(
        t0 + TAP_HOLD_MILLIS + DOUBLE_TAP_TIMEOUT_MILLIS,
        downPoint,
        false,
        pointer = 0,
      )

    assertTrue(consumes)
  }

  @Test
  fun aDownOneMillisecondPastTheDoubleTapTimeoutIsAFirstTap() {
    val machine = machineOf(RcClickActionType.DOUBLE)
    machine.tap(t0)

    val consumes =
      machine.onDown(
        t0 + TAP_HOLD_MILLIS + DOUBLE_TAP_TIMEOUT_MILLIS + 1,
        downPoint,
        false,
        pointer = 0,
      )

    assertFalse(consumes)
  }

  @Test
  fun aDownAnOverflowingTimeAfterTheFirstTapIsAFirstTap() {
    // The gap is about 2^64 ms, past any timeout, though its two's-complement difference is small.
    val machine = machineOf(RcClickActionType.DOUBLE)
    machine.onDown(Long.MIN_VALUE, downPoint, false, pointer = 0)
    machine.onUp(Long.MIN_VALUE, downPoint, consumed = false, visible = true, pointer = 0)

    assertFalse(machine.onDown(Long.MAX_VALUE, downPoint, false, pointer = 0))
  }

  @Test
  fun aDownJustInsideTheDoubleTapSlopIsASecondTap() {
    val machine = machineOf(RcClickActionType.DOUBLE)
    machine.tap(t0)
    val justInside = RcLocalPoint(INSIDE_X + DOUBLE_TAP_SLOP_PX - SLOP_EPSILON_PX, INSIDE_Y)

    assertTrue(machine.onDown(t0 + QUICK_GAP_MILLIS, justInside, false, pointer = 0))
  }

  @Test
  fun aDownExactlyAtTheDoubleTapSlopIsAFirstTap() {
    val machine = machineOf(RcClickActionType.DOUBLE)
    machine.tap(t0)
    val atSlop = RcLocalPoint(INSIDE_X + DOUBLE_TAP_SLOP_PX, INSIDE_Y)

    assertFalse(machine.onDown(t0 + QUICK_GAP_MILLIS, atSlop, false, pointer = 0))
  }

  @Test
  fun theDoubleTapDistanceIsEuclideanNotPerAxis() {
    // Each axis is inside the slop; the diagonal (75 * sqrt(2) = 106 px) is not.
    val machine = machineOf(RcClickActionType.DOUBLE)
    machine.tap(t0)
    val perAxis = DOUBLE_TAP_SLOP_PX * PER_AXIS_FRACTION_OF_SLOP
    val diagonal = RcLocalPoint(INSIDE_X + perAxis, INSIDE_Y + perAxis)

    assertFalse(machine.onDown(t0 + QUICK_GAP_MILLIS, diagonal, false, pointer = 0))
  }

  @Test
  fun thePairingDistanceIsMeasuredFromTheLastUpNotTheLastDown() {
    // The second down is beyond the slop from the first down and inside it of the first up.
    val machine = machineOf(RcClickActionType.DOUBLE)
    val firstUp = RcLocalPoint(INSIDE_X + DOUBLE_TAP_SLOP_PX * NEAR_SLOP_FRACTION, INSIDE_Y)
    val secondDown =
      RcLocalPoint(INSIDE_X + DOUBLE_TAP_SLOP_PX * BEYOND_FIRST_DOWN_FRACTION, INSIDE_Y)
    machine.onDown(t0, downPoint, false, pointer = 0)
    machine.onUp(t0 + TAP_HOLD_MILLIS, firstUp, consumed = false, visible = true, pointer = 0)

    assertTrue(
      machine.onDown(t0 + TAP_HOLD_MILLIS + QUICK_GAP_MILLIS, secondDown, false, pointer = 0),
    )
  }

  @Test
  fun aFirstDownWithNoEarlierTapIsNeverASecondTap() {
    val machine = machineOf(RcClickActionType.DOUBLE)

    assertFalse(machine.onDown(0L, downPoint, false, pointer = 0))
  }

  @Test
  fun aSecondTapFiresAtItsUpAndTheThirdTapStartsOver() {
    val machine = machineOf(RcClickActionType.DOUBLE)
    machine.tap(t0)
    machine.onDown(t0 + QUICK_GAP_MILLIS, downPoint, false, pointer = 0)

    val secondUp = machine.up(t0 + QUICK_GAP_MILLIS + TAP_HOLD_MILLIS)
    val thirdDownConsumes =
      machine.onDown(t0 + 2 * QUICK_GAP_MILLIS + TAP_HOLD_MILLIS, downPoint, false, pointer = 0)

    assertEquals(downPoint, secondUp.firedAt)
    assertFalse(thirdDownConsumes)
  }

  @Test
  fun aFirstTapFiresNothingAndConsumesNothing() {
    val machine = machineOf(RcClickActionType.DOUBLE)

    val consumesDown = machine.onDown(t0, downPoint, false, pointer = 0)
    val up = machine.up(t0 + TAP_HOLD_MILLIS)

    assertFalse(consumesDown)
    assertFalse(up.consumes)
    assertNull(up.firedAt)
  }

  @Test
  fun aDownAnEarlierModifierConsumedKeepsTheFirstTapOfThisOne() {
    // :375-377: the ignored down leaves mHasFirstTap alone.
    val machine = machineOf(RcClickActionType.DOUBLE)
    machine.tap(t0)

    machine.onDown(t0 + OTHER_DOWN_DELAY_MILLIS, downPoint, consumed = true, pointer = 0)

    assertTrue(machine.onDown(t0 + QUICK_GAP_MILLIS, downPoint, false, pointer = 0))
  }

  @Test
  fun aCancelledPressKeepsAnEarlierFirstTap() {
    // :489-498 cancelPress clears the candidate and keeps mHasFirstTap.
    val machine = machineOf(RcClickActionType.DOUBLE)
    machine.tap(t0)
    machine.onDown(t0 + OTHER_DOWN_DELAY_MILLIS, downPoint, false, pointer = 0)
    machine.cancelPress()

    assertTrue(machine.onDown(t0 + QUICK_GAP_MILLIS, downPoint, false, pointer = 0))
  }

  @Test
  fun aSecondTapThatWasCancelledFiresNothingAtTheUp() {
    val machine = machineOf(RcClickActionType.DOUBLE)
    machine.tap(t0)
    machine.onDown(t0 + QUICK_GAP_MILLIS, downPoint, false, pointer = 0)
    machine.cancelPress()

    val up = machine.up(t0 + QUICK_GAP_MILLIS + TAP_HOLD_MILLIS)

    assertNull(up.firedAt)
  }

  @Test
  fun aForgottenFirstTapIsNotPairedWithTheNextTap() {
    val machine = machineOf(RcClickActionType.DOUBLE)
    machine.tap(downAt = t0)

    machine.forgetFirstTap()

    assertFalse(
      machine.onDown(t0 + TAP_HOLD_MILLIS + QUICK_GAP_MILLIS, downPoint, false, pointer = 0),
    )
  }

  @Test
  fun aSecondTapInAnInvisibleComponentFiresNothingButEndsTheDouble() {
    val machine = machineOf(RcClickActionType.DOUBLE)
    machine.tap(t0)
    machine.onDown(t0 + QUICK_GAP_MILLIS, downPoint, false, pointer = 0)

    val up = machine.up(t0 + QUICK_GAP_MILLIS + TAP_HOLD_MILLIS, visible = false)
    val pairsAgain =
      machine.onDown(t0 + 2 * QUICK_GAP_MILLIS + TAP_HOLD_MILLIS, downPoint, false, pointer = 0)

    assertNull(up.firedAt)
    assertFalse(up.consumes)
    assertFalse(pairsAgain)
  }

  @Test
  fun aMoveAfterTheLongPressFiredNeitherCancelsItNorLetsItsUpGo() {
    val machine = machineOf(RcClickActionType.LONG)
    machine.onDown(t0, downPoint, false, pointer = 0)
    machine.onDeadline(t0 + LONG_PRESS_TIMEOUT_MILLIS, visible = true)

    machine.onMove(inBounds = false, consumed = false, pointer = 0)
    val up = machine.up(t0 + LONG_HOLD_MILLIS)

    assertTrue(up.consumes)
  }

  // SINGLE and CLICK: the press starts on an unconsumed down and fires at an unconsumed up.

  @Test
  fun aSingleOrClickConsumesTheDownAndFiresAtTheUpWhateverTheHoldTime() {
    listOf(RcClickActionType.SINGLE, RcClickActionType.CLICK).forEach { type ->
      val machine = machineOf(type)

      val consumesDown = machine.onDown(t0, downPoint, false, pointer = 0)
      val up = machine.up(t0 + LONG_HOLD_MILLIS)

      assertTrue(consumesDown, "$type consumes the down")
      assertEquals(downPoint, up.firedAt, "$type fires at the up")
    }
  }

  @Test
  fun aConsumedDownStartsNoPress() {
    val machine = machineOf(RcClickActionType.SINGLE)

    val consumesDown = machine.onDown(t0, downPoint, consumed = true, pointer = 0)
    val up = machine.up(t0 + TAP_HOLD_MILLIS)

    assertFalse(consumesDown)
    assertNull(up.firedAt)
  }

  @Test
  fun aConsumedUpFiresNothing() {
    val machine = machineOf(RcClickActionType.SINGLE)
    machine.onDown(t0, downPoint, false, pointer = 0)

    val up = machine.up(t0 + TAP_HOLD_MILLIS, consumed = true)

    assertNull(up.firedAt)
    assertFalse(up.consumes)
  }

  @Test
  fun aSecondDownWhilePressedIsIgnored() {
    val machine = machineOf(RcClickActionType.SINGLE)
    machine.onDown(t0, downPoint, false, pointer = 0)

    assertFalse(
      machine.onDown(t0 + 1, RcLocalPoint(FAR_INSIDE_X, FAR_INSIDE_Y), false, pointer = 0),
    )
  }

  @Test
  fun anUpWithNoPressIsIgnored() {
    val machine = machineOf(RcClickActionType.SINGLE)

    val up = machine.up(t0)

    assertNull(up.firedAt)
    assertFalse(up.consumes)
  }

  @Test
  fun aSecondUpWithNoNewDownFiresNothing() {
    val machine = machineOf(RcClickActionType.SINGLE)
    machine.onDown(t0, downPoint, false, pointer = 0)
    machine.up(t0 + TAP_HOLD_MILLIS)

    assertNull(machine.up(t0 + 2 * TAP_HOLD_MILLIS).firedAt)
  }

  @Test
  fun aMoveInsideTheFrameKeepsThePressAndAMoveOutsideOrConsumedCancelsIt() {
    listOf(
        Triple(true, false, true),
        Triple(false, false, false),
        Triple(true, true, false),
      )
      .forEach { (inBounds, consumed, clicks) ->
        val machine = machineOf(RcClickActionType.SINGLE)
        machine.onDown(t0, downPoint, false, pointer = 0)

        machine.onMove(inBounds, consumed, pointer = 0)

        assertEquals(
          clicks,
          machine.up(t0 + TAP_HOLD_MILLIS).firedAt != null,
          "inBounds=$inBounds consumed=$consumed",
        )
      }
  }

  // LONG: wake at the deadline (:465-487), inclusive (:476-478), at the down position.

  @Test
  fun aLongMachineAsksToBeWokenAtTheLongPressTimeoutAfterItsDown() {
    val machine = machineOf(RcClickActionType.LONG)

    machine.onDown(t0, downPoint, false, pointer = 0)

    assertEquals(t0 + LONG_PRESS_TIMEOUT_MILLIS, machine.wakeAtMillis)
  }

  @Test
  fun aLongMachineDoesNotConsumeTheDown() {
    assertFalse(machineOf(RcClickActionType.LONG).onDown(t0, downPoint, false, pointer = 0))
  }

  @Test
  fun aMachineThatHasNoPendingLongPressAsksForNoWake() {
    listOf(RcClickActionType.SINGLE, RcClickActionType.CLICK, RcClickActionType.DOUBLE).forEach {
      val machine = machineOf(it)

      machine.onDown(t0, downPoint, false, pointer = 0)

      assertNull(machine.wakeAtMillis, "$it")
    }
  }

  @Test
  fun aLongMachineWhoseDownWasConsumedAsksForNoWake() {
    val machine = machineOf(RcClickActionType.LONG)

    machine.onDown(t0, downPoint, consumed = true, pointer = 0)

    assertNull(machine.wakeAtMillis)
  }

  @Test
  fun aDeadlineOneMillisecondEarlyDoesNothingAndTheExactOneFiresAtTheDownPosition() {
    val machine = machineOf(RcClickActionType.LONG)
    machine.onDown(t0, downPoint, false, pointer = 0)

    val early = machine.onDeadline(t0 + LONG_PRESS_TIMEOUT_MILLIS - 1, visible = true)
    val exact = machine.onDeadline(t0 + LONG_PRESS_TIMEOUT_MILLIS, visible = true)

    assertNull(early)
    assertEquals(downPoint, exact)
  }

  @Test
  fun aLongPressFiresOncePerPressAndSwallowsTheUp() {
    val machine = machineOf(RcClickActionType.LONG)
    machine.onDown(t0, downPoint, false, pointer = 0)
    machine.onDeadline(t0 + LONG_PRESS_TIMEOUT_MILLIS, visible = true)

    val again = machine.onDeadline(t0 + LONG_HOLD_MILLIS, visible = true)
    val up = machine.up(t0 + LONG_HOLD_MILLIS, point = RcLocalPoint(FAR_INSIDE_X, FAR_INSIDE_Y))

    assertNull(again)
    assertTrue(up.consumes)
    assertNull(up.firedAt)
    assertNull(machine.wakeAtMillis)
  }

  @Test
  fun aLongPressInAnInvisibleComponentStaysPendingThenFiresOnceVisible() {
    val machine = machineOf(RcClickActionType.LONG)
    machine.onDown(t0, downPoint, false, pointer = 0)

    val whileInvisible = machine.onDeadline(t0 + LONG_PRESS_TIMEOUT_MILLIS, visible = false)
    val pendingWake = machine.wakeAtMillis
    val whenVisible = machine.onDeadline(t0 + LONG_HOLD_MILLIS, visible = true)

    assertNull(whileInvisible)
    assertEquals(t0 + LONG_PRESS_TIMEOUT_MILLIS, pendingWake)
    assertEquals(downPoint, whenVisible)
  }

  @Test
  fun aDueLongPressThatWasNeverVisibleSwallowsTheUpButRunsNothing() {
    val machine = machineOf(RcClickActionType.LONG)
    machine.onDown(t0, downPoint, false, pointer = 0)
    machine.onDeadline(t0 + LONG_PRESS_TIMEOUT_MILLIS, visible = false)

    val up = machine.up(t0 + LONG_HOLD_MILLIS, visible = false)

    assertTrue(up.consumes)
    assertNull(up.firedAt)
  }

  @Test
  fun aLongMachineThatWasNotHeldToTheDeadlineSwallowsNothing() {
    val machine = machineOf(RcClickActionType.LONG)
    machine.onDown(t0, downPoint, false, pointer = 0)

    val up = machine.up(t0 + LONG_PRESS_TIMEOUT_MILLIS - 1)

    assertFalse(up.consumes)
    assertNull(machine.onDeadline(t0 + LONG_HOLD_MILLIS, visible = true))
  }

  @Test
  fun aCancelledLongPressNeverFires() {
    val machine = machineOf(RcClickActionType.LONG)
    machine.onDown(t0, downPoint, false, pointer = 0)

    machine.cancelPress()

    assertNull(machine.wakeAtMillis)
    assertNull(machine.onDeadline(t0 + LONG_HOLD_MILLIS, visible = true))
  }

  @Test
  fun aLateDeadlineOfAnEarlierPressDoesNotFireInTheNextPress() {
    val machine = machineOf(RcClickActionType.LONG)
    machine.onDown(t0, downPoint, false, pointer = 0)
    machine.up(t0 + TAP_HOLD_MILLIS)
    machine.onDown(t0 + QUICK_GAP_MILLIS, downPoint, false, pointer = 0)

    val late = machine.onDeadline(t0 + LONG_PRESS_TIMEOUT_MILLIS, visible = true)

    assertNull(late)
  }

  private fun machineOf(type: RcClickActionType) = RcClickMachine(type, androidxDefaultConfig)

  private fun RcClickMachine.tap(downAt: Long) {
    onDown(downAt, downPoint, false, pointer = 0)
    up(downAt + TAP_HOLD_MILLIS)
  }

  private fun RcClickMachine.up(
    timeMillis: Long,
    point: RcLocalPoint = downPoint,
    consumed: Boolean = false,
    visible: Boolean = true,
  ) = onUp(timeMillis, point, consumed, visible, pointer = 0)

  private companion object {
    /** A step smaller than a slop: "just inside" and "just outside". */
    const val SLOP_EPSILON_PX = 0.01f

    /** Each axis is inside the slop but the diagonal (0.75 * sqrt(2) = 1.06 slops) is not. */
    const val PER_AXIS_FRACTION_OF_SLOP = 0.75f

    /** Close to the slop but inside it. */
    const val NEAR_SLOP_FRACTION = 0.9f

    /** Past the slop from the first down, yet only 0.6 slops from an up at [NEAR_SLOP_FRACTION]. */
    const val BEYOND_FIRST_DOWN_FRACTION = 1.5f

    /**
     * A second press that starts, then ends, before the pairing tap, inside the double-tap timeout.
     */
    const val OTHER_DOWN_DELAY_MILLIS = 20L
  }
}
