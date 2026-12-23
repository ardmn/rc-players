package ee.schimke.composeai.rcplayer.runtime

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

/**
 * Several fingers on one router, each on its own path as in AndroidX's `PointerInputRouter`
 * (`PointerInputRouter.java:189-205`). Rows M1-M10 of the T3b algorithm doc.
 */
class RcPointerRouterPointersTest {
  private val t0 = PLAYER_UPTIME_MILLIS
  private val firstFinger = 0
  private val secondFinger = 1
  private val secondBoxX = SECOND_BOX_LEFT_PX + INSIDE_X
  private val secondFingerDownAt = t0 + SECOND_FINGER_DOWN_DELAY_MILLIS
  private val secondFingerUpAt = t0 + SECOND_FINGER_UP_DELAY_MILLIS
  private val firstFingerUpAt = t0 + FIRST_FINGER_UP_DELAY_MILLIS
  private val secondFingerUpAfterMoveAt = t0 + SECOND_FINGER_UP_AFTER_MOVE_DELAY_MILLIS
  private val secondFingerLateUpAt = firstFingerUpAt + TAP_HOLD_MILLIS

  @Test
  fun twoFingersOnTwoClickTargetsEachClickAtTheirOwnUp() {
    val flow = TapFlow(document(clickBox("a"), clickBox("b", left = SECOND_BOX_LEFT_PX)))

    flow.down(t0, pointer = firstFinger)
    flow.down(secondFingerDownAt, x = secondBoxX, pointer = secondFinger)
    flow.up(secondFingerUpAt, x = secondBoxX, pointer = secondFinger)
    flow.up(firstFingerUpAt, pointer = firstFinger)

    assertEquals(listOf("b", "a"), flow.ran)
  }

  @Test
  fun aSecondFingerOnAPressedClickClicksAtItsUpAndTheFirstFingersUpDoesNothing() {
    // ClickModifierOperation2.java:213-217: the first up while pressed clicks and ends the press.
    val flow = TapFlow(clickBox("box"))
    flow.down(t0, pointer = firstFinger)
    flow.down(secondFingerDownAt, pointer = secondFinger)

    flow.up(secondFingerUpAt, pointer = secondFinger)
    val afterSecondUp = flow.ran
    flow.up(firstFingerUpAt, pointer = firstFinger)

    assertEquals(listOf("click"), afterSecondUp, "the second finger's up")
    assertEquals(listOf("click"), flow.ran)
  }

  @Test
  fun aSecondFingerLeavingAPressedClickBoxCancelsTheClick() {
    // ClickModifierOperation2.java:219-226: a move of any routed pointer that leaves the box
    // cancels the press.
    val flow = TapFlow(clickBox("box"))
    flow.down(t0, pointer = firstFinger)
    flow.down(secondFingerDownAt, pointer = secondFinger)

    flow.move(secondFingerUpAt, x = OUTSIDE_X, y = INSIDE_Y, pointer = secondFinger)
    flow.up(secondFingerUpAfterMoveAt, x = OUTSIDE_X, y = INSIDE_Y, pointer = secondFinger)
    flow.up(firstFingerUpAt, pointer = firstFinger)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aLongHeldByOneFingerDoesNotForgetTheFirstTapOfADoubleOnAnotherFingersPath() {
    // A fired LONG makes only its own finger's path forget first taps: the LONG fires on the first
    // finger's path only.
    val boxB = boxFrame(left = SECOND_BOX_LEFT_PX)
    val flow =
      TapFlow(
        document(
          node("a", boxFrame(), modifier(RcClickActionType.LONG, "aLong")),
          node(
            "b",
            boxB,
            modifier(RcClickActionType.SINGLE, "bSingle", boxB),
            modifier(RcClickActionType.DOUBLE, "bDouble", boxB),
          ),
        ),
        deliverWakes = true,
      )
    flow.down(t0, pointer = firstFinger)
    flow.tap(t0 + FIRST_TAP_OF_B_MILLIS, x = secondBoxX, pointer = secondFinger)

    // B's second tap is still held when A's LONG fires at t0 + LONG_PRESS_TIMEOUT_MILLIS.
    flow.down(t0 + SECOND_TAP_OF_B_MILLIS, x = secondBoxX, pointer = secondFinger)
    flow.up(t0 + SECOND_TAP_OF_B_UP_MILLIS, x = secondBoxX, pointer = secondFinger)
    flow.up(t0 + LONG_HOLD_MILLIS, pointer = firstFinger)

    assertEquals(listOf("bSingle", "aLong", "bDouble"), flow.ran)
  }

  @Test
  fun aLongOfOneFingerKeepsTheFirstTapOfADoubleWhenAnotherFingersSecondPressIsCancelled() {
    // A's LONG forgets only A's path, so B's third tap still completes the DOUBLE
    // (AndroidX oracle).
    val boxB = boxFrame(left = SECOND_BOX_LEFT_PX)
    val flow =
      TapFlow(
        document(
          node("a", boxFrame(), modifier(RcClickActionType.LONG, "aLong")),
          node(
            "b",
            boxB,
            modifier(RcClickActionType.SINGLE, "bSingle", boxB),
            modifier(RcClickActionType.DOUBLE, "bDouble", boxB),
          ),
        ),
        deliverWakes = true,
      )
    flow.down(t0, pointer = firstFinger)
    flow.tap(t0 + FIRST_TAP_OF_B_MILLIS, x = secondBoxX, pointer = secondFinger)
    flow.down(t0 + SECOND_TAP_OF_B_MILLIS, x = secondBoxX, pointer = secondFinger)
    val afterLongDeadline = t0 + LONG_PRESS_TIMEOUT_MILLIS + 1
    flow.cancel(afterLongDeadline)

    flow.tap(afterLongDeadline + 1, x = secondBoxX, pointer = secondFinger)

    assertEquals(listOf("bSingle", "aLong", "bDouble"), flow.ran)
  }

  @Test
  fun aSecondFingerOnAPressedInnerSinglePressesTheOuterSingleOnItsOwnPath() {
    // The inner SINGLE ignores the second down and returns NOT_CONSUMED (:375-377), so it
    // bubbles to the outer SINGLE on that finger's path.
    val flow = TapFlow(nested(outer = RcClickActionType.SINGLE, inner = RcClickActionType.SINGLE))
    flow.down(t0, pointer = firstFinger)
    flow.down(secondFingerDownAt, pointer = secondFinger)

    flow.up(secondFingerUpAt, pointer = secondFinger)
    val afterSecondUp = flow.ran
    flow.up(firstFingerUpAt, pointer = firstFinger)

    assertEquals(listOf("outer"), afterSecondUp, "the second finger's up")
    assertEquals(listOf("outer", "inner"), flow.ran)
  }

  @Test
  fun aTapOfAnotherFingerPairsWithTheFirstTapOfADouble() {
    val flow =
      TapFlow(
        node(
          "box",
          boxFrame(),
          modifier(RcClickActionType.SINGLE, "single"),
          modifier(RcClickActionType.DOUBLE, "double"),
        ),
      )
    flow.tap(t0, pointer = firstFinger)

    flow.tap(t0 + QUICK_GAP_MILLIS, pointer = secondFinger)

    assertEquals(listOf("single", "double"), flow.ran)
  }

  @Test
  fun aConsumedMoveOfAnotherFingerInAChildEndsTheParentsSinglePressOfTheFirstFinger() {
    // MultiClickModifierOperation2.java:328-334 cancels on a consumed move with no pointer id; the
    // parent is on B's path as well (PointerInputRouter.java:189-205).
    val parentFrame = boxFrame(size = 2 * BOX_SIZE_PX)
    val flow =
      TapFlow(
        node(
          "parent",
          parentFrame,
          modifier(RcClickActionType.SINGLE, "parent", parentFrame),
          children = listOf(node("child", boxFrame())),
        ),
      )
    flow.down(t0, x = OUTER_ONLY_PX, y = OUTER_ONLY_PX, pointer = firstFinger)
    flow.down(secondFingerDownAt, pointer = secondFinger)

    flow.move(
      secondFingerUpAt,
      x = CHILD_X_OF_THE_SECOND_FINGER_PX,
      y = INSIDE_Y,
      consumed = true,
      pointer = secondFinger,
    )
    flow.up(firstFingerUpAt, x = OUTER_ONLY_PX, y = OUTER_ONLY_PX, pointer = firstFinger)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun anUnconsumedMoveOfAnotherFingerOutOfTheBoxKeepsASinglePress() {
    // MultiClickModifierOperation2.java:351: a move cancels only when isPressed(its pointer id).
    assertEquals(listOf("single"), ranWhenAnotherFingerMovesOut(RcClickActionType.SINGLE, false))
  }

  @Test
  fun anUnconsumedMoveOfAnotherFingerOutOfTheBoxKeepsALongPress() {
    assertEquals(listOf("long"), ranWhenAnotherFingerMovesOut(RcClickActionType.LONG, false))
  }

  @Test
  fun anUnconsumedMoveOfAnotherFingerOutOfTheBoxKeepsASecondTapOfADouble() {
    assertEquals(listOf("double"), ranWhenAnotherFingerMovesOut(RcClickActionType.DOUBLE, false))
  }

  @Test
  fun aConsumedMoveOfAnotherFingerEndsASinglePress() {
    assertEquals(emptyList(), ranWhenAnotherFingerMovesOut(RcClickActionType.SINGLE, true))
  }

  @Test
  fun aConsumedMoveOfAnotherFingerEndsALongPress() {
    assertEquals(emptyList(), ranWhenAnotherFingerMovesOut(RcClickActionType.LONG, true))
  }

  @Test
  fun aConsumedMoveOfAnotherFingerEndsASecondTapOfADouble() {
    assertEquals(emptyList(), ranWhenAnotherFingerMovesOut(RcClickActionType.DOUBLE, true))
  }

  @Test
  fun theUpOfAnotherFingerReturnsALongPressThatIsDueFirstAndThenItsOwnClick() {
    // Rule 8: every event delivers the due deadlines of the whole held tree before its own walk.
    val clickFrame = boxFrame(left = SECOND_BOX_LEFT_PX)
    val flow =
      TapFlow(
        document(
          node("a", boxFrame(), modifier(RcClickActionType.LONG, "aLong")),
          node("b", clickFrame, modifier(RcClickActionType.CLICK, "bClick", clickFrame)),
        ),
      )
    flow.down(t0, pointer = firstFinger)
    flow.down(secondFingerDownAt, x = secondBoxX, pointer = secondFinger)

    flow.up(t0 + LONG_HOLD_MILLIS, x = secondBoxX, pointer = secondFinger)

    assertEquals(listOf("aLong", "bClick"), flow.ran)
  }

  @Test
  fun aCancelWithTwoFingersDownClicksNothingAtEitherUp() {
    val flow = TapFlow(document(clickBox("a"), clickBox("b", left = SECOND_BOX_LEFT_PX)))
    flow.down(t0, pointer = firstFinger)
    flow.down(secondFingerDownAt, x = secondBoxX, pointer = secondFinger)

    flow.cancel(secondFingerUpAt)
    flow.up(firstFingerUpAt, pointer = firstFinger)
    flow.up(secondFingerLateUpAt, x = secondBoxX, pointer = secondFinger)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aCancelWithTwoFingersDownEndsALongPressOfEach() {
    val boxB = boxFrame(left = SECOND_BOX_LEFT_PX)
    val flow =
      TapFlow(
        document(
          node("a", boxFrame(), modifier(RcClickActionType.LONG, "aLong")),
          node("b", boxB, modifier(RcClickActionType.LONG, "bLong", boxB)),
        ),
        deliverWakes = true,
      )
    flow.down(t0, pointer = firstFinger)
    flow.down(secondFingerDownAt, x = secondBoxX, pointer = secondFinger)

    flow.cancel(secondFingerUpAt)
    flow.up(t0 + LONG_HOLD_MILLIS, pointer = firstFinger)
    flow.up(t0 + LONG_HOLD_MILLIS, x = secondBoxX, pointer = secondFinger)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aClickPressedByThreeFingersClicksAtTheFirstUpWhateverTheOrderOfRelease() {
    // ClickModifierOperation2.java:213-217; the fingers are released in reverse order of landing.
    val flow = TapFlow(clickBox("box"))
    flow.down(t0, pointer = 0)
    flow.down(secondFingerDownAt, pointer = 1)
    flow.down(secondFingerDownAt + 1, pointer = 2)

    flow.up(secondFingerUpAt, pointer = 2)
    flow.up(secondFingerUpAt + 1, pointer = 1)
    flow.up(secondFingerUpAt + 2, pointer = 0)

    assertEquals(listOf("click"), flow.ran)
  }

  @Test
  fun aFingerThatLandsAfterEveryEarlierFingerIsUpPressesTheClickAgain() {
    val flow = TapFlow(clickBox("box"))
    flow.down(t0, pointer = 0)
    flow.down(secondFingerDownAt, pointer = 1)
    flow.up(secondFingerUpAt, pointer = 1)
    flow.up(firstFingerUpAt, pointer = 0)

    flow.tap(t0 + LONG_HOLD_MILLIS, pointer = 2)

    assertEquals(listOf("click", "click"), flow.ran)
  }

  @Test
  fun aDownWhoseConsumerIsOnAnotherFingersPathOnlyIsRejected() {
    val flow = TapFlow(document(clickBox("a"), clickBox("b", left = SECOND_BOX_LEFT_PX)))
    flow.down(t0, pointer = firstFinger)

    assertFailsWith<IllegalArgumentException> {
      flow.down(secondFingerDownAt, x = secondBoxX, consumedAt = "a", pointer = secondFinger)
    }
  }

  @Test
  fun aThirtyThirdFingerIsRejectedAndTheThirtySecondFingersUpStillClicks() {
    // Pointer ids are 0..31 (HitPathTrackerTest.kt:595); the adapter hands each finger a slot.
    val flow = TapFlow(clickBox("box"))
    repeat(MAX_FINGERS) { flow.down(t0 + it, pointer = it) }

    assertFailsWith<IllegalArgumentException> { flow.down(t0 + MAX_FINGERS, pointer = MAX_FINGERS) }
    flow.up(t0 + LONG_HOLD_MILLIS, pointer = MAX_FINGERS - 1)

    assertEquals(listOf("click"), flow.ran)
  }

  /**
   * A presses [type]'s modifier of one box (a DOUBLE: its second tap); B lands in the box, then
   * moves out of it with [consumed] as given; A lets go after the long-press timeout. What ran.
   */
  private fun ranWhenAnotherFingerMovesOut(
    type: RcClickActionType,
    consumed: Boolean,
  ): List<String> {
    val name = type.name.lowercase()
    val flow = TapFlow(node("box", boxFrame(), modifier(type, name)), deliverWakes = true)
    if (type == RcClickActionType.DOUBLE) flow.tap(t0, pointer = firstFinger)
    val pressAt = t0 + QUICK_GAP_MILLIS
    flow.down(pressAt, pointer = firstFinger)
    flow.down(pressAt + SECOND_FINGER_DOWN_DELAY_MILLIS, pointer = secondFinger)

    flow.move(
      pressAt + SECOND_FINGER_UP_DELAY_MILLIS,
      x = OUTSIDE_X,
      y = INSIDE_Y,
      consumed = consumed,
      pointer = secondFinger,
    )
    flow.up(pressAt + LONG_HOLD_MILLIS, pointer = firstFinger)

    return flow.ran
  }

  private fun clickBox(key: String, left: Float = 0f): RectNode {
    val frame = boxFrame(left = left)
    return node(
      key,
      frame,
      modifier(RcClickActionType.CLICK, if (key == "box") "click" else key, frame),
    )
  }

  private companion object {
    /**
     * Finishes B's first tap before A's long press is due and well inside the double-tap timeout.
     */
    const val FIRST_TAP_OF_B_MILLIS = 200L

    /** B's second tap lands and lifts around A's long press, which is due at 500. */
    const val SECOND_TAP_OF_B_MILLIS = 480L
    const val SECOND_TAP_OF_B_UP_MILLIS = 520L

    /** A point inside the child, where the second finger moves; the first finger is outside it. */
    const val CHILD_X_OF_THE_SECOND_FINGER_PX = INSIDE_X + 1

    /** Pointer ids are 0..31, so this many fingers fit. */
    const val MAX_FINGERS = 32

    /** The second finger lands, then lifts, and the first lifts last, all within one tap hold. */
    const val SECOND_FINGER_DOWN_DELAY_MILLIS = 5L
    const val SECOND_FINGER_UP_DELAY_MILLIS = 10L
    const val SECOND_FINGER_UP_AFTER_MOVE_DELAY_MILLIS = 15L
    const val FIRST_FINGER_UP_DELAY_MILLIS = 20L
  }
}
