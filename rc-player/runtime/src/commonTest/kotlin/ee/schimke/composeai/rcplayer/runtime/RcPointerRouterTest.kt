package ee.schimke.composeai.rcplayer.runtime

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * The router and the hit path, from `PointerInputRouter.java`, `HitPathTracker.java`,
 * `ComponentModifiers.java` and `ClickModifierOperation2.java` at AndroidX 6640f95471fa. "Matches
 * Compose" cites `Clickable.kt` or `HitPathTracker.kt` of compose-multiplatform-core 676a540d6e0.
 */
class RcPointerRouterTest {
  private val t0 = PLAYER_UPTIME_MILLIS

  // Hit path (HitPathTracker.java:168-181, :218-240).

  @Test
  fun theHitPathIsTheRootThenTheLastDrawnChildThatHoldsThePointAtEachLevel() {
    val below = node("below", boxFrame())
    val top = node("top", boxFrame(), children = listOf(node("topChild", boxFrame(size = 50f))))
    val root = document(below, top)

    val keys = rcHitPath(root, INSIDE_NARROW_BOX_PX, INSIDE_NARROW_BOX_PX).map { it.key }

    assertEquals(listOf("document", "top", "topChild"), keys)
  }

  @Test
  fun aChildThatIsNotDrawnIsSkippedAndTheOneBelowIsHit() {
    val below = node("below", boxFrame())
    val hidden = node("hidden", boxFrame(), visible = false)

    val keys =
      rcHitPath(document(below, hidden), INSIDE_NARROW_BOX_PX, INSIDE_NARROW_BOX_PX).map { it.key }

    assertEquals(listOf("document", "below"), keys)
  }

  @Test
  fun aPointOutsideTheRootHasNoHitPath() {
    assertEquals(emptyList(), rcHitPath(document(), DOCUMENT_SIZE_PX, 0f))
  }

  @Test
  fun aTopSiblingWithOnlyADoubleHidesTheClickOfTheSiblingBelow() {
    // Only the topmost sibling is on the path (:218-230); the old per-component fall-through is
    // gone.
    val top = node("top", boxFrame(), modifier(RcClickActionType.DOUBLE, "topDouble"))
    val below = node("below", boxFrame(), modifier(RcClickActionType.SINGLE, "belowSingle"))
    val flow = TapFlow(document(below, top))

    flow.tap(downAt = t0)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aBoxThatBecomesInvisibleBetweenDownAndUpRunsNothing() {
    // MultiClickModifierOperation2.java:546-562: performAction is false when not visible.
    val visible = node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single"))
    val flow = TapFlow(document(visible))
    flow.down(t0)
    flow.relayout(
      document(
        node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single"), visible = false),
      ),
    )

    flow.up(t0 + TAP_HOLD_MILLIS)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aClickThatBecomesInvisibleBetweenDownAndUpRunsNothing() {
    // Deliberate difference: AndroidX's CLICK runs at a pointer up with no visibility check
    // (ClickModifierOperation2.java:214, :439-465), its SINGLE checks (MultiClickModifierOperation2
    // .java:546-554); the core decides a CLICK as a SINGLE.
    val flow =
      TapFlow(document(node("box", boxFrame(), modifier(RcClickActionType.CLICK, "click"))))
    flow.down(t0)
    flow.relayout(
      document(
        node("box", boxFrame(), modifier(RcClickActionType.CLICK, "click"), visible = false),
      ),
    )

    flow.up(t0 + TAP_HOLD_MILLIS)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aHiddenRootIsOnTheHitPathAsHitPathTrackerOnlyAsksItToContainThePoint() {
    // HitPathTracker.java:169 checks the root with `contains`; only children must be drawn.
    val hiddenRoot = node("document", boxFrame(DOCUMENT_SIZE_PX), visible = false)

    val keys = rcHitPath(hiddenRoot, INSIDE_X, INSIDE_Y).map { it.key }

    assertEquals(listOf("document"), keys)
  }

  @Test
  fun aDownOnAHiddenRootWithAClickIsClaimedAndRunsNothing() {
    // The claim follows the hit path of HitPathTracker.java:169. A hidden CLICK runs nothing, the
    // difference of aClickThatBecomesInvisibleBetweenDownAndUpRunsNothing.
    val hiddenRoot =
      node(
        "document",
        boxFrame(DOCUMENT_SIZE_PX),
        modifier(RcClickActionType.CLICK, "click", boxFrame(DOCUMENT_SIZE_PX)),
        visible = false,
      )
    val flow = TapFlow(hiddenRoot)

    val isClaimed = flow.down(t0)
    flow.up(t0 + TAP_HOLD_MILLIS)

    assertTrue(isClaimed)
    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aVisibleChildOfAnInvisibleRootRunsNothing() {
    // A node's `visible` is folded over its ancestors, so the child of a hidden root is hidden.
    val child = node("child", boxFrame(), modifier(RcClickActionType.SINGLE, "single"))
    val flow =
      TapFlow(
        node("document", boxFrame(DOCUMENT_SIZE_PX), children = listOf(child), visible = false),
      )

    flow.tap(downAt = t0)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aLongPressThatRemovesItselfSwallowsTheUpWhetherOrNotItsDeadlineWasDelivered() {
    listOf(false, true).forEach { deliverWakes ->
      lateinit var flow: TapFlow
      val withoutLong =
        document(node("outer", boxFrame(), modifier(RcClickActionType.SINGLE, "single")))
      flow = TapFlow(outerSingleWithInnerLong(), deliverWakes = deliverWakes)
      flow.onFired("inner", "long") { _, _ -> flow.relayout(withoutLong) }
      flow.down(t0)

      flow.up(t0 + LONG_HOLD_MILLIS)

      assertEquals(listOf("long"), flow.ran, "deliverWakes=$deliverWakes")
    }
  }

  @Test
  fun aNodeThatIsGoneDuringAPressRunsNothingAndTheNextTapOnTheNewNodeClicks() {
    val flow =
      TapFlow(document(node("old", boxFrame(), modifier(RcClickActionType.SINGLE, "single"))))
    flow.down(t0)
    flow.relayout(document(node("new", boxFrame(), modifier(RcClickActionType.SINGLE, "single"))))
    flow.up(t0 + TAP_HOLD_MILLIS)

    flow.tap(downAt = t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("single"), flow.ran)
  }

  @Test
  fun aLongPressThatFiredThenWentGoneStillSwallowsTheUpOfASingleBelowIt() {
    val gone = document(node("outer", boxFrame(), modifier(RcClickActionType.SINGLE, "single")))
    val flow = TapFlow(outerSingleWithInnerLong())
    flow.down(t0)
    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS)
    flow.relayout(gone)

    flow.up(t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("long"), flow.ran)
  }

  @Test
  fun aLongPressInvisibleAtItsDeadlineStaysPendingAndFiresOnceVisible() {
    val flow = TapFlow(document(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long"))))
    flow.down(t0)
    flow.relayout(
      document(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long"), visible = false)),
    )
    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS)
    flow.relayout(document(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long"))))

    flow.move(t0 + LONG_HOLD_MILLIS, INSIDE_X, INSIDE_Y)

    assertEquals(listOf("long"), flow.ran)
  }

  @Test
  fun aHiddenNodeAsksForNoWakeAndShowingItAsksAgainAtTheSameDeadline() {
    // AndroidX checks the deadline only in the paint of a visible component (:231).
    val shown = document(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long")))
    val hidden =
      document(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long"), visible = false))
    val flow = TapFlow(shown)
    flow.down(t0)

    flow.relayout(hidden)
    val wakeWhileHidden = flow.wakeAtMillis
    flow.relayout(shown)

    assertNull(wakeWhileHidden)
    assertEquals(t0 + LONG_PRESS_TIMEOUT_MILLIS, flow.wakeAtMillis)
  }

  @Test
  fun aNodeThatIsGoneAsksForNoWakeAndComingBackAsksAgain() {
    val shown = document(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long")))
    val flow = TapFlow(shown)
    flow.down(t0)

    flow.relayout(document())
    val wakeWhileGone = flow.wakeAtMillis
    flow.relayout(shown)

    assertNull(wakeWhileGone)
    assertEquals(t0 + LONG_PRESS_TIMEOUT_MILLIS, flow.wakeAtMillis)
  }

  @Test
  fun anInnerSingleInAnOuterSingleRunsOnlyTheInner() {
    val flow =
      TapFlow(document(nested(outer = RcClickActionType.SINGLE, inner = RcClickActionType.SINGLE)))

    flow.tap(downAt = t0)

    assertEquals(listOf("inner"), flow.ran)
  }

  @Test
  fun anInnerLongInAnOuterSingleClicksTheOuterOnATapAndLongPressesTheInnerOnAHold() {
    // LONG only watches, so the outer SINGLE takes the down.
    val tree = document(nested(outer = RcClickActionType.SINGLE, inner = RcClickActionType.LONG))
    val tapped = TapFlow(tree)
    val held = TapFlow(tree)

    tapped.tap(downAt = t0)
    held.down(t0)
    held.up(t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("outer"), tapped.ran)
    assertEquals(listOf("inner"), held.ran)
  }

  @Test
  fun aHoldOnAnInnerSingleDoesNotReachTheOuterLong() {
    val flow =
      TapFlow(document(nested(outer = RcClickActionType.LONG, inner = RcClickActionType.SINGLE)))

    flow.down(t0)
    flow.up(t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("inner"), flow.ran)
  }

  @Test
  fun anInnerRegionWhoseFrameMissesThePointLetsTheOuterOneRun() {
    val inner =
      node(
        "inner",
        boxFrame(size = 10f),
        modifier(RcClickActionType.SINGLE, "inner", boxFrame(size = 10f)),
      )
    val outer =
      node(
        "outer",
        boxFrame(),
        modifier(RcClickActionType.SINGLE, "outer"),
        children = listOf(inner),
      )
    val flow = TapFlow(document(outer))

    flow.tap(downAt = t0)

    assertEquals(listOf("outer"), flow.ran)
  }

  @Test
  fun everyModifierOfAnInnerBoxDoesNotLetTheOuterRun() {
    val inner =
      node(
        "inner",
        boxFrame(),
        modifier(RcClickActionType.SINGLE, "innerSingle"),
        modifier(RcClickActionType.CLICK, "innerClick"),
      )
    val outer =
      node(
        "outer",
        boxFrame(),
        modifier(RcClickActionType.SINGLE, "outer"),
        children = listOf(inner),
      )
    val flow = TapFlow(document(outer))

    flow.tap(downAt = t0)

    assertEquals(listOf("innerClick"), flow.ran)
  }

  @Test
  fun aClickAndASingleOnOneComponentRunOnlyTheLastOne() {
    // The last modifier consumes the down, so the other never starts
    // (ClickModifierOperation2.java:207-211).
    val flow =
      TapFlow(
        node(
          "box",
          boxFrame(),
          modifier(RcClickActionType.CLICK, "click"),
          modifier(RcClickActionType.SINGLE, "single"),
        ),
      )

    flow.tap(downAt = t0)

    assertEquals(listOf("single"), flow.ran)
  }

  @Test
  fun twoClickModifiersOnOneComponentRunOne() {
    // Deliberate difference, matches Compose Clickable.kt:1677; AndroidX shares one pressed flag
    // (ClickModifierOperation2.java:93-125). The second took the down; its frame holds the up.
    val first = boxFrame()
    val second = boxFrame(left = SECOND_FRAME_LEFT_PX, top = SECOND_FRAME_LEFT_PX)
    val flow =
      TapFlow(
        node(
          "box",
          boxFrame(size = 2 * BOX_SIZE_PX),
          modifier(RcClickActionType.CLICK, "first", first),
          modifier(RcClickActionType.CLICK, "second", second),
        ),
      )

    flow.down(t0, x = FIRST_PRESS_PX, y = FIRST_PRESS_PX)
    flow.move(t0 + 1, x = RELEASE_PX, y = RELEASE_PX)
    flow.up(t0 + TAP_HOLD_MILLIS, x = RELEASE_PX, y = RELEASE_PX)

    assertEquals(listOf("second"), flow.ran)
  }

  @Test
  fun aLongInsideALongHoldFiresBothAtTheDeadlineOuterFirst() {
    // Neither consumes the down (MultiClickModifierOperation2.java:390-394). A frame paints the
    // outer component first (LayoutComponent.java:826-873;
    // MultiClickModifierOperation2.java:465-486).
    val flow =
      TapFlow(document(nested(outer = RcClickActionType.LONG, inner = RcClickActionType.LONG)))

    flow.down(t0)
    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS)
    flow.up(t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("outer", "inner"), flow.ran)
  }

  @Test
  fun twoLongsOfOneComponentFireInModifierOrderAtTheDeadline() {
    // ComponentModifiers.java:587, :640-666: a frame paints a component's modifiers in list order.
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
    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS)
    flow.up(t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("first", "second"), flow.ran)
  }

  @Test
  fun twoTapsOnAClickOnlyBoxAreTwoClicks() {
    // PointerInputRouterMultiClickTest.kt:183: no pairing, no double click to fall back from.
    val flow = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.CLICK, "click")))

    flow.tap(downAt = t0)
    flow.tap(downAt = t0 + QUICK_GAP_MILLIS)

    assertEquals(listOf("click", "click"), flow.ran)
  }

  // Consumption by handlers that are not click modifiers (`consumedAt` is the consumer's node key).

  @Test
  fun aDownConsumedByTheOuterComponentStillRunsTheInnerSingle() {
    // The main pass walks the deepest component first (:290-329), so the outer consumer comes too
    // late to stop it.
    val flow = TapFlow(document(nested(outer = null, inner = RcClickActionType.SINGLE)))

    flow.down(t0, consumedAt = OUTER_NODE_KEY)
    flow.up(t0 + TAP_HOLD_MILLIS)

    assertEquals(listOf("inner"), flow.ran)
  }

  @Test
  fun aConsumerListedAfterAClickModifierOnTheSameComponentRunsBeforeItAndStopsIt() {
    // PointerInputRouter.java:308-309: bubbling visits the last modifier first.
    val flow = TapFlow(document(nested(outer = null, inner = RcClickActionType.SINGLE)))
    flow.down(t0)

    flow.up(t0 + TAP_HOLD_MILLIS, consumedAt = INNER_NODE_KEY, consumerPosition = 1)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aConsumerListedBeforeAClickModifierOnTheSameComponentRunsAfterIt() {
    // The same lines: the click runs first and sees the up unconsumed.
    val flow = TapFlow(document(nested(outer = null, inner = RcClickActionType.SINGLE)))
    flow.down(t0)

    flow.up(t0 + TAP_HOLD_MILLIS, consumedAt = INNER_NODE_KEY, consumerPosition = 0)

    assertEquals(listOf("inner"), flow.ran)
  }

  // Semantic click (ComponentModifiers.java:812-851, CoreDocument.java:1882-1906).

  @Test
  fun aSemanticClickRunsEveryClickAndSingleOfTheNodeLastModifierFirstAtTheCentre() {
    // ClickModifierOperation2.java:419-428 and MultiClickModifierOperation2.java:529-539.
    val box =
      node(
        "box",
        boxFrame(),
        modifier(RcClickActionType.CLICK, "click"),
        modifier(RcClickActionType.LONG, "long"),
        modifier(RcClickActionType.SINGLE, "single"),
        modifier(RcClickActionType.DOUBLE, "double"),
      )
    val flow = TapFlow(document(box))

    val handled = flow.semanticClick(box)

    assertTrue(handled)
    assertEquals(
      listOf(
        Fired(
          nodeKey = "box",
          name = "single",
          type = RcClickActionType.SINGLE,
          localX = BOX_SIZE_PX / 2,
          localY = BOX_SIZE_PX / 2,
        ),
        Fired(
          nodeKey = "box",
          name = "click",
          type = RcClickActionType.CLICK,
          localX = BOX_SIZE_PX / 2,
          localY = BOX_SIZE_PX / 2,
        ),
      ),
      flow.fired,
    )
  }

  @Test
  fun aSemanticClickIgnoresTheFramesAndTheBoundsOfThePointer() {
    val farAway = boxFrame(left = 5 * BOX_SIZE_PX)
    val box = node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single", farAway))
    val flow = TapFlow(document(box))

    assertTrue(flow.semanticClick(box))
  }

  @Test
  fun aSemanticClickOnAnInvisibleNodeOrOneWithoutClicksRunsNothing() {
    val hidden =
      node("hidden", boxFrame(), modifier(RcClickActionType.SINGLE, "single"), visible = false)
    val longOnly = node("longOnly", boxFrame(), modifier(RcClickActionType.LONG, "long"))
    val flow = TapFlow(document(hidden, longOnly))

    assertFalse(flow.semanticClick(hidden))
    assertFalse(flow.semanticClick(longOnly))
    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aSemanticClickLeavesThePressAndTheFirstTapAlone() {
    val box = combinedBox()
    val flow = TapFlow(box)
    flow.down(t0)

    flow.semanticClick(box)
    flow.up(t0 + TAP_HOLD_MILLIS)
    flow.tap(downAt = t0 + QUICK_GAP_MILLIS)

    assertEquals(listOf("single", "single", "double"), flow.ran)
  }

  @Test
  fun aSemanticClickOfAParentRunsAClickingChildOnly() {
    // Component.java:1612-1652: the unconditional click offers the children first; one that
    // handles it ends the walk.
    val child = node("child", boxFrame(), modifier(RcClickActionType.SINGLE, "child"))
    val parentFrame = boxFrame(size = 2 * BOX_SIZE_PX)
    val parent =
      node(
        "parent",
        parentFrame,
        modifier(RcClickActionType.CLICK, "parent", parentFrame),
        children = listOf(child),
      )
    val flow = TapFlow(document(parent))

    val handled = flow.semanticClick(parent)

    assertTrue(handled)
    assertEquals(listOf("child"), flow.ran)
    assertEquals(listOf("child"), flow.fired.map { it.nodeKey })
  }

  @Test
  fun twoSiblingNodesWithTheSameModifierKeyRunTheirOwnActions() {
    val secondFrame = boxFrame(left = SECOND_BOX_LEFT_PX)
    val flow =
      TapFlow(
        document(
          node("first", boxFrame(), modifier(RcClickActionType.SINGLE, "tap")),
          node("second", secondFrame, modifier(RcClickActionType.SINGLE, "tap", secondFrame)),
        ),
      )
    val actionsOf = mutableListOf<String>()
    flow.onFired("first", "tap") { _, _ -> actionsOf += "first" }
    flow.onFired("second", "tap") { _, _ -> actionsOf += "second" }

    flow.tap(downAt = t0)
    flow.tap(downAt = t0 + LONG_HOLD_MILLIS, x = INSIDE_X + SECOND_BOX_LEFT_PX, y = INSIDE_Y)

    assertEquals(listOf("first", "second"), actionsOf)
    assertEquals(listOf("first", "second"), flow.fired.map { it.nodeKey })
  }

  @Test
  fun aSemanticClickOfAParentRunsItsOwnClickWhenNoChildHandlesIt() {
    val child = node("child", boxFrame(), modifier(RcClickActionType.LONG, "child"))
    val parentFrame = boxFrame(size = 2 * BOX_SIZE_PX)
    val parent =
      node(
        "parent",
        parentFrame,
        modifier(RcClickActionType.CLICK, "parent", parentFrame),
        children = listOf(child),
      )
    val flow = TapFlow(document(parent))

    flow.semanticClick(parent)

    assertEquals(listOf("parent"), flow.ran)
  }

  @Test
  fun aSemanticClickOnANodeOfAReplacedDocumentRunsNothing() {
    val replaced = node("replaced", boxFrame(), modifier(RcClickActionType.SINGLE, "replaced"))
    val flow = TapFlow(document(replaced))
    flow.replaceDocument(
      document(node("other", boxFrame(), modifier(RcClickActionType.SINGLE, "other"))),
    )

    val handled = flow.semanticClick(replaced)

    assertFalse(handled)
    assertEquals(emptyList(), flow.ran)
  }

  // Document and event order.

  @Test
  fun aTapAfterTheDocumentIsReplacedRunsTheNewDocumentAndDoesNotPairWithTheOldTap() {
    // pv/ClickModifierOperationTest.kt:340 on one flow; PointerInputRouter.java:125-129.
    val flow = TapFlow(combinedBox())
    flow.tap(downAt = t0)

    flow.replaceDocument(combinedBox())
    flow.tap(downAt = t0 + QUICK_GAP_MILLIS)

    assertEquals(listOf("single", "single"), flow.ran)
  }

  @Test
  fun aNewLayoutOfTheSameDocumentKeepsTheFirstTap() {
    val flow = TapFlow(combinedBox())
    flow.tap(downAt = t0)

    flow.relayout(combinedBox())
    flow.tap(downAt = t0 + QUICK_GAP_MILLIS)

    assertEquals(listOf("single", "double"), flow.ran)
  }

  @Test
  fun aLongOfARemovedNodeDoesNotFireInALaterTapOfTheRestoredNode() {
    val ran = longRemovedThenRestored(removedLayout = document())

    assertEquals(emptyList(), ran)
  }

  @Test
  fun aKeyWhoseTypeChangedStartsWithAFreshMachine() {
    val flow =
      TapFlow(document(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "same"))))
    flow.tap(downAt = t0)
    flow.relayout(document(node("box", boxFrame(), modifier(RcClickActionType.LONG, "same"))))

    flow.tap(downAt = t0 + LONG_HOLD_MILLIS)

    assertEquals(listOf("same"), flow.ran)
  }

  @Test
  fun aLongPressThatMovesItsOwnFrameKeepsSwallowingTheUpWhenAMoveAtTheOldPointFollows() {
    // A fired long press is finished (Compose TapGestureDetector.kt:147-150): its action moved its
    // frame away, a move at the old point is outside the new frame, and the SINGLE must not click.
    listOf(false, true).forEach { deliverWakes ->
      val wideFrame = boxFrame(size = 2 * BOX_SIZE_PX)
      fun layout(longFrame: RectFrame) =
        document(
          node(
            "box",
            wideFrame,
            modifier(RcClickActionType.SINGLE, "single", wideFrame),
            modifier(RcClickActionType.LONG, "long", longFrame),
          ),
        )
      lateinit var flow: TapFlow
      flow = TapFlow(layout(boxFrame()), deliverWakes = deliverWakes)
      flow.onFired("box", "long") { _, _ ->
        flow.relayout(layout(boxFrame(left = SECOND_BOX_LEFT_PX)))
      }
      flow.down(t0)

      flow.move(t0 + LONG_PRESS_TIMEOUT_MILLIS + 1, x = INSIDE_X, y = INSIDE_Y)
      flow.up(t0 + LONG_HOLD_MILLIS)

      assertEquals(listOf("long"), flow.ran, "deliverWakes=$deliverWakes")
    }
  }

  // A component the layout no longer has is asked for no geometry.

  @Test
  fun aNodeDetachedDuringAPressIsAskedNoGeometryAtTheUpAndNoLaterUpClicks() {
    val shown = document(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single")))
    val flow = TapFlow(shown)
    flow.down(t0)
    flow.relayout(document())

    flow.up(t0 + TAP_HOLD_MILLIS)
    flow.relayout(shown)
    flow.up(t0 + LONG_HOLD_MILLIS)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aNodeDetachedDuringAPressIsAskedNoGeometryAtAMoveAndItsPressEnds() {
    val shown = document(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single")))
    val flow = TapFlow(shown)
    flow.down(t0)
    flow.relayout(document())
    flow.move(t0 + TAP_HOLD_MILLIS, INSIDE_X, INSIDE_Y)
    flow.relayout(shown)

    flow.up(t0 + LONG_HOLD_MILLIS)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun aNodeDetachedDuringAPressIsAskedNoGeometryAtASecondDown() {
    val first = node("first", boxFrame(), modifier(RcClickActionType.SINGLE, "firstSingle"))
    val secondFrame = boxFrame(left = SECOND_BOX_LEFT_PX)
    val second =
      node("second", secondFrame, modifier(RcClickActionType.SINGLE, "secondSingle", secondFrame))
    val flow = TapFlow(document(first, second))
    flow.down(t0)
    flow.relayout(document(second))

    flow.down(t0 + TAP_HOLD_MILLIS, x = SECOND_BOX_LEFT_PX + INSIDE_X, y = INSIDE_Y, pointer = 1)
    flow.up(t0 + LONG_HOLD_MILLIS, x = SECOND_BOX_LEFT_PX + INSIDE_X, y = INSIDE_Y, pointer = 1)

    assertEquals(listOf("secondSingle"), flow.ran)
  }

  @Test
  fun aModifierInsertedBeforeAKeptSingleDuringAPressLeavesItsClickAtTheUp() {
    val single = modifier(RcClickActionType.SINGLE, "single")
    val flow = TapFlow(document(node("box", boxFrame(), single)))
    flow.down(t0)
    flow.relayout(
      document(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long"), single)),
    )

    flow.up(t0 + TAP_HOLD_MILLIS)

    assertEquals(listOf("single"), flow.ran)
  }

  @Test
  fun aModifierRemovedAfterAKeptSingleDuringAPressLeavesItsClickAtTheUp() {
    val single = modifier(RcClickActionType.SINGLE, "single")
    val flow =
      TapFlow(document(node("box", boxFrame(), single, modifier(RcClickActionType.LONG, "long"))))
    flow.down(t0)
    flow.relayout(document(node("box", boxFrame(), single)))

    flow.up(t0 + TAP_HOLD_MILLIS)

    assertEquals(listOf("single"), flow.ran)
  }

  // Event times are read as the last one seen when they are earlier (AndroidX reads its clock).

  @Test
  fun aLongPressDueWhileHiddenIsRequestedAtTheLastEventTimeAndFiresThere() {
    val shown = document(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long")))
    val hidden =
      document(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long"), visible = false))
    val flow = TapFlow(shown)
    flow.down(t0)
    flow.relayout(hidden)
    flow.move(t0 + LONG_HOLD_MILLIS, INSIDE_X, INSIDE_Y)
    flow.relayout(shown)

    val wakeAt = flow.wakeAtMillis
    flow.wake(checkNotNull(wakeAt))

    assertEquals(t0 + LONG_HOLD_MILLIS, wakeAt)
    assertEquals(listOf("long"), flow.ran)
  }

  @Test
  fun anUpDatedBeforeTheDeadlineThatAlreadyFiredIsReadAtTheDeadline() {
    val flow = TapFlow(document(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long"))))
    flow.down(t0)
    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS)

    flow.up(t0 + LONG_PRESS_TIMEOUT_MILLIS - 1)

    assertEquals(listOf("long"), flow.ran)
  }

  // The semantic click offers only components of the current document.

  // The hit test and the frame's paint order the same children differently (legacy z-order).

  @Test
  fun aHitUsesTheHitOrderAndTheDeadlinesFireInPaintOrder() {
    // Float z 0.5 / 0 hits in the order [lower, upper] (`LayoutComponent.java:217-218, 267-277`);
    // legacy paint compares `(int) (a.z - b.z)` = 0 and keeps [upper, lower] (`:849-856`).
    val upperFrame = boxFrame(left = OVERLAP_START_PX)
    val lowerFrame = boxFrame()
    val upper = node("upper", upperFrame, modifier(RcClickActionType.LONG, "upperLong", upperFrame))
    val lower = node("lower", lowerFrame, modifier(RcClickActionType.LONG, "lowerLong", lowerFrame))
    val root =
      node(
        "document",
        boxFrame(DOCUMENT_SIZE_PX),
        children = listOf(lower, upper),
        paintOrder = listOf(upper, lower),
      )
    val flow = TapFlow(root)

    flow.down(t0, x = OVERLAP_START_PX + 1f, y = INSIDE_Y)
    flow.down(t0 + TAP_HOLD_MILLIS, x = LOWER_ONLY_X, y = INSIDE_Y, pointer = 1)
    flow.up(t0 + LONG_HOLD_MILLIS, x = LOWER_ONLY_X, y = INSIDE_Y, pointer = 1)

    assertEquals(listOf("upperLong", "lowerLong"), flow.ran)
  }

  // A down the router refuses changes nothing.

  @Test
  fun aRefusedDownKeepsTheFirstTapOfADouble() {
    val double = document(node("box", boxFrame(), modifier(RcClickActionType.DOUBLE, "same")))
    val flow = TapFlow(double)
    flow.tap(downAt = t0)
    assertFailsWith<IllegalArgumentException> {
      flow.down(t0 + QUICK_GAP_MILLIS, consumedAt = "ghost")
    }

    flow.tap(downAt = t0 + 2 * QUICK_GAP_MILLIS)

    assertEquals(listOf("same"), flow.ran)
  }

  // The core runs no action: it returns what fired, and the adapter runs it.

  @Test
  fun aTapReturnsTheClickToRunFromTheUpAndNothingFromTheDown() {
    val router =
      routerOn(
        androidxDefaultConfig,
        document(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single"))),
      )

    val down = router.down(t0, INSIDE_X, INSIDE_Y, pointer = 0)
    val up = router.up(t0 + TAP_HOLD_MILLIS, INSIDE_X, INSIDE_Y, pointer = 0)

    assertTrue(down.isClaimed)
    assertEquals(emptyList(), down.fired.map(::describe))
    assertEquals(
      listOf(FiredClickShape("box", "single", RcClickActionType.SINGLE, INSIDE_X, INSIDE_Y)),
      up.map(::describe),
    )
  }

  @Test
  fun aDueLongPressIsReturnedByTheDeadlineAndTheUpThatFollowsReturnsNothing() {
    val router =
      routerOn(
        androidxDefaultConfig,
        document(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long"))),
      )
    router.down(t0, INSIDE_X, INSIDE_Y, pointer = 0)

    val atDeadline = router.onDeadline(t0 + LONG_PRESS_TIMEOUT_MILLIS)
    val onRelease = router.up(t0 + LONG_HOLD_MILLIS, INSIDE_X, INSIDE_Y, pointer = 0)

    assertEquals(
      listOf(FiredClickShape("box", "long", RcClickActionType.LONG, INSIDE_X, INSIDE_Y)),
      atDeadline.map(::describe),
    )
    assertEquals(emptyList(), onRelease.map(::describe))
  }

  @Test
  fun aSemanticClickReturnsTheClicksAndAnEmptyListWhenNothingHandlesIt() {
    val box = node("box", boxFrame(), modifier(RcClickActionType.CLICK, "click"))
    val plain = node("plain", boxFrame())
    val layout = RectLayout(document(box, plain))
    val router = RcPointerRouter(layout.targetOf(layout.root))

    val clicks = router.semanticClick(box.key)
    val none = router.semanticClick(plain.key)

    assertEquals(
      listOf(
        FiredClickShape("box", "click", RcClickActionType.CLICK, BOX_SIZE_PX / 2, BOX_SIZE_PX / 2),
      ),
      clicks.map(::describe),
    )
    assertEquals(emptyList(), none.map(::describe))
  }

  @Test
  fun aDownAfterAnActionChangedTheLayoutSeesTheNewLayout() {
    val targetFrame = boxFrame(left = SECOND_BOX_LEFT_PX)
    fun target(visible: Boolean) =
      node(
        "target",
        targetFrame,
        modifier(RcClickActionType.SINGLE, "target", targetFrame),
        visible = visible,
      )
    val opener = node("opener", boxFrame(), modifier(RcClickActionType.SINGLE, "open"))
    val flow = TapFlow(document(opener, target(visible = false)))
    flow.onFired("opener", "open") { _, _ ->
      flow.relayout(document(opener, target(visible = true)))
    }

    flow.tap(downAt = t0)
    flow.tap(downAt = t0 + LONG_HOLD_MILLIS, x = INSIDE_X + SECOND_BOX_LEFT_PX, y = INSIDE_Y)

    assertEquals(listOf("open", "target"), flow.ran)
  }

  @Test
  fun aMoveOutOfTheOnlyPendingLongPressClearsTheWake() {
    val flow = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long")))
    flow.down(t0)

    flow.move(t0 + 1, OUTSIDE_X, INSIDE_Y)

    assertNull(flow.wakeAtMillis)
  }

  @Test
  fun aConsumedMoveClearsTheWakeOfALongPress() {
    val flow = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long")))
    flow.down(t0)

    flow.move(t0 + 1, INSIDE_X, INSIDE_Y, consumed = true)

    assertNull(flow.wakeAtMillis)
  }

  @Test
  fun aLongPressTimeoutTooLargeToAddToTheClockNeverFires() {
    // MultiClickModifierOperation2.java:476-478 compares the elapsed time with the timeout; adding
    // the timeout to the down time would overflow.
    val flow =
      TapFlow(
        node("box", boxFrame(), modifier(RcClickActionType.LONG, "long")),
        androidxDefaultConfig.copy(longPressTimeoutMillis = Long.MAX_VALUE),
      )
    flow.down(t0)

    flow.move(t0 + 1, x = INSIDE_X, y = INSIDE_Y)
    flow.up(t0 + TAP_HOLD_MILLIS)

    assertEquals(emptyList(), flow.ran)
  }

  private data class FiredClickShape(
    val nodeKey: Any,
    val modifierKey: Any,
    val type: RcClickActionType,
    val localX: Float,
    val localY: Float,
  )

  private fun describe(click: RcFiredClick) =
    FiredClickShape(click.nodeKey, click.modifierKey, click.type, click.at.x, click.at.y)

  /** An outer box with a SINGLE holding an inner box of the same frame with a LONG. */
  private fun outerSingleWithInnerLong() =
    document(
      node(
        "outer",
        boxFrame(),
        modifier(RcClickActionType.SINGLE, "single"),
        children = listOf(node("inner", boxFrame(), modifier(RcClickActionType.LONG, "long"))),
      ),
    )

  /** Presses a LONG, relayouts without it, releases, restores it and taps; returns what ran. */
  private fun longRemovedThenRestored(removedLayout: RectNode): List<String> {
    val restored = document(node("box", boxFrame(), modifier(RcClickActionType.LONG, "long")))
    val flow = TapFlow(restored)
    flow.down(t0)
    flow.relayout(removedLayout)
    flow.up(t0 + TAP_HOLD_MILLIS)
    flow.relayout(restored)

    flow.tap(downAt = t0 + LONG_HOLD_MILLIS)

    return flow.ran
  }

  private companion object {
    /** The upper box starts at 60: the boxes overlap on 60..100, where the hit test picks upper. */
    const val OVERLAP_START_PX = 60f

    /** A point in the lower box, left of the upper one. */
    const val LOWER_ONLY_X = 30f

    /** Frames 0..100 and 40..140: a press at 60 is in both, a release at 110 only in the second. */
    const val SECOND_FRAME_LEFT_PX = 40f
    const val FIRST_PRESS_PX = 60f
    const val RELEASE_PX = 110f
  }
}
