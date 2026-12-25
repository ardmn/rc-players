package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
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
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * Nested click modifiers behave as the same nest of real Compose `Modifier.clickable`s: the
 * reference is Compose itself, run in the same harness with the same touches (Clickable.kt
 * `ClickableNode`: starts on an unconsumed all-down event and consumes it, so only the innermost
 * node under the pointer runs). Each cell also states the result the specification gives; where the
 * player differs on purpose, [RcClickModifierOrderTest] says why.
 */
@OptIn(ExperimentalTestApi::class, ExperimentalRcPlayerApi::class, ExperimentalComposeUiApi::class)
class RcClickComposeParityTest : RcClickChainTestBase() {

  @Test
  fun twoClicksSeparatedByPaddingRunTheInnermostUnderTheFinger() {
    val rc = listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))

    for ((press, expected) in listOf(BOX_CENTER to SECOND_HANDLER, RING to FIRST_HANDLER)) {
      assertSameAsCompose(
        rc,
        nest(padding = PADDING_INSET.dp),
        { tap(press) },
        hostActions(expected),
      )
    }
  }

  @Test
  fun threeNestedClicksRunTheInnermostUnderTheFinger() {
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
    for ((press, expected) in
      listOf(
        BOX_CENTER to THIRD_HANDLER,
        MIDDLE_RING to SECOND_HANDLER,
        RING to FIRST_HANDLER,
      )) {
      assertSameAsCompose(rc, compose, { tap(press) }, hostActions(expected))
    }
  }

  @Test
  fun aRoundedClipBetweenTwoClicksLeavesItsCornerToTheOuterClick() {
    val radius = RcFloatWord.literal(CORNER_RADIUS)
    val roundedClip = listOf<RcOperation>(RcRoundedClipRectModifier(radius, radius, radius, radius))
    val rc =
      listOf(click(FIRST_HANDLER), roundedClip, padding(CLIPPED_INSET), click(SECOND_HANDLER))
    val compose = { record: (Int) -> Unit ->
      Modifier.clickable(null, null) { record(FIRST_HANDLER) }
        .clip(RoundedCornerShape(CORNER_RADIUS.dp))
        .padding(CLIPPED_INSET.dp)
        .clickable(null, null) { record(SECOND_HANDLER) }
    }

    assertSameAsCompose(rc, compose, { tap(CLIPPED_CORNER) }, hostActions(FIRST_HANDLER))
    assertSameAsCompose(rc, compose, { tap(BOX_CENTER) }, hostActions(SECOND_HANDLER))
  }

  @Test
  fun anOffsetBetweenTwoClicksGivesTheInnerOneItsMovedBox() {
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

  @Test
  fun aSecondFingerOnTheInnerClickDoesNotStartAnotherClick() {
    val rc = listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))

    assertSameAsCompose(
      rc,
      nest(padding = PADDING_INSET.dp),
      { twoFingers(first = BOX_CENTER, second = BOX_CENTER) },
      hostActions(SECOND_HANDLER),
    )
  }

  @Test
  fun aSecondFingerInTheRingStartsNothingInTheOuterClickAfterTheFirstOneOnTheInner() {
    val rc = listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))

    assertSameAsCompose(
      rc,
      nest(padding = PADDING_INSET.dp),
      { twoFingers(first = BOX_CENTER, second = RING) },
      expected = null,
    )
  }

  @Test
  fun aTapInTheRingAfterTwoFingersRunsOnlyTheOuterClick() {
    val rc = listOf(click(FIRST_HANDLER), padding(), click(SECOND_HANDLER))

    val events =
      play(rc) {
        twoFingers(first = BOX_CENTER, second = BOX_CENTER)
        tap(RING)
      }

    assertEquals(hostActions(SECOND_HANDLER, FIRST_HANDLER), events)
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

  private companion object {
    const val FIRST_FINGER = 0
    const val SECOND_FINGER = 1
    const val OFFSET_X = 20f
    const val CORNER_RADIUS = 40f
    const val CLIPPED_INSET = 5f

    /**
     * Inside the inner click's rectangle, 45 px from the corner circle's centre: outside the clip.
     */
    val CLIPPED_CORNER = Offset(8f, 8f)

    val INSIDE_BOTH_BOXES = Offset(60f, BOX_SIDE / 2)
    val INSIDE_FIRST_BOX_ONLY = Offset(10f, BOX_SIDE / 2)
  }
}
