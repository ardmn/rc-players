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
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.BOX_CENTER
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.END
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.FIRST_HANDLER
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.FOURTH_HANDLER
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.NO_ANIMATION
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.RING
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.SCENE
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.SECOND_HANDLER
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.START
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.THIRD_HANDLER
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.TOP
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.blackBox
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.click
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.document
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.documentOf
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.double
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.doubleTap
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.hostActions
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.long
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.padding
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.playDocument
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.pressDown
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.release
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.tap
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.test.assertEquals

/**
 * Clicks in the flat layout ([LocalRcFlattenLayout]): the innermost one runs, and a press outlives
 * a new document. "With a direct child" is a container whose child has no content component around
 * it.
 */
val RcFlatNestedClickTest by testSuite {
  for ((name, layout) in
    listOf(
      "row" to RcRowLayout(CONTAINER_ID, NO_ANIMATION, START, TOP, ZERO),
      "column" to RcColumnLayout(CONTAINER_ID, NO_ANIMATION, START, TOP, ZERO),
    )) {
    test("a row and a column with direct children run one click when flattened, $name") {
      val document = withDirectChild(layout, listOf(click(FIRST_HANDLER), click(SECOND_HANDLER)))

      val events = playDocument(document, flatten = true) { tap(BOX_CENTER) }

      assertEquals(hostActions(SECOND_HANDLER), events, "$layout")
    }
  }

  for ((name, documentWith) in COMPONENTS_HOLDING_A_CHAIN) {
    test(
      "a press in the flat layout outlives a change of the click count, $name, one click to two",
    ) {
      assertEquals(
        hostActions(THIRD_HANDLER),
        holdInTheRingWhileFlattened(
          documentWith(listOf(click(FIRST_HANDLER))),
          documentWith(listOf(click(THIRD_HANDLER), padding(), click(FOURTH_HANDLER))),
        ),
        "$name, one click to two",
      )
    }

    test(
      "a press in the flat layout outlives a change of the click count, $name, two clicks to one",
    ) {
      assertEquals(
        hostActions(THIRD_HANDLER),
        holdInTheRingWhileFlattened(
          documentWith(listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))),
          documentWith(listOf(click(THIRD_HANDLER))),
        ),
        "$name, two clicks to one",
      )
    }
  }

  test("a press on a flattened row with a direct child outlives an offset it gains") {
    val row = RcRowLayout(CONTAINER_ID, NO_ANIMATION, START, TOP, ZERO)
    val offset = listOf<RcOperation>(RcOffsetModifier(ZERO, ZERO))

    val events =
      holdInTheRingWhileFlattened(
        before = withDirectChild(row, listOf(click(FIRST_HANDLER))),
        after = withDirectChild(row, listOf(click(THIRD_HANDLER), offset)),
      )

    assertEquals(hostActions(THIRD_HANDLER), events)
  }

  test("a press on a flattened row with a direct child outlives a sibling added below it") {
    val layout = RcRowLayout(CONTAINER_ID, NO_ANIMATION, START, TOP, ZERO)
    val row = directChildOf(layout, listOf(click(FIRST_HANDLER)))
    val sibling = listOf(RcBoxLayout(SIBLING_BOX_ID, NO_ANIMATION, START, TOP)) + blackBox() + END

    val events =
      holdInTheRingWhileFlattened(before = documentOf(row), after = documentOf(row + sibling))

    assertEquals(hostActions(FIRST_HANDLER), events)
  }

  test("a flattened row with a direct child still runs its long and double clicks") {
    val row = RcRowLayout(CONTAINER_ID, NO_ANIMATION, START, TOP, ZERO)
    val longClick = withDirectChild(row, listOf(long(FIRST_HANDLER)))
    val doubleClick = withDirectChild(row, listOf(double(SECOND_HANDLER)))

    val held =
      playDocument(longClick, flatten = true) {
        onRoot().performTouchInput { longClick(BOX_CENTER) }
      }
    val tappedTwice = playDocument(doubleClick, flatten = true) { doubleTap(BOX_CENTER) }

    assertEquals(hostActions(FIRST_HANDLER), held)
    assertEquals(hostActions(SECOND_HANDLER).toSet(), tappedTwice.toSet())
  }

  test("a press in the flat layout whose click is removed and added again runs nothing") {
    val twoClicks = listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))
    val twoNewClicks = listOf(click(THIRD_HANDLER), padding(), click(FOURTH_HANDLER))
    var shown by mutableStateOf(document(listOf(twoClicks)))

    playingFlattened({ shown }) { events ->
      pressDown(BOX_CENTER)
      shown = document(listOf(listOf(click(THIRD_HANDLER))))
      waitForIdle()
      shown = document(listOf(twoNewClicks))
      waitForIdle()
      release()
      waitForIdle()

      assertEquals(hostActions(), events)

      tap(BOX_CENTER)
      waitForIdle()

      assertEquals(hostActions(FOURTH_HANDLER), events)
    }
  }
}

/** What a press in [RING] runs when [before] is replaced by [after] while it is held. */
private fun holdInTheRingWhileFlattened(
  before: RcDocument,
  after: RcDocument,
): List<RcPlayerEvent> {
  var shown by mutableStateOf(before)
  var run = emptyList<RcPlayerEvent>()

  playingFlattened({ shown }) { events ->
    pressDown(RING)
    shown = after
    waitForIdle()
    release()
    waitForIdle()
    run = events
  }
  return run
}

private fun playingFlattened(
  document: () -> RcDocument,
  body: SkikoComposeUiTest.(events: List<RcPlayerEvent>) -> Unit,
) {
  val events = mutableListOf<RcPlayerEvent>()
  runSkikoComposeUiTest(size = Size(SCENE, SCENE), density = Density(1f)) {
    setContent {
      CompositionLocalProvider(
        LocalRcFlattenLayout provides true,
        LocalRcDeferLayoutAnimations provides true,
      ) {
        RcComposePlayer(document(), onEvent = events::add)
      }
    }
    waitForIdle()
    body(events)
  }
}

private fun withDirectChild(layout: RcOperation, chain: List<List<RcOperation>>): RcDocument =
  documentOf(directChildOf(layout, chain))

/** A component of [layout] carrying [chain] whose child has no content component around it. */
private fun directChildOf(
  layout: RcOperation,
  chain: List<List<RcOperation>>,
): List<RcOperation> =
  listOf(layout) +
    blackBox() +
    chain.flatten() +
    RcBoxLayout(CHILD_ID, NO_ANIMATION, START, TOP) +
    blackBox(CHILD_SIDE) +
    END +
    END

private val ZERO = RcFloatWord.literal(0f)
private const val SIBLING_BOX_ID = 11
private const val CONTAINER_ID = 13
private const val CHILD_ID = 14
private const val CHILD_SIDE = 20f

private val COMPONENTS_HOLDING_A_CHAIN =
  mapOf<String, (List<List<RcOperation>>) -> RcDocument>(
    "box" to { chain -> document(listOf(chain)) },
    "row with a direct child" to
      { chain ->
        withDirectChild(RcRowLayout(CONTAINER_ID, NO_ANIMATION, START, TOP, ZERO), chain)
      },
  )
