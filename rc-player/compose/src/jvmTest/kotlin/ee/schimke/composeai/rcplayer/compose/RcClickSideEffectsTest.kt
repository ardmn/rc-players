@file:OptIn(
  ExperimentalTestApi::class,
  ExperimentalRcPlayerApi::class,
  ExperimentalComposeUiApi::class,
)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.isFocusable
import androidx.compose.ui.test.isFocused
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performKeyInput
import androidx.compose.ui.test.performMouseInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.pressKey
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.BOX_CENTER
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.BOX_SIDE
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.END
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.FIRST_BOX_ID
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.FIRST_HANDLER
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.FOURTH_HANDLER
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.NO_ANIMATION
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.PADDING_INSET
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.SCENE
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.SECOND_HANDLER
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.SETTLE_MILLIS
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.START
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.THIRD_HANDLER
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.TOP
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.blackBox
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.click
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.document
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.documentOf
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.double
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.doubleTapAt
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.holdAt
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.hostActions
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.long
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.padding
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.play
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.pressDown
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.release
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.rippleCentre
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.single
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.tap
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.tapAt
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.touchDown
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRippleModifier
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcStateLayout
import ee.schimke.composeai.rcplayer.protocol.RcTouchUpModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * What several CLICK modifiers on one component keep, and which of their actions each input runs.
 */
val RcClickSideEffectsTest by testSuite {
  for ((name, chain) in NAMED_HOSTED_CHAINS) {
    for (input in Input.entries) {
      test("pressing a tall component leaves the host scroll where it is, $name, $input") {
        val host = ScrollState(initial = 0)

        playing(tallDocument(chain), host = scrollingHost(host)) {
          input.press(this)
          settle()

          assertEquals(0, host.value, "$input $chain")
        }
      }
    }
  }

  for (flatten in listOf(false, true)) {
    test("a click the host makes from an action of a tap runs every click, flat=$flatten") {
      val events = eventsWithHostClick(document(listOf(TWO_CLICK_CHAIN)), flatten)

      // The tap's own click, then the host's, innermost first.
      assertEquals(hostActions(SECOND_HANDLER, SECOND_HANDLER, FIRST_HANDLER), events)
    }

    test("a click the host makes on the parent of a tapped component runs all, flat=$flatten") {
      val events = eventsWithHostClick(CLICKED_CHILD_IN_TWO_CLICKS, flatten)

      assertEquals(hostActions(THIRD_HANDLER, SECOND_HANDLER, FIRST_HANDLER), events)
    }

    test("a click on a child the finger has left runs all its clicks, flat=$flatten") {
      val events =
        eventsWithHostClick(TWO_CLICK_CHILD_IN_TOUCH_UP, flatten, clickedSide = CHILD_SIDE) {
          onRoot().performTouchInput {
            down(Offset(CHILD_SIDE / 2, CHILD_SIDE / 2))
            moveTo(Offset(CHILD_SIDE + PADDING_INSET, CHILD_SIDE / 2))
            up()
          }
        }

      assertEquals(hostActions(THIRD_HANDLER, SECOND_HANDLER, FIRST_HANDLER), events)
    }
  }

  for ((name, chain) in NAMED_HOSTED_CHAINS) {
    test("a mouse click focuses the component, $name") {
      playing(tallDocument(chain), host = scrollingHost(ScrollState(initial = 0))) {
        Input.MOUSE.press(this)
        settle()

        val focused = onAllNodes(isFocused()).fetchSemanticsNodes().map { it.size }
        assertEquals(listOf(IntSize(HOST_SIDE, TALL_SIDE)), focused, "$chain")
      }
    }
  }

  for ((name, chain) in NAMED_HOSTED_CHAINS) {
    for (input in Input.entries) {
      test("a press on a tall component runs one action, $name, $input") {
        playing(tallDocument(chain), host = scrollingHost(ScrollState(initial = 0))) { events ->
          input.press(this)
          settle()

          assertEquals(1, events.size, "$input $chain")
        }
      }
    }
  }

  for ((name, chain) in NAMED_HOSTED_CHAINS) {
    test("a finger drag scrolls the host past the touch slop, $name") {
      val host = ScrollState(initial = 0)

      playing(tallDocument(chain), host = scrollingHost(host)) {
        dragUp()

        assertEquals(DRAGGED_SCROLL, host.value, "$chain")
      }
    }
  }

  for ((name, chain) in NAMED_HOSTED_CHAINS) {
    test("a finger drag runs no action, $name") {
      playing(tallDocument(chain), host = scrollingHost(ScrollState(initial = 0))) { events ->
        dragUp()

        assertEquals(hostActions(), events, "$chain")
      }
    }
  }

  test("a mouse click in the inner click runs only that click") {
    playing(document(listOf(TWO_CLICK_CHAIN))) { events ->
      onRoot().performMouseInput { click(BOX_CENTER) }
      settle()

      assertEquals(hostActions(SECOND_HANDLER), events)
    }
  }

  test("enter after a mouse click runs every click innermost first") {
    playing(document(listOf(TWO_CLICK_CHAIN))) { events ->
      onRoot().performMouseInput { click(BOX_CENTER) }
      settle()
      val eventsOfTheClick = events.size
      pressOnKeyboard(Key.Enter)

      assertEquals(hostActions(SECOND_HANDLER, FIRST_HANDLER), events.drop(eventsOfTheClick))
    }
  }

  test("a component with two clicks is one focus stop") {
    playing(document(listOf(TWO_CLICK_CHAIN))) {
      pressOnKeyboard(Key.Tab)

      onAllNodes(isFocusable()).assertCountEquals(1)
      onAllNodes(isFocused()).assertCountEquals(1)
    }
  }

  test("tab then enter runs every click innermost first") {
    playing(document(listOf(TWO_CLICK_CHAIN))) { events ->
      pressOnKeyboard(Key.Tab)
      pressOnKeyboard(Key.Enter)

      assertEquals(hostActions(SECOND_HANDLER, FIRST_HANDLER), events)
    }
  }

  test("the ripple of a scrolled component starts at the press") {
    play(listOf(SCROLLED_CHAIN), manualClock = true) {
      scrollContentAndPress(press = OFF_CENTRE_PRESS)

      val centre = rippleCentre()
      // Pixel indices are read at pixel centres, half a pixel short of the touch position.
      val expected = OFF_CENTRE_PRESS - Offset(HALF_PIXEL, HALF_PIXEL)
      assertEquals(expected.x, centre.x, absoluteTolerance = HALF_PIXEL, "$centre")
      assertEquals(expected.y, centre.y, absoluteTolerance = HALF_PIXEL, "$centre")
      release()
    }
  }

  test("a press on a scrolled component runs only the inner click") {
    val events =
      play(listOf(SCROLLED_CHAIN), manualClock = true) {
        scrollContentAndPress()
        release()
      }

    assertEquals(hostActions(SECOND_HANDLER), events)
  }

  for ((place, press) in listOf("inside" to BOX_CENTER, "outside" to at(IN_FIRST_INSET))) {
    test("a tap inside or outside the inner click gives one haptic, $place") {
      val haptics = mutableListOf<HapticFeedbackType>()
      val recorder =
        object : HapticFeedback {
          override fun performHapticFeedback(hapticFeedbackType: HapticFeedbackType) {
            haptics += hapticFeedbackType
          }
        }

      playing(
        document(listOf(listOf(RIPPLE) + TWO_CLICK_CHAIN)),
        host = { content ->
          CompositionLocalProvider(LocalHapticFeedback provides recorder, content = content)
        },
      ) {
        tap(press)
        settle()

        assertEquals(1, haptics.size, "$press: $haptics")
      }
    }
  }

  test("a tap outside every click box runs the touch down and the outer click") {
    val events = tapAt(at(IN_FIRST_INSET), TOUCH_DOWN_CHAIN)

    assertEquals(hostActions(THIRD_HANDLER, FIRST_HANDLER), events)
  }

  test("a tap between the clicks runs the touch down and the outer click") {
    val events = tapAt(at(IN_SECOND_INSET), TOUCH_DOWN_CHAIN)

    assertEquals(hostActions(THIRD_HANDLER, FIRST_HANDLER), events)
  }

  test("a tap in the inner click runs the touch down and the inner click") {
    val events = tapAt(BOX_CENTER, TOUCH_DOWN_CHAIN)

    assertEquals(hostActions(THIRD_HANDLER, SECOND_HANDLER), events)
  }

  test("a press that leaves the inner click runs nothing") {
    val events =
      play(TWO_CLICK_CHAIN) {
        onRoot().performTouchInput {
          down(BOX_CENTER)
          moveTo(at(IN_FIRST_INSET))
          up()
        }
      }

    assertEquals(hostActions(), events)
  }

  test("a press that leaves the inner click and returns runs nothing") {
    val events =
      play(TWO_CLICK_CHAIN) {
        onRoot().performTouchInput {
          down(BOX_CENTER)
          moveTo(at(IN_FIRST_INSET))
          moveTo(BOX_CENTER)
          up()
        }
      }

    assertEquals(hostActions(), events)
  }

  test("a finger just inside a small inner click runs it") {
    val events = tapAt(Offset(JUST_INSIDE_SMALL_CLICK, BOX_SIDE / 2), SMALL_INNER_CHAIN)

    assertEquals(hostActions(SECOND_HANDLER), events)
  }

  for ((name, chain) in listOf("one click" to click(FIRST_HANDLER), "two clicks" to TWO_CLICKS)) {
    test("two clicks are one clickable node like one click, $name") {
      playing(document(listOf(listOf(chain)))) {
        val nodes =
          onAllNodes(hasClickAction()).fetchSemanticsNodes().map {
            it.boundsInRoot to it.config.getOrNull(SemanticsProperties.Role)
          }

        assertEquals(listOf(Rect(0f, 0f, BOX_SIDE, BOX_SIDE) to null), nodes, "$chain")
      }
    }
  }

  test("a press held while the document is replaced runs its clicks new action") {
    var shown by mutableStateOf(document(listOf(TWO_CLICK_CHAIN)))
    val replacement =
      document(listOf(listOf(click(THIRD_HANDLER), padding(WIDE_INSET), click(FOURTH_HANDLER))))

    playing({ shown }) { events ->
      pressDown(BOX_CENTER)
      shown = replacement
      waitForIdle()
      release()
      settle()

      assertEquals(hostActions(FOURTH_HANDLER), events)
    }
  }

  test(
    "a press held while its click is removed runs nothing and the next tap runs the click left",
  ) {
    var shown by mutableStateOf(document(listOf(TWO_CLICK_CHAIN)))

    playing({ shown }) { events ->
      pressDown(BOX_CENTER)
      shown = document(listOf(listOf(click(THIRD_HANDLER))))
      waitForIdle()
      release()
      settle()

      assertEquals(hostActions(), events)

      tap(BOX_CENTER)
      settle()

      assertEquals(hostActions(THIRD_HANDLER), events)
    }
  }

  test(
    "a press held while its click is removed and added again runs nothing and the next tap runs the inner click",
  ) {
    var shown by mutableStateOf(document(listOf(TWO_CLICK_CHAIN)))
    val twoNewClicks = listOf(click(THIRD_HANDLER), padding(WIDE_INSET), click(FOURTH_HANDLER))

    playing({ shown }) { events ->
      pressDown(BOX_CENTER)
      shown = document(listOf(listOf(click(THIRD_HANDLER))))
      waitForIdle()
      shown = document(listOf(twoNewClicks))
      waitForIdle()
      release()
      settle()

      assertEquals(hostActions(), events)

      tap(BOX_CENTER)
      settle()

      assertEquals(hostActions(FOURTH_HANDLER), events)
    }
  }

  test("a state layout that drops its size still runs the inner click") {
    // The state layout ignores its own width and height, which stand before both clicks.
    val body =
      listOf(RcStateLayout(FIRST_BOX_ID, NO_ANIMATION, START, TOP, indexId = STATE_INDEX_ID)) +
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(BOX_SIDE)) +
        RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(BOX_SIDE)) +
        click(FIRST_HANDLER) +
        click(SECOND_HANDLER) +
        RcLayoutContent(CONTENT_ID) +
        RcBoxLayout(CHILD_ID, NO_ANIMATION, START, TOP) +
        blackBox() +
        END +
        END +
        END

    playing(documentOf(body, data = listOf(RcIntegerConstant(STATE_INDEX_ID, 0)))) { events ->
      tap(BOX_CENTER)
      settle()

      assertEquals(hostActions(SECOND_HANDLER), events)
    }
  }

  test("one click keeps its gestures") {
    assertGestures(
      chain = listOf(click(FIRST_HANDLER)),
      tap = hostActions(FIRST_HANDLER),
      hold = hostActions(FIRST_HANDLER),
      doubleTap = hostActions(FIRST_HANDLER, FIRST_HANDLER),
    )
  }

  test("a click then a single click keep their gestures") {
    assertGestures(
      chain = listOf(click(FIRST_HANDLER), single(SECOND_HANDLER)),
      tap = hostActions(FIRST_HANDLER, SECOND_HANDLER),
      hold = hostActions(FIRST_HANDLER, SECOND_HANDLER),
      doubleTap = hostActions(FIRST_HANDLER, SECOND_HANDLER, FIRST_HANDLER, SECOND_HANDLER),
    )
  }

  test("a click then a long click keep their gestures") {
    assertGestures(
      chain = listOf(click(FIRST_HANDLER), long(SECOND_HANDLER)),
      tap = hostActions(FIRST_HANDLER),
      hold = hostActions(SECOND_HANDLER),
      doubleTap = hostActions(FIRST_HANDLER, FIRST_HANDLER),
    )
  }

  test("a double click then a click keep their gestures") {
    assertGestures(
      chain = listOf(double(SECOND_HANDLER), click(FIRST_HANDLER)),
      tap = hostActions(FIRST_HANDLER),
      hold = hostActions(FIRST_HANDLER),
      doubleTap = hostActions(SECOND_HANDLER),
    )
  }
}

private fun assertGestures(
  chain: List<List<RcOperation>>,
  tap: List<RcPlayerEvent>,
  hold: List<RcPlayerEvent>,
  doubleTap: List<RcPlayerEvent>,
) {
  val actual =
    listOf(tapAt(BOX_CENTER, chain), holdAt(BOX_CENTER, chain), doubleTapAt(BOX_CENTER, chain))

  assertEquals(listOf(tap, hold, doubleTap), actual, "tap, hold, double tap")
}

private fun playing(
  document: RcDocument,
  host: @Composable (@Composable () -> Unit) -> Unit = { it() },
  body: SkikoComposeUiTest.(events: List<RcPlayerEvent>) -> Unit,
) = playing({ document }, host, body)

/** Plays the document [shown] inside [host]; [body] sees the events as they arrive. */
private fun playing(
  shown: () -> RcDocument,
  host: @Composable (@Composable () -> Unit) -> Unit = { it() },
  body: SkikoComposeUiTest.(events: List<RcPlayerEvent>) -> Unit,
) {
  val events = mutableListOf<RcPlayerEvent>()
  runSkikoComposeUiTest(size = Size(SCENE, SCENE), density = Density(1f)) {
    setContent { host { RcComposePlayer(shown(), onEvent = events::add) } }
    waitForIdle()
    body(events)
  }
}

/** Makes [gesture]; from its first action the host clicks the component [clickedSide] px wide. */
private fun eventsWithHostClick(
  document: RcDocument,
  flatten: Boolean,
  clickedSide: Float = BOX_SIDE,
  gesture: SkikoComposeUiTest.() -> Unit = { tap(BOX_CENTER) },
): List<RcPlayerEvent> {
  val events = mutableListOf<RcPlayerEvent>()
  runSkikoComposeUiTest(size = Size(SCENE, SCENE), density = Density(1f)) {
    var clickWithoutPoint: (() -> Boolean)? = null
    setContent {
      CompositionLocalProvider(
        LocalRcFlattenLayout provides flatten,
        LocalRcDeferLayoutAnimations provides flatten,
      ) {
        RcComposePlayer(
          document = document,
          onEvent = { event ->
            events += event
            if (events.size == 1) clickWithoutPoint?.invoke()
          },
        )
      }
    }
    val clicked =
      onAllNodes(hasClickAction()).fetchSemanticsNodes().single {
        it.size.width == clickedSide.toInt()
      }
    clickWithoutPoint = clicked.config[SemanticsActions.OnClick].action

    gesture()
    settle()
  }
  return events
}

private fun SkikoComposeUiTest.settle() {
  mainClock.advanceTimeBy(SETTLE_MILLIS)
  waitForIdle()
}

private fun SkikoComposeUiTest.pressOnKeyboard(key: Key) {
  onRoot().performKeyInput { pressKey(key) }
  settle()
}

/** A finger moving [DRAG_STEPS] times [DRAG_STEP] px up, resting before it lifts: no fling. */
private fun SkikoComposeUiTest.dragUp() {
  onRoot().performTouchInput {
    down(Offset(HOSTED_PRESS.x, DRAG_START_Y))
    repeat(DRAG_STEPS) { moveBy(Offset(0f, -DRAG_STEP)) }
    advanceEventTime(REST_MILLIS)
    up()
  }
  settle()
}

/** Scrolls the component's own content with the wheel, then puts a finger down at [press]. */
private fun SkikoComposeUiTest.scrollContentAndPress(press: Offset = BOX_CENTER) {
  onRoot().performMouseInput {
    moveTo(BOX_CENTER)
    scroll(WHEEL_DISTANCE)
  }
  mainClock.advanceTimeBy(SETTLE_MILLIS)
  waitForIdle()
  val scrolled =
    onAllNodes(hasScrollAction()).fetchSemanticsNodes().mapNotNull {
      it.config.getOrNull(SemanticsProperties.VerticalScrollAxisRange)?.value?.invoke()
    }
  assertTrue(scrolled.single() > 0f, "scrolled: $scrolled")
  pressDown(press)
  mainClock.advanceTimeBy(RIPPLE_GROWTH_MILLIS)
}

private fun scrollingHost(
  state: ScrollState,
): @Composable (@Composable () -> Unit) -> Unit = { content ->
  Column(Modifier.size(HOST_SIDE.dp).verticalScroll(state)) {
    Box(Modifier.size(TALL_SIDE.dp)) { content() }
  }
}

/** A [TALL_SIDE] component carrying [chain], with a clickable child [CHILD_TOP] px down. */
private fun tallDocument(chain: List<RcOperation>): RcDocument {
  val childTop = RcPaddingModifier(ZERO, RcFloatWord.literal(CHILD_TOP), ZERO, ZERO)
  return documentOf(
    body =
      listOf(RcBoxLayout(FIRST_BOX_ID, NO_ANIMATION, START, TOP)) +
        blackBox(TALL_SIDE.toFloat()) +
        chain +
        RcLayoutContent(CONTENT_ID) +
        RcBoxLayout(CHILD_ID, NO_ANIMATION, START, TOP) +
        childTop +
        click(THIRD_HANDLER) +
        padding(WIDE_INSET) +
        END +
        END +
        END,
    sceneSide = TALL_SIDE.toFloat(),
  )
}

private enum class Input {
  MOUSE {
    override fun press(test: SkikoComposeUiTest) {
      test.onRoot().performMouseInput { click(HOSTED_PRESS) }
    }
  },
  FINGER {
    override fun press(test: SkikoComposeUiTest) {
      test.onRoot().performTouchInput {
        down(HOSTED_PRESS)
        up()
      }
    }
  };

  abstract fun press(test: SkikoComposeUiTest)
}

/** The padding `p` between the two clicks. */
private const val WIDE_INSET = 2 * PADDING_INSET

/** `p40`: leaves a 20 px inner click, smaller than the 48 dp minimum touch target. */
private const val SMALL_CLICK_INSET = 40f
private const val JUST_INSIDE_SMALL_CLICK = 41f

/** Inside the first of two [WIDE_INSET] paddings, then inside the second only. */
private const val IN_FIRST_INSET = 5f
private const val IN_SECOND_INSET = 25f

private const val HOST_SIDE = 200
private const val TALL_SIDE = 600
private const val CHILD_TOP = 500f
private const val CONTENT_ID = 4
private const val CHILD_ID = 5
private const val STATE_INDEX_ID = 20

private const val DRAG_START_Y = 150f
private const val DRAG_STEPS = 8
private const val DRAG_STEP = 10f
private const val REST_MILLIS = 200L

/** The 80 px drag less the 18 px touch slop. */
private const val DRAGGED_SCROLL = 62

private const val SCROLLED_CONTENT_HEIGHT = 400f
private const val WHEEL_DISTANCE = 60f
private const val RIPPLE_GROWTH_MILLIS = 160L

private const val HALF_PIXEL = 0.5f

private val ZERO = RcFloatWord.literal(0f)
private val HOSTED_PRESS = Offset(x = 70f, y = 70f)

/** Inside the inner click, off the centre in x and y. */
private val OFF_CENTRE_PRESS = Offset(x = 45f, y = 55f)
private val RIPPLE: List<RcOperation> = listOf(RcRippleModifier)

private val TWO_CLICK_CHAIN =
  listOf(click(FIRST_HANDLER), padding(WIDE_INSET), click(SECOND_HANDLER))
private val TWO_CLICKS = TWO_CLICK_CHAIN.flatten()
private const val CHILD_SIDE = BOX_SIDE - 2 * WIDE_INSET

/** The child, in the top left corner, has two clicks; its parent only a touch up. */
private val TWO_CLICK_CHILD_IN_TOUCH_UP =
  documentOf(
    listOf(RcBoxLayout(FIRST_BOX_ID, NO_ANIMATION, START, TOP)) +
      blackBox() +
      listOf(RcTouchUpModifier, RcHostAction(THIRD_HANDLER), END) +
      RcLayoutContent(CONTENT_ID) +
      RcBoxLayout(CHILD_ID, NO_ANIMATION, START, TOP) +
      blackBox(CHILD_SIDE) +
      click(FIRST_HANDLER) +
      padding() +
      click(SECOND_HANDLER) +
      END +
      END +
      END,
  )
private val CLICKED_CHILD_IN_TWO_CLICKS =
  documentOf(
    listOf(RcBoxLayout(FIRST_BOX_ID, NO_ANIMATION, START, TOP)) +
      blackBox() +
      TWO_CLICKS +
      RcLayoutContent(CONTENT_ID) +
      RcBoxLayout(CHILD_ID, NO_ANIMATION, START, TOP) +
      blackBox(CHILD_SIDE) +
      click(THIRD_HANDLER) +
      END +
      END +
      END,
  )
private val NAMED_HOSTED_CHAINS =
  listOf(
    "clicks together" to click(FIRST_HANDLER) + click(SECOND_HANDLER),
    "clicks around a padding" to TWO_CLICKS,
  )

private val TOUCH_DOWN_CHAIN =
  listOf(touchDown(THIRD_HANDLER), padding(WIDE_INSET)) + TWO_CLICK_CHAIN
private val SMALL_INNER_CHAIN =
  listOf(click(FIRST_HANDLER), padding(SMALL_CLICK_INSET), click(SECOND_HANDLER))

private val SCROLLED_CHAIN: List<RcOperation> =
  RIPPLE +
    click(FIRST_HANDLER) +
    padding(WIDE_INSET) +
    RcScrollModifier(RcScrollModifier.VERTICAL, ZERO, ZERO, ZERO) +
    END +
    padding(WIDE_INSET) +
    click(SECOND_HANDLER) +
    RcLayoutContent(CONTENT_ID) +
    RcBoxLayout(CHILD_ID, NO_ANIMATION, START, TOP) +
    RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(BOX_SIDE)) +
    RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(SCROLLED_CONTENT_HEIGHT)) +
    END +
    END

private fun at(coordinate: Float) = Offset(coordinate, coordinate)
