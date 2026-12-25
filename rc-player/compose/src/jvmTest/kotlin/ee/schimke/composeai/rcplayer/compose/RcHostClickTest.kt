@file:OptIn(
  ExperimentalTestApi::class,
  ExperimentalRcPlayerApi::class,
  ExperimentalComposeUiApi::class,
)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.TouchInjectionScope
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.END
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.FIRST_BOX_ID
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.NO_ANIMATION
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.SCENE
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.SETTLE_MILLIS
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.START
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.TOP
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.blackBox
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.click
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.documentOf
import ee.schimke.composeai.rcplayer.compose.RcClickChainPlayer.padding
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTouchUpModifier
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * A click the host makes from an action of a gesture has no point, so it runs every click of its
 * component, innermost first, and leaves the rest of the gesture as it was.
 */
val RcHostClickTest by testSuite {
  for (flatten in listOf(false, true)) {
    for (gesture in HostedGesture.entries) {
      test("a host click from an action of $gesture runs every click, flat=$flatten") {
        var hostClicks = 0
        for (touchUpBoxes in subsetsOf(NestedBox.entries)) {
          val document = nestedBoxes(touchUpBoxes)
          val gestureAlone = actionsOf(gesture, document, flatten)
          val clicksRun = gestureAlone.filter { action ->
            NestedBox.entries.none { it.touchUp == action }
          }
          assertEquals(listOfNotNull(gesture.chosenClick), clicksRun, "touch up: $touchUpBoxes")

          for (actionIndex in gestureAlone.indices) {
            for (clicked in NestedBox.entries) {
              val actions =
                actionsOf(gesture, document, flatten, HostClick(clicked, during = actionIndex))
              hostClicks++

              val expected =
                gestureAlone.take(actionIndex + 1) +
                  listOf(clicked.innerClick, clicked.outerClick) +
                  gestureAlone.drop(actionIndex + 1)
              assertEquals(
                expected,
                actions,
                "touch up: $touchUpBoxes, $clicked clicked during action $actionIndex",
              )
            }
          }
        }

        assertTrue(hostClicks > 0, "the host clicked during $gesture")
      }
    }
  }
}

/** Three boxes, each inside the one before; every box has two clicks with a padding between. */
private enum class NestedBox(
  val side: Float,
  val outerClick: Int,
  val innerClick: Int,
  val touchUp: Int,
) {
  LARGE(side = 160f, outerClick = 11, innerClick = 12, touchUp = 13),
  MIDDLE(side = 110f, outerClick = 21, innerClick = 22, touchUp = 23),
  SMALL(side = 60f, outerClick = 31, innerClick = 32, touchUp = 33),
}

private class HostClick(val box: NestedBox, val during: Int)

/** What the fingers do, and the click they choose without the host. */
private enum class HostedGesture(
  val chosenClick: Int?,
  val perform: TouchInjectionScope.() -> Unit,
) {
  TAP_IN_SMALL(
    NestedBox.SMALL.innerClick,
    {
      down(IN_SMALL)
      up()
    },
  ),
  TAP_IN_RING_OF_SMALL(
    NestedBox.SMALL.outerClick,
    {
      down(IN_RING_OF_SMALL)
      up()
    },
  ),
  TAP_IN_MIDDLE(
    NestedBox.MIDDLE.innerClick,
    {
      down(IN_MIDDLE)
      up()
    },
  ),
  TAP_IN_LARGE(
    NestedBox.LARGE.innerClick,
    {
      down(IN_LARGE)
      up()
    },
  ),
  DRAG_FROM_SMALL_TO_MIDDLE(
    null,
    {
      down(IN_SMALL)
      moveTo(IN_MIDDLE)
      up()
    },
  ),
  DRAG_OUT_OF_ALL(
    null,
    {
      down(IN_SMALL)
      moveTo(OUTSIDE)
      up()
    },
  ),
  TWO_FINGERS_IN_SMALL(
    NestedBox.SMALL.innerClick,
    {
      down(pointerId = 0, position = IN_SMALL)
      down(pointerId = 1, position = IN_RING_OF_SMALL)
      up(pointerId = 1)
      up(pointerId = 0)
    },
  ),
}

private const val INSET = 8f

/** A box starts one [INSET] inside the box around it, and its inner click one more inside. */
private val IN_SMALL = Offset(x = 40f, y = 40f)
private val IN_RING_OF_SMALL = Offset(x = 20f, y = 20f)
private val IN_MIDDLE = Offset(x = 100f, y = 20f)
private val IN_LARGE = Offset(x = 150f, y = 100f)
private val OUTSIDE = Offset(x = 190f, y = 190f)

private const val FIRST_CONTENT_ID = 40

/** The boxes of [NestedBox]; those in [touchUpBoxes] also have a touch up before their clicks. */
private fun nestedBoxes(touchUpBoxes: Set<NestedBox>): RcDocument {
  fun box(index: Int): List<RcOperation> {
    val box = NestedBox.entries[index]
    val touchUp =
      if (box in touchUpBoxes) listOf(RcTouchUpModifier, RcHostAction(box.touchUp), END)
      else emptyList()
    val content =
      if (index == NestedBox.entries.lastIndex) emptyList()
      else listOf(RcLayoutContent(FIRST_CONTENT_ID + index)) + box(index + 1) + END

    return listOf(RcBoxLayout(FIRST_BOX_ID + index, NO_ANIMATION, START, TOP)) +
      blackBox(box.side) +
      touchUp +
      click(box.outerClick) +
      padding(INSET) +
      click(box.innerClick) +
      content +
      END
  }
  return documentOf(box(index = 0))
}

/** The ids of the actions [gesture] runs, with those of [hostClick] made from inside one. */
private fun actionsOf(
  gesture: HostedGesture,
  document: RcDocument,
  flatten: Boolean,
  hostClick: HostClick? = null,
): List<Int> {
  val actions = mutableListOf<Int>()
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
            actions += (event as RcPlayerEvent.HostAction).actionId
            // Cleared first: the host's own click sends actions too.
            if (actions.size - 1 == hostClick?.during) {
              clickWithoutPoint.also { clickWithoutPoint = null }?.invoke()
            }
          },
        )
      }
    }
    if (hostClick != null) {
      val node =
        onAllNodes(hasClickAction()).fetchSemanticsNodes().single {
          it.size.width == hostClick.box.side.toInt()
        }
      clickWithoutPoint = node.config[SemanticsActions.OnClick].action
    }

    onRoot().performTouchInput { gesture.perform(this) }
    mainClock.advanceTimeBy(SETTLE_MILLIS)
    waitForIdle()
  }
  return actions
}

private fun <T> subsetsOf(items: List<T>): List<Set<T>> =
  items.fold(listOf(emptySet())) { subsets, item -> subsets + subsets.map { it + item } }
