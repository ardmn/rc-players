@file:OptIn(
  ExperimentalTestApi::class,
  ExperimentalRcPlayerApi::class,
  ExperimentalComposeUiApi::class,
)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.TouchInjectionScope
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
import androidx.compose.ui.unit.LayoutDirection
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.BOX_CENTER
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.BOX_SIDE
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.END
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.FIRST_BOX_ID
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.FIRST_HANDLER
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.FOURTH_HANDLER
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.FRACTIONAL_INSET
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.JUST_PAST_TWO_PADDINGS
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.MIDDLE_RING
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.NO_ANIMATION
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.PADDING_INSET
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.RING
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.SCENE
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.SECOND_BOX_CENTER
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.SECOND_HANDLER
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.SETTLE_MILLIS
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.START
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.THIRD_HANDLER
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.TOP
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.blackBox
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.click
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.document
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.documentOf
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.double
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.hostActions
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.long
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.padding
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.play
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.playDocument
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.pressDown
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.release
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.rippleCentre
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.single
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.tap
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.tapAt
import ee.schimke.composeai.rcplayer.protocol.RcAccessibilitySemantics
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerAttribute
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRippleModifier
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTouchDownModifier
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.math.roundToInt
import kotlin.test.assertEquals

/**
 * A press runs only the innermost `CLICK` whose box holds it, as in Compose; how AndroidX's two
 * input paths differ is in RC_CONFORMANCE_PUSHBACK.md, section 27.
 */
val RcClickModifierOrderTest by testSuite {
  for (flatten in listOf(false, true)) {
    test("only the last of two click modifiers runs, flatten=$flatten") {
      val events = tapAt(BOX_CENTER, listOf(click(FIRST_HANDLER), click(SECOND_HANDLER)), flatten)

      assertEquals(hostActions(SECOND_HANDLER), events, "flatten=$flatten")
    }
  }

  test("only the last of three click modifiers runs") {
    val events =
      tapAt(BOX_CENTER, listOf(click(FIRST_HANDLER), click(SECOND_HANDLER), click(THIRD_HANDLER)))

    assertEquals(hostActions(THIRD_HANDLER), events)
  }

  for (flatten in listOf(false, true)) {
    test(
      "a padding between two click modifiers still leaves only the last running, flatten=$flatten",
    ) {
      val events =
        tapAt(BOX_CENTER, listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER)), flatten)

      assertEquals(hostActions(SECOND_HANDLER), events, "flatten=$flatten")
    }
  }

  test("the actions of one click modifier run in list order") {
    val events = tapAt(BOX_CENTER, listOf(click(FIRST_HANDLER, SECOND_HANDLER)))

    assertEquals(hostActions(FIRST_HANDLER, SECOND_HANDLER), events)
  }

  test("only the last click modifier runs and keeps its actions in list order") {
    val events =
      tapAt(
        BOX_CENTER,
        listOf(click(FIRST_HANDLER, SECOND_HANDLER), click(THIRD_HANDLER, FOURTH_HANDLER)),
      )

    assertEquals(hostActions(THIRD_HANDLER, FOURTH_HANDLER), events)
  }

  for (flatten in listOf(false, true)) {
    test("a tap in the ring around the inner click runs the outer one, flatten=$flatten") {
      val events =
        tapAt(RING, listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER)), flatten)

      assertEquals(hostActions(FIRST_HANDLER), events, "flatten=$flatten")
    }
  }

  for (flatten in listOf(false, true)) {
    test("a single click modifier runs whether the layout is flattened or not, flatten=$flatten") {
      val events = tapAt(BOX_CENTER, listOf(click(FIRST_HANDLER)), flatten)

      assertEquals(hostActions(FIRST_HANDLER), events, "flatten=$flatten")
    }
  }

  test("a tap on one component runs only that component's click modifier") {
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

  test("every padding ring runs the innermost click that holds it") {
    val chain = listOf(padding(), click(FIRST_HANDLER), padding(), click(SECOND_HANDLER), padding())

    assertEquals(emptyList(), tapAt(RING, chain), "outside every click")
    assertEquals(hostActions(FIRST_HANDLER), tapAt(MIDDLE_RING, chain), "inside the first click")
    assertEquals(hostActions(SECOND_HANDLER), tapAt(BOX_CENTER, chain), "inside the second click")
  }

  test("three nested clicks run the one whose region holds the press") {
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

  test("a clip between the clicks still leaves the ring to the outer click") {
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

  test("each padding between the clicks rounds on its own") {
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

  test("a layer written before the clicks moves their boxes") {
    val chain = listOf(movedLayer(), click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))

    assertEquals(hostActions(FIRST_HANDLER), tapAt(RING + LAYER_SHIFT, chain))
    assertEquals(hostActions(SECOND_HANDLER), tapAt(BOX_CENTER + LAYER_SHIFT, chain))
  }

  test("a layer moves a click written right before a scroll") {
    // No background: it would put the layer on before the scroll is reached.
    val boxWithoutBackground =
      listOf(
        RcBoxLayout(FIRST_BOX_ID, NO_ANIMATION, START, TOP),
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(BOX_SIDE)),
        RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(BOX_SIDE)),
      )
    val scroll = listOf(RcScrollModifier(RcScrollModifier.VERTICAL, ZERO, ZERO, ZERO), END)
    val body =
      boxWithoutBackground +
        movedLayer() +
        click(FIRST_HANDLER) +
        click(SECOND_HANDLER) +
        scroll +
        END
    val onlyInTheMovedBox = Offset(BOX_SIDE + LAYER_SHIFT.x / 2, BOX_SIDE / 2)

    val events = playDocument(documentOf(body)) { tap(onlyInTheMovedBox) }

    assertEquals(hostActions(SECOND_HANDLER), events)
  }

  test("clicks between paddings do not move the content") {
    // AndroidX sums a run of paddings and rounds the sum, whatever clicks are between them.
    val clicks = FIRST_HANDLER..FOURTH_HANDLER
    val left = (clicks.count() * FRACTIONAL_INSET).roundToInt()
    val bothSides = (2 * clicks.count() * FRACTIONAL_INSET).roundToInt()
    val content = redBackground()
    val chain = clicks.flatMap {
      listOf(click(it), padding(FRACTIONAL_INSET))
    }

    val drawn = redPixelsAcross(chain + listOf(content))

    assertEquals(left until left + (BOX_SIDE.toInt() - bothSides), drawn)
  }

  test("a tap on a moved inner click outside the outer box runs nothing") {
    val offset =
      listOf<RcOperation>(RcOffsetModifier(RcFloatWord.literal(OFFSET_X), RcFloatWord.literal(0f)))

    val events =
      tapAt(PAST_THE_OUTER_BOX, listOf(click(FIRST_HANDLER), offset, click(SECOND_HANDLER)))

    // Unlike Compose: the one click of the component is pressed in the first click's box only.
    assertEquals(hostActions(), events)
  }

  test("a touch down before the clicks leaves its ring to the first click") {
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
    assertEquals(hostActions(FIRST_HANDLER, SECOND_HANDLER), tapAt(RING, chain), "ring")
  }

  test("a rounded clip between two clicks leaves its corner to the inner click") {
    // AndroidX tests the rectangle: ComponentModifiers.resolveInteractiveLocalCoords, 6640f95471fa.
    val radius = RcFloatWord.literal(CORNER_RADIUS)
    val chain =
      listOf(
        click(FIRST_HANDLER),
        listOf(RcRoundedClipRectModifier(radius, radius, radius, radius)),
        padding(CLIPPED_INSET),
        click(SECOND_HANDLER),
      )

    assertEquals(hostActions(SECOND_HANDLER), tapAt(CLIPPED_CORNER, chain), "corner")
    assertEquals(hostActions(SECOND_HANDLER), tapAt(BOX_CENTER, chain), "centre")
  }

  test("an inner click drawn outside the first one leaves the press to the sibling below") {
    val offset =
      listOf<RcOperation>(RcOffsetModifier(RcFloatWord.literal(OFFSET_X), RcFloatWord.literal(0f)))
    val document = overClickableSibling(listOf(click(FIRST_HANDLER), offset, click(SECOND_HANDLER)))

    val events = playDocument(document) { tap(PAST_THE_OUTER_BOX) }

    assertEquals(hostActions(THIRD_HANDLER), events)
  }

  for ((name, expected, gesture) in SECOND_FINGER_GESTURES) {
    test("a second finger does not change the chosen click, $name") {
      // AndroidX follows only the first finger (PointerInputManager.java, `mTrackedPointerId`,
      // 6640f95471fa). Compose would cancel the click when the second one leaves it.
      val chain = listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))
      val events = play(chain) { onRoot().performTouchInput(gesture) }

      assertEquals(hostActions(expected), events, name)
    }
  }

  test("a box that moves from under a resting finger still clicks") {
    val shift = RcFloatWord(NAN_VARIABLE_BITS or SHIFT_ID)
    val moveOnTouchDown =
      listOf(
        RcTouchDownModifier,
        RcValueFloatChangeAction(SHIFT_ID, RcFloatWord.literal(FAR_SHIFT)),
        END,
      )
    val offset = listOf<RcOperation>(RcOffsetModifier(shift, RcFloatWord.literal(0f)))
    val chain = listOf(moveOnTouchDown, click(FIRST_HANDLER), offset, click(SECOND_HANDLER))
    val document =
      document(listOf(chain), data = listOf(RcFloatConstant(SHIFT_ID, RcFloatWord.literal(0f))))

    val events =
      playDocument(document) {
        pressDown(NEAR_LEFT_EDGE)
        waitForIdle()
        release()
      }

    assertEquals(hostActions(SECOND_HANDLER), events)
  }

  test("a press just outside a small component runs the click nearest to it") {
    val document =
      document(listOf(listOf(click(FIRST_HANDLER), click(SECOND_HANDLER))), boxSide = SMALL_SIDE)

    val events = playDocument(document) { tap(JUST_OUTSIDE_SMALL_COMPONENT) }

    assertEquals(hostActions(SECOND_HANDLER), events)
  }

  for (press in OUTSIDE_SMALL_CLICK) {
    test("a finger just outside a small inner click runs the outer one, x=${press.x}") {
      val chain = listOf(click(FIRST_HANDLER), padding(SMALL_TARGET_INSET), click(SECOND_HANDLER))
      // Unlike Compose, which by default enlarges a 20 px target to 48 dp.
      assertEquals(hostActions(FIRST_HANDLER), tapAt(press, chain), "press=$press")
    }
  }

  test("an accessibility click runs every click innermost first") {
    val events =
      play(listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))) {
        onNode(hasClickAction()).performSemanticsAction(SemanticsActions.OnClick)
      }

    assertEquals(hostActions(SECOND_HANDLER, FIRST_HANDLER), events)
  }

  test("an accessibility click while a finger is held runs every click innermost first") {
    val events =
      play(listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))) {
        pressDown(BOX_CENTER)
        onNode(hasClickAction()).performSemanticsAction(SemanticsActions.OnClick)
      }

    assertEquals(hostActions(SECOND_HANDLER, FIRST_HANDLER), events)
  }

  test("a keyboard enter runs every click innermost first") {
    val events =
      play(listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))) {
        onNode(hasClickAction()).requestFocus()
        onNode(hasClickAction()).performKeyInput { pressKey(Key.Enter) }
      }

    assertEquals(hostActions(SECOND_HANDLER, FIRST_HANDLER), events)
  }

  test("a snapshot click runs every click innermost first") {
    val session =
      RcNativeSnapshotSession(
        RcDocumentCodec.encode(
          document(listOf(listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER)))),
        ),
      )

    val click = session.click(componentId = FIRST_BOX_ID)

    assertEquals(listOf(SECOND_HANDLER, FIRST_HANDLER), click.events.map { it.actionId })
  }

  test("an accessibility click and long click run their own kind only") {
    val chain = listOf(single(FIRST_HANDLER), padding(), long(SECOND_HANDLER))

    val clicked =
      play(chain) { onNode(hasClickAction()).performSemanticsAction(SemanticsActions.OnClick) }
    val longClicked =
      play(chain) { onNode(hasClickAction()).performSemanticsAction(SemanticsActions.OnLongClick) }

    assertEquals(hostActions(FIRST_HANDLER), clicked, "click")
    assertEquals(hostActions(SECOND_HANDLER), longClicked, "long click")
  }

  test("an accessibility click never runs an inner double") {
    val events =
      play(listOf(click(FIRST_HANDLER), padding(), double(SECOND_HANDLER))) {
        onNode(hasClickAction()).performSemanticsAction(SemanticsActions.OnClick)
      }

    assertEquals(hostActions(FIRST_HANDLER), events)
  }

  for ((place, press) in listOf("centre" to BOX_CENTER, "ring" to RING)) {
    test("the ripple starts under the finger in the inner click and in the ring, $place") {
      val chain =
        listOf(listOf(RcRippleModifier), click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))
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

  test("a ripple between the clicks starts under the finger in the inner click") {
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

  test("a click registered with the host listener runs every click innermost first") {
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

  for ((place, press) in listOf("centre" to BOX_CENTER, "ring" to RING)) {
    test("a hidden component with clicks never takes a press from the sibling below it, $place") {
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
      val visibility = listOf<RcOperation>(RcIntegerConstant(INVISIBLE_ID, INVISIBLE_VISIBILITY))
      val document =
        documentOf(
          body = stack + RcLayoutContent(STACK_ID + 1) + siblingBelow + hiddenOnTop + END,
          data = visibility,
        )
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

  test("a hidden component with clicks adds no click action to the semantics tree") {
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

  test("several click modifiers make one semantics node without a role") {
    val facts = clickNodeFacts(listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER)))

    assertEquals(1, facts.clickActionNodes, "nodes with a click action")
    assertEquals(
      null,
      facts.role,
      "a CLICK-only component sets no role, as Compose clickable(role = null)",
    )
  }

  test("a multi click component is a button") {
    val facts = clickNodeFacts(listOf(single(FIRST_HANDLER), padding(), long(SECOND_HANDLER)))

    assertEquals(1, facts.clickActionNodes, "nodes with a click action")
    assertEquals(Role.Button, facts.role)
  }

  test("a click only component keeps the role the document gave it") {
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

  test("the semantics bounds follow the offset written before the clicks") {
    val offset =
      listOf<RcOperation>(RcOffsetModifier(RcFloatWord.literal(OFFSET_X), RcFloatWord.literal(0f)))

    val facts =
      clickNodeFacts(listOf(offset, click(FIRST_HANDLER), padding(), click(SECOND_HANDLER)))

    assertEquals(Rect(OFFSET_X, 0f, OFFSET_X + BOX_SIDE, BOX_SIDE), facts.bounds)
  }

  test("a new document moves a click between paddings of the same sum") {
    val narrow = PADDING_INSET
    val wide = WIDE_INSET
    fun documentWith(before: Float, after: Float) =
      document(
        listOf(
          listOf(
            click(FIRST_HANDLER),
            horizontalPadding(left = before, right = 0f),
            click(SECOND_HANDLER),
            horizontalPadding(left = after, right = 0f),
          ),
        ),
      )
    val betweenBothEdges = Offset((narrow + wide) / 2, BOX_SIDE / 2)
    var shown by mutableStateOf(documentWith(before = narrow, after = wide))
    val events = mutableListOf<RcPlayerEvent>()

    runSkikoComposeUiTest(size = Size(SCENE, SCENE), density = Density(1f)) {
      setContent { RcComposePlayer(shown, onEvent = events::add) }
      waitForIdle()
      tap(betweenBothEdges)
      shown = documentWith(before = wide, after = narrow)
      waitForIdle()
      tap(betweenBothEdges)
      tap(BOX_CENTER)
      waitForIdle()
    }

    assertEquals(hostActions(SECOND_HANDLER, FIRST_HANDLER, SECOND_HANDLER), events)
  }

  test("a click between paddings is mirrored from right to left") {
    // The left padding of the wire is Compose's start: the ring is on the right here.
    val ring = WIDE_INSET
    val chain =
      listOf(
        click(FIRST_HANDLER),
        horizontalPadding(left = ring, right = 0f),
        click(SECOND_HANDLER),
        padding(),
      )
    val events = mutableListOf<RcPlayerEvent>()

    runSkikoComposeUiTest(size = Size(BOX_SIDE, BOX_SIDE), density = Density(1f)) {
      setContent {
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
          RcComposePlayer(document(listOf(chain), sceneSide = BOX_SIDE), onEvent = events::add)
        }
      }
      waitForIdle()
      tap(Offset(ring / 2, BOX_SIDE / 2))
      tap(Offset(BOX_SIDE - ring / 2, BOX_SIDE / 2))
      waitForIdle()
    }

    assertEquals(hostActions(SECOND_HANDLER, FIRST_HANDLER), events)
  }

  test("clicks between uneven paddings do not move the content") {
    // Four rounded sums on the right in turn: 11, 10, 11, 10 px. Only the last one counts.
    val first = horizontalPadding(left = UNEVEN_LEFT, right = UNEVEN_RIGHT)
    val later = horizontalPadding(left = LATER_LEFT, right = 0f)
    val paddings = listOf(first, later, later, later)
    val leftSum = UNEVEN_LEFT + paddings.drop(1).size * LATER_LEFT
    val left = leftSum.roundToInt()
    val bothSides = (leftSum + UNEVEN_RIGHT).roundToInt()
    val chain = paddings.flatMapIndexed { index, inset ->
      listOf(click(FIRST_HANDLER + index), inset)
    }

    val drawn = redPixelsAcross(chain + listOf(redBackground()))

    assertEquals(left until left + (BOX_SIDE.toInt() - bothSides), drawn)
  }
}

private fun horizontalPadding(left: Float, right: Float): List<RcOperation> =
  listOf(RcPaddingModifier(RcFloatWord.literal(left), ZERO, RcFloatWord.literal(right), ZERO))

private fun movedLayer(): List<RcOperation> =
  listOf(
    RcGraphicsLayerModifier(
      listOf(
        RcGraphicsLayerAttribute.FloatValue(
          RcGraphicsLayerModifier.TRANSLATION_X,
          RcFloatWord.literal(LAYER_SHIFT.x),
        ),
      ),
    ),
  )

private fun redBackground(): List<RcOperation> =
  listOf(
    RcBackgroundModifier(
      flags = 0,
      colorId = 0,
      reserved1 = 0,
      reserved2 = 0,
      red = RcFloatWord.literal(1f),
      green = RcFloatWord.literal(0f),
      blue = RcFloatWord.literal(0f),
      alpha = RcFloatWord.literal(1f),
      shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
    ),
  )

/** The columns a box carrying [chain] paints red, across its middle. */
private fun redPixelsAcross(chain: List<List<RcOperation>>): IntRange {
  var red = IntRange.EMPTY
  runSkikoComposeUiTest(size = Size(SCENE, SCENE), density = Density(1f)) {
    setContent { RcComposePlayer(document(listOf(chain))) }
    waitForIdle()
    val pixels = onRoot().captureToImage().toPixelMap()
    val middle = BOX_CENTER.y.toInt()
    val columns =
      (0 until BOX_SIDE.toInt()).filter { x ->
        val color = pixels[x, middle]
        color.red == 1f && color.green == 0f
      }
    if (columns.isNotEmpty()) red = columns.first()..columns.last()
  }
  return red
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

private fun SkikoComposeUiTest.assertRippleStartedAt(press: Offset) {
  // The wave has barely left its origin: the centre of what it has lit is where it started.
  val centre = rippleCentre()
  assertEquals(press.x, centre.x, RIPPLE_TOLERANCE_PX, "the ripple started at $centre")
  assertEquals(press.y, centre.y, RIPPLE_TOLERANCE_PX, "the ripple started at $centre")
}

/** A box carrying [chain] over a clickable box twice its size that sends [THIRD_HANDLER]. */
private fun overClickableSibling(chain: List<List<RcOperation>>): RcDocument {
  val stack = listOf<RcOperation>(RcBoxLayout(STACK_ID, NO_ANIMATION, START, TOP))
  val sibling =
    listOf(RcBoxLayout(SIBLING_BOX_ID, NO_ANIMATION, START, TOP)) +
      blackBox(SCENE) +
      click(THIRD_HANDLER) +
      END
  val top =
    listOf(RcBoxLayout(FIRST_BOX_ID, NO_ANIMATION, START, TOP)) + blackBox() + chain.flatten() + END
  return documentOf(stack + RcLayoutContent(STACK_ID + 1) + sibling + top + END + END)
}

/** Less than a box, so the moved box overlaps its own place. */
private val LAYER_SHIFT = Offset(x = BOX_SIDE / 2, y = 0f)
private val ZERO = RcFloatWord.literal(0f)
private const val WIDE_INSET = 30f

/** Parts of a pixel, so that every further padding rounds the other way. */
private const val UNEVEN_LEFT = 10.25f
private const val UNEVEN_RIGHT = 10.375f
private const val LATER_LEFT = 10.5f
private const val RIPPLE_FRAME_MILLIS = 48L
private const val RIPPLE_TOLERANCE_PX = 2f
private const val OFFSET_X = 20f

/** Leaves a 20 px inner click, below Compose's 48 dp minimum touch target. */
private const val SMALL_TARGET_INSET = 40f

/** The small click's touch target reaches 14 px past its box, which starts at x=40. */
private const val BEYOND_THE_TOUCH_MARGIN = 10f
private const val INSIDE_THE_TOUCH_MARGIN = 30f
private const val BESIDE_THE_BOX_EDGE = 39f
private val OUTSIDE_SMALL_CLICK =
  listOf(BEYOND_THE_TOUCH_MARGIN, INSIDE_THE_TOUCH_MARGIN, BESIDE_THE_BOX_EDGE).map {
    Offset(x = it, y = BOX_SIDE / 2)
  }

private const val CORNER_RADIUS = 40f
private const val CLIPPED_INSET = 5f

/** Inside the inner rectangle, 45 px from the corner circle's centre: outside the clip. */
private val CLIPPED_CORNER = Offset(8f, 8f)

/** A float word with this NaN payload and an id reads the float variable of that id. */
private const val NAN_VARIABLE_BITS = 0x7fc00000
private const val SHIFT_ID = 40

/** Moves the inner box from under [NEAR_LEFT_EDGE]. */
private const val FAR_SHIFT = 60f
private val NEAR_LEFT_EDGE = Offset(x = 2f, y = BOX_SIDE / 2)

/** A component smaller than the 48 dp touch target, and a press 3 px to its right. */
private const val SMALL_SIDE = 20f
private val JUST_OUTSIDE_SMALL_COMPONENT = Offset(x = 23f, y = 10f)

/** 10 px right of the outer box, inside an inner box moved by [OFFSET_X]. */
private val PAST_THE_OUTER_BOX = Offset(x = 110f, y = BOX_SIDE / 2)
private const val HIDDEN_BOX_ID = 10
private const val SIBLING_BOX_ID = 11
private const val STACK_ID = 12
private const val INVISIBLE_ID = 101
private const val INVISIBLE_VISIBILITY = 2
private const val DESCRIPTION_TEXT_ID = 20

private val SECOND_FINGER_GESTURES =
  listOf<Triple<String, Int, TouchInjectionScope.() -> Unit>>(
    Triple("second moves out", SECOND_HANDLER) {
      down(0, BOX_CENTER)
      down(1, BOX_CENTER)
      moveTo(1, RING)
      up(1)
      up(0)
    },
    Triple("second presses in the ring", SECOND_HANDLER) {
      down(0, BOX_CENTER)
      down(1, RING)
      up(1)
      up(0)
    },
    Triple("second presses in the inner click", FIRST_HANDLER) {
      down(0, RING)
      down(1, BOX_CENTER)
      up(1)
      up(0)
    },
  )
