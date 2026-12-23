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
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse

// lint-ok: R37 attribution. Ported from AndroidX compose/remote at 6640f95471fa (Apache 2.0), from
// remote-core/src/test/java/androidx/compose/remote/core/input/, so the hit path of our core is
// held to the tests of the View player's. Each test keeps its AndroidX name behind a prefix naming
// its file, and its expected values:
// - hitPathTest_: HitPathTrackerTest.kt has 12 tests; all are ported. AndroidX counts the events
//   each component records (HitPathTrackerTest.kt:362-519); the core runs no events on a
//   component, so a move is counted as the calls for a local point, one per click modifier held.
//   `pointer down outside the root` is ported as one pointer: the original holds pointer 0 on the
//   box and sends pointer 1 down, move and up outside the root; here the only pointer goes down
//   outside the root. `path of twenty components` is ported twice (a deadline fires outer first as
//   the initial pass goes; the up goes inner first as the main pass does, and a LONG due at the
//   up has fired by then, in the frame painted before the up). `overlapping children -
//   higher zIndex child wins` is ported with the layout ordering the children as
//   LayoutComponent.java:217-218 and the core taking the last. `pointers at different depths` and
//   `child added while another branch is down` are ported twice each (the deadline is the initial
//   pass, the up the main pass; a due LONG fires before the up), with the pointers 0, 1, 2
// (and 3): each
//   joins the held path, and a component hit again still gets each event once.
//   `second pointer on another child`, `pointer up removes its own branch`, the two `two pointers
//   on one child`, `pointer id 31`, `pointer id above 31` and `negative pointer id` are ported with
//   the original pointer ids.
// - hitPathVisibilityTest_: HitPathTrackerVisibilityTest.kt. `gone component on top` and `invisible
//   component on top` are one test: a component is shown or not, the layout does not tell GONE from
//   INVISIBLE.
// - PointerInputRouterTouchLifecycleTest.kt is not ported: its four tests run the touch-down,
//   touch-up and touch-cancel modifiers, which are not click modifiers. A cancelled tap and a tap
//   after a cancelled one are `clickTest_cancelledTap_doesNotRunActions` and
//   `multiClickTest_singleClickModifier_cancelledTap_doesNotRunActions` (RcTapAndroidxPortTest).
//   PointerInputRouterTouchDownTest.kt, PointerInputRouterTouchUpTest.kt and
//   PointerInputRouterRippleTest.kt run those modifiers and the ripple, not clicks.
//   PointerInputRouterScrollTest.kt needs a scroll modifier; its click cases (`drag within touch
//   slop still clicks`, `drag beyond touch slop scrolls and cancels the click`) are the in-frame
//   drag and the consumed move of `clickTest_dragWithinBox_runsClickActions` and
//   `clickTest_moveConsumedByParent_cancelsClick`.

class RcTapHitPathPortTest {
  private val t0 = PLAYER_UPTIME_MILLIS

  // HitPathTrackerTest.kt

  @Test
  fun hitPathTest_secondPointerOnAnotherChild_theSharedParentGetsEachEventOnce() {
    // HitPathTrackerTest.kt:63: pointer 0 on the left box, pointer 1 on the right one; pointer 1
    // moves, and the left box is under pointer 0 only.
    val flow = TapFlow(sideBySideDocument())
    flow.down(t0, x = LEFT_BOX_X, y = PATH_POINT_PX, pointer = FIRST_POINTER)
    flow.down(t0 + 1, x = RIGHT_BOX_X, y = PATH_POINT_PX, pointer = SECOND_POINTER)

    val localPointCalls =
      flow.moveCountingLocalPoints(
        t0 + MOVE_OFFSET_MILLIS,
        x = RIGHT_BOX_X,
        y = PATH_POINT_PX,
        pointer = SECOND_POINTER,
      )

    assertEquals(mapOf("parent" to 1, "right" to 1), localPointCalls)
  }

  @Test
  fun hitPathTest_pointerUpRemovesItsOwnBranchAndKeepsTheOtherOne() {
    // HitPathTrackerTest.kt:173: pointer 0 was on the left box and is up; pointer 1 moves on the
    // right box.
    val flow = TapFlow(sideBySideDocument())
    flow.down(t0, x = LEFT_BOX_X, y = PATH_POINT_PX, pointer = FIRST_POINTER)
    flow.down(t0 + 1, x = RIGHT_BOX_X, y = PATH_POINT_PX, pointer = SECOND_POINTER)
    flow.up(t0 + 2, x = LEFT_BOX_X, y = PATH_POINT_PX, pointer = FIRST_POINTER)

    val localPointCalls =
      flow.moveCountingLocalPoints(
        t0 + MOVE_OFFSET_MILLIS,
        x = RIGHT_BOX_X,
        y = PATH_POINT_PX,
        pointer = SECOND_POINTER,
      )

    assertEquals(mapOf("parent" to 1, "right" to 1), localPointCalls)
  }

  @Test
  fun hitPathTest_twoPointersOnOneChild_theChildStaysWhileOneOfThemIsDown() {
    // HitPathTrackerTest.kt:236: pointers 0 and 1 went down on the child, and pointer 0 is up.
    val flow = TapFlow(sideBySideDocument())
    flow.down(t0, x = TWO_FINGERS_X, y = PATH_POINT_PX, pointer = FIRST_POINTER)
    flow.down(t0 + 1, x = SECOND_FINGER_X, y = PATH_POINT_PX, pointer = SECOND_POINTER)
    flow.up(t0 + 2, x = TWO_FINGERS_X, y = PATH_POINT_PX, pointer = FIRST_POINTER)

    val localPointCalls =
      flow.moveCountingLocalPoints(
        t0 + MOVE_OFFSET_MILLIS,
        x = SECOND_FINGER_X,
        y = PATH_POINT_PX,
        pointer = SECOND_POINTER,
      )

    assertEquals(mapOf("parent" to 1, "left" to 1), localPointCalls)
  }

  @Test
  fun hitPathTest_twoPointersOnOneChild_theChildIsRemovedWhenBothAreUp() {
    // HitPathTrackerTest.kt:293: both pointers went down on the left box and are up; a new pointer
    // goes down on the right box, and its deadline reaches the parent and the right box only.
    val flow = TapFlow(sideBySideDocument())
    flow.down(t0, x = TWO_FINGERS_X, y = PATH_POINT_PX, pointer = FIRST_POINTER)
    flow.down(t0 + 1, x = SECOND_FINGER_X, y = PATH_POINT_PX, pointer = SECOND_POINTER)
    flow.up(t0 + 2, x = TWO_FINGERS_X, y = PATH_POINT_PX, pointer = FIRST_POINTER)
    flow.up(t0 + 3, x = SECOND_FINGER_X, y = PATH_POINT_PX, pointer = SECOND_POINTER)
    flow.down(t0 + MOVE_OFFSET_MILLIS, x = RIGHT_BOX_X, y = PATH_POINT_PX, pointer = FIRST_POINTER)

    flow.wake(t0 + MOVE_OFFSET_MILLIS + LONG_PRESS_TIMEOUT_MILLIS)

    assertEquals(listOf("parent", "right"), flow.ran)
  }

  @Test
  fun hitPathTest_pointerId31AndAnotherPointerOnOneComponent_itGetsEachEventOnce() {
    // HitPathTrackerTest.kt:554: 31 is the largest pointer id.
    val flow = TapFlow(node("box", boxFrame(), modifier(RcClickActionType.LONG, "box")))
    flow.down(t0, x = TWO_FINGERS_X, y = PATH_POINT_PX, pointer = LARGEST_POINTER)
    flow.down(t0 + 1, x = SECOND_FINGER_X, y = PATH_POINT_PX, pointer = FIRST_POINTER)

    val localPointCalls =
      flow.moveCountingLocalPoints(
        t0 + MOVE_OFFSET_MILLIS,
        x = TWO_FINGERS_X,
        y = PATH_POINT_PX,
        pointer = LARGEST_POINTER,
      )

    assertEquals(mapOf("box" to 1), localPointCalls)
  }

  @Test
  fun hitPathTest_pointerIdAbove31IsRejected() {
    // HitPathTrackerTest.kt:595.
    val flow = TapFlow(document())

    assertFailsWith<IllegalArgumentException> {
      flow.down(t0, x = PATH_POINT_PX, y = PATH_POINT_PX, pointer = LARGEST_POINTER + 1)
    }
  }

  @Test
  fun hitPathTest_negativePointerIdIsRejected() {
    // HitPathTrackerTest.kt:609.
    val flow = TapFlow(document())

    assertFailsWith<IllegalArgumentException> {
      flow.down(t0, x = PATH_POINT_PX, y = PATH_POINT_PX, pointer = -1)
    }
  }

  @Test
  fun hitPathTest_pointerDownOutsideTheRoot_noComponentGetsItsEvents() {
    // Root(100x100) > Box(100x100); the down is at (150, 35).
    val flow =
      TapFlow(
        node(
          "root",
          boxFrame(),
          children = listOf(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "box"))),
        ),
      )

    val isClaimed = flow.down(t0, x = OUTSIDE_THE_ROOT_X, y = INSIDE_Y)
    flow.up(t0 + TAP_HOLD_MILLIS, x = OUTSIDE_THE_ROOT_X, y = INSIDE_Y)

    assertFalse(isClaimed)
    assertEquals(emptyList(), flow.ran)
  }

  @Test
  fun hitPathTest_pathOfTwentyComponents_everyComponentGetsTheEventInOrder_atTheDeadline() {
    // The initial pass goes outer to inner; a frame paints the held path in that order.
    val flow = TapFlow(nestedLongs(PATH_LENGTH))

    flow.down(t0, PATH_POINT_PX, PATH_POINT_PX)
    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS)

    assertEquals((1..PATH_LENGTH).map { "box $it" }, flow.ran)
  }

  @Test
  fun hitPathTest_pathOfTwentyComponents_everyComponentGetsTheEventInOrder_atTheUp() {
    // The oracle paints a frame before the up: every LONG is due, and that frame fires due LONGs in
    // paint order, outer first, before the up's walk (the condition this rule is pinned under).
    val flow = TapFlow(nestedLongs(PATH_LENGTH))

    flow.down(t0, PATH_POINT_PX, PATH_POINT_PX)
    flow.up(t0 + LONG_HOLD_MILLIS, PATH_POINT_PX, PATH_POINT_PX)

    assertEquals((1..PATH_LENGTH).map { "box $it" }, flow.ran)
  }

  @Test
  fun hitPathTest_overlappingChildren_higherZIndexChildWinsOverLaterSibling() {
    // The layout lists [back (z=1), front (z=5)] in hit order; the core takes the last.
    val back = node("back", boxFrame(), modifier(RcClickActionType.LONG, "back"))
    val front = node("front", boxFrame(), modifier(RcClickActionType.LONG, "front"))
    val parent =
      node(
        "parent",
        boxFrame(),
        modifier(RcClickActionType.LONG, "parent"),
        children = listOf(back, front),
      )
    val flow = TapFlow(document(parent))

    flow.down(t0)
    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS)

    assertEquals(listOf("parent", "front"), flow.ran)
  }

  @Test
  fun hitPathTest_pointersAtDifferentDepths_aChildHitAgainGetsEachEventOnce_atTheDeadline() {
    val flow = TapFlow(differentDepthsDocument())
    pressDifferentDepths(flow)

    flow.wake(t0 + LONG_PRESS_TIMEOUT_MILLIS)

    assertEquals(listOf("parent", "right"), flow.ran)
  }

  @Test
  fun hitPathTest_pointersAtDifferentDepths_aChildHitAgainGetsEachEventOnce_atTheUp() {
    val flow = TapFlow(differentDepthsDocument())
    pressDifferentDepths(flow)

    // The oracle paints a frame before the up: both LONGs are due, and that frame fires due LONGs
    // in paint order, parent first, before the up's walk (the condition this rule is pinned
    // under).
    flow.up(t0 + LONG_HOLD_MILLIS, x = RIGHT_BOX_X, y = PATH_POINT_PX, pointer = FIRST_POINTER)

    assertEquals(listOf("parent", "right"), flow.ran)
  }

  @Test
  fun hitPathTest_pointersAtDifferentDepths_aChildHitAgainGetsEachEventOnce_atAMove() {
    val flow = TapFlow(differentDepthsDocument())
    pressDifferentDepths(flow)

    val localPointCalls =
      flow.moveCountingLocalPoints(
        t0 + MOVE_OFFSET_MILLIS,
        x = RIGHT_BOX_X,
        y = PATH_POINT_PX,
        pointer = FIRST_POINTER,
      )

    // One call per click modifier: parent and right have one LONG each, a node is held once.
    assertEquals(mapOf("parent" to 1, "right" to 1), localPointCalls)
  }

  @Test
  fun hitPathTest_childAddedWhileAnotherBranchIsDown_itGetsEachEventOnce_atAMove() {
    val flow = TapFlow(addedChildDocument())
    pressAddedChild(flow)

    val localPointCalls =
      flow.moveCountingLocalPoints(
        t0 + MOVE_OFFSET_MILLIS,
        x = INNER_TWO_X,
        y = PATH_POINT_PX,
        pointer = THIRD_POINTER,
      )

    // One call per click modifier: left and inner 2 have one LONG each, a node is held once.
    assertEquals(mapOf("left" to 1, "inner 2" to 1), localPointCalls)
  }

  @Test
  fun hitPathTest_childAddedWhileAnotherBranchIsDown_itGetsEachEventOnce_atTheDeadline() {
    val flow = TapFlow(addedChildDocument())
    pressAddedChild(flow)

    flow.wake(t0 + LAST_DOWN_OFFSET_MILLIS + LONG_PRESS_TIMEOUT_MILLIS)

    assertEquals(listOf("left", "inner 2"), flow.ran)
  }

  @Test
  fun hitPathTest_childAddedWhileAnotherBranchIsDown_itGetsEachEventOnce_atTheUp() {
    val flow = TapFlow(addedChildDocument())
    pressAddedChild(flow)

    flow.up(t0 + LONG_HOLD_MILLIS, x = INNER_TWO_X, y = PATH_POINT_PX, pointer = THIRD_POINTER)

    // AndroidX oracle: `left` is held by pointer 0 and `inner 2` by pointer 2; a frame fires them
    // in paint order before the up.
    assertEquals(listOf("left", "inner 2"), flow.ran)
  }

  // HitPathTrackerVisibilityTest.kt: Root(100x300) > [bottom Box(100x50), top Box(100x50)].

  @Test
  fun hitPathVisibilityTest_goneOrInvisibleComponentOnTopIsNotHit() {
    val flow = TapFlow(overlappingClickBoxes(topVisible = false))

    flow.tap(downAt = t0, x = OVERLAP_X, y = OVERLAP_Y)

    assertEquals(listOf("bottom"), flow.ran)
  }

  @Test
  fun hitPathVisibilityTest_visibleComponentOnTopIsHit() {
    val flow = TapFlow(overlappingClickBoxes(topVisible = true))

    flow.tap(downAt = t0, x = OVERLAP_X, y = OVERLAP_Y)

    assertEquals(listOf("top"), flow.ran)
  }

  @Test
  fun hitPathVisibilityTest_pointerOverNothingVisibleIsNeitherDispatchedNorConsumed() {
    val flow = TapFlow(overlappingClickBoxes(topVisible = false))

    val isClaimed = flow.down(t0, x = OVERLAP_X, y = BELOW_BOTH_BOXES_Y)
    flow.up(t0 + TAP_HOLD_MILLIS, x = OVERLAP_X, y = BELOW_BOTH_BOXES_Y)

    assertFalse(isClaimed)
    assertEquals(emptyList(), flow.ran)
  }

  /** Root(100x100) > 20 boxes of 100x100, each in the one before it, each with a LONG. */
  private fun nestedLongs(count: Int): RectNode =
    (count downTo 1)
      .fold(emptyList<RectNode>()) { inner, number ->
        listOf(
          node(
            "box $number",
            boxFrame(),
            modifier(RcClickActionType.LONG, "box $number"),
            children = inner,
          ),
        )
      }
      .let { node("root", boxFrame(), children = it) }

  /** Root(200x100) > parent(200x100) > [left(100x100), right(100x100)], each with a LONG. */
  private fun sideBySideDocument(): RectNode {
    val left = longBox("left", RectFrame(0f, 0f, BOX_SIZE_PX, BOX_SIZE_PX))
    val right = longBox("right", RectFrame(BOX_SIZE_PX, 0f, BOX_SIZE_PX, BOX_SIZE_PX))
    val parent =
      longBox("parent", RectFrame(0f, 0f, TWO_BOXES_WIDTH_PX, BOX_SIZE_PX), listOf(left, right))
    return node(
      "root",
      RectFrame(0f, 0f, TWO_BOXES_WIDTH_PX, BOX_SIZE_PX),
      children = listOf(parent),
    )
  }

  private fun longBox(key: String, frame: RectFrame, children: List<RectNode> = emptyList()) =
    node(key, frame, modifier(RcClickActionType.LONG, key, frame), children = children)

  private fun silentBox(key: String, frame: RectFrame, children: List<RectNode> = emptyList()) =
    node(key, frame, children = children)

  /** `pointers at different depths`: the pointers are the downs on right, inner and right again. */
  private fun differentDepthsDocument(): RectNode {
    val inner = silentBox("inner", RectFrame(0f, 0f, BOX_SIZE_PX, BOX_SIZE_PX))
    val left = silentBox("left", RectFrame(0f, 0f, BOX_SIZE_PX, BOX_SIZE_PX), listOf(inner))
    val right = longBox("right", RectFrame(BOX_SIZE_PX, 0f, BOX_SIZE_PX, BOX_SIZE_PX))
    val parent =
      longBox("parent", RectFrame(0f, 0f, TWO_BOXES_WIDTH_PX, BOX_SIZE_PX), listOf(left, right))
    return node(
      "root",
      RectFrame(0f, 0f, TWO_BOXES_WIDTH_PX, BOX_SIZE_PX),
      children = listOf(parent),
    )
  }

  private fun pressDifferentDepths(flow: TapFlow) {
    flow.down(t0, x = RIGHT_BOX_X, y = PATH_POINT_PX, pointer = FIRST_POINTER)
    flow.down(t0 + 1, x = PATH_POINT_PX, y = PATH_POINT_PX, pointer = SECOND_POINTER)
    flow.down(t0 + 2, x = RIGHT_BOX_AGAIN_X, y = PATH_POINT_PX, pointer = THIRD_POINTER)
  }

  /** `child added while another branch is down`: downs on inner 1, right, inner 2 and inner 2. */
  private fun addedChildDocument(): RectNode {
    val inner1 = silentBox("inner 1", RectFrame(0f, 0f, BOX_SIZE_PX, BOX_SIZE_PX))
    val inner2 = longBox("inner 2", RectFrame(BOX_SIZE_PX, 0f, BOX_SIZE_PX, BOX_SIZE_PX))
    val left =
      longBox("left", RectFrame(0f, 0f, TWO_BOXES_WIDTH_PX, BOX_SIZE_PX), listOf(inner1, inner2))
    val right = silentBox("right", RectFrame(TWO_BOXES_WIDTH_PX, 0f, BOX_SIZE_PX, BOX_SIZE_PX))
    val parent =
      silentBox("parent", RectFrame(0f, 0f, THREE_BOXES_WIDTH_PX, BOX_SIZE_PX), listOf(left, right))
    return node(
      "root",
      RectFrame(0f, 0f, THREE_BOXES_WIDTH_PX, BOX_SIZE_PX),
      children = listOf(parent),
    )
  }

  private fun pressAddedChild(flow: TapFlow) {
    flow.down(t0, x = PATH_POINT_PX, y = PATH_POINT_PX, pointer = FIRST_POINTER)
    flow.down(t0 + 1, x = RIGHT_OF_LEFT_X, y = PATH_POINT_PX, pointer = SECOND_POINTER)
    flow.down(t0 + 2, x = INNER_TWO_X, y = PATH_POINT_PX, pointer = THIRD_POINTER)
    flow.down(
      t0 + LAST_DOWN_OFFSET_MILLIS,
      x = INNER_TWO_AGAIN_X,
      y = PATH_POINT_PX,
      pointer = FOURTH_POINTER,
    )
  }

  private fun overlappingClickBoxes(topVisible: Boolean): RectNode {
    val boxFrame =
      RectFrame(left = 0f, top = 0f, width = BOX_SIZE_PX, height = OVERLAP_BOX_HEIGHT_PX)
    return node(
      "root",
      RectFrame(left = 0f, top = 0f, width = BOX_SIZE_PX, height = OVERLAP_ROOT_HEIGHT_PX),
      children =
        listOf(
          node("bottom", boxFrame, modifier(RcClickActionType.CLICK, "bottom", boxFrame)),
          node(
            "top",
            boxFrame,
            modifier(RcClickActionType.CLICK, "top", boxFrame),
            visible = topVisible,
          ),
        ),
    )
  }

  private companion object {
    /** The pointer ids of the original tests: 0, 1, 2, 3 and the largest, 31. */
    const val FIRST_POINTER = 0
    const val SECOND_POINTER = 1
    const val THIRD_POINTER = 2
    const val FOURTH_POINTER = 3
    const val LARGEST_POINTER = 31

    /** `HitPathTrackerTest.kt:63-360`: x of the left box, and the two fingers of one child. */
    const val LEFT_BOX_X = 50f
    const val TWO_FINGERS_X = 40f
    const val SECOND_FINGER_X = 60f

    /** `HitPathTrackerTest.kt`: the down is at x=150 outside a root of 100x100. */
    const val OUTSIDE_THE_ROOT_X = 150f
    const val PATH_LENGTH = 20
    const val PATH_POINT_PX = 50f

    /**
     * `HitPathTrackerTest.kt` `pointers at different depths`: boxes of 100x100 in a root of 200.
     */
    const val TWO_BOXES_WIDTH_PX = 200f
    const val RIGHT_BOX_X = 150f
    const val RIGHT_BOX_AGAIN_X = 160f

    /** `child added while another branch is down`: a root of 300x100. */
    const val THREE_BOXES_WIDTH_PX = 300f
    const val RIGHT_OF_LEFT_X = 250f
    const val INNER_TWO_X = 150f
    const val INNER_TWO_AGAIN_X = 160f

    /** The fourth down comes this long after the first, so every long press is then pending. */
    const val LAST_DOWN_OFFSET_MILLIS = 3L

    /** A move after the last down and before any long press is due. */
    const val MOVE_OFFSET_MILLIS = 10L

    /** `HitPathTrackerVisibilityTest.kt`: boxes of 100x50 in a root of 100x300. */
    const val OVERLAP_BOX_HEIGHT_PX = 50f
    const val OVERLAP_ROOT_HEIGHT_PX = 300f
    const val OVERLAP_X = 50f
    const val OVERLAP_Y = 25f
    const val BELOW_BOTH_BOXES_Y = 200f
  }
}
