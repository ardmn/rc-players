package ee.schimke.composeai.rcplayer.runtime

import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * Several fingers on one router, each on its own path as in AndroidX's `PointerInputRouter`
 * (`PointerInputRouter.java:189-205`). Rows M1-M7 of the T3b algorithm doc.
 */
class RcPointerRouterPointersTest {
  private val t0 = PLAYER_UPTIME_MILLIS
  private val firstFinger = 0
  private val secondFinger = 1
  private val secondBoxX = SECOND_BOX_LEFT_PX + INSIDE_X
  private val secondFingerDownAt = t0 + SECOND_FINGER_DOWN_DELAY_MILLIS
  private val secondFingerUpAt = t0 + SECOND_FINGER_UP_DELAY_MILLIS
  private val firstFingerUpAt = t0 + FIRST_FINGER_UP_DELAY_MILLIS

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
    flow.up(firstFingerUpAt, x = OUTSIDE_X, y = INSIDE_Y, pointer = secondFinger)
    flow.up(firstFingerUpAt + TAP_HOLD_MILLIS, pointer = firstFinger)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aLongHeldByOneFingerDoesNotForgetTheFirstTapOfADoubleOnAnotherFingersPath() {
    // D-1 is per pointer: the LONG fires on the first finger's path only.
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

    flow.tap(
      t0 + LONG_PRESS_TIMEOUT_MILLIS + SECOND_FINGER_DOWN_DELAY_MILLIS,
      x = secondBoxX,
      pointer = secondFinger,
    )
    flow.up(t0 + LONG_HOLD_MILLIS, pointer = firstFinger)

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

    /** The second finger lands, then lifts, and the first lifts last, all within one tap hold. */
    const val SECOND_FINGER_DOWN_DELAY_MILLIS = 5L
    const val SECOND_FINGER_UP_DELAY_MILLIS = 10L
    const val FIRST_FINGER_UP_DELAY_MILLIS = 20L
  }
}
