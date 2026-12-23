package ee.schimke.composeai.rcplayer.runtime

import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * What the router keeps of a held press when the layout changes under it: modifiers dropped or
 * edited in place, and a semantic click resolved by key, from `PointerInputRouter.java` and
 * `CoreDocument.java` at AndroidX 6640f95471fa.
 */
class RcPointerRouterHeldPressTest {
  private val t0 = PLAYER_UPTIME_MILLIS

  private companion object {
    /** Many LONGs fired by one deadline on one component. */
    const val SIMULTANEOUS_LONG_PRESSES = 2000
  }

  @Test
  fun aLongPressWhoseHoldIntervalOverflowsFiresOnceFromTheDeadlineAndTheUpFiresNothing() {
    // `Long.MAX_VALUE - Long.MIN_VALUE` overflows, so a naive `now - downTime` would look negative.
    val flow = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long")))
    flow.down(Long.MIN_VALUE)
    flow.wake(Long.MAX_VALUE)
    assertEquals(listOf("long"), flow.ran)

    flow.up(Long.MAX_VALUE)

    assertEquals(listOf("long"), flow.ran)
  }

  @Test
  fun aFiredLongPressRemovedDuringThePressTakesNoUpSoTheParentsSingleClicks() {
    val withLong = longChildUnderSingleParent(withLong = true)
    val flow = TapFlow(withLong)
    flow.down(t0)
    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS)
    flow.relayout(longChildUnderSingleParent(withLong = false))

    flow.up(t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("childLong", "parentSingle"), flow.ran)
  }

  @Test
  fun aSingleAfterAFiredLongPressThatWasRemovedIsBlockedByAConsumerListedAfterIt() {
    val flow = TapFlow(boxWith("long"))
    flow.down(t0)
    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS)
    flow.relayout(boxWith("single"))
    flow.down(t0 + LONG_PRESS_TIMEOUT_MILLIS + TAP_HOLD_MILLIS, pointer = 1)

    flow.up(t0 + LONG_HOLD_MILLIS, consumedAt = "box", consumerPosition = 1, pointer = 1)

    assertEquals(listOf("long"), flow.ran)
  }

  @Test
  fun aLongPressRestoredAfterItsFiredPressWasDroppedFiresOnTheNextHold() {
    val flow = TapFlow(longChildUnderSingleParent(withLong = true))
    flow.down(t0)
    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS)
    flow.relayout(longChildUnderSingleParent(withLong = false))
    flow.up(t0 + LONG_HOLD_MILLIS)
    flow.relayout(longChildUnderSingleParent(withLong = true))

    val nextHoldAt = t0 + 2 * LONG_HOLD_MILLIS
    flow.down(nextHoldAt)
    flow.wake(nextHoldAt + LONG_PRESS_TIMEOUT_MILLIS)

    assertEquals(listOf("childLong", "parentSingle", "childLong"), flow.ran)
  }

  @Test
  fun aSingleKeepsItsPressWhenALongPressIsInsertedDuringIt() {
    // The press lives on the modifier object (`MultiClickModifierOperation2.java:121-142`); the
    // router reads the current list at each event (`PointerInputRouter.java:300-321`).
    val flow = TapFlow(boxWith("single"))
    flow.down(t0)
    flow.relayout(boxWith("single", "long"))

    flow.up(t0 + TAP_HOLD_MILLIS)

    assertEquals(listOf("single"), flow.ran)
  }

  @Test
  fun aSingleRemovedDuringThePressEndsItsPressAndTheOneKeptStillClicks() {
    val flow = TapFlow(boxWith("removed", "kept"))
    flow.down(t0)
    flow.relayout(boxWith("kept"))

    flow.up(t0 + TAP_HOLD_MILLIS)

    assertEquals(listOf("kept"), flow.ran)
  }

  @Test
  fun aFiredLongPressKeptWhenAModifierIsInsertedDoesNotFireAgainInTheGesture() {
    val flow = TapFlow(boxWith("long"))
    flow.down(t0)
    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS)
    flow.relayout(boxWith("long", "single"))

    flow.wake(t0 + LONG_HOLD_MILLIS)
    flow.up(t0 + 2 * LONG_HOLD_MILLIS)

    assertEquals(listOf("long"), flow.ran)
  }

  @Test
  fun aDetachedNodeInThePaintOrderListIsSkippedAndTheOtherLongPressStillFires() {
    // A frame paints the components the layout still has (`LayoutComponent.java:849-875`).
    val first = node("first", boxFrame(), modifier(RcClickActionType.LONG, "firstLong"))
    val secondFrame = boxFrame(left = SECOND_BOX_LEFT_PX)
    val second =
      node("second", secondFrame, modifier(RcClickActionType.LONG, "secondLong", secondFrame))
    val flow = TapFlow(document(first, second))
    flow.down(t0)
    flow.down(t0 + 1, x = SECOND_BOX_LEFT_PX + INSIDE_X, y = INSIDE_Y, pointer = 1)
    flow.relayout(
      node(
        "document",
        boxFrame(DOCUMENT_SIZE_PX),
        children = listOf(second),
        paintOrder = listOf(first, second),
      ),
    )

    flow.wake(t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("secondLong"), flow.ran)
  }

  @Test
  fun aTargetThatChangesItsModifierListInPlaceEndsThePressWithNoClick() {
    val modifiers =
      mutableListOf(
        RcClickModifier(
          key = "first",
          type = RcClickActionType.SINGLE,
          config = androidxDefaultConfig,
        ),
      )
    val router = RcPointerRouter(InPlaceModifiersTarget(modifiers))
    router.down(timeMillis = t0, x = INSIDE_X, y = INSIDE_Y, pointer = 0)
    modifiers[0] =
      RcClickModifier(
        key = "replacement",
        type = RcClickActionType.LONG,
        config = androidxDefaultConfig,
      )

    val clicks =
      router.up(timeMillis = t0 + TAP_HOLD_MILLIS, x = INSIDE_X, y = INSIDE_Y, pointer = 0)

    assertEquals(emptyList(), clicks.map { it.modifierKey })
  }

  @Test
  fun aTargetThatChangesItsModifierListInPlaceTwiceEndsThePressBothTimes() {
    val modifiers =
      mutableListOf(
        RcClickModifier(
          key = "first",
          type = RcClickActionType.SINGLE,
          config = androidxDefaultConfig,
        ),
      )
    val router = RcPointerRouter(InPlaceModifiersTarget(modifiers))
    router.down(timeMillis = t0, x = INSIDE_X, y = INSIDE_Y, pointer = 0)
    modifiers[0] =
      RcClickModifier(
        key = "second",
        type = RcClickActionType.SINGLE,
        config = androidxDefaultConfig,
      )
    val secondDownAt = t0 + QUICK_GAP_MILLIS
    router.down(timeMillis = secondDownAt, x = INSIDE_X, y = INSIDE_Y, pointer = 1)
    modifiers[0] =
      RcClickModifier(
        key = "third",
        type = RcClickActionType.SINGLE,
        config = androidxDefaultConfig,
      )

    val clicksOfSecondFinger =
      router.up(
        timeMillis = secondDownAt + TAP_HOLD_MILLIS,
        x = INSIDE_X,
        y = INSIDE_Y,
        pointer = 1,
      )
    val clicksOfFirstFinger =
      router.up(
        timeMillis = secondDownAt + TAP_HOLD_MILLIS + 1,
        x = INSIDE_X,
        y = INSIDE_Y,
        pointer = 0,
      )

    assertEquals(
      emptyList(),
      (clicksOfSecondFinger + clicksOfFirstFinger).map { it.modifierKey },
    )
  }

  @Test
  fun aSemanticClickOnAKeyTheCurrentDocumentLacksRunsNothing() {
    val oldRoot = document(node("old", boxFrame(), modifier(RcClickActionType.SINGLE, "old")))
    val router = RcPointerRouter(RectLayout(oldRoot).targetOf(oldRoot))
    val newRoot = document(node("new", boxFrame(), modifier(RcClickActionType.SINGLE, "new")))
    router.replaceDocument(RectLayout(newRoot).targetOf(newRoot))

    val clicks = router.semanticClick("old")

    assertEquals(emptyList(), clicks.map { it.modifierKey })
  }

  @Test
  fun aSemanticClickResolvesItsKeyInTheCurrentDocumentWhenTheOldDocumentUsedTheSameKey() {
    val oldRoot = document(node("child", boxFrame(), modifier(RcClickActionType.SINGLE, "oldTap")))
    val router = RcPointerRouter(RectLayout(oldRoot).targetOf(oldRoot))
    val newRoot = document(node("child", boxFrame(), modifier(RcClickActionType.SINGLE, "newTap")))
    router.replaceDocument(RectLayout(newRoot).targetOf(newRoot))

    val clicks = router.semanticClick("child")

    assertEquals(listOf("newTap"), clicks.map { it.modifierKey })
  }

  @Test
  fun aConsumerNamedByAHeldNodeTheLayoutDroppedIsStillOnThePathAndItsKeyIsNotRead() {
    val shown = document(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single")))
    val flow = TapFlow(shown)
    flow.down(t0)
    flow.relayout(document())

    flow.up(t0 + TAP_HOLD_MILLIS, consumedAt = "box", consumerPosition = 0)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun anUpAfterTheDocumentWasReplacedRunsNothingEvenWithAConsumer() {
    val flow = TapFlow(boxWith("single"))
    flow.down(t0)
    flow.replaceDocument(boxWith("single"))

    flow.up(t0 + TAP_HOLD_MILLIS, consumedAt = "box", consumerPosition = 0)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aPressEndedByReplacingTheDocumentIsNotResumedWhenTheSameDocumentComesBack() {
    val first = boxWith("long")
    val root = RectLayout(first).targetOf(first)
    val router = RcPointerRouter(root)
    router.down(timeMillis = t0, x = INSIDE_X, y = INSIDE_Y, pointer = 0)
    val other = boxWith("other")
    router.replaceDocument(RectLayout(other).targetOf(other))
    router.replaceDocument(root)
    val nextDownAt = t0 + 2 * LONG_HOLD_MILLIS

    router.down(timeMillis = nextDownAt, x = INSIDE_X, y = INSIDE_Y, pointer = 0)

    assertEquals(nextDownAt + LONG_PRESS_TIMEOUT_MILLIS, router.wakeAtMillis)
  }

  @Test
  fun aFiredLongPressRemovedAndThenItsComponentDetachedTakesNoUpSoTheParentsSingleClicks() {
    // `HitPathTracker` keeps the component after it leaves the layout, and its modifier list is the
    // one it had when it left (`PointerInputRouter.java:300-321`).
    val flow = TapFlow(longChildUnderSingleParent(withLong = true))
    flow.down(t0)
    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS)
    flow.relayout(longChildUnderSingleParent(withLong = false))
    flow.relayout(parentWithoutChild())

    flow.up(t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("childLong", "parentSingle"), flow.ran)
  }

  @Test
  fun aFiredLongPressRemovedThenDetachedWithAnEventBetweenTakesNoUpSoTheParentsSingleClicks() {
    val flow = TapFlow(longChildUnderSingleParent(withLong = true))
    flow.down(t0)
    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS)
    flow.relayout(longChildUnderSingleParent(withLong = false))
    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS + 1)
    flow.relayout(parentWithoutChild())

    flow.up(t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("childLong", "parentSingle"), flow.ran)
  }

  @Test
  fun aFiredLongPressKeptWhileItsComponentIsDetachedStillTakesTheUp() {
    val flow = TapFlow(longChildUnderSingleParent(withLong = true))
    flow.down(t0)
    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS)
    flow.relayout(parentWithoutChild())

    flow.up(t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("childLong"), flow.ran)
  }

  @Test
  fun everyLongPressOfOneComponentFiresTogetherAndEndsTheFirstTapOfItsDouble() {
    val longs =
      List(SIMULTANEOUS_LONG_PRESSES) {
        RcClickModifier(key = it, type = RcClickActionType.LONG, config = androidxDefaultConfig)
      }
    val double =
      RcClickModifier(
        key = "double",
        type = RcClickActionType.DOUBLE,
        config = androidxDefaultConfig,
      )
    val router = RcPointerRouter(InPlaceModifiersTarget(longs + double))
    router.down(timeMillis = t0, x = INSIDE_X, y = INSIDE_Y, pointer = 0)

    val firedAtDeadline = router.onDeadline(timeMillis = t0 + LONG_PRESS_TIMEOUT_MILLIS)
    router.up(timeMillis = t0 + LONG_HOLD_MILLIS, x = INSIDE_X, y = INSIDE_Y, pointer = 0)
    val secondDownMillis = t0 + LONG_HOLD_MILLIS + QUICK_GAP_MILLIS
    router.down(timeMillis = secondDownMillis, x = INSIDE_X, y = INSIDE_Y, pointer = 0)
    val firedAtSecondUp =
      router.up(
        timeMillis = secondDownMillis + TAP_HOLD_MILLIS,
        x = INSIDE_X,
        y = INSIDE_Y,
        pointer = 0,
      )

    assertEquals(longs.map { it.key }, firedAtDeadline.map { it.modifierKey })
    assertEquals(emptyList(), firedAtSecondUp.map { it.modifierKey })
  }

  private fun boxWith(vararg names: String) =
    document(
      node(
        "box",
        boxFrame(),
        *names
          .map {
            modifier(
              if (it.startsWith("long")) RcClickActionType.LONG else RcClickActionType.SINGLE,
              it,
            )
          }
          .toTypedArray(),
      ),
    )

  private fun parentWithoutChild() =
    document(node("parent", boxFrame(), modifier(RcClickActionType.SINGLE, "parentSingle")))

  private fun longChildUnderSingleParent(withLong: Boolean) =
    document(
      node(
        "parent",
        boxFrame(),
        modifier(RcClickActionType.SINGLE, "parentSingle"),
        children =
          listOf(
            node(
              "child",
              boxFrame(),
              *listOfNotNull(
                  modifier(RcClickActionType.LONG, "childLong").takeIf { withLong },
                )
                .toTypedArray(),
            ),
          ),
      ),
    )
}
