@file:OptIn(
  ExperimentalTestApi::class,
  ExperimentalRcPlayerApi::class,
  ExperimentalComposeUiApi::class,
)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.BOX_CENTER
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.BOX_SIDE
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.FIRST_HANDLER
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.MIDDLE_RING
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.PADDING_INSET
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.RING
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.SCENE
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.SECOND_HANDLER
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.SETTLE_MILLIS
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.THIRD_HANDLER
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.click
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.hostActions
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.padding
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.play
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.tap
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.test.assertEquals

/**
 * The same nest of real Compose `Modifier.clickable`s, given the same touches, is the reference:
 * only the innermost one under the pointer runs. [RcClickModifierOrderTest] holds the deliberate
 * differences.
 */
val RcClickComposeParityTest by testSuite {
  for ((place, press, expected) in
    listOf(
      Triple("centre", BOX_CENTER, SECOND_HANDLER),
      Triple("ring", RING, FIRST_HANDLER),
    )) {
    test("two clicks separated by padding run the innermost under the finger, $place") {
      val rc = listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))
      assertSameAsCompose(
        rc,
        nest(padding = PADDING_INSET.dp),
        { tap(press) },
        hostActions(expected),
      )
    }
  }

  for ((place, press, expected) in
    listOf(
      Triple("centre", BOX_CENTER, THIRD_HANDLER),
      Triple("middle ring", MIDDLE_RING, SECOND_HANDLER),
      Triple("ring", RING, FIRST_HANDLER),
    )) {
    test("three nested clicks run the innermost under the finger, $place") {
      val rc =
        listOf(
          click(FIRST_HANDLER),
          padding(),
          click(SECOND_HANDLER),
          padding(),
          click(THIRD_HANDLER),
        )

      val compose = { record: (Int) -> Unit ->
        Modifier.clickable(null, null) { record(FIRST_HANDLER) }
          .padding(PADDING_INSET.dp)
          .clickable(null, null) { record(SECOND_HANDLER) }
          .padding(PADDING_INSET.dp)
          .clickable(null, null) { record(THIRD_HANDLER) }
      }
      assertSameAsCompose(rc, compose, { tap(press) }, hostActions(expected))
    }
  }

  test("an offset between two clicks gives the inner one its moved box") {
    val offset =
      listOf<RcOperation>(RcOffsetModifier(RcFloatWord.literal(OFFSET_X), RcFloatWord.literal(0f)))
    val rc = listOf(click(FIRST_HANDLER), offset, click(SECOND_HANDLER))
    val compose = { record: (Int) -> Unit ->
      Modifier.clickable(null, null) { record(FIRST_HANDLER) }
        .offset(OFFSET_X.dp, 0.dp)
        .clickable(null, null) { record(SECOND_HANDLER) }
    }

    assertSameAsCompose(
      rc,
      compose,
      { tap(INSIDE_BOTH_BOXES) },
      hostActions(SECOND_HANDLER),
    )
    assertSameAsCompose(rc, compose, { tap(INSIDE_FIRST_BOX_ONLY) }, expected = null)
  }

  test("a second finger on the inner click does not start another click") {
    val rc = listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))

    assertSameAsCompose(
      rc,
      nest(padding = PADDING_INSET.dp),
      { twoFingers(first = BOX_CENTER, second = BOX_CENTER) },
      hostActions(SECOND_HANDLER),
    )
  }

  test(
    "a second finger in the ring starts nothing in the outer click after the first one on the inner",
  ) {
    val rc = listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))

    assertSameAsCompose(
      rc,
      nest(padding = PADDING_INSET.dp),
      { twoFingers(first = BOX_CENTER, second = RING) },
      expected = null,
    )
  }

  test("a tap in the ring after two fingers runs only the outer click") {
    val rc = listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))

    val events =
      play(rc) {
        twoFingers(first = BOX_CENTER, second = BOX_CENTER)
        tap(RING)
      }

    assertEquals(hostActions(SECOND_HANDLER, FIRST_HANDLER), events)
  }
}

private fun SkikoComposeUiTest.twoFingers(first: Offset, second: Offset) {
  onRoot().performTouchInput {
    down(FIRST_FINGER, first)
    down(SECOND_FINGER, second)
    up(SECOND_FINGER)
    up(FIRST_FINGER)
  }
}

/** `Modifier.clickable(first).padding(padding).clickable(second)`, recording handler ids. */
private fun nest(padding: Dp): (record: (Int) -> Unit) -> Modifier = { record ->
  Modifier.clickable(null, null) { record(FIRST_HANDLER) }
    .padding(padding)
    .clickable(null, null) { record(SECOND_HANDLER) }
}

/**
 * Plays [gesture] on the RC [chain] and on a [BOX_SIDE] Compose box carrying [composeModifier],
 * asserts both give the same events, and [expected] when it is not null.
 */
private fun assertSameAsCompose(
  chain: List<List<RcOperation>>,
  composeModifier: (record: (Int) -> Unit) -> Modifier,
  gesture: SkikoComposeUiTest.() -> Unit,
  expected: List<RcPlayerEvent>?,
) {
  val reference = mutableListOf<RcPlayerEvent>()
  runSkikoComposeUiTest(size = Size(SCENE, SCENE), density = Density(1f)) {
    setContent {
      Box(
        Modifier.size(BOX_SIDE.dp)
          .then(composeModifier { reference.add(RcPlayerEvent.HostAction(it)) }),
      )
    }
    waitForIdle()
    gesture()
    mainClock.advanceTimeBy(SETTLE_MILLIS)
  }

  val player = play(chain, gesture = gesture)

  assertEquals(reference, player, "the Compose clickable chain gave $reference")
  if (expected != null) assertEquals(expected, reference, "the specified result")
}

private const val FIRST_FINGER = 0
private const val SECOND_FINGER = 1
private const val OFFSET_X = 20f
private val INSIDE_BOTH_BOXES = Offset(x = 60f, y = BOX_SIDE / 2)
private val INSIDE_FIRST_BOX_ONLY = Offset(x = 10f, y = BOX_SIDE / 2)
