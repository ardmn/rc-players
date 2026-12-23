package ee.schimke.composeai.rcplayer.runtime

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse

/**
 * What the router does with a second down while a press is held, with a node that left the layout,
 * and with a layout or config it cannot key or time (`MultiClickModifierOperation2.java:375-377`).
 */
class RcPointerRouterInputTest {
  private val t0 = PLAYER_UPTIME_MILLIS

  @Test
  fun aDownWhileAPressIsHeldIsIgnoredAndTheFirstPressCompletesAtTheUp() {
    // MultiClickModifierOperation2.java:375-377 ignores a down while pressed, so the long press
    // is timed from the first down.
    val flow = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long")))
    flow.down(t0)
    val secondDownAt = t0 + LONG_PRESS_TIMEOUT_MILLIS - TIMEOUT_MARGIN_MILLIS

    flow.down(secondDownAt, x = FAR_INSIDE_X, y = FAR_INSIDE_Y, pointer = 1)
    flow.up(t0 + LONG_PRESS_TIMEOUT_MILLIS + TIMEOUT_MARGIN_MILLIS)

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
  fun aDownOfAnotherFingerOnTheBackgroundWhileAClickIsHeldIsNotClaimed() {
    // AndroidX oracle: the walk of the second finger holds no handler (`PointerInputRouter.java:
    // 189-205`), so its down is not dispatched.
    val router =
      routerOn(
        androidxDefaultConfig,
        document(node("box", boxFrame(), modifier(RcClickActionType.CLICK, "click"))),
      )
    router.down(timeMillis = t0, x = INSIDE_X, y = INSIDE_Y)

    val second =
      router.down(timeMillis = t0 + 1, x = OUTSIDE_EVERY_BOX_PX, y = OUTSIDE_EVERY_BOX_PX)

    assertFalse(second.isClaimed)
  }

  @Test
  fun aDownWhoseConsumerIsOnTheHeldPathAndNotOnItsOwnHitPathIsAccepted() {
    val router =
      routerOn(
        androidxDefaultConfig,
        document(node("box", boxFrame(), modifier(RcClickActionType.CLICK, "click"))),
      )
    router.down(timeMillis = t0, x = INSIDE_X, y = INSIDE_Y)

    val second =
      router.down(
        timeMillis = t0 + 1,
        x = OUTSIDE_EVERY_BOX_PX,
        y = OUTSIDE_EVERY_BOX_PX,
        consumedAt = "box",
        consumerPosition = 0,
      )

    assertEquals(emptyList(), second.fired)
  }

  @Test
  fun aSecondDownIntoAdjacentLongBoxesFiresThemInPaintOrderWhateverTheInsertionOrder() {
    // LayoutComponent.java:849-875 paints children in order, so the first box is checked first.
    // The oracle paints a frame before the up and it fires every due LONG: both fire, first box
    // first (the condition this rule is pinned under).
    val firstFrame = boxFrame()
    val secondFrame = boxFrame(left = SECOND_BOX_LEFT_PX)
    val flow =
      TapFlow(
        document(
          node("first", firstFrame, modifier(RcClickActionType.LONG, "firstLong", firstFrame)),
          node("second", secondFrame, modifier(RcClickActionType.LONG, "secondLong", secondFrame)),
        ),
      )
    flow.down(t0)
    flow.down(t0 + QUICK_GAP_MILLIS, x = SECOND_BOX_LEFT_PX + INSIDE_X, y = INSIDE_Y, pointer = 1)

    flow.up(t0 + LONG_HOLD_MILLIS + QUICK_GAP_MILLIS, x = INSIDE_X, y = INSIDE_Y)

    assertEquals(listOf("firstLong", "secondLong"), flow.ran)
  }

  @Test
  fun aDownBeforeTheLastEventTimeIsReadAtTheLastEventTime() {
    val flow = TapFlow(document(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "tap"))))
    flow.tap(downAt = t0)

    flow.down(t0)
    flow.up(t0 + QUICK_GAP_MILLIS)

    assertEquals(listOf("tap", "tap"), flow.ran)
  }

  @Test
  fun anEventBeforeTheLastEventTimeStillFiresALongPressThatWasDueWhileHidden() {
    val shown = document(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long")))
    val hidden =
      document(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long"), visible = false))
    val flow = TapFlow(shown)
    flow.down(t0)
    flow.relayout(hidden)
    flow.move(t0 + LONG_HOLD_MILLIS, INSIDE_X, INSIDE_Y)
    flow.relayout(shown)

    flow.move(t0 + TAP_HOLD_MILLIS, INSIDE_X, INSIDE_Y)

    assertEquals(listOf("long"), flow.ran)
  }

  @Test
  fun aNegativeConsumerPositionIsRefusedAndChangesNothing() {
    val flow = TapFlow(document(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "tap"))))
    flow.down(t0)

    assertFailsWith<IllegalArgumentException> {
      flow.up(t0 + TAP_HOLD_MILLIS, consumedAt = "box", consumerPosition = -1)
    }
    flow.up(t0 + TAP_HOLD_MILLIS)

    assertEquals(listOf("tap"), flow.ran)
  }

  // A refused argument changes nothing, so the call can be repeated with a valid one.

  @Test
  fun anUpWithAConsumerOffThePathThrowsBeforeItDeliversTheLongPressDeadline() {
    val flow = TapFlow(document(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long"))))
    flow.down(t0)
    val upAfterTimeout = t0 + LONG_HOLD_MILLIS

    assertFailsWith<IllegalArgumentException> { flow.up(upAfterTimeout, consumedAt = "ghost") }
    flow.up(upAfterTimeout)

    assertEquals(listOf("long"), flow.ran)
  }

  @Test
  fun aDownWithAConsumerOffThePathThrowsBeforeItDeliversTheLongPressDeadline() {
    val flow = TapFlow(document(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long"))))
    flow.down(t0)
    val downAfterTimeout = t0 + LONG_HOLD_MILLIS

    assertFailsWith<IllegalArgumentException> {
      flow.down(downAfterTimeout, consumedAt = "ghost", pointer = 1)
    }
    flow.up(downAfterTimeout)

    assertEquals(listOf("long"), flow.ran)
  }

  // A second down while a press is held joins the press path (PointerInputRouter.java:134-136 and
  // HitPathTracker.java:168-181); each modifier then decides for itself.

  @Test
  fun aDownOnAnotherNodeWhileALongPressIsHeldRunsThatNodesClickAtTheUp() {
    val farBox = boxFrame(left = SECOND_BOX_LEFT_PX)
    val farX = INSIDE_X + SECOND_BOX_LEFT_PX
    val flow =
      TapFlow(
        document(
          node("held", boxFrame(), modifier(RcClickActionType.LONG, "long")),
          node("other", farBox, modifier(RcClickActionType.CLICK, "click", farBox)),
        ),
      )
    flow.down(t0)

    flow.down(t0 + QUICK_GAP_MILLIS, x = farX, y = INSIDE_Y, pointer = 1)
    flow.up(t0 + QUICK_GAP_MILLIS + TAP_HOLD_MILLIS, x = farX, y = INSIDE_Y, pointer = 1)

    assertEquals(listOf("click"), flow.ran)
  }

  @Test
  fun aSecondDownOnTheSameLongModifierDoesNotRestartItsTimeout() {
    // MultiClickModifierOperation2.java:375-377 ignores a down while pressed.
    val flow = TapFlow(document(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long"))))
    flow.down(t0)

    flow.down(t0 + LONG_HOLD_MILLIS - TIMEOUT_MARGIN_MILLIS, pointer = 1)
    flow.up(t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("long"), flow.ran)
  }

  @Test
  fun aNodeThatLeftTheLayoutWhileNoPressWasHeldAndCameBackKeepsItsFirstTap() {
    fun layout() = document(node("box", boxFrame(), modifier(RcClickActionType.DOUBLE, "double")))
    val flow = TapFlow(layout())
    flow.tap(downAt = t0)

    flow.relayout(document())
    flow.relayout(layout())
    flow.tap(downAt = t0 + QUICK_GAP_MILLIS)

    assertEquals(listOf("double"), flow.ran)
  }

  @Test
  fun aNodeThatLeftTheLayoutDuringAnotherPressAndCameBackKeepsItsFirstTap() {
    val doubleBox = node("double", boxFrame(), modifier(RcClickActionType.DOUBLE, "double"))
    val secondFrame = boxFrame(left = SECOND_BOX_LEFT_PX)
    val singleBox =
      node("single", secondFrame, modifier(RcClickActionType.SINGLE, "single", secondFrame))
    val flow = TapFlow(document(doubleBox, singleBox))
    flow.tap(downAt = t0)
    flow.down(t0 + 2 * TAP_HOLD_MILLIS, x = SECOND_BOX_LEFT_PX + INSIDE_X, y = INSIDE_Y)

    flow.relayout(document(singleBox))
    flow.relayout(document(doubleBox, singleBox))
    flow.up(t0 + 3 * TAP_HOLD_MILLIS, x = SECOND_BOX_LEFT_PX + INSIDE_X, y = INSIDE_Y)
    flow.tap(downAt = t0 + 4 * TAP_HOLD_MILLIS)

    assertEquals(listOf("single", "double"), flow.ran)
  }

  @Test
  fun aConsumerThatIsNotOnTheHeldPathIsRefused() {
    val router =
      routerOn(
        androidxDefaultConfig,
        document(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single"))),
      )
    router.down(timeMillis = t0, x = INSIDE_X, y = INSIDE_Y)

    assertFailsWith<IllegalArgumentException> {
      router.up(timeMillis = t0 + TAP_HOLD_MILLIS, x = INSIDE_X, y = INSIDE_Y, consumedAt = "ghost")
    }
  }

  @Test
  fun aDownWhoseConsumerIsNotOnTheHitPathIsRefused() {
    val router =
      routerOn(
        androidxDefaultConfig,
        document(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single"))),
      )

    assertFailsWith<IllegalArgumentException> {
      router.down(timeMillis = t0, x = INSIDE_X, y = INSIDE_Y, consumedAt = "ghost")
    }
  }

  @Test
  fun aConfigThatIsNotPositiveAndFiniteIsRefused() {
    val badValues = listOf(0f, -1f, Float.NaN, Float.POSITIVE_INFINITY)

    badValues.forEach { slop ->
      assertFailsWith<IllegalArgumentException>("slop $slop") {
        androidxDefaultConfig.copy(doubleTapSlop = slop)
      }
    }
    assertFailsWith<IllegalArgumentException> {
      androidxDefaultConfig.copy(longPressTimeoutMillis = 0)
    }
    assertFailsWith<IllegalArgumentException> {
      androidxDefaultConfig.copy(doubleTapTimeoutMillis = -1)
    }
  }

  @Test
  fun aLongInsideALongFiresOuterFirstWhenTheDeadlineWasMissed() {
    // The oracle paints a frame before the up and it fires every due LONG, in paint order (the
    // condition this rule is pinned under).
    val flow =
      TapFlow(document(nested(outer = RcClickActionType.LONG, inner = RcClickActionType.LONG)))

    flow.down(t0)
    flow.up(t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("outer", "inner"), flow.ran)
  }

  @Test
  fun twoLongsOfOneComponentFireInModifierOrderWhenTheDeadlineWasMissed() {
    // The oracle paints a frame before the up and it fires every due LONG: the component's LONGs
    // fire in modifier order (the condition this rule is pinned under).
    val flow =
      TapFlow(
        node(
          "box",
          boxFrame(),
          modifier(RcClickActionType.LONG, "first"),
          modifier(RcClickActionType.LONG, "second"),
        ),
      )

    flow.down(t0)
    flow.up(t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("first", "second"), flow.ran)
  }
}
