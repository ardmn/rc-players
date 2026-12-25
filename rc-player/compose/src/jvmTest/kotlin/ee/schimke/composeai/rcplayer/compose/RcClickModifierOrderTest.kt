package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performKeyInput
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.pressKey
import androidx.compose.ui.test.requestFocus
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcAccessibilitySemantics
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRippleModifier
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTouchDownModifier
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * A press at a known point runs only the innermost `CLICK` whose region holds the point
 * (ClickModifierOperation2.java:207-216); a click without a point runs every one, innermost first
 * (ComponentModifiers.java:812-850). Regions follow Compose padding, not AndroidX's whole box
 * (docs/design/RC_CONFORMANCE_PUSHBACK.md section 27). A modifier's own actions run in list order.
 */
@OptIn(ExperimentalTestApi::class, ExperimentalRcPlayerApi::class, ExperimentalComposeUiApi::class)
class RcClickModifierOrderTest : RcClickChainTestBase() {

  @Test
  fun onlyTheLastOfTwoClickModifiersRuns() {
    for (flatten in listOf(false, true)) {
      val events = tapAt(BOX_CENTER, listOf(click(FIRST_HANDLER), click(SECOND_HANDLER)), flatten)

      assertEquals(hostActions(SECOND_HANDLER), events, "flatten=$flatten")
    }
  }

  @Test
  fun onlyTheLastOfThreeClickModifiersRuns() {
    val events =
      tapAt(BOX_CENTER, listOf(click(FIRST_HANDLER), click(SECOND_HANDLER), click(THIRD_HANDLER)))

    assertEquals(hostActions(THIRD_HANDLER), events)
  }

  @Test
  fun aPaddingBetweenTwoClickModifiersStillLeavesOnlyTheLastRunning() {
    for (flatten in listOf(false, true)) {
      val events =
        tapAt(BOX_CENTER, listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER)), flatten)

      assertEquals(hostActions(SECOND_HANDLER), events, "flatten=$flatten")
    }
  }

  @Test
  fun theActionsOfOneClickModifierRunInListOrder() {
    val events = tapAt(BOX_CENTER, listOf(click(FIRST_HANDLER, SECOND_HANDLER)))

    assertEquals(hostActions(FIRST_HANDLER, SECOND_HANDLER), events)
  }

  @Test
  fun onlyTheLastClickModifierRunsAndKeepsItsActionsInListOrder() {
    val events =
      tapAt(
        BOX_CENTER,
        listOf(click(FIRST_HANDLER, SECOND_HANDLER), click(THIRD_HANDLER, FOURTH_HANDLER)),
      )

    assertEquals(hostActions(THIRD_HANDLER, FOURTH_HANDLER), events)
  }

  @Test
  fun aTapInTheRingAroundTheInnerClickRunsTheOuterOne() {
    for (flatten in listOf(false, true)) {
      val events =
        tapAt(RING, listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER)), flatten)

      assertEquals(hostActions(FIRST_HANDLER), events, "flatten=$flatten")
    }
  }

  @Test
  fun aSingleClickModifierRunsWhetherTheLayoutIsFlattenedOrNot() {
    for (flatten in listOf(false, true)) {
      val events = tapAt(BOX_CENTER, listOf(click(FIRST_HANDLER)), flatten)

      assertEquals(hostActions(FIRST_HANDLER), events, "flatten=$flatten")
    }
  }

  @Test
  fun aTapOnOneComponentRunsOnlyThatComponentsClickModifier() {
    val events = mutableListOf<RcPlayerEvent>()
    runSkikoComposeUiTest(size = Size(SCENE, SCENE), density = Density(1f)) {
      setContent {
        RcComposePlayer(
          document(
            componentChains = listOf(listOf(click(FIRST_HANDLER)), listOf(click(SECOND_HANDLER))),
          ),
          onEvent = events::add,
        )
      }
      waitForIdle()
      onRoot().performTouchInput {
        down(SECOND_BOX_CENTER)
        up()
      }
      mainClock.advanceTimeBy(SETTLE_MILLIS)
    }

    assertEquals(hostActions(SECOND_HANDLER), events)
  }

  @Test
  fun everyPaddingRingRunsTheInnermostClickThatHoldsIt() {
    val chain = listOf(padding(), click(FIRST_HANDLER), padding(), click(SECOND_HANDLER), padding())

    assertEquals(emptyList(), tapAt(RING, chain), "outside every click")
    assertEquals(hostActions(FIRST_HANDLER), tapAt(MIDDLE_RING, chain), "inside the first click")
    assertEquals(hostActions(SECOND_HANDLER), tapAt(BOX_CENTER, chain), "inside the second click")
  }

  @Test
  fun threeNestedClicksRunTheOneWhoseRegionHoldsThePress() {
    val chain =
      listOf(
        click(FIRST_HANDLER),
        padding(),
        click(SECOND_HANDLER),
        padding(),
        click(THIRD_HANDLER),
      )

    assertEquals(hostActions(THIRD_HANDLER), tapAt(BOX_CENTER, chain), "inner")
    assertEquals(hostActions(SECOND_HANDLER), tapAt(MIDDLE_RING, chain), "middle ring")
    assertEquals(hostActions(FIRST_HANDLER), tapAt(RING, chain), "outer ring")
  }

  @Test
  fun aClipBetweenTheClicksStillLeavesTheRingToTheOuterClick() {
    val squareClip = RcFloatWord.literal(0f)
    val chain =
      listOf(
        click(FIRST_HANDLER),
        listOf(RcRoundedClipRectModifier(squareClip, squareClip, squareClip, squareClip)),
        padding(),
        click(SECOND_HANDLER),
      )

    assertEquals(hostActions(FIRST_HANDLER), tapAt(RING, chain), "ring")
    assertEquals(hostActions(SECOND_HANDLER), tapAt(BOX_CENTER, chain), "inner")
  }

  @Test
  fun eachPaddingBetweenTheClicksRoundsOnItsOwn() {
    // Each 10.4 px padding rounds to 10 px on its own, so the second click starts at 20 px; two
    // merged paddings (20.8 px) would round to 21 px and leave a press at 20.5 px to the first.
    val fractional = RcFloatWord.literal(FRACTIONAL_INSET)
    val fractionalPadding =
      listOf<RcOperation>(RcPaddingModifier(fractional, fractional, fractional, fractional))
    val chain =
      listOf(
        fractionalPadding,
        click(FIRST_HANDLER),
        fractionalPadding,
        click(SECOND_HANDLER),
        fractionalPadding,
      )

    assertEquals(hostActions(SECOND_HANDLER), tapAt(JUST_PAST_TWO_PADDINGS, chain))
  }

  @Test
  fun aFingerJustOutsideASmallInnerClickRunsTheOuterOne() {
    val chain = listOf(click(FIRST_HANDLER), padding(SMALL_TARGET_INSET), click(SECOND_HANDLER))

    for (press in listOf(FAR_OUTSIDE_SMALL_CLICK, JUST_OUTSIDE_SMALL_CLICK)) {
      // Unlike Compose: enlarging the touch target is a setting, not a default.
      assertEquals(hostActions(FIRST_HANDLER), tapAt(press, chain), "press=$press")
    }
  }

  @Test
  fun aTapOnAMovedInnerClickOutsideTheOuterBoxRunsNothing() {
    val offset =
      listOf<RcOperation>(RcOffsetModifier(RcFloatWord.literal(OFFSET_X), RcFloatWord.literal(0f)))

    val events =
      tapAt(PAST_THE_OUTER_BOX, listOf(click(FIRST_HANDLER), offset, click(SECOND_HANDLER)))

    // Unlike Compose: the one click of the component is pressed in the first click's box only.
    assertEquals(hostActions(), events)
  }

  @Test
  fun aTouchDownObserverNeverStopsTheClicksAfterIt() {
    val chain =
      listOf(
        listOf(RcTouchDownModifier, RcHostAction(FIRST_HANDLER), END),
        padding(),
        click(SECOND_HANDLER),
        padding(),
        click(THIRD_HANDLER),
      )

    assertEquals(hostActions(FIRST_HANDLER, THIRD_HANDLER), tapAt(BOX_CENTER, chain), "inner")
    assertEquals(hostActions(FIRST_HANDLER, SECOND_HANDLER), tapAt(MIDDLE_RING, chain), "middle")
    assertEquals(hostActions(FIRST_HANDLER), tapAt(RING, chain), "ring")
  }

  @Test
  fun anAccessibilityClickRunsEveryClickInnermostFirst() {
    val events =
      play(listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))) {
        onNode(hasClickAction()).performSemanticsAction(SemanticsActions.OnClick)
      }

    assertEquals(hostActions(SECOND_HANDLER, FIRST_HANDLER), events)
  }

  @Test
  fun anAccessibilityClickWhileAFingerIsHeldRunsEveryClickInnermostFirst() {
    val events =
      play(listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))) {
        pressDown(BOX_CENTER)
        onNode(hasClickAction()).performSemanticsAction(SemanticsActions.OnClick)
      }

    assertEquals(hostActions(SECOND_HANDLER, FIRST_HANDLER), events)
  }

  @Test
  fun aKeyboardEnterRunsEveryClickInnermostFirst() {
    val events =
      play(listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))) {
        onNode(hasClickAction()).requestFocus()
        onNode(hasClickAction()).performKeyInput { pressKey(Key.Enter) }
      }

    assertEquals(hostActions(SECOND_HANDLER, FIRST_HANDLER), events)
  }

  @Test
  fun aSnapshotClickRunsEveryClickInnermostFirst() {
    val session =
      RcNativeSnapshotSession(
        RcDocumentCodec.encode(
          document(listOf(listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER)))),
        ),
      )

    val click = session.click(componentId = FIRST_BOX_ID)

    assertEquals(listOf(SECOND_HANDLER, FIRST_HANDLER), click.events.map { it.actionId })
  }

  @Test
  fun anAccessibilityClickAndLongClickRunTheirOwnKindOnly() {
    val chain = listOf(single(FIRST_HANDLER), padding(), long(SECOND_HANDLER))

    val clicked =
      play(chain) { onNode(hasClickAction()).performSemanticsAction(SemanticsActions.OnClick) }
    val longClicked =
      play(chain) { onNode(hasClickAction()).performSemanticsAction(SemanticsActions.OnLongClick) }

    assertEquals(hostActions(FIRST_HANDLER), clicked, "click")
    assertEquals(hostActions(SECOND_HANDLER), longClicked, "long click")
  }

  @Test
  fun anAccessibilityClickNeverRunsAnOuterDouble() {
    val events =
      play(listOf(click(FIRST_HANDLER), padding(), double(SECOND_HANDLER))) {
        onNode(hasClickAction()).performSemanticsAction(SemanticsActions.OnClick)
      }

    assertEquals(hostActions(FIRST_HANDLER), events)
  }

  @Test
  fun theRippleStartsUnderTheFingerInTheInnerClickAndInTheRing() {
    val chain =
      listOf(listOf(RcRippleModifier), click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))

    for (press in listOf(BOX_CENTER, RING)) {
      runSkikoComposeUiTest(size = Size(SCENE, SCENE), density = Density(1f)) {
        val events = mutableListOf<RcPlayerEvent>()
        setContent {
          RcComposePlayer(document(listOf(chain)), onEvent = events::add)
        }
        waitForIdle()
        mainClock.autoAdvance = false
        onRoot().performTouchInput { down(press) }
        mainClock.advanceTimeBy(RIPPLE_FRAME_MILLIS)

        assertRippleStartedAt(press)

        onRoot().performTouchInput { up() }
        mainClock.advanceTimeBy(SETTLE_MILLIS)
        val expected = if (press == BOX_CENTER) SECOND_HANDLER else FIRST_HANDLER
        assertEquals(hostActions(expected), events, "press at $press")
      }
    }
  }

  @Test
  fun aRippleBetweenTheClicksStartsUnderTheFingerInTheInnerClick() {
    val chain =
      listOf(click(FIRST_HANDLER), listOf(RcRippleModifier), padding(), click(SECOND_HANDLER))

    runSkikoComposeUiTest(size = Size(SCENE, SCENE), density = Density(1f)) {
      setContent { RcComposePlayer(document(listOf(chain))) }
      waitForIdle()
      mainClock.autoAdvance = false
      onRoot().performTouchInput { down(BOX_CENTER) }
      mainClock.advanceTimeBy(RIPPLE_FRAME_MILLIS)

      assertRippleStartedAt(BOX_CENTER)

      onRoot().performTouchInput { up() }
    }
  }

  @Test
  fun aClickRegisteredWithTheHostListenerRunsEveryClickInnermostFirst() {
    val registered = mutableListOf<() -> Unit>()
    val listener =
      object : RcComponentCoordinatesListener {
        override fun onPositioned(componentId: Int, coordinates: LayoutCoordinates) = Unit

        override fun onClickActionAdded(componentId: Int, click: () -> Unit) {
          if (componentId == FIRST_BOX_ID) registered.add(click)
        }

        override fun onClickActionRemoved(componentId: Int, click: () -> Unit) {
          if (componentId == FIRST_BOX_ID) registered.remove(click)
        }
      }
    val events = mutableListOf<RcPlayerEvent>()
    runSkikoComposeUiTest(size = Size(SCENE, SCENE), density = Density(1f)) {
      setContent {
        CompositionLocalProvider(LocalRcComponentCoordinates provides listener) {
          RcComposePlayer(
            document(listOf(listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER)))),
            onEvent = events::add,
          )
        }
      }
      waitForIdle()

      registered.toList().forEach { it() }
      waitForIdle()
    }

    assertEquals(hostActions(SECOND_HANDLER, FIRST_HANDLER), events)
  }

  @Test
  fun aHiddenComponentWithClicksNeverTakesAPressFromTheSiblingBelowIt() {
    val hiddenOnTop =
      listOf(
        RcBoxLayout(HIDDEN_BOX_ID, NO_ANIMATION, START, TOP),
        RcVisibilityModifier(INVISIBLE_ID),
      ) + blackBox() + click(FIRST_HANDLER) + padding() + click(SECOND_HANDLER) + END
    val siblingBelow =
      listOf(RcBoxLayout(SIBLING_BOX_ID, NO_ANIMATION, START, TOP)) +
        blackBox() +
        click(THIRD_HANDLER) +
        END
    val stack = listOf(RcBoxLayout(STACK_ID, NO_ANIMATION, START, TOP)) + blackBox()
    val data = listOf<RcOperation>(RcIntegerConstant(INVISIBLE_ID, INVISIBLE_VISIBILITY))
    val document =
      documentOf(
        body = stack + RcLayoutContent(STACK_ID + 1) + siblingBelow + hiddenOnTop + END,
        data = data,
      )

    for (press in listOf(BOX_CENTER, RING)) {
      val events = mutableListOf<RcPlayerEvent>()
      runSkikoComposeUiTest(size = Size(SCENE, SCENE), density = Density(1f)) {
        setContent { RcComposePlayer(document, onEvent = events::add) }
        waitForIdle()
        tap(press)
        mainClock.advanceTimeBy(SETTLE_MILLIS)
      }

      assertEquals(hostActions(THIRD_HANDLER), events, "press at $press")
    }
  }

  @Test
  fun aHiddenComponentWithClicksAddsNoClickActionToTheSemanticsTree() {
    val hiddenOnly =
      documentOf(
        body =
          listOf(
            RcBoxLayout(HIDDEN_BOX_ID, NO_ANIMATION, START, TOP),
            RcVisibilityModifier(INVISIBLE_ID),
          ) + blackBox() + click(FIRST_HANDLER) + END,
        data = listOf(RcIntegerConstant(INVISIBLE_ID, INVISIBLE_VISIBILITY)),
      )
    var clickActionNodes = -1
    runSkikoComposeUiTest(size = Size(SCENE, SCENE), density = Density(1f)) {
      setContent { RcComposePlayer(hiddenOnly) }
      waitForIdle()
      clickActionNodes = onAllNodes(hasClickAction()).fetchSemanticsNodes().size
    }

    assertEquals(0, clickActionNodes)
  }

  @Test
  fun severalClickModifiersMakeOneSemanticsNodeWithoutARole() {
    val facts = clickNodeFacts(listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER)))

    assertEquals(1, facts.clickActionNodes, "nodes with a click action")
    assertEquals(
      null,
      facts.role,
      "a CLICK-only component sets no role, as Compose clickable(role = null)",
    )
  }

  @Test
  fun aMultiClickComponentIsAButton() {
    val facts = clickNodeFacts(listOf(single(FIRST_HANDLER), padding(), long(SECOND_HANDLER)))

    assertEquals(1, facts.clickActionNodes, "nodes with a click action")
    assertEquals(Role.Button, facts.role)
  }

  @Test
  fun aClickOnlyComponentKeepsTheRoleTheDocumentGaveIt() {
    val switchRole =
      listOf<RcOperation>(
        RcAccessibilitySemantics(
          contentDescriptionId = DESCRIPTION_TEXT_ID,
          role = RcAccessibilitySemantics.ROLE_SWITCH,
          textId = DESCRIPTION_TEXT_ID,
          stateDescriptionId = DESCRIPTION_TEXT_ID,
          mode = RcAccessibilitySemantics.MODE_SET,
          enabled = true,
          clickable = true,
        ),
      )

    val facts =
      clickNodeFacts(
        listOf(switchRole, click(FIRST_HANDLER)),
        data = listOf(RcTextData(DESCRIPTION_TEXT_ID, "Wi-Fi")),
      )

    assertEquals(Role.Switch, facts.role)
  }

  @Test
  fun theSemanticsBoundsFollowTheOffsetWrittenBeforeTheClicks() {
    val offset =
      listOf<RcOperation>(RcOffsetModifier(RcFloatWord.literal(OFFSET_X), RcFloatWord.literal(0f)))

    val facts =
      clickNodeFacts(listOf(offset, click(FIRST_HANDLER), padding(), click(SECOND_HANDLER)))

    assertEquals(Rect(OFFSET_X, 0f, OFFSET_X + BOX_SIDE, BOX_SIDE), facts.bounds)
  }

  @Test
  fun aPressOnARippleAndSeveralClicksPlaysOneHaptic() {
    val haptics = mutableListOf<HapticFeedbackType>()
    val recorder =
      object : HapticFeedback {
        override fun performHapticFeedback(hapticFeedbackType: HapticFeedbackType) {
          haptics.add(hapticFeedbackType)
        }
      }
    val chain =
      listOf(listOf(RcRippleModifier), click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))

    runSkikoComposeUiTest(size = Size(SCENE, SCENE), density = Density(1f)) {
      setContent {
        CompositionLocalProvider(LocalHapticFeedback provides recorder) {
          RcComposePlayer(document(listOf(chain)))
        }
      }
      waitForIdle()
      tap(BOX_CENTER)
      mainClock.advanceTimeBy(SETTLE_MILLIS)
    }

    assertEquals(1, haptics.size, "haptics performed: $haptics")
  }

  /** What the semantics tree says about the clickable component of [chain]. */
  private fun clickNodeFacts(
    chain: List<List<RcOperation>>,
    data: List<RcOperation> = emptyList(),
  ): ClickNodeFacts {
    var facts: ClickNodeFacts? = null
    runSkikoComposeUiTest(size = Size(SCENE, SCENE), density = Density(1f)) {
      setContent { RcComposePlayer(document(listOf(chain), data)) }
      waitForIdle()
      val nodes = onAllNodes(hasClickAction()).fetchSemanticsNodes()
      facts =
        ClickNodeFacts(
          clickActionNodes = nodes.size,
          role = nodes.firstOrNull()?.config?.getOrNull(SemanticsProperties.Role),
          bounds = nodes.firstOrNull()?.boundsInRoot ?: Rect.Zero,
        )
    }
    return requireNotNull(facts)
  }

  private data class ClickNodeFacts(val clickActionNodes: Int, val role: Role?, val bounds: Rect)

  private fun SkikoComposeUiTest.assertNoRipple() {
    val pixels = onRoot().captureToImage().toPixelMap()
    val lit =
      (0 until pixels.height).sumOf { y ->
        (0 until pixels.width).count { x -> pixels[x, y].red > 0f }
      }
    assertEquals(0, lit, "pixels lit by a ripple")
  }

  /** The wave has barely left its origin: the centre of what it has lit is where it started. */
  private fun SkikoComposeUiTest.assertRippleStartedAt(press: Offset) {
    val pixels = onRoot().captureToImage().toPixelMap()
    var litX = 0.0
    var litY = 0.0
    var lit = 0.0
    for (y in 0 until pixels.height) for (x in 0 until pixels.width) {
      val light = pixels[x, y].red.toDouble()
      litX += x * light
      litY += y * light
      lit += light
    }
    assertTrue(lit > 0.0, "no ripple drawn (press at $press)")
    assertTrue(
      abs(litX / lit - press.x) < RIPPLE_TOLERANCE_PX &&
        abs(litY / lit - press.y) < RIPPLE_TOLERANCE_PX,
      "the ripple started at (${litX / lit}, ${litY / lit}), not under the press at $press",
    )
  }

  private companion object {
    const val RIPPLE_FRAME_MILLIS = 48L
    const val RIPPLE_TOLERANCE_PX = 2.0
    const val OFFSET_X = 20f

    /** Leaves a 20 px inner click, below Compose's 48 dp minimum touch target. */
    const val SMALL_TARGET_INSET = 40f

    /** 30 px left of the small click's box: beyond the 14 px margin of its touch target. */
    val FAR_OUTSIDE_SMALL_CLICK = Offset(10f, BOX_SIDE / 2)

    /** 10 px left of the small click's box: inside that margin. */
    val JUST_OUTSIDE_SMALL_CLICK = Offset(30f, BOX_SIDE / 2)

    /** 10 px right of the outer box, inside an inner box moved by [OFFSET_X]. */
    val PAST_THE_OUTER_BOX = Offset(110f, BOX_SIDE / 2)
    const val HIDDEN_BOX_ID = 10
    const val SIBLING_BOX_ID = 11
    const val STACK_ID = 12
    const val INVISIBLE_ID = 101
    const val INVISIBLE_VISIBILITY = 2
    const val DESCRIPTION_TEXT_ID = 20
  }
}
