package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toComposeImageBitmap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.unit.dp
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.jetbrains.skia.Image

/**
 * A host's animation clock on the layout transitions that run on Compose transitions: a
 * `StateLayout`'s switch between alternatives, and what a component shows while its visibility
 * transition moves between the host's clock and frames.
 */
class RcLayoutTransitionClockTest {
  @Test
  fun aFrozenHostClockHoldsAnAlternativeSwitchUntilItMoves() =
    frozenHostClockHoldsASwitch(sharesElements = false)

  @Test
  fun aFrozenHostClockHoldsASharedElementSwitchUntilItMoves() =
    frozenHostClockHoldsASwitch(sharesElements = true)

  /**
   * A paused preview refuses the frames a held switch polls on: the clock's own change resumes it.
   */
  @Test
  fun aFrozenHostClockHoldsASwitchWhileInfiniteFramesAreRefused() =
    frozenHostClockHoldsASwitch(sharesElements = true, context = RefusedInfiniteAnimations)

  /** Animations off (a duration scale of 0) end a switch at once, whatever the host clock does. */
  @Test
  fun aDurationScaleOfZeroEndsASwitchOnAFrozenHostClockAtOnce() =
    RcLayoutAnimationScene(
        sizePx = SCENE_SIZE_PX,
        hostClock = RcAnimationClock { RC_FROZEN_HOST_CLOCK_SECONDS },
        coroutineContext = motionDurationScale(scaleFactor = 0f),
      ) {
        Alternatives(sharesElements = true)
      }
      .use { scene ->
        scene.renderFrame()
        target = SECOND_ALTERNATIVE

        val switched = scene.renderFramesFor(RC_SCENE_FRAME_MILLIS * 2)

        assertEquals(
          expected = SECOND_COLOR,
          actual = switched.center(),
          message = "the second alternative shows",
        )
      }

  /** The cross-fade holds at its start, follows the clock half way, and ends when it passes. */
  private fun frozenHostClockHoldsASwitch(
    sharesElements: Boolean,
    context: CoroutineContext = EmptyCoroutineContext,
  ) {
    var clockSeconds by mutableFloatStateOf(RC_FROZEN_HOST_CLOCK_SECONDS)
    RcLayoutAnimationScene(
        sizePx = SCENE_SIZE_PX,
        hostClock = RcAnimationClock { clockSeconds },
        coroutineContext = context,
      ) {
        Alternatives(sharesElements)
      }
      .use { scene ->
        scene.renderFrame()
        target = SECOND_ALTERNATIVE

        val held = scene.renderFramesFor(RC_HELD_FOR_MILLIS)
        val heldWhileStill = scene.activity.isHeld
        clockSeconds += HALF_A_SPEC_SECONDS
        val halfway = scene.renderFramesFor(RC_SCENE_FRAME_MILLIS * 2)
        clockSeconds += RC_LINEAR_SPEC_SECONDS
        val done = scene.renderFramesFor(RC_SCENE_FRAME_MILLIS * 2)

        assertEquals(
          expected = FIRST_COLOR,
          actual = held.center(),
          message = "the first alternative still shows",
        )
        assertTrue(actual = heldWhileStill, message = "the switch is not reported held")
        assertSamePixel(
          expected = crossFadedOver(bottom = FIRST_COLOR, top = SECOND_COLOR, progress = HALF_WAY),
          actual = halfway.center(),
          message = "half way",
        )
        assertEquals(
          expected = SECOND_COLOR,
          actual = done.center(),
          message = "the second alternative shows",
        )
        assertTrue(actual = scene.activity.isIdle, message = "the switch still runs")
      }
  }

  /**
   * A component shown again half way through its exit enters from nothing on a new start, as
   * AndroidX `AnimateMeasure.updateTarget` restarts a changed visibility from its former target: on
   * a still clock it stays at the start of that enter.
   */
  @Test
  fun aComponentShownAgainMidExitOnAHostClockEntersFromNothing() {
    var clockSeconds by mutableFloatStateOf(RC_FROZEN_HOST_CLOCK_SECONDS)
    RcLayoutAnimationScene(sizePx = SCENE_SIZE_PX, hostClock = RcAnimationClock { clockSeconds }) {
        ShownComponent()
      }
      .use { scene ->
        scene.renderFrame()
        visibility = RcAndroidxVisibility.GONE
        scene.renderFramesFor(RC_SCENE_FRAME_MILLIS * 2)
        clockSeconds += HALF_A_SPEC_SECONDS
        val halfway = scene.renderFramesFor(RC_SCENE_FRAME_MILLIS * 2)

        visibility = RcAndroidxVisibility.VISIBLE
        val restarted = scene.renderFramesFor(RC_SCENE_FRAME_MILLIS * 2)
        val held = scene.renderFramesFor(RC_HELD_FOR_MILLIS)

        assertEquals(
          expected = 1 - HALF_WAY,
          actual = halfway.center().alpha,
          absoluteTolerance = RC_PIXEL_CHANNEL_STEP,
          message = "half faded",
        )
        assertEquals(
          expected = 0f,
          actual = restarted.center().alpha,
          message = "the enter starts from nothing",
        )
        assertEquals(
          expected = 0f,
          actual = held.center().alpha,
          message = "the enter holds at its start",
        )
        assertEquals(
          expected = 1,
          actual = contentStatesCreated,
          message = "the content was composed again",
        )
      }
  }

  @Test
  fun aHostClockAddedAndRemovedKeepsTheStateInsideAShownComponent() =
    RcLayoutAnimationScene(sizePx = SCENE_SIZE_PX, hostClock = null) { ShownComponent() }
      .use { scene ->
        scene.renderFrame()

        scene.hostClock = RcAnimationClock { RC_FROZEN_HOST_CLOCK_SECONDS }
        scene.renderFramesFor(RC_SCENE_FRAME_MILLIS * 2)
        scene.hostClock = null
        scene.renderFramesFor(RC_SCENE_FRAME_MILLIS * 2)

        assertEquals(expected = 1, actual = contentStatesCreated)
      }

  @Test
  fun aHostClockAddedMidExitKeepsTheStateInsideTheExitingComponent() =
    RcLayoutAnimationScene(sizePx = SCENE_SIZE_PX, hostClock = null) { ShownComponent() }
      .use { scene ->
        scene.renderFrame()
        visibility = RcAndroidxVisibility.GONE
        scene.renderFramesFor(RC_SCENE_FRAME_MILLIS)

        scene.hostClock = RcAnimationClock { RC_FROZEN_HOST_CLOCK_SECONDS }
        val held = scene.renderFramesFor(RC_HELD_FOR_MILLIS)

        assertEquals(expected = 1, actual = contentStatesCreated)
        assertTrue(actual = held.center().alpha > 0f, message = "the exit holds: ${held.center()}")
      }

  /** The first frame on a host clock that arrives mid-exit shows the exit where it was. */
  @Test
  fun aHostClockAddedMidExitShowsNoFrameOfTheExitsStart() =
    RcLayoutAnimationScene(sizePx = SCENE_SIZE_PX, hostClock = null) { ShownComponent() }
      .use { scene ->
        scene.renderFrame()
        visibility = RcAndroidxVisibility.GONE
        val exiting = scene.renderFramesFor(RC_SCENE_FRAME_MILLIS * 2)

        scene.hostClock = RcAnimationClock { RC_FROZEN_HOST_CLOCK_SECONDS }
        val firstOnTheHostClock = scene.renderFrame()

        assertTrue(
          actual = firstOnTheHostClock.center().alpha <= exiting.center().alpha,
          message =
            "back towards the start: ${exiting.center()} -> ${firstOnTheHostClock.center()}",
        )
      }

  /** A host clock added as an enter ends on frames carries it past its end: it lands shown. */
  @Test
  fun aHostClockAddedAtTheEndOfAnEnterLandsItShown() =
    RcLayoutAnimationScene(sizePx = SCENE_SIZE_PX, hostClock = null) { ShownComponent() }
      .use { scene ->
        visibility = RcAndroidxVisibility.GONE
        scene.renderFrame()
        visibility = RcAndroidxVisibility.VISIBLE
        scene.renderFramesFor(RC_LINEAR_SPEC_MILLIS)

        scene.hostClock = RcAnimationClock { RC_FROZEN_HOST_CLOCK_SECONDS }
        val landed = scene.renderFramesFor(RC_SCENE_FRAME_MILLIS * 3)

        assertEquals(expected = FIRST_COLOR, actual = landed.center(), message = "shown")
        assertTrue(actual = scene.activity.isIdle, message = "the enter still runs")
      }

  @Test
  fun aHostClockAddedAndRemovedKeepsTheStateInsideAnAlternative() =
    RcLayoutAnimationScene(sizePx = SCENE_SIZE_PX, hostClock = null) {
        Alternatives(sharesElements = true)
      }
      .use { scene ->
        scene.renderFrame()

        scene.hostClock = RcAnimationClock { RC_FROZEN_HOST_CLOCK_SECONDS }
        scene.renderFramesFor(RC_SCENE_FRAME_MILLIS * 2)
        scene.hostClock = null
        scene.renderFramesFor(RC_SCENE_FRAME_MILLIS * 2)

        assertEquals(expected = 1, actual = contentStatesCreated)
      }

  /** AndroidX lays a new target out in the frame that changes it (conformance golds). */
  @Test
  fun anAlternativeSwitchedToOnAFrozenHostClockComposesInTheFrameThatSwitches() =
    RcLayoutAnimationScene(
        sizePx = SCENE_SIZE_PX,
        hostClock = RcAnimationClock { RC_FROZEN_HOST_CLOCK_SECONDS },
      ) {
        Alternatives(sharesElements = false)
      }
      .use { scene ->
        scene.renderFrame()

        target = SECOND_ALTERNATIVE
        scene.renderFrame()

        assertEquals(
          expected = 2,
          actual = contentStatesCreated,
          message = "the second alternative is not composed yet",
        )
      }

  /** A host clock gone back before a switch's start shows its start, as the bounds do. */
  @Test
  fun aHostClockGoneBackBeforeASwitchStartedShowsItsStart() {
    var clockSeconds by mutableFloatStateOf(RC_FROZEN_HOST_CLOCK_SECONDS)
    RcLayoutAnimationScene(sizePx = SCENE_SIZE_PX, hostClock = RcAnimationClock { clockSeconds }) {
        Alternatives(sharesElements = false)
      }
      .use { scene ->
        scene.renderFrame()
        target = SECOND_ALTERNATIVE
        scene.renderFramesFor(RC_SCENE_FRAME_MILLIS * 2)

        clockSeconds -= RC_LINEAR_SPEC_SECONDS
        val wentBack = scene.renderFramesFor(RC_SCENE_FRAME_MILLIS * 2)

        assertEquals(
          expected = FIRST_COLOR,
          actual = wentBack.center(),
          message = "the switch is not at its start",
        )
        assertTrue(
          actual = scene.activity.isHeld,
          message = "a clock that stopped before the start holds the switch",
        )
      }
  }

  /** The state the scene's content reads; [contentStatesCreated] counts its `remember`s run. */
  private var target by mutableIntStateOf(0)
  private var visibility by mutableIntStateOf(RcAndroidxVisibility.VISIBLE)
  private var contentStatesCreated = 0

  /** A `StateLayout`'s two alternatives, each a square filling the scene. */
  @Composable
  private fun Alternatives(sharesElements: Boolean) {
    RcAnimatedAlternatives(
      target = target,
      spec = linearRcAnimationSpec(),
      alignment = Alignment.TopStart,
      label = "alternatives",
      sharedElements = { emptyMap() },
      sharesElements = sharesElements,
    ) { index ->
      Square(color = if (index == 0) FIRST_COLOR else SECOND_COLOR)
    }
  }

  /** A component whose visibility follows [visibility], shown as a square filling the scene. */
  @Composable
  private fun ShownComponent() {
    RcVisibilityTransition(
      visibility = visibility,
      spec = linearRcAnimationSpec(),
      componentId = SHOWN_COMPONENT_ID,
      enabled = true,
      modifier = Modifier,
      gone = {},
    ) { modifier ->
      Square(color = FIRST_COLOR, modifier = modifier)
    }
  }

  @Composable
  private fun Square(color: Color, modifier: Modifier = Modifier) {
    remember { contentStatesCreated += 1 }
    Box(modifier.size(SCENE_SIZE_PX.dp).background(color))
  }

  private companion object {
    const val HALF_A_SPEC_SECONDS = RC_LINEAR_SPEC_SECONDS / 2
    const val SCENE_SIZE_PX = 20
    const val SECOND_ALTERNATIVE = 1
    /**
     * The document id [ShownComponent] reports as: any one id, as the scene shows one component.
     */
    const val SHOWN_COMPONENT_ID = 1
    val FIRST_COLOR = Color.Red
    val SECOND_COLOR = Color.Blue
    /** A linear fade's progress when the host clock has moved half its spec on. */
    const val HALF_WAY = HALF_A_SPEC_SECONDS / RC_LINEAR_SPEC_SECONDS

    /**
     * [bottom] faded out and [top] faded in by [progress], drawn source-over on a clear scene;
     * AnimatedContent draws the incoming one on top.
     */
    fun crossFadedOver(bottom: Color, top: Color, progress: Float): Color {
      val topAlpha = progress
      val bottomAlpha = (1 - progress) * (1 - topAlpha)
      val alpha = topAlpha + bottomAlpha
      fun channel(bottomChannel: Float, topChannel: Float) =
        (bottomChannel * bottomAlpha + topChannel * topAlpha) / alpha

      return Color(
        red = channel(bottomChannel = bottom.red, topChannel = top.red),
        green = channel(bottomChannel = bottom.green, topChannel = top.green),
        blue = channel(bottomChannel = bottom.blue, topChannel = top.blue),
        alpha = alpha,
      )
    }

    /**
     * Fails unless [actual] stores [expected] to within one step on every premultiplied channel.
     */
    fun assertSamePixel(expected: Color, actual: Color, message: String) {
      val expectedChannels = expected.premultipliedChannels()
      val actualChannels = actual.premultipliedChannels()

      assertTrue(
        actual =
          expectedChannels.zip(actualChannels).all { (expectedChannel, actualChannel) ->
            abs(expectedChannel - actualChannel) <= RC_PIXEL_CHANNEL_STEP
          },
        message = "$message: expected $expected, was $actual",
      )
    }

    /** Red, green and blue multiplied by alpha, then alpha: what an 8-bit pixel stores. */
    fun Color.premultipliedChannels(): List<Float> =
      listOf(red * alpha, green * alpha, blue * alpha, alpha)

    /** The colour at the middle of a rendered frame. */
    fun Image.center(): Color =
      toComposeImageBitmap().toPixelMap().let { it[it.width / 2, it.height / 2] }
  }
}
