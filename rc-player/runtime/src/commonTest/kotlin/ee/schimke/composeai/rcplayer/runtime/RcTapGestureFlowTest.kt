package ee.schimke.composeai.rcplayer.runtime

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * Single, double and long press through the router. Lines are `MultiClickModifierOperation2.java`
 * at AndroidX 6640f95471fa unless named; "matches Compose" cites `TapGestureDetector.kt` of
 * compose-multiplatform-core 676a540d6e0 (1.13.10-alpha01), foundation commonMain gestures.
 */
class RcTapGestureFlowTest {
  private val t0 = PLAYER_UPTIME_MILLIS

  @Test
  fun aTapRunsTheSingleAtTheUpWithoutWaitingForTheDoubleTapTimeout() {
    val flow = TapFlow(combinedBox())

    flow.tap(downAt = t0)

    assertEquals(listOf("single"), flow.ran)
  }

  @Test
  fun aDoubleTapRunsSingleThenDouble() {
    // :395-402, :437-450; PointerInputRouterMultiClickTest.kt:90.
    val flow = TapFlow(combinedBox())

    flow.tap(downAt = t0)
    flow.tap(downAt = t0 + TAP_HOLD_MILLIS + 1)

    assertEquals(listOf("single", "double"), flow.ran)
  }

  @Test
  fun aLongPressRunsLongWhileTheFingerIsHeldAndNothingOnRelease() {
    // :465-474 checkLongPress from paint(), :432-435 swallow.
    val flow = TapFlow(combinedBox(), deliverWakes = true)
    flow.down(t0)

    flow.move(t0 + LONG_PRESS_TIMEOUT_MILLIS + 1, INSIDE_X, INSIDE_Y)
    assertEquals(listOf("long"), flow.ran)
    flow.up(t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("long"), flow.ran)
  }

  @Test
  fun aHoldOnASingleOnlyBoxClicksOnReleaseWhetherOrNotTheDeadlineWasDelivered() {
    // pv/MultiClickModifierOperationTest.kt:690.
    listOf(false, true).forEach { deliverWakes ->
      val flow =
        TapFlow(
          node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single")),
          deliverWakes = deliverWakes,
        )

      flow.down(t0)
      flow.up(t0 + LONG_HOLD_MILLIS)

      assertEquals(listOf("single"), flow.ran, "deliverWakes=$deliverWakes")
    }
  }

  @Test
  fun aHoldOnAClickOnlyBoxClicksOnceOnRelease() {
    val flow = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.CLICK, "click")))

    flow.down(t0)
    flow.up(t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("click"), flow.ran)
  }

  @Test
  fun aTapRightAfterAFiredLongPressDoesNotPairWithIt() {
    // Deliberate difference, matches Compose TapGestureDetector.kt:147-151; AndroidX has no rule.
    // The double timeout is 1000 ms, longer than the 500 ms long press, so only the rule can
    // keep the tap from being the second half of a double.
    val config = androidxDefaultConfig.copy(doubleTapTimeoutMillis = 2 * LONG_PRESS_TIMEOUT_MILLIS)
    val flow = TapFlow(combinedBox(), config)
    flow.down(t0)
    flow.up(t0 + LONG_HOLD_MILLIS)

    flow.tap(downAt = t0 + LONG_HOLD_MILLIS + 1)

    assertEquals(listOf("long", "single"), flow.ran)
  }

  @Test
  fun aTapAtThePlaceOfAFiredLongPressDoesNotPairWithTheUpOfThatHold() {
    // Deliberate difference, matches Compose TapGestureDetector.kt:206-210; AndroidX has no rule.
    // A tap, a far hold that fires a long press, then a tap at that hold's place is a first tap.
    val config = androidxDefaultConfig.copy(doubleTapTimeoutMillis = LONG_DOUBLE_TAP_TIMEOUT_MILLIS)
    val flow = TapFlow(combinedBox(frame = boxFrame(size = WIDE_BOX_PX)), config)
    flow.tap(downAt = t0, x = FIRST_TAP_X, y = INSIDE_Y)
    flow.down(t0 + QUICK_GAP_MILLIS, x = FAR_HOLD_X, y = INSIDE_Y)
    flow.up(t0 + QUICK_GAP_MILLIS + LONG_HOLD_MILLIS, x = FAR_HOLD_X, y = INSIDE_Y)

    flow.tap(
      downAt = t0 + 2 * QUICK_GAP_MILLIS + LONG_HOLD_MILLIS,
      x = FAR_HOLD_X,
      y = INSIDE_Y,
    )

    assertEquals(listOf("single", "long", "single"), flow.ran)
  }

  @Test
  fun aCancelledLongPressForgetsTheEarlierTapOfTheSameDouble() {
    // Deliberate difference, matches Compose TapGestureDetector.kt:206-210; AndroidX has no rule.
    // The pairing ends when the long press fires, not at an up that may never come.
    val config = androidxDefaultConfig.copy(doubleTapTimeoutMillis = LONG_DOUBLE_TAP_TIMEOUT_MILLIS)
    val flow =
      TapFlow(combinedBox(frame = boxFrame(size = WIDE_BOX_PX)), config, deliverWakes = true)
    flow.tap(downAt = t0, x = FIRST_TAP_X, y = INSIDE_Y)
    flow.down(t0 + QUICK_GAP_MILLIS, x = FAR_HOLD_X, y = INSIDE_Y)
    flow.cancel(t0 + QUICK_GAP_MILLIS + LONG_HOLD_MILLIS)

    flow.tap(downAt = t0 + 2 * QUICK_GAP_MILLIS + LONG_HOLD_MILLIS, x = FIRST_TAP_X, y = INSIDE_Y)

    assertEquals(listOf("single", "long", "single"), flow.ran)
  }

  @Test
  fun aFiredLongPressIsFinishedAndNoLaterMoveCancelsItsSwallowOfTheUp() {
    // Deliberate difference, matches Compose TapGestureDetector.kt:147-150, :234-239; AndroidX
    // MultiClickModifierOperation2.java:350-355. A move past the small LONG frame must not let the
    // SINGLE below it click.
    listOf(false, true).forEach { deliverWakes ->
      val longFrame = boxFrame(size = SMALL_BOX_PX)
      val box =
        node(
          "box",
          boxFrame(),
          modifier(RcClickActionType.SINGLE, "single"),
          modifier(RcClickActionType.LONG, "long", longFrame),
        )
      val flow = TapFlow(box, deliverWakes = deliverWakes)
      flow.down(t0, x = IN_BOX_A_X, y = IN_SMALL_BOXES_Y)
      if (deliverWakes) flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS)

      flow.move(t0 + LONG_HOLD_MILLIS, x = IN_BOX_B_X, y = IN_SMALL_BOXES_Y)
      flow.up(t0 + LONG_HOLD_MILLIS + 1, x = IN_BOX_B_X, y = IN_SMALL_BOXES_Y)

      assertEquals(listOf("long"), flow.ran, "deliverWakes=$deliverWakes")
    }
  }

  @Test
  fun aLongPressOnAnotherBoxForgetsTheFirstTapsOfItsOwnPathOnly() {
    val config = androidxDefaultConfig.copy(doubleTapTimeoutMillis = LONG_DOUBLE_TAP_TIMEOUT_MILLIS)
    val boxA = combinedBox(key = "a", frame = boxFrame(size = SMALL_BOX_PX), namePrefix = "a")
    val boxB =
      combinedBox(
        key = "b",
        frame = boxFrame(size = SMALL_BOX_PX, left = SMALL_BOX_B_LEFT_PX),
        namePrefix = "b",
      )
    val boxC =
      combinedBox(
        key = "c",
        frame = boxFrame(size = SMALL_BOX_PX, top = SMALL_BOX_B_LEFT_PX),
        namePrefix = "c",
      )
    val flow = TapFlow(document(boxA, boxB, boxC), config)
    val holdStart = t0 + QUICK_GAP_MILLIS
    val tapOnCAt = holdStart + LONG_HOLD_MILLIS + QUICK_GAP_MILLIS
    val secondTapOnAAt = tapOnCAt + QUICK_GAP_MILLIS
    flow.tap(downAt = t0, x = IN_BOX_A_X, y = IN_SMALL_BOXES_Y)
    flow.down(holdStart, x = IN_BOX_B_X, y = IN_SMALL_BOXES_Y)
    flow.up(holdStart + LONG_HOLD_MILLIS, x = IN_BOX_B_X, y = IN_SMALL_BOXES_Y)
    flow.tap(downAt = tapOnCAt, x = IN_BOX_A_X, y = IN_BOX_B_X)

    flow.tap(downAt = secondTapOnAAt, x = IN_BOX_A_X, y = IN_SMALL_BOXES_Y)

    assertEquals(listOf("aSingle", "bLong", "cSingle", "aDouble"), flow.ran)
  }

  @Test
  fun aTapRightAfterADoubleIsASingleAndStartsNewPairing() {
    val flow = TapFlow(combinedBox())
    flow.tap(downAt = t0)
    flow.tap(downAt = t0 + QUICK_GAP_MILLIS)

    flow.tap(downAt = t0 + 2 * QUICK_GAP_MILLIS)

    assertEquals(listOf("single", "double", "single"), flow.ran)
  }

  @Test
  fun twoTapsBeyondTheDoubleTapTimeoutAreTwoSingles() {
    val flow = TapFlow(combinedBox())

    flow.tap(downAt = t0)
    flow.tap(downAt = t0 + TAP_HOLD_MILLIS + DOUBLE_TAP_TIMEOUT_MILLIS + 1)

    assertEquals(listOf("single", "single"), flow.ran)
  }

  @Test
  fun twoTapsBeyondTheDoubleTapSlopAreTwoSingles() {
    val flow = TapFlow(combinedBox(frame = boxFrame(size = DOUBLE_TAP_SLOP_PX * 3)))

    flow.tap(downAt = t0, x = 0f, y = 0f)
    flow.tap(downAt = t0 + TAP_HOLD_MILLIS + 1, x = DOUBLE_TAP_SLOP_PX, y = 0f)

    assertEquals(listOf("single", "single"), flow.ran)
  }

  @Test
  fun aSingleThenALateSecondDownThenUpRunsSingleThenDouble() {
    // Up 0, down 290, up 350: inside the 300 ms timeout (:398).
    val flow = TapFlow(combinedBox())
    val firstUpAt = t0
    val secondDownAfterFirstUp = 290L
    val secondUpAfterFirstUp = 350L

    flow.tap(downAt = firstUpAt, holdMillis = 0)
    flow.down(firstUpAt + secondDownAfterFirstUp)
    flow.up(firstUpAt + secondUpAfterFirstUp)

    assertEquals(listOf("single", "double"), flow.ran)
  }

  @Test
  fun aDragInsideTheBoxPastTheTouchSlopClicksAtTheUpPosition() {
    val flow = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.CLICK, "click")))
    flow.down(t0)

    flow.move(t0 + 1, FAR_INSIDE_X, FAR_INSIDE_Y)
    flow.up(t0 + TAP_HOLD_MILLIS, FAR_INSIDE_X, FAR_INSIDE_Y)

    assertEquals(
      listOf(
        Fired(
          nodeKey = "box",
          name = "click",
          type = RcClickActionType.CLICK,
          localX = FAR_INSIDE_X,
          localY = FAR_INSIDE_Y,
        ),
      ),
      flow.fired,
    )
  }

  @Test
  fun leavingTheBoxAndComingBackDoesNotRestoreTheClick() {
    val flow = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.CLICK, "click")))
    flow.down(t0)

    flow.move(t0 + 1, OUTSIDE_X, INSIDE_Y)
    flow.move(t0 + 2, INSIDE_X, INSIDE_Y)
    flow.up(t0 + TAP_HOLD_MILLIS, INSIDE_X, INSIDE_Y)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aConsumedMoveInsideTheBoxCancelsTheClick() {
    val flow = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.CLICK, "click")))
    flow.down(t0)

    flow.move(t0 + 1, FAR_INSIDE_X, FAR_INSIDE_Y, consumed = true)
    flow.up(t0 + TAP_HOLD_MILLIS, FAR_INSIDE_X, FAR_INSIDE_Y)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aMoveFarInsideTheBoxBeforeTheDeadlineStillFiresTheLongPressAtTheDownPosition() {
    // :480-487 performs at mDownX, mDownY.
    val flow = TapFlow(combinedBox())
    flow.down(t0)

    flow.move(t0 + 1, FAR_INSIDE_X, FAR_INSIDE_Y)
    flow.up(t0 + LONG_HOLD_MILLIS, FAR_INSIDE_X, FAR_INSIDE_Y)

    assertEquals(
      listOf(
        Fired(
          nodeKey = "box",
          name = "long",
          type = RcClickActionType.LONG,
          localX = INSIDE_X,
          localY = INSIDE_Y,
        ),
      ),
      flow.fired,
    )
  }

  @Test
  fun leavingTheBoxBeforeTheDeadlineMeansNoLongPressAndNothingAtTheUp() {
    val flow = TapFlow(combinedBox())
    flow.down(t0)

    flow.move(t0 + 1, OUTSIDE_X, INSIDE_Y)
    flow.up(t0 + LONG_HOLD_MILLIS, OUTSIDE_X, INSIDE_Y)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aFiredLongPressIgnoresLeavingAndReturningAndTheUp() {
    // Deliberate difference, matches Compose TapGestureDetector.kt:147-150, :234-239; AndroidX
    // MultiClickModifierOperation2.java:350-355.
    val flow = TapFlow(combinedBox(), deliverWakes = true)
    flow.down(t0)
    flow.move(t0 + LONG_PRESS_TIMEOUT_MILLIS, INSIDE_X, INSIDE_Y)

    flow.move(t0 + LONG_PRESS_TIMEOUT_MILLIS + 1, OUTSIDE_X, INSIDE_Y)
    flow.move(t0 + LONG_PRESS_TIMEOUT_MILLIS + 2, INSIDE_X, INSIDE_Y)
    flow.up(t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("long"), flow.ran)
  }

  @Test
  fun aHoldOnASingleThenADragInsideTheBoxClicksAtTheUpPosition() {
    val flow = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single")))
    flow.down(t0)
    flow.move(t0 + LONG_PRESS_TIMEOUT_MILLIS + 1, FAR_INSIDE_X, FAR_INSIDE_Y)

    flow.up(t0 + LONG_HOLD_MILLIS, FAR_INSIDE_X, FAR_INSIDE_Y)

    assertEquals(
      listOf(
        Fired(
          nodeKey = "box",
          name = "single",
          type = RcClickActionType.SINGLE,
          localX = FAR_INSIDE_X,
          localY = FAR_INSIDE_Y,
        ),
      ),
      flow.fired,
    )
  }

  @Test
  fun aHoldOnASingleThenLeavingTheBoxRunsNothing() {
    val flow = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single")))
    flow.down(t0)
    flow.move(t0 + LONG_PRESS_TIMEOUT_MILLIS + 1, OUTSIDE_X, INSIDE_Y)

    flow.up(t0 + LONG_HOLD_MILLIS, OUTSIDE_X, INSIDE_Y)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aMoveInsideTheBoxDuringEitherTapOfADoubleChangesNothing() {
    val flow = TapFlow(combinedBox())

    flow.down(t0)
    flow.move(t0 + 1, FAR_INSIDE_X, FAR_INSIDE_Y)
    flow.up(t0 + TAP_HOLD_MILLIS, FAR_INSIDE_X, FAR_INSIDE_Y)
    flow.down(t0 + TAP_HOLD_MILLIS + 1, FAR_INSIDE_X, FAR_INSIDE_Y)
    flow.move(t0 + TAP_HOLD_MILLIS + 2, INSIDE_X, INSIDE_Y)
    flow.up(t0 + 2 * TAP_HOLD_MILLIS, INSIDE_X, INSIDE_Y)

    assertEquals(listOf("single", "double"), flow.ran)
  }

  @Test
  fun aSecondTapThatLeavesTheBoxFiresNothing() {
    val flow = TapFlow(combinedBox())
    flow.tap(downAt = t0)
    flow.down(t0 + TAP_HOLD_MILLIS + 1)

    flow.move(t0 + TAP_HOLD_MILLIS + 2, OUTSIDE_X, INSIDE_Y)
    flow.up(t0 + TAP_HOLD_MILLIS + 3, OUTSIDE_X, INSIDE_Y)

    assertEquals(listOf("single"), flow.ran)
  }

  @Test
  fun aPaintedPairedTapHeldPastTheLongPressTimeoutIsStillADouble() {
    // The second down is a candidate and consumes (:396-402), so LONG sees `consumed` and never
    // starts.
    val flow = TapFlow(combinedBox(), deliverWakes = true)
    flow.tap(downAt = t0)

    flow.down(t0 + QUICK_GAP_MILLIS)
    flow.up(t0 + QUICK_GAP_MILLIS + LONG_HOLD_MILLIS)

    assertEquals(listOf("single", "double"), flow.ran)
  }

  // Per-modifier state: what each modifier keeps of its own presses and taps.

  @Test
  fun aTapThenALongPressOnASingleLongBoxHasNothingToPairWith() {
    // No DOUBLE modifier, no first-tap state.
    val flow =
      TapFlow(
        node(
          "box",
          boxFrame(),
          modifier(RcClickActionType.SINGLE, "single"),
          modifier(RcClickActionType.LONG, "long"),
        ),
        deliverWakes = true,
      )
    flow.tap(downAt = t0)

    flow.down(t0 + QUICK_GAP_MILLIS)
    flow.up(t0 + QUICK_GAP_MILLIS + LONG_HOLD_MILLIS)

    assertEquals(listOf("single", "long"), flow.ran)
  }

  @Test
  fun anInnerSingleDoesNotGiveAnOuterDoubleTheHistoryOfAPressItNeverReceived() {
    // The outer DOUBLE ignores the consumed downs (:375-377), so no tap of it pairs.
    val inner = node("inner", boxFrame(), modifier(RcClickActionType.SINGLE, "innerSingle"))
    val outer =
      node(
        "outer",
        boxFrame(size = 2 * BOX_SIZE_PX),
        modifier(RcClickActionType.SINGLE, "outerSingle", boxFrame(size = 2 * BOX_SIZE_PX)),
        modifier(RcClickActionType.DOUBLE, "outerDouble", boxFrame(size = 2 * BOX_SIZE_PX)),
        children = listOf(inner),
      )
    val flow = TapFlow(document(outer))

    flow.tap(downAt = t0, x = FAR_INSIDE_X, y = FAR_INSIDE_Y)
    flow.tap(
      downAt = t0 + QUICK_GAP_MILLIS + TAP_HOLD_MILLIS,
      x = BEYOND_INNER_EDGE_PX,
      y = BEYOND_INNER_EDGE_PX,
    )

    assertEquals(listOf("innerSingle", "outerSingle"), flow.ran)
  }

  @Test
  fun anInnerSingleInAnOuterDoubleClicksTheInnerTwice() {
    val inner = node("inner", boxFrame(), modifier(RcClickActionType.SINGLE, "innerSingle"))
    val outer =
      node(
        "outer",
        boxFrame(size = 2 * BOX_SIZE_PX),
        modifier(RcClickActionType.DOUBLE, "outerDouble", boxFrame(size = 2 * BOX_SIZE_PX)),
        children = listOf(inner),
      )
    val flow = TapFlow(document(outer))

    flow.tap(downAt = t0)
    flow.tap(downAt = t0 + QUICK_GAP_MILLIS)

    assertEquals(listOf("innerSingle", "innerSingle"), flow.ran)
  }

  @Test
  fun aPressThatLeftAnInnerDoubleDoesNotKeepItsPairing() {
    // A cancelled press records no first tap (:415-417, :445-450, :489-492).
    val outerFrame = boxFrame(size = 2 * BOX_SIZE_PX)
    val inner = node("inner", boxFrame(), modifier(RcClickActionType.DOUBLE, "innerDouble"))
    val outer =
      node(
        "outer",
        outerFrame,
        modifier(RcClickActionType.SINGLE, "outerSingle", outerFrame),
        children = listOf(inner),
      )
    val flow = TapFlow(document(outer))
    flow.down(t0, NEAR_INNER_EDGE_X, INSIDE_Y)
    flow.move(t0 + TAP_HOLD_MILLIS, BEYOND_INNER_EDGE_PX, INSIDE_Y)
    flow.up(t0 + 2 * TAP_HOLD_MILLIS, BEYOND_INNER_EDGE_PX, INSIDE_Y)

    flow.tap(
      downAt = t0 + 2 * TAP_HOLD_MILLIS + QUICK_GAP_MILLIS,
      x = NEAR_INNER_EDGE_X,
      y = INSIDE_Y,
    )

    assertEquals(listOf("outerSingle", "outerSingle"), flow.ran)
  }

  @Test
  fun aFirstTapThatLeftTheBoxIsNotAFirstTapAndAnEarlierOneIsKept() {
    // :489-498 cancelPress keeps mHasFirstTap.
    val flow = TapFlow(combinedBox())
    flow.tap(downAt = t0)
    val leavingDownAt = t0 + TAP_HOLD_MILLIS + QUICK_GAP_MILLIS
    flow.down(leavingDownAt)
    flow.move(leavingDownAt + 1, OUTSIDE_X, INSIDE_Y)
    flow.up(leavingDownAt + 2, OUTSIDE_X, INSIDE_Y)

    flow.tap(downAt = t0 + TAP_HOLD_MILLIS + DOUBLE_TAP_TIMEOUT_MILLIS - 1)

    assertEquals(listOf("single", "double"), flow.ran)
  }

  @Test
  fun aHoldReleasedWithoutTheDeadlineIsALongPressAtTheDownPositionNotTheUpPosition() {
    // The long press due before the up fires ahead of it, in the frame the oracle paints before
    // every event (the condition this rule is pinned under), at the down position
    // (`MultiClickModifierOperation2.java:426-431`).
    val flow = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long")))
    flow.down(t0, INSIDE_X, INSIDE_Y)
    flow.move(t0 + 1, FAR_INSIDE_X, FAR_INSIDE_Y)

    flow.up(t0 + LONG_HOLD_MILLIS, FAR_INSIDE_X, FAR_INSIDE_Y)

    assertEquals(
      listOf(
        Fired(
          nodeKey = "box",
          name = "long",
          type = RcClickActionType.LONG,
          localX = INSIDE_X,
          localY = INSIDE_Y,
        ),
      ),
      flow.fired,
    )
  }

  @Test
  fun aHoldExactlyAtTheLongPressTimeoutReleasedWithoutTheDeadlineIsALongPress() {
    val flow = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long")))

    flow.down(t0)
    flow.up(t0 + LONG_PRESS_TIMEOUT_MILLIS)

    assertEquals(listOf("long"), flow.ran)
  }

  @Test
  fun aHoldOneMillisecondShortOfTheLongPressTimeoutIsNoLongPress() {
    val flow = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long")))

    flow.down(t0)
    flow.up(t0 + LONG_PRESS_TIMEOUT_MILLIS - 1)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aHoldOnASingleLongBoxWithAMissedDeadlineGivesTheSameLogAsADeliveredOne() {
    // The adapter's timer jitter does not change the result.
    val logs =
      listOf(false, true).map { deliverWakes ->
        val flow = TapFlow(combinedBox(), deliverWakes = deliverWakes)
        flow.down(t0)
        flow.up(t0 + LONG_HOLD_MILLIS)
        flow.tap(downAt = t0 + LONG_HOLD_MILLIS + QUICK_GAP_MILLIS)
        flow.fired
      }

    assertEquals(logs[0], logs[1])
  }

  @Test
  fun aMissedLongPressDeadlineFiresBeforeTheUpOfAnotherFingerRunsTheDeeperSingle() {
    // AndroidX oracle: a frame fires the due LONG (`MultiClickModifierOperation2.java:230-231,
    // 465-472`) before the up of the other finger runs the SINGLE
    // (`PointerInputRouter.java:290-329`).
    val flow =
      TapFlow(document(nested(outer = RcClickActionType.LONG, inner = RcClickActionType.SINGLE)))
    flow.down(t0, x = OUTER_ONLY_PX, y = OUTER_ONLY_PX)
    flow.down(t0 + TAP_HOLD_MILLIS, INSIDE_X, INSIDE_Y, pointer = 1)

    flow.up(t0 + LONG_HOLD_MILLIS, INSIDE_X, INSIDE_Y, pointer = 1)

    assertEquals(listOf("outer", "inner"), flow.ran)
  }

  @Test
  fun leavingOnlyTheNarrowLongLeavesTheWideSingleAClickAtTheUp() {
    // One machine per modifier, each cancelled by its own frame.
    val narrow = boxFrame(size = 2 * INSIDE_NARROW_BOX_PX)
    val wide = boxFrame(size = 2 * BOX_SIZE_PX)
    val inner = node("inner", narrow, modifier(RcClickActionType.LONG, "long", narrow))
    val outer =
      node(
        "outer",
        wide,
        modifier(RcClickActionType.SINGLE, "single", wide),
        children = listOf(inner),
      )
    val flow = TapFlow(document(outer))
    flow.down(t0, INSIDE_NARROW_BOX_PX, INSIDE_NARROW_BOX_PX)

    flow.move(t0 + TAP_HOLD_MILLIS, BEYOND_NARROW_BOX_X, INSIDE_NARROW_BOX_PX)
    flow.up(t0 + LONG_HOLD_MILLIS, BEYOND_NARROW_BOX_X, INSIDE_NARROW_BOX_PX)

    assertEquals(listOf("single"), flow.ran)
  }

  @Test
  fun leavingOnlyTheNarrowLongOfOneComponentLeavesItsWideSingleAClickAtTheUp() {
    val narrow = boxFrame(size = 2 * INSIDE_NARROW_BOX_PX)
    val wide = boxFrame(size = 2 * BOX_SIZE_PX)
    val box =
      node(
        "box",
        wide,
        modifier(RcClickActionType.SINGLE, "single", wide),
        modifier(RcClickActionType.LONG, "long", narrow),
      )
    val flow = TapFlow(document(box))
    flow.down(t0, INSIDE_NARROW_BOX_PX, INSIDE_NARROW_BOX_PX)

    flow.move(t0 + TAP_HOLD_MILLIS, BEYOND_NARROW_BOX_X, INSIDE_NARROW_BOX_PX)
    flow.up(t0 + LONG_HOLD_MILLIS, BEYOND_NARROW_BOX_X, INSIDE_NARROW_BOX_PX)

    assertEquals(listOf("single"), flow.ran)
  }

  @Test
  fun aLongModifierBeforeASingleOfTheSameComponentNeverStartsWhenHeld() {
    // The walk is last modifier first, so SINGLE consumes the down and LONG never starts
    // (PointerInputRouter.java:308-309; compose/remote/remote-core/doc/POINTER_INPUT.md:388-389).
    val flow =
      TapFlow(
        node(
          "box",
          boxFrame(),
          modifier(RcClickActionType.LONG, "long"),
          modifier(RcClickActionType.SINGLE, "single"),
        ),
      )

    flow.down(t0)
    flow.up(t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("single"), flow.ran)
  }

  @Test
  fun aDoubleModifierBeforeASingleOfTheSameComponentNeverSeesASecondTap() {
    // SINGLE, walked first, consumes both downs.
    val flow =
      TapFlow(
        node(
          "box",
          boxFrame(),
          modifier(RcClickActionType.DOUBLE, "double"),
          modifier(RcClickActionType.SINGLE, "single"),
        ),
      )

    flow.tap(downAt = t0)
    flow.tap(downAt = t0 + QUICK_GAP_MILLIS)

    assertEquals(listOf("single", "single"), flow.ran)
  }

  @Test
  fun tapsOnABThenAComeBackToAAsADouble() {
    // Each DOUBLE keeps its own first tap (A, B, A).
    val flow = TapFlow(document(smallBoxA(), smallBoxB()))

    flow.tap(downAt = t0, x = IN_BOX_A_X, y = IN_SMALL_BOXES_Y)
    flow.tap(downAt = t0 + QUICK_GAP_MILLIS, x = IN_BOX_B_X, y = IN_SMALL_BOXES_Y)
    flow.tap(downAt = t0 + 2 * QUICK_GAP_MILLIS, x = IN_BOX_A_X, y = IN_SMALL_BOXES_Y)

    assertEquals(listOf("aSingle", "bSingle", "aDouble"), flow.ran)
  }

  @Test
  fun aSecondTapOnAnotherDoubleDoesNotPairWithTheFirst() {
    val flow = TapFlow(document(smallBoxA(), smallBoxB()))

    flow.tap(downAt = t0, x = IN_BOX_A_X, y = IN_SMALL_BOXES_Y)
    flow.tap(downAt = t0 + QUICK_GAP_MILLIS, x = IN_BOX_B_X, y = IN_SMALL_BOXES_Y)

    assertEquals(listOf("aSingle", "bSingle"), flow.ran)
  }

  @Test
  fun aMoveToMinusOneMinusOneIsOutsideThePointerBounds() {
    // ClickModifierOperation2.java:243-245; no point is special on the pointer path.
    val flow = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single")))
    flow.down(t0)

    flow.move(t0 + 1, -1f, -1f)
    flow.up(t0 + TAP_HOLD_MILLIS)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aTapAtTheLeftAndTopEdgeIsInsideAndAtTheRightAndBottomEdgeIsOutside() {
    val flow = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single")))

    flow.tap(downAt = t0, x = 0f, y = 0f)
    flow.tap(downAt = t0 + LONG_HOLD_MILLIS, x = BOX_SIZE_PX, y = BOX_SIZE_PX)

    assertEquals(listOf("single"), flow.ran)
  }

  @Test
  fun aFrameThatMovesBetweenDownAndMoveCancelsTheClickByTheLiveFrame() {
    // Bounds are read from the live frame of each event (PointerInputRouter.java:235-237).
    val flow =
      TapFlow(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single", boxFrame())))
    flow.down(t0)
    flow.relayout(
      node(
        "box",
        boxFrame(left = 60f),
        modifier(RcClickActionType.SINGLE, "single", boxFrame(left = 60f)),
      ),
    )

    flow.move(t0 + 1, INSIDE_X, INSIDE_Y)
    flow.up(t0 + TAP_HOLD_MILLIS)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aFrameThatMovesBetweenDownAndUpWithNoMoveStillClicksAtTheLiveLocalPosition() {
    val flow =
      TapFlow(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single", boxFrame())))
    flow.down(t0)
    val shiftedFrame = boxFrame(left = FRAME_SHIFT_PX, size = 2 * BOX_SIZE_PX)
    flow.relayout(
      node("box", shiftedFrame, modifier(RcClickActionType.SINGLE, "single", shiftedFrame)),
    )

    flow.up(t0 + TAP_HOLD_MILLIS)

    assertEquals(
      listOf(
        Fired(
          nodeKey = "box",
          name = "single",
          type = RcClickActionType.SINGLE,
          localX = INSIDE_X - FRAME_SHIFT_PX,
          localY = INSIDE_Y,
        ),
      ),
      flow.fired,
    )
  }

  @Test
  fun aPressWithNoClickModifierOnItsPathIsNotClaimedAndRunsNothing() {
    val flow = TapFlow(document(node("plain", boxFrame())))

    val claimed = flow.down(t0)
    flow.up(t0 + TAP_HOLD_MILLIS)

    assertFalse(claimed)
    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aPressOnAPathWithAClickModifierIsClaimedAndALongOnlyPathIsToo() {
    // PointerInputRouter.java:57-63, :383: the LONG observes the down without consuming it.
    val single = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single")))
    val long = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long")))

    assertTrue(single.down(t0))
    assertTrue(long.down(t0))
  }

  @Test
  fun anUnclaimedPressHasNoDeadlineAndKeepsThePairingOfTheLastTap() {
    val flow = TapFlow(combinedBox())
    flow.tap(downAt = t0)
    flow.down(t0 + 2 * TAP_HOLD_MILLIS, x = OUTSIDE_EVERY_BOX_PX, y = OUTSIDE_EVERY_BOX_PX)
    flow.up(t0 + 3 * TAP_HOLD_MILLIS, x = OUTSIDE_EVERY_BOX_PX, y = OUTSIDE_EVERY_BOX_PX)

    assertNull(flow.wakeAtMillis)
    flow.tap(downAt = t0 + QUICK_GAP_MILLIS)

    assertEquals(listOf("single", "double"), flow.ran)
  }

  @Test
  fun aDownAsksToBeWokenAtTheLongPressTimeoutAndTheUpClearsIt() {
    val flow = TapFlow(combinedBox())

    flow.down(t0)
    val whileHeld = flow.wakeAtMillis
    flow.up(t0 + TAP_HOLD_MILLIS)

    assertEquals(t0 + LONG_PRESS_TIMEOUT_MILLIS, whileHeld)
    assertNull(flow.wakeAtMillis)
  }

  @Test
  fun aPairedDownAsksForNoWakeBecauseTheDoubleOwnsThePress() {
    val flow = TapFlow(combinedBox())
    flow.tap(downAt = t0)

    flow.down(t0 + QUICK_GAP_MILLIS)

    assertNull(flow.wakeAtMillis)
  }

  @Test
  fun aWakeBeforeTheDeadlineDoesNothingAndTheDueOneFiresOnce() {
    val flow = TapFlow(combinedBox())
    flow.down(t0)

    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS - 1)
    val early = flow.ran
    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS)
    flow.wake(t0 + LONG_HOLD_MILLIS)

    assertEquals(emptyList(), early)
    assertEquals(listOf("long"), flow.ran)
  }

  @Test
  fun aCancelClearsTheDeadlineAndALateWakeDoesNotFireInTheNextPress() {
    val flow = TapFlow(combinedBox())
    flow.down(t0)
    flow.cancel(t0 + TAP_HOLD_MILLIS)
    flow.down(t0 + QUICK_GAP_MILLIS)

    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aCancelledPressRunsNothingEvenIfAnUpFollows() {
    val flow = TapFlow(combinedBox())
    flow.down(t0)

    flow.cancel(t0 + TAP_HOLD_MILLIS)
    flow.up(t0 + TAP_HOLD_MILLIS)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun anUpWithNoPressAndASecondUpRunNothing() {
    val flow = TapFlow(combinedBox())

    flow.up(t0)
    flow.tap(downAt = t0 + LONG_HOLD_MILLIS)
    flow.up(t0 + 2 * LONG_HOLD_MILLIS)

    assertEquals(listOf("single"), flow.ran)
  }

  @Test
  fun aTapAfterAFiredLongPressThatTheCancelEnded() {
    val flow = TapFlow(combinedBox(), deliverWakes = true)
    flow.down(t0)
    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS)
    flow.cancel(t0 + LONG_PRESS_TIMEOUT_MILLIS + 1)

    flow.tap(downAt = t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("long", "single"), flow.ran)
  }

  private fun smallBoxA() =
    combinedBox(key = "a", frame = boxFrame(size = SMALL_BOX_PX), namePrefix = "a")

  private fun smallBoxB() =
    combinedBox(
      key = "b",
      frame = boxFrame(size = SMALL_BOX_PX, left = SMALL_BOX_B_LEFT_PX),
      namePrefix = "b",
    )

  private companion object {
    /** Two 50 px boxes side by side, 10 px apart, and a tap in the middle of each. */
    const val SMALL_BOX_PX = 50f
    const val SMALL_BOX_B_LEFT_PX = 60f
    const val IN_BOX_A_X = 25f
    const val IN_BOX_B_X = 85f
    const val IN_SMALL_BOXES_Y = 25f

    /** A double-tap timeout past the long-press timeout, and a box wide enough for the far hold. */
    const val LONG_DOUBLE_TAP_TIMEOUT_MILLIS = 1000L
    const val WIDE_BOX_PX = 3 * BOX_SIZE_PX
    const val FIRST_TAP_X = 20f

    /** Further than the double-tap slop (100 px) from [FIRST_TAP_X]. */
    const val FAR_HOLD_X = 170f
  }
}
