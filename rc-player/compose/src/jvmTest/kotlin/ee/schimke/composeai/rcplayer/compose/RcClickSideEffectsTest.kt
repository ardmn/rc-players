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
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.BOX_CENTER
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.BOX_SIDE
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.END
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.FIRST_BOX_ID
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.FIRST_HANDLER
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.FOURTH_HANDLER
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.NO_ANIMATION
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.PADDING_INSET
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.SCENE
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
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.doubleTapAt
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.holdAt
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.hostActions
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.long
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.padding
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.play
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.pressDown
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.release
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.rippleCentre
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.single
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.tap
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.tapAt
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.touchDown
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRippleModifier
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcStateLayout
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * What several CLICK modifiers on one component keep, and which of their actions each input runs.
 */
@OptIn(ExperimentalTestApi::class, ExperimentalRcPlayerApi::class, ExperimentalComposeUiApi::class)
class RcClickSideEffectsTest {

  @Test
  fun pressingATallComponentLeavesTheHostScrollWhereItIs() = forEachHostedPress { chain, input ->
    val host = ScrollState(initial = 0)

    playing(tallDocument(chain), host = scrollingHost(host)) {
      input.press(this)
      settle()

      assertEquals(0, host.value, "$input $chain")
    }
  }

  @Test
  fun aMouseClickFocusesTheComponent() {
    for (chain in HOSTED_CHAINS) {
      playing(tallDocument(chain), host = scrollingHost(ScrollState(initial = 0))) {
        Input.MOUSE.press(this)
        settle()

        val focused = onAllNodes(isFocused()).fetchSemanticsNodes().map { it.size }
        assertEquals(listOf(IntSize(HOST_SIDE, TALL_SIDE)), focused, "$chain")
      }
    }
  }

  @Test
  fun aPressOnATallComponentRunsOneAction() {
    val actionCounts = mutableListOf<Int>()
    forEachHostedPress { chain, input ->
      playing(tallDocument(chain), host = scrollingHost(ScrollState(initial = 0))) { events ->
        input.press(this)
        settle()

        actionCounts += events.size
      }
    }

    assertEquals(List(HOSTED_CHAINS.size * Input.entries.size) { 1 }, actionCounts)
  }

  @Test
  fun aFingerDragScrollsTheHostPastTheTouchSlop() {
    for (chain in HOSTED_CHAINS) {
      val host = ScrollState(initial = 0)

      playing(tallDocument(chain), host = scrollingHost(host)) {
        dragUp()

        assertEquals(DRAGGED_SCROLL, host.value, "$chain")
      }
    }
  }

  @Test
  fun aFingerDragRunsNoAction() {
    for (chain in HOSTED_CHAINS) {
      playing(tallDocument(chain), host = scrollingHost(ScrollState(initial = 0))) { events ->
        dragUp()

        assertEquals(hostActions(), events, "$chain")
      }
    }
  }

  @Test
  fun aMouseClickInTheInnerClickRunsOnlyThatClick() =
    playing(document(listOf(TWO_CLICK_CHAIN))) { events ->
      onRoot().performMouseInput { click(BOX_CENTER) }
      settle()

      assertEquals(hostActions(SECOND_HANDLER), events)
    }

  @Test
  fun enterAfterAMouseClickRunsEveryClickInnermostFirst() =
    playing(document(listOf(TWO_CLICK_CHAIN))) { events ->
      onRoot().performMouseInput { click(BOX_CENTER) }
      settle()
      val eventsOfTheClick = events.size
      pressOnKeyboard(Key.Enter)

      assertEquals(hostActions(SECOND_HANDLER, FIRST_HANDLER), events.drop(eventsOfTheClick))
    }

  @Test
  fun aComponentWithTwoClicksIsOneFocusStop() =
    playing(document(listOf(TWO_CLICK_CHAIN))) {
      pressOnKeyboard(Key.Tab)

      onAllNodes(isFocusable()).assertCountEquals(1)
      onAllNodes(isFocused()).assertCountEquals(1)
    }

  @Test
  fun tabThenEnterRunsEveryClickInnermostFirst() =
    playing(document(listOf(TWO_CLICK_CHAIN))) { events ->
      pressOnKeyboard(Key.Tab)
      pressOnKeyboard(Key.Enter)

      assertEquals(hostActions(SECOND_HANDLER, FIRST_HANDLER), events)
    }

  @Test
  fun theRippleOfAScrolledComponentStartsAtThePress() {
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

  @Test
  fun aPressOnAScrolledComponentRunsOnlyTheInnerClick() {
    val events =
      play(listOf(SCROLLED_CHAIN), manualClock = true) {
        scrollContentAndPress()
        release()
      }

    assertEquals(hostActions(SECOND_HANDLER), events)
  }

  @Test
  fun aTapInsideOrOutsideTheInnerClickGivesOneHaptic() {
    for (press in listOf(BOX_CENTER, at(IN_FIRST_INSET))) {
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

  @Test
  fun aTapOutsideEveryClickBoxRunsTheTouchDownAndTheOuterClick() {
    val events = tapAt(at(IN_FIRST_INSET), TOUCH_DOWN_CHAIN)

    assertEquals(hostActions(THIRD_HANDLER, FIRST_HANDLER), events)
  }

  @Test
  fun aTapBetweenTheClicksRunsTheTouchDownAndTheOuterClick() {
    val events = tapAt(at(IN_SECOND_INSET), TOUCH_DOWN_CHAIN)

    assertEquals(hostActions(THIRD_HANDLER, FIRST_HANDLER), events)
  }

  @Test
  fun aTapInTheInnerClickRunsTheTouchDownAndTheInnerClick() {
    val events = tapAt(BOX_CENTER, TOUCH_DOWN_CHAIN)

    assertEquals(hostActions(THIRD_HANDLER, SECOND_HANDLER), events)
  }

  @Test
  fun aPressThatLeavesTheInnerClickRunsNothing() {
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

  @Test
  fun aPressThatLeavesTheInnerClickAndReturnsRunsNothing() {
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

  @Test
  fun aFingerJustInsideASmallInnerClickRunsIt() {
    val events = tapAt(Offset(JUST_INSIDE_SMALL_CLICK, BOX_SIDE / 2), SMALL_INNER_CHAIN)

    assertEquals(hostActions(SECOND_HANDLER), events)
  }

  @Test
  fun twoClicksAreOneClickableNodeLikeOneClick() {
    for (chain in listOf(click(FIRST_HANDLER), TWO_CLICKS)) {
      playing(document(listOf(listOf(chain)))) {
        val nodes =
          onAllNodes(hasClickAction()).fetchSemanticsNodes().map {
            it.boundsInRoot to it.config.getOrNull(SemanticsProperties.Role)
          }

        assertEquals(listOf(Rect(0f, 0f, BOX_SIDE, BOX_SIDE) to null), nodes, "$chain")
      }
    }
  }

  @Test
  fun aPressHeldWhileTheDocumentIsReplacedRunsItsClicksNewAction() {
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

  @Test
  fun aPressHeldWhileItsClickIsRemovedRunsNothingAndTheNextTapRunsTheClickLeft() {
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

  @Test
  fun aPressHeldWhileItsClickIsRemovedAndAddedAgainRunsNothingAndTheNextTapRunsTheInnerClick() {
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

  @Test
  fun aStateLayoutThatDropsItsSizeStillRunsTheInnerClick() {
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

  @Test
  fun oneClickKeepsItsGestures() =
    assertGestures(
      chain = listOf(click(FIRST_HANDLER)),
      tap = hostActions(FIRST_HANDLER),
      hold = hostActions(FIRST_HANDLER),
      doubleTap = hostActions(FIRST_HANDLER, FIRST_HANDLER),
    )

  @Test
  fun aClickThenASingleClickKeepTheirGestures() =
    assertGestures(
      chain = listOf(click(FIRST_HANDLER), single(SECOND_HANDLER)),
      tap = hostActions(FIRST_HANDLER, SECOND_HANDLER),
      hold = hostActions(FIRST_HANDLER, SECOND_HANDLER),
      doubleTap = hostActions(FIRST_HANDLER, SECOND_HANDLER, FIRST_HANDLER, SECOND_HANDLER),
    )

  @Test
  fun aClickThenALongClickKeepTheirGestures() =
    assertGestures(
      chain = listOf(click(FIRST_HANDLER), long(SECOND_HANDLER)),
      tap = hostActions(FIRST_HANDLER),
      hold = hostActions(SECOND_HANDLER),
      doubleTap = hostActions(FIRST_HANDLER, FIRST_HANDLER),
    )

  @Test
  fun aDoubleClickThenAClickKeepTheirGestures() =
    assertGestures(
      chain = listOf(double(SECOND_HANDLER), click(FIRST_HANDLER)),
      tap = hostActions(FIRST_HANDLER),
      hold = hostActions(FIRST_HANDLER),
      doubleTap = hostActions(SECOND_HANDLER),
    )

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

  private fun forEachHostedPress(check: (List<RcOperation>, Input) -> Unit) {
    for (chain in HOSTED_CHAINS) for (input in Input.entries) check(chain, input)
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

  private companion object {
    /** The padding `p` between the two clicks. */
    const val WIDE_INSET = 2 * PADDING_INSET

    /** `p40`: leaves a 20 px inner click, smaller than the 48 dp minimum touch target. */
    const val SMALL_CLICK_INSET = 40f
    const val JUST_INSIDE_SMALL_CLICK = 41f

    /** Inside the first of two [WIDE_INSET] paddings, then inside the second only. */
    const val IN_FIRST_INSET = 5f
    const val IN_SECOND_INSET = 25f

    const val HOST_SIDE = 200
    const val TALL_SIDE = 600
    const val CHILD_TOP = 500f
    const val CONTENT_ID = 4
    const val CHILD_ID = 5
    const val STATE_INDEX_ID = 20

    const val DRAG_START_Y = 150f
    const val DRAG_STEPS = 8
    const val DRAG_STEP = 10f
    const val REST_MILLIS = 200L

    /** The 80 px drag less the 18 px touch slop. */
    const val DRAGGED_SCROLL = 62

    const val SCROLLED_CONTENT_HEIGHT = 400f
    const val WHEEL_DISTANCE = 60f
    const val RIPPLE_GROWTH_MILLIS = 160L

    const val HALF_PIXEL = 0.5f

    val ZERO = RcFloatWord.literal(0f)
    val HOSTED_PRESS = Offset(x = 70f, y = 70f)

    /** Inside the inner click, off the centre in x and y. */
    val OFF_CENTRE_PRESS = Offset(x = 45f, y = 55f)
    val RIPPLE: List<RcOperation> = listOf(RcRippleModifier)

    val TWO_CLICK_CHAIN = listOf(click(FIRST_HANDLER), padding(WIDE_INSET), click(SECOND_HANDLER))
    val TWO_CLICKS = TWO_CLICK_CHAIN.flatten()
    val HOSTED_CHAINS = listOf(click(FIRST_HANDLER) + click(SECOND_HANDLER), TWO_CLICKS)

    val TOUCH_DOWN_CHAIN = listOf(touchDown(THIRD_HANDLER), padding(WIDE_INSET)) + TWO_CLICK_CHAIN
    val SMALL_INNER_CHAIN =
      listOf(click(FIRST_HANDLER), padding(SMALL_CLICK_INSET), click(SECOND_HANDLER))

    val SCROLLED_CHAIN: List<RcOperation> =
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

    fun at(coordinate: Float) = Offset(coordinate, coordinate)
  }
}
