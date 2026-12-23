/*
 * Copyright 2026 The Android Open Source Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */
package ee.schimke.composeai.rcplayer.runtime

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse

// lint-ok: R37 attribution. Ported from AndroidX compose/remote at 6640f95471fa (Apache 2.0), so
// the Kotlin and Swift routers are held to the tests of the View player's. Each test keeps its
// AndroidX name behind a prefix naming its file, and its expected values:
// - routerTest_: remote-core/src/test/java/androidx/compose/remote/core/input/
//   PointerInputRouterMultiClickTest.kt
// - multiClickTest_ and clickTest_: remote-player-view/src/test/java/androidx/compose/remote/core/
//   operations/layout/MultiClickModifierOperationTest.kt and ClickModifierOperationTest.kt
// - playerTest_: remote-player-view/src/test/java/androidx/compose/remote/player/view/
//   RemoteComposePlayerTest.kt, its four clickableComponent_ tests; the others need an Android
//   View (scroll, intercept, theme, document loading).
// - documentRouterTest_: remote-core/src/test/java/androidx/compose/remote/core/input/
//   PointerInputRouterDocumentTest.kt; its root-handler, padding and ripple cases need AndroidX
//   layout and modifier types and no click router, so they are not ported.
// - ClickModifierPressedPropertyTest.kt (remote-core/src/test/java/androidx/compose/remote/core/
//   operations/layout/) has 11 tests of a press kept in the component's property bundle. Ported as
//   click tests, by what the press does: `an up after a down clears the pressed property and runs
//   the click` is `clickTest_tapInsideBox_runsAllClickActions`; `a cancel clears the pressed
//   property and there is no click` is `clickTest_cancelledTap_doesNotRunActions`; `a move out of
//   the box clears the pressed property and the up does not click` is
//   `clickTest_dragReleasingOutsideBox_doesNotRunClickActions`; `a move that something else
//   consumed clears the pressed property` is `clickTest_moveConsumedByParent_cancelsClick`; `an up
//   with no down before it does not make a bundle` is RcClickMachineTest's
//   `anUpWithNoPressIsIgnored`. Not ported, six tests of the bundle and the pressed property
//   itself, which the core does not have (a machine keeps whether it is pressed, and the player
//   draws no pressed state in this patch): `the component of a click modifier has no bundle before
//   the first press`, `a down makes a bundle and sets the pressed property` (its other half, a
//   down runs no click, is RcClickMachineTest's `aSingleOrClickConsumesTheDownAndFiresAtTheUp...`),
//   `the pressed property is written into the bundle the document gave the component`, `a press on
//   a component with a full bundle does not throw and does not click`, `a click modifier that was
//   not laid out does not click` (a modifier is in a component's list or the router never meets
//   it) and `pressing and releasing notifies property listeners right away`.
// Not ported: remote-core/src/test/java/androidx/compose/remote/core/ClickReentrancyTest.kt. The
// core runs no actions, so the re-entrancy depth goes with the action executor and its tests.
// The core returns the clicks to run, so a test that checks an action's effects (the int and float
// changes, haptics) is ported as the click that must run; the full action port goes with the
// executor.

class RcTapAndroidxPortTest {
  private val driver = ViewGestureDriver()

  /** `ClickModifierOperationTest.kt` gestures start at once: no 500 ms of clock before each. */
  private val clickDriver = ViewGestureDriver(gapBeforeGestureMillis = 0L)

  // PointerInputRouterMultiClickTest.kt: Root(100x100) > Box(100x50), pressed at (50, 25).

  @Test
  fun routerTest_tapFiresOnlyTheSingleClick() {
    val flow = TapFlow(routerRoot(combinedBox(frame = routerBoxFrame())))

    driver.tapWithNoHold(flow, x = ROUTER_PRESS_X, y = ROUTER_PRESS_Y)

    assertEquals(listOf("single"), flow.ran)
  }

  @Test
  fun routerTest_doubleTapFiresTheSingleClickOnceAndTheDoubleClickOnce() {
    val flow = TapFlow(routerRoot(combinedBox(frame = routerBoxFrame())))

    driver.tapWithNoHold(flow, x = ROUTER_PRESS_X, y = ROUTER_PRESS_Y)
    driver.now += DOUBLE_TAP_TIMEOUT_MILLIS / 2
    driver.tapWithNoHold(flow, x = ROUTER_PRESS_X, y = ROUTER_PRESS_Y)

    assertEquals(listOf("single", "double"), flow.ran)
  }

  @Test
  fun routerTest_twoSlowTapsFireTheSingleClickTwice() {
    val flow = TapFlow(routerRoot(combinedBox(frame = routerBoxFrame())))

    driver.tapWithNoHold(flow, x = ROUTER_PRESS_X, y = ROUTER_PRESS_Y)
    driver.now += DOUBLE_TAP_TIMEOUT_MILLIS + 1
    driver.tapWithNoHold(flow, x = ROUTER_PRESS_X, y = ROUTER_PRESS_Y)

    assertEquals(listOf("single", "single"), flow.ran)
  }

  @Test
  fun routerTest_withoutADoubleClickModifierEveryTapIsASingleClick() {
    val flow =
      TapFlow(
        routerRoot(
          node(
            "box",
            routerBoxFrame(),
            modifier(RcClickActionType.SINGLE, "single", routerBoxFrame()),
            modifier(RcClickActionType.LONG, "long", routerBoxFrame()),
          ),
        ),
      )

    driver.tapWithNoHold(flow, x = ROUTER_PRESS_X, y = ROUTER_PRESS_Y)
    driver.now += DOUBLE_TAP_TIMEOUT_MILLIS / 2
    driver.tapWithNoHold(flow, x = ROUTER_PRESS_X, y = ROUTER_PRESS_Y)

    assertEquals(listOf("single", "single"), flow.ran)
  }

  // MultiClickModifierOperationTest.kt

  @Test
  fun multiClickTest_singleClickModifier_tapInsideBox_runsActions() {
    val flow = TapFlow(boxWith(RcClickActionType.SINGLE, "single"))

    driver.singleTap(flow)

    assertEquals(listOf("single"), flow.ran)
  }

  @Test
  fun multiClickTest_longClickModifier_longPressInsideBox_runsActions() {
    // The frame the oracle paints before the up fires the due long press, ahead of the up (the
    // condition this rule is pinned under).
    val flow = TapFlow(boxWith(RcClickActionType.LONG, "long"))

    driver.longPress(flow)

    assertEquals(listOf("long"), flow.ran)
  }

  @Test
  fun multiClickTest_longClickModifier_longPressWithFrameDuringHold_runsActions() {
    val flow = TapFlow(boxWith(RcClickActionType.LONG, "long"), deliverWakes = true)

    driver.longPress(flow)

    assertEquals(listOf("long"), flow.ran)
  }

  @Test
  fun multiClickTest_longClickModifier_singleTapAndDoubleTap_doNotRunActions() {
    val flow = TapFlow(boxWith(RcClickActionType.LONG, "long"))

    driver.singleTap(flow)
    driver.now += GAP_BETWEEN_GESTURES_MILLIS
    driver.doubleTap(flow)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun multiClickTest_doubleClickModifier_doubleTapInsideBox_runsActions() {
    val flow = TapFlow(boxWith(RcClickActionType.DOUBLE, "double"))

    driver.doubleTap(flow)

    assertEquals(listOf("double"), flow.ran)
  }

  @Test
  fun multiClickTest_doubleClickModifier_singleTapAndLongPress_doNotRunActions() {
    val flow = TapFlow(boxWith(RcClickActionType.DOUBLE, "double"))

    driver.singleTap(flow)
    driver.now += GAP_BETWEEN_GESTURES_MILLIS
    driver.longPress(flow)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun multiClickTest_tapOutsideBox_doesNotRunActions() {
    val flow =
      TapFlow(document(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single"))))

    driver.singleTap(flow, x = TAP_OUTSIDE_BOX_PX, y = TAP_OUTSIDE_BOX_PX)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun multiClickTest_tapInsideInvisibleBox_doesNotRunActions() {
    val flow =
      TapFlow(
        document(
          node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single"), visible = false),
        ),
      )

    driver.singleTap(flow)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun multiClickTest_singleClickModifier_cancelledTap_doesNotRunActions() {
    val flow = TapFlow(boxWith(RcClickActionType.SINGLE, "single"))

    driver.cancelledTap(flow)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun multiClickTest_singleClickModifier_dragReleasingOutsideBox_doesNotRunActions() {
    val flow =
      TapFlow(document(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single"))))

    driver.swipe(flow, startX = INSIDE_X, startY = INSIDE_Y, endX = OUTSIDE_X, endY = INSIDE_Y)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun multiClickTest_singleClickModifier_dragWithinBox_runsActions() {
    val flow = TapFlow(boxWith(RcClickActionType.SINGLE, "single"))

    driver.swipe(flow, startX = INSIDE_X, startY = INSIDE_Y, endX = DRAG_END_X, endY = DRAG_END_Y)

    assertEquals(listOf("single"), flow.ran)
  }

  @Test
  fun multiClickTest_singleClickModifier_downConsumedByChild_doesNotRunActions() {
    val flow = TapFlow(document(nested(outer = RcClickActionType.SINGLE, inner = null)))

    driver.singleTap(flow, consumedDownAt = INNER_NODE_KEY)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun multiClickTest_singleClickModifier_upConsumedByChild_doesNotRunActions() {
    val flow = TapFlow(document(nested(outer = RcClickActionType.SINGLE, inner = null)))

    driver.singleTap(flow, consumedUpAt = INNER_NODE_KEY)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun multiClickTest_singleClickModifier_moveConsumedByParent_cancelsClick() {
    // The 200 px parent consumes moves (`consumed` on the move): `nested` is a 200 px box around.
    val flow = TapFlow(document(nested(outer = null, inner = RcClickActionType.SINGLE)))

    driver.swipe(
      flow,
      startX = INSIDE_X,
      startY = INSIDE_Y,
      endX = DRAG_END_X,
      endY = DRAG_END_Y,
      movesConsumed = true,
    )

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun multiClickTest_longClickModifier_moveConsumedByParent_cancelsLongPress() {
    // dispatchLongPress(moveBeforeHold = true, drawFrameDuringHold = true).
    val flow =
      TapFlow(document(nested(outer = null, inner = RcClickActionType.LONG)), deliverWakes = true)
    driver.now += GAP_BETWEEN_GESTURES_MILLIS
    flow.down(driver.now, INSIDE_X, INSIDE_Y)

    driver.now += SWIPE_STEP_MILLIS
    flow.move(driver.now, INSIDE_X + MOVE_BEFORE_HOLD_PX, INSIDE_Y, consumed = true)
    driver.now += LONG_HOLD_MILLIS
    flow.up(driver.now, INSIDE_X, INSIDE_Y)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun multiClickTest_doubleClickModifier_slowDoubleTap_doesNotRunActions() {
    val flow = TapFlow(boxWith(RcClickActionType.DOUBLE, "double"))

    driver.singleTap(flow)
    driver.singleTap(flow)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun multiClickTest_doubleClickModifier_tripleTap_runsActionsOnce() {
    val flow = TapFlow(boxWith(RcClickActionType.DOUBLE, "double"))

    driver.doubleTap(flow)
    driver.quickTap(flow)

    assertEquals(listOf("double"), flow.ran)
  }

  @Test
  fun multiClickTest_doubleClickModifier_secondTapFarAway_doesNotRunActions() {
    val farApart = 190f // (10, 10) and (190, 190) in a 200x200 box
    val nearCorner = 10f
    val flow = TapFlow(boxWith(RcClickActionType.DOUBLE, "double", boxFrame(size = 200f)))

    driver.singleTap(flow, x = nearCorner, y = nearCorner)
    driver.quickTap(flow, x = farApart, y = farApart)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun multiClickTest_combinedClick_tap_runsOnlySingleClickActions() {
    val flow = TapFlow(combinedBox())

    driver.singleTap(flow)

    assertEquals(listOf("single"), flow.ran)
  }

  @Test
  fun multiClickTest_combinedClick_doubleTap_runsSingleClickOnceAndDoubleClickOnce() {
    val flow = TapFlow(combinedBox())

    driver.doubleTap(flow)

    assertEquals(listOf("single", "double"), flow.ran)
  }

  @Test
  fun multiClickTest_combinedClick_longPress_runsOnlyLongClickActions() {
    val flow = TapFlow(combinedBox(), deliverWakes = true)

    driver.longPress(flow)

    assertEquals(listOf("long"), flow.ran)
  }

  @Test
  fun multiClickTest_combinedClick_longPressWithoutFrame_runsOnlyLongClickActions() {
    // No deadline is delivered before the up: the long press is found there, at the down position.
    val flow = TapFlow(combinedBox(), deliverWakes = false)

    driver.longPress(flow)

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
  fun multiClickTest_longClickModifier_pressShorterThanPlatformLongPressTimeout_doesNotRunActions() {
    val slowPlatform = 1000L // TestViewConfiguration.setLongPressTimeout(1000)
    val holdShorterThanTimeout = 600L
    val flow =
      TapFlow(
        boxWith(RcClickActionType.LONG, "long"),
        androidxDefaultConfig.copy(longPressTimeoutMillis = slowPlatform),
        deliverWakes = true,
      )

    driver.longPress(flow, holdMillis = holdShorterThanTimeout, drawFrameDuringHold = true)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun multiClickTest_longClickModifier_pressLongerThanPlatformLongPressTimeout_runsActions() {
    val fastPlatform = 200L // TestViewConfiguration.setLongPressTimeout(200)
    val holdLongerThanTimeout = 300L
    val flow =
      TapFlow(
        boxWith(RcClickActionType.LONG, "long"),
        androidxDefaultConfig.copy(longPressTimeoutMillis = fastPlatform),
        deliverWakes = true,
      )

    driver.longPress(flow, holdMillis = holdLongerThanTimeout)

    assertEquals(listOf("long"), flow.ran)
  }

  @Test
  fun multiClickTest_doubleClickModifier_secondTapAfterPlatformDoubleTapTimeout_doesNotRunActions() {
    val shortTimeout = 30L // TestViewConfiguration.setDoubleTapTimeout(30); second down is 50 ms on
    val flow =
      TapFlow(
        boxWith(RcClickActionType.DOUBLE, "double"),
        androidxDefaultConfig.copy(doubleTapTimeoutMillis = shortTimeout),
      )

    driver.doubleTap(flow)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun multiClickTest_doubleClickModifier_secondTapWithinPlatformDoubleTapTimeout_runsActions() {
    val longTimeout = 1000L // setDoubleTapTimeout(1000)
    val flow =
      TapFlow(
        boxWith(RcClickActionType.DOUBLE, "double"),
        androidxDefaultConfig.copy(doubleTapTimeoutMillis = longTimeout),
      )

    driver.singleTap(flow)
    driver.singleTap(flow)

    assertEquals(listOf("double"), flow.ran)
  }

  @Test
  fun multiClickTest_doubleClickModifier_secondTapBeyondPlatformDoubleTapSlop_doesNotRunActions() {
    val tightSlop = 10f // TestViewConfiguration.setScaledDoubleTapSlop(10); taps 30 px apart
    val secondTapX = INSIDE_X + SECOND_TAP_DISTANCE_PX
    val flow =
      TapFlow(
        boxWith(RcClickActionType.DOUBLE, "double", boxFrame(size = 200f)),
        androidxDefaultConfig.copy(doubleTapSlop = tightSlop),
      )

    driver.singleTap(flow)
    driver.quickTap(flow, x = secondTapX)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun multiClickTest_singleClickModifier_longPressInsideBox_runsActions() {
    // pv/MultiClickModifierOperationTest.kt:690: a hold on a SINGLE-only box is a click at the up.
    val flow = TapFlow(boxWith(RcClickActionType.SINGLE, "single"))

    driver.longPress(flow)

    assertEquals(listOf("single"), flow.ran)
  }

  @Test
  fun multiClickTest_singleClickModifier_accessibilityClick_runsActions() {
    // pv/MultiClickModifierOperationTest.kt:629.
    val box = node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single"))
    val flow = TapFlow(box)

    flow.semanticClick(box)

    assertEquals(listOf("single"), flow.ran)
  }

  @Test
  fun multiClickTest_combinedClick_accessibilityClick_runsOnlySingleClickActions() {
    // pv/MultiClickModifierOperationTest.kt:656.
    val box = combinedBox()
    val flow = TapFlow(box)

    flow.semanticClick(box)

    assertEquals(listOf("single"), flow.ran)
  }

  // ClickModifierOperationTest.kt

  @Test
  fun clickTest_tapInsideBox_runsAllClickActions() {
    // AndroidX runs three actions and a haptic here; the core returns the one click that runs them.
    val flow = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.CLICK, "click")))

    clickDriver.singleTap(flow)

    assertEquals(
      listOf(
        Fired(
          nodeKey = "box",
          name = "click",
          type = RcClickActionType.CLICK,
          localX = INSIDE_X,
          localY = INSIDE_Y,
        ),
      ),
      flow.fired,
    )
  }

  @Test
  fun clickTest_tapOutsideBox_doesNotRunActions() {
    val flow =
      TapFlow(document(node("box", boxFrame(), modifier(RcClickActionType.CLICK, "click"))))

    clickDriver.singleTap(flow, x = TAP_OUTSIDE_BOX_PX, y = TAP_OUTSIDE_BOX_PX)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun clickTest_dragReleasingOutsideBox_doesNotRunClickActions() {
    val flow =
      TapFlow(document(node("box", boxFrame(), modifier(RcClickActionType.CLICK, "click"))))

    clickDriver.swipe(flow, startX = INSIDE_X, startY = INSIDE_Y, endX = OUTSIDE_X, endY = INSIDE_Y)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun clickTest_dragWithinBox_runsClickActions() {
    val flow = TapFlow(boxWith(RcClickActionType.CLICK, "click"))

    clickDriver.swipe(
      flow,
      startX = INSIDE_X,
      startY = INSIDE_Y,
      endX = DRAG_END_X,
      endY = DRAG_END_Y,
    )

    assertEquals(listOf("click"), flow.ran)
  }

  @Test
  fun clickTest_dragAlongLeftEdgeOfBox_runsClickActions() {
    val flow = TapFlow(boxWith(RcClickActionType.CLICK, "click"))

    clickDriver.swipe(
      flow,
      startX = 0f,
      startY = EDGE_DRAG_START_Y,
      endX = 0f,
      endY = EDGE_DRAG_END_Y,
    )

    assertEquals(listOf("click"), flow.ran)
  }

  @Test
  fun clickTest_cancelledTap_doesNotRunActions() {
    val flow = TapFlow(boxWith(RcClickActionType.CLICK, "click"))

    clickDriver.cancelledTap(flow)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun clickTest_tapInsideInvisibleBox_doesNotRunActions() {
    val flow =
      TapFlow(
        document(
          node("box", boxFrame(), modifier(RcClickActionType.CLICK, "click"), visible = false),
        ),
      )

    clickDriver.singleTap(flow)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun clickTest_downConsumedByChild_doesNotRunActions() {
    val flow = TapFlow(document(nested(outer = RcClickActionType.CLICK, inner = null)))

    clickDriver.singleTap(flow, consumedDownAt = INNER_NODE_KEY)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun clickTest_upConsumedByChild_doesNotRunActions() {
    val flow = TapFlow(document(nested(outer = RcClickActionType.CLICK, inner = null)))

    clickDriver.singleTap(flow, consumedUpAt = INNER_NODE_KEY)

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun clickTest_moveConsumedByChild_cancelsClick() {
    val flow = TapFlow(document(nested(outer = RcClickActionType.CLICK, inner = null)))

    clickDriver.swipe(
      flow,
      startX = INSIDE_X,
      startY = INSIDE_Y,
      endX = DRAG_END_X,
      endY = DRAG_END_Y,
      movesConsumed = true,
    )

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun clickTest_moveConsumedByParent_cancelsClick() {
    val flow = TapFlow(document(nested(outer = null, inner = RcClickActionType.CLICK)))

    clickDriver.swipe(
      flow,
      startX = INSIDE_X,
      startY = INSIDE_Y,
      endX = DRAG_END_X,
      endY = DRAG_END_Y,
      movesConsumed = true,
    )

    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun clickTest_accessibilityClick_runsClickActions() {
    // pv/ClickModifierOperationTest.kt:313.
    val box = node("box", boxFrame(), modifier(RcClickActionType.CLICK, "click"))
    val flow = TapFlow(box)

    flow.semanticClick(box)

    assertEquals(listOf("click"), flow.ran)
  }

  @Test
  fun clickTest_tapInsideClickableChild_runsOnlyChildActions() {
    val child = node("child", boxFrame(), modifier(RcClickActionType.CLICK, "child"))
    val parent =
      node(
        "parent",
        boxFrame(size = 200f),
        modifier(RcClickActionType.CLICK, "parent", boxFrame(size = 200f)),
        children = listOf(child),
      )
    val flow = TapFlow(document(parent))

    clickDriver.singleTap(flow)

    assertEquals(listOf("child"), flow.ran)
  }

  @Test
  fun clickTest_tapBesideClickableChild_runsParentActions() {
    val besideChild = 150f
    val child = node("child", boxFrame(), modifier(RcClickActionType.CLICK, "child"))
    val parent =
      node(
        "parent",
        boxFrame(size = 200f),
        modifier(RcClickActionType.CLICK, "parent", boxFrame(size = 200f)),
        children = listOf(child),
      )
    val flow = TapFlow(document(parent))

    clickDriver.singleTap(flow, x = besideChild, y = besideChild)

    assertEquals(listOf("parent"), flow.ran)
  }

  @Test
  fun clickTest_tapAfterDocumentIsReplaced_runsClickActionsOfNewDocument() {
    // The same router sees both documents, as the player does (PointerInputRouter.java:125-129).
    val flow = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.CLICK, "old")))
    clickDriver.singleTap(flow)

    flow.replaceDocument(node("box", boxFrame(), modifier(RcClickActionType.CLICK, "new")))
    clickDriver.singleTap(flow)

    assertEquals(listOf("old", "new"), flow.ran)
  }

  // RemoteComposePlayerTest.kt

  @Test
  fun playerTest_clickableComponent_consumesWhenClickingInteractiveComponent() {
    val flow = TapFlow(leftClickableAndRightPlainBoxes())

    assertEquals(true, flow.down(PLAYER_UPTIME_MILLIS, LEFT_BOX_X, MIDDLE_Y))
  }

  @Test
  fun playerTest_clickableComponent_doesNotConsumeWhenClickingNonInteractiveComponent() {
    val flow = TapFlow(leftClickableAndRightPlainBoxes())

    assertEquals(false, flow.down(PLAYER_UPTIME_MILLIS, RIGHT_BOX_X, MIDDLE_Y))
  }

  @Test
  fun playerTest_clickableComponent_consecutiveClicks_dispatchesEachClick() {
    val flow = TapFlow(leftClickableAndRightPlainBoxes())

    driver.singleTap(flow, x = LEFT_BOX_X, y = MIDDLE_Y)
    driver.singleTap(flow, x = LEFT_BOX_X, y = MIDDLE_Y)

    assertEquals(listOf("click", "click"), flow.ran)
  }

  @Test
  fun playerTest_clickableComponent_doesNotClickWhenReleasingDragGesture() {
    val flow = TapFlow(leftClickableAndRightPlainBoxes())

    val isClaimed =
      driver.swipe(
        flow,
        startX = LEFT_BOX_X,
        startY = MIDDLE_Y,
        endX = SWIPE_END_X,
        endY = MIDDLE_Y,
      )

    assertEquals(emptyList(), flow.ran)
    assertEquals(true, isClaimed)
  }

  // PointerInputRouterDocumentTest.kt

  @Test
  fun documentRouterTest_tapAfterTheDocumentIsReplaced_clicksInTheNewDocument() {
    val flow = TapFlow(boxWith(RcClickActionType.CLICK, "click1"))
    flow.tap(downAt = PLAYER_UPTIME_MILLIS)

    flow.replaceDocument(boxWith(RcClickActionType.CLICK, "click2"))
    flow.tap(downAt = PLAYER_UPTIME_MILLIS + LONG_HOLD_MILLIS)

    assertEquals(listOf("click1", "click2"), flow.ran)
  }

  @Test
  fun documentRouterTest_documentReplacedWhileThePointerIsDown_getsANewGesture() {
    val flow = TapFlow(boxWith(RcClickActionType.CLICK, "click1"))
    flow.down(PLAYER_UPTIME_MILLIS)

    flow.replaceDocument(boxWith(RcClickActionType.CLICK, "click2"))
    flow.up(PLAYER_UPTIME_MILLIS + TAP_HOLD_MILLIS)
    flow.tap(downAt = PLAYER_UPTIME_MILLIS + LONG_HOLD_MILLIS)

    assertEquals(listOf("click2"), flow.ran)
  }

  @Test
  fun documentRouterTest_documentWithoutALayout_isNeitherDispatchedNorConsumed() {
    // The router takes a root, so a root with no components is the closest to AndroidX's null
    // root layout component (PointerInputRouter.java:119).
    val flow = TapFlow(document())

    val downClaimed = flow.down(PLAYER_UPTIME_MILLIS)
    val ranAfterDown = flow.ran.toList()
    flow.move(PLAYER_UPTIME_MILLIS + 1, INSIDE_X, INSIDE_Y)
    val ranAfterMove = flow.ran.toList()
    flow.up(PLAYER_UPTIME_MILLIS + TAP_HOLD_MILLIS)

    assertFalse(downClaimed)
    assertEquals(emptyList(), ranAfterDown)
    assertEquals(emptyList(), ranAfterMove)
    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun documentRouterTest_tapAfterADocumentWithoutALayout_clicks() {
    val flow = TapFlow(document())
    flow.tap(downAt = PLAYER_UPTIME_MILLIS)

    flow.replaceDocument(boxWith(RcClickActionType.CLICK, "click"))
    flow.tap(downAt = PLAYER_UPTIME_MILLIS + LONG_HOLD_MILLIS)

    assertEquals(listOf("click"), flow.ran)
  }

  /**
   * `createLeftBoxInteractiveDocument` of `RemoteComposePlayerTest.kt`: a row of two 150x300 boxes,
   * a click on the left one only, under the [DOCUMENT_SIZE_PX] root.
   */
  private fun leftClickableAndRightPlainBoxes(): RectNode {
    val leftFrame =
      RectFrame(left = 0f, top = 0f, width = PLAYER_BOX_WIDTH_PX, height = PLAYER_BOX_HEIGHT_PX)
    val rightFrame =
      RectFrame(
        left = PLAYER_BOX_WIDTH_PX,
        top = 0f,
        width = PLAYER_BOX_WIDTH_PX,
        height = PLAYER_BOX_HEIGHT_PX,
      )
    return document(
      node("left", leftFrame, modifier(RcClickActionType.CLICK, "click", leftFrame)),
      node("right", rightFrame),
    )
  }

  private fun boxWith(
    type: RcClickActionType,
    name: String,
    frame: RectFrame = boxFrame(),
  ) = document(node("box", frame, modifier(type, name, frame)))

  /** The `Root(100x100)` of `PointerInputRouterMultiClickTest.kt` around [box]. */
  private fun routerRoot(box: RectNode) = node("root", boxFrame(), children = listOf(box))

  /** The `BoxLayout` of `PointerInputRouterMultiClickTest.kt`: 100 wide, 50 high. */
  private fun routerBoxFrame() =
    RectFrame(left = 0f, top = 0f, width = BOX_SIZE_PX, height = BOX_SIZE_PX / 2)

  private companion object {
    /** The point `PointerInputRouterMultiClickTest.kt` presses, in the middle of its box. */
    const val ROUTER_PRESS_X = 50f
    const val ROUTER_PRESS_Y = 25f

    /** Where AndroidX's tap-outside tests tap: past the 100x100 box, inside the player. */
    const val TAP_OUTSIDE_BOX_PX = 150f

    /** Where AndroidX's drag-within-box tests release: inside the box, past the touch slop. */
    const val DRAG_END_X = 75f
    const val DRAG_END_Y = 65f

    /** The left-edge drag of `dragAlongLeftEdgeOfBox_runsClickActions`. */
    const val EDGE_DRAG_START_Y = 20f
    const val EDGE_DRAG_END_Y = 80f

    /** The slight move after the down of AndroidX's `dispatchLongPress(moveBeforeHold = true)`. */
    const val MOVE_BEFORE_HOLD_PX = 20f

    /** Distance of the second tap in the `setScaledDoubleTapSlop(10)` test, past that slop. */
    const val SECOND_TAP_DISTANCE_PX = 30f
  }
}

/** The timing of AndroidX's `dispatchSingleTap`, `dispatchDoubleTap`, ... test helpers. */
private class ViewGestureDriver(
  var now: Long = PLAYER_UPTIME_MILLIS,
  private val gapBeforeGestureMillis: Long = GAP_BETWEEN_GESTURES_MILLIS,
) {
  fun singleTap(
    flow: TapFlow,
    x: Float = INSIDE_X,
    y: Float = INSIDE_Y,
    consumedDownAt: String? = null,
    consumedUpAt: String? = null,
  ) {
    now += gapBeforeGestureMillis
    flow.down(now, x, y, consumedDownAt)
    now += TAP_HOLD_MILLIS
    flow.up(now, x, y, consumedUpAt)
  }

  /** A tap whose down and up share one instant: the router test's `FakeClock` never advances. */
  fun tapWithNoHold(flow: TapFlow, x: Float, y: Float) {
    flow.down(now, x, y)
    flow.up(now, x, y)
  }

  fun doubleTap(flow: TapFlow, x: Float = INSIDE_X, y: Float = INSIDE_Y) {
    now += gapBeforeGestureMillis
    flow.down(now, x, y)
    now += TAP_HOLD_MILLIS
    flow.up(now, x, y)
    now += QUICK_GAP_MILLIS
    flow.down(now, x, y)
    now += TAP_HOLD_MILLIS
    flow.up(now, x, y)
  }

  fun longPress(
    flow: TapFlow,
    x: Float = INSIDE_X,
    y: Float = INSIDE_Y,
    holdMillis: Long = LONG_HOLD_MILLIS,
    drawFrameDuringHold: Boolean = false,
  ) {
    now += gapBeforeGestureMillis
    flow.down(now, x, y)
    now += holdMillis
    if (drawFrameDuringHold) flow.wake(now)
    flow.up(now, x, y)
  }

  /** A tap that follows the previous one closely enough to count as a double tap. */
  fun quickTap(flow: TapFlow, x: Float = INSIDE_X, y: Float = INSIDE_Y) {
    now += QUICK_GAP_MILLIS
    flow.down(now, x, y)
    now += TAP_HOLD_MILLIS
    flow.up(now, x, y)
  }

  fun cancelledTap(flow: TapFlow) {
    now += gapBeforeGestureMillis
    flow.down(now, INSIDE_X, INSIDE_Y)
    now += TAP_HOLD_MILLIS
    flow.cancel(now)
  }

  fun swipe(
    flow: TapFlow,
    startX: Float,
    startY: Float,
    endX: Float,
    endY: Float,
    movesConsumed: Boolean = false,
  ): Boolean {
    now += gapBeforeGestureMillis
    val isClaimed = flow.down(now, startX, startY)
    for (step in 1..SWIPE_STEPS) {
      now += SWIPE_STEP_MILLIS
      val x = startX + (endX - startX) * step / SWIPE_STEPS
      val y = startY + (endY - startY) * step / SWIPE_STEPS
      flow.move(now, x, y, consumed = movesConsumed)
    }
    now += SWIPE_STEP_MILLIS
    flow.up(now, endX, endY)
    return isClaimed
  }
}

private const val GAP_BETWEEN_GESTURES_MILLIS = 500L
private const val SWIPE_STEPS = 5
private const val SWIPE_STEP_MILLIS = 20L

/** `RemoteComposePlayerTest.kt`: the two boxes are 150x300; its clicks land in the middle. */
private const val PLAYER_BOX_WIDTH_PX = 150f
private const val PLAYER_BOX_HEIGHT_PX = 300f
private const val LEFT_BOX_X = 75f
private const val RIGHT_BOX_X = 225f
private const val MIDDLE_Y = 150f
private const val SWIPE_END_X = 250f
