package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.Alignment
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PixelMap
import androidx.compose.ui.graphics.toComposeImageBitmap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.milliseconds
import kotlinx.coroutines.Dispatchers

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
    Scene(hostClock = RcAnimationClock { FROZEN_CLOCK_SECONDS }, context = AnimationsOff) {
        Alternatives(sharesElements = true)
      }
      .use { scene ->
        scene.renderFrame()
        target = SECOND_ALTERNATIVE

        val switched = scene.renderFramesFor(FRAME_MILLIS * 2)

        assertEquals(SECOND_COLOR, switched.center(), "the second alternative shows")
      }

  /** The cross-fade holds at its start, follows the clock half way, and ends when it passes. */
  private fun frozenHostClockHoldsASwitch(
    sharesElements: Boolean,
    context: CoroutineContext = EmptyCoroutineContext,
  ) {
    var clockSeconds by mutableFloatStateOf(FROZEN_CLOCK_SECONDS)
    Scene(hostClock = RcAnimationClock { clockSeconds }, context = context) {
        Alternatives(sharesElements)
      }
      .use { scene ->
        scene.renderFrame()
        target = SECOND_ALTERNATIVE

        val held = scene.renderFramesFor(HELD_FOR_MILLIS)
        val heldWhileStill = scene.activity.isHeld
        clockSeconds += HALF_A_SPEC_SECONDS
        val halfway = scene.renderFramesFor(FRAME_MILLIS * 2)
        clockSeconds += SPEC_SECONDS
        val done = scene.renderFramesFor(FRAME_MILLIS * 2)

        assertEquals(FIRST_COLOR, held.center(), "the first alternative still shows")
        assertTrue(heldWhileStill, "the switch is not reported held")
        assertTrue(halfway.center().blue in CROSS_FADED, "half way: ${halfway.center()}")
        assertTrue(halfway.center().red in CROSS_FADED, "half way: ${halfway.center()}")
        assertEquals(SECOND_COLOR, done.center(), "the second alternative shows")
        assertTrue(scene.activity.isIdle, "the switch still runs")
      }
  }

  /**
   * A component shown again half way through its exit enters from nothing on a new start, as
   * AndroidX `AnimateMeasure.updateTarget` restarts a changed visibility from its former target: on
   * a still clock it stays at the start of that enter.
   */
  @Test
  fun aComponentShownAgainMidExitOnAHostClockEntersFromNothing() {
    var clockSeconds by mutableFloatStateOf(FROZEN_CLOCK_SECONDS)
    Scene(hostClock = RcAnimationClock { clockSeconds }) { ShownComponent() }
      .use { scene ->
        scene.renderFrame()
        visibility = GONE
        scene.renderFramesFor(FRAME_MILLIS * 2)
        clockSeconds += HALF_A_SPEC_SECONDS
        val halfway = scene.renderFramesFor(FRAME_MILLIS * 2)

        visibility = VISIBLE
        val restarted = scene.renderFramesFor(FRAME_MILLIS * 2)
        val held = scene.renderFramesFor(HELD_FOR_MILLIS)

        assertTrue(halfway.center().alpha in HALF_FADED, "half faded: ${halfway.center()}")
        assertEquals(0f, restarted.center().alpha, "the enter starts from nothing")
        assertEquals(0f, held.center().alpha, "the enter holds at its start")
        assertEquals(1, contentStatesCreated, "the content was composed again")
      }
  }

  @Test
  fun aHostClockAddedAndRemovedKeepsTheStateInsideAShownComponent() =
    Scene(hostClock = null) { ShownComponent() }
      .use { scene ->
        scene.renderFrame()

        scene.hostClock = RcAnimationClock { FROZEN_CLOCK_SECONDS }
        scene.renderFramesFor(FRAME_MILLIS * 2)
        scene.hostClock = null
        scene.renderFramesFor(FRAME_MILLIS * 2)

        assertEquals(1, contentStatesCreated)
      }

  @Test
  fun aHostClockAddedMidExitKeepsTheStateInsideTheExitingComponent() =
    Scene(hostClock = null) { ShownComponent() }
      .use { scene ->
        scene.renderFrame()
        visibility = GONE
        scene.renderFramesFor(FRAME_MILLIS)

        scene.hostClock = RcAnimationClock { FROZEN_CLOCK_SECONDS }
        val held = scene.renderFramesFor(HELD_FOR_MILLIS)

        assertEquals(1, contentStatesCreated)
        assertTrue(held.center().alpha > 0f, "the exit holds: ${held.center()}")
      }

  /** The first frame on a host clock that arrives mid-exit shows the exit where it was. */
  @Test
  fun aHostClockAddedMidExitShowsNoFrameOfTheExitsStart() =
    Scene(hostClock = null) { ShownComponent() }
      .use { scene ->
        scene.renderFrame()
        visibility = GONE
        val exiting = scene.renderFramesFor(FRAME_MILLIS * 2)

        scene.hostClock = RcAnimationClock { FROZEN_CLOCK_SECONDS }
        val firstOnTheHostClock = scene.renderFrame()

        assertTrue(
          firstOnTheHostClock.center().alpha <= exiting.center().alpha,
          "back towards the start: ${exiting.center()} -> ${firstOnTheHostClock.center()}",
        )
      }

  /** A host clock added as an enter ends on frames carries it past its end: it lands shown. */
  @Test
  fun aHostClockAddedAtTheEndOfAnEnterLandsItShown() =
    Scene(hostClock = null) { ShownComponent() }
      .use { scene ->
        visibility = GONE
        scene.renderFrame()
        visibility = VISIBLE
        scene.renderFramesFor(SPEC_MILLIS)

        scene.hostClock = RcAnimationClock { FROZEN_CLOCK_SECONDS }
        val landed = scene.renderFramesFor(FRAME_MILLIS * 3)

        assertEquals(FIRST_COLOR, landed.center(), "shown")
        assertTrue(scene.activity.isIdle, "the enter still runs")
      }

  @Test
  fun aHostClockAddedAndRemovedKeepsTheStateInsideAnAlternative() =
    Scene(hostClock = null) { Alternatives(sharesElements = true) }
      .use { scene ->
        scene.renderFrame()

        scene.hostClock = RcAnimationClock { FROZEN_CLOCK_SECONDS }
        scene.renderFramesFor(FRAME_MILLIS * 2)
        scene.hostClock = null
        scene.renderFramesFor(FRAME_MILLIS * 2)

        assertEquals(1, contentStatesCreated)
      }

  /** AndroidX lays a newly shown component out in the frame that shows it (conformance golds). */
  @Test
  fun aComponentShownOnAFrozenHostClockComposesInTheFrameThatShowsIt() =
    Scene(hostClock = RcAnimationClock { FROZEN_CLOCK_SECONDS }) { ShownComponent() }
      .use { scene ->
        visibility = GONE
        scene.renderFrame()

        visibility = VISIBLE
        scene.renderFrame()

        assertEquals(1, contentStatesCreated, "the shown component is not composed yet")
      }

  @Test
  fun anAlternativeSwitchedToOnAFrozenHostClockComposesInTheFrameThatSwitches() =
    Scene(hostClock = RcAnimationClock { FROZEN_CLOCK_SECONDS }) {
        Alternatives(sharesElements = false)
      }
      .use { scene ->
        scene.renderFrame()

        target = SECOND_ALTERNATIVE
        scene.renderFrame()

        assertEquals(2, contentStatesCreated, "the second alternative is not composed yet")
      }

  /** A host clock gone back before a switch's start shows its start, as the bounds do. */
  @Test
  fun aHostClockGoneBackBeforeASwitchStartedShowsItsStart() {
    var clockSeconds by mutableFloatStateOf(FROZEN_CLOCK_SECONDS)
    Scene(hostClock = RcAnimationClock { clockSeconds }) { Alternatives(sharesElements = false) }
      .use { scene ->
        scene.renderFrame()
        target = SECOND_ALTERNATIVE
        scene.renderFramesFor(FRAME_MILLIS * 2)

        clockSeconds -= SPEC_SECONDS
        val wentBack = scene.renderFramesFor(FRAME_MILLIS * 2)

        assertEquals(FIRST_COLOR, wentBack.center(), "the switch is not at its start")
        assertTrue(scene.activity.isHeld, "a clock that stopped before the start holds the switch")
      }
  }

  /** The state the scene's content reads; [contentStatesCreated] counts its `remember`s run. */
  private var target by mutableIntStateOf(0)
  private var visibility by mutableIntStateOf(VISIBLE)
  private var contentStatesCreated = 0

  /** A `StateLayout`'s two alternatives, each a square filling the scene. */
  @Composable
  private fun Alternatives(sharesElements: Boolean) {
    RcAnimatedAlternatives(
      target = target,
      spec = LinearSpec,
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
      spec = LinearSpec,
      componentId = 1,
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

  /** [content] under [hostClock], on frames [FRAME_MILLIS] apart. */
  private class Scene(
    hostClock: RcAnimationClock?,
    context: CoroutineContext = EmptyCoroutineContext,
    content: @Composable () -> Unit,
  ) : AutoCloseable {
    var hostClock by mutableStateOf(hostClock)
    val activity = RcLayoutAnimationActivity()
    private var frameMillis = 0L

    private val scene =
      ImageComposeScene(
        width = SCENE_SIZE_PX,
        height = SCENE_SIZE_PX,
        density = Density(1f),
        coroutineContext = Dispatchers.Unconfined + context,
      ) {
        CompositionLocalProvider(
          LocalRcLayoutAnimationActivity provides activity,
          LocalRcAnimationClock provides this@Scene.hostClock,
          content = content,
        )
      }

    fun renderFrame(): PixelMap {
      Snapshot.sendApplyNotifications()
      val image = scene.render(frameMillis.milliseconds.inWholeNanoseconds)
      frameMillis += FRAME_MILLIS
      return image.toComposeImageBitmap().toPixelMap()
    }

    /** Renders [millis] of frames; returns the last. */
    fun renderFramesFor(millis: Long): PixelMap =
      (1..(millis / FRAME_MILLIS).toInt()).map { renderFrame() }.last()

    override fun close() = scene.close()
  }

  private companion object {
    const val FRAME_MILLIS = 100L
    const val SPEC_MILLIS = 300L
    const val SPEC_SECONDS = SPEC_MILLIS.toFloat() / MILLIS_PER_SECOND
    const val HALF_A_SPEC_SECONDS = SPEC_SECONDS / 2
    /** Long past the spec on frames: what a still clock must hold for. */
    const val HELD_FOR_MILLIS = 1_000L
    const val FROZEN_CLOCK_SECONDS = 2.5f
    const val SCENE_SIZE_PX = 20
    const val SECOND_ALTERNATIVE = 1
    /** AndroidX visibility values. */
    const val GONE = 0
    const val VISIBLE = 1
    val FIRST_COLOR = Color.Red
    val SECOND_COLOR = Color.Blue
    /** A channel of two squares cross-fading half way, whichever is drawn on top. */
    val CROSS_FADED = .2f..0.8f
    /** Alpha half way through a linear fade. */
    val HALF_FADED = .3f..0.7f

    val LinearSpec: RcAnimationSpec =
      DefaultRcAnimationSpec.copy(
        motionDurationMillis = RcFloatWord.literal(SPEC_MILLIS.toFloat()),
        motionEasingType = RcAndroidxEasing.CUBIC_LINEAR,
        visibilityDurationMillis = RcFloatWord.literal(SPEC_MILLIS.toFloat()),
        visibilityEasingType = RcAndroidxEasing.CUBIC_LINEAR,
      )

    val AnimationsOff =
      object : MotionDurationScale {
        override val scaleFactor = 0f
      }

    fun PixelMap.center(): Color = this[width / 2, height / 2]
  }
}
