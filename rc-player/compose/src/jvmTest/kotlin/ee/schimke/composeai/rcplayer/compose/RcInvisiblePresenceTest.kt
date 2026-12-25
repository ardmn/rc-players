@file:OptIn(ExperimentalTestApi::class)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.PixelMap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSequence
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcLayoutAnimation
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * INVISIBLE as AndroidX plays it: a component that is not visible takes no press, which goes on to
 * the component below; it changes to and from VISIBLE in place, fading over its spec while keeping
 * its space; and it changes to and from GONE silently, as there is nothing shown to animate.
 */
val RcInvisiblePresenceTest by testSuite {
  testSuite("a press on an invisible component goes to the component below") {
    for (nested in listOf(false, true)) for (visibility in listOf(VISIBLE, INVISIBLE)) {
      test("nested=$nested, visibility $visibility") {
        runSkikoComposeUiTest(size = Size(STACK, STACK), density = Density(1f)) {
          val events = mutableListOf<RcPlayerEvent>()
          setContent { RcComposePlayer(stackDocument(visibility, nested), onEvent = events::add) }
          waitForIdle()
          onRoot().performTouchInput {
            down(Offset(STACK / 2, STACK / 2))
            up()
          }
          mainClock.advanceTimeBy(1_000)
          val top = if (nested) NESTED_ACTION else TOP_ACTION
          assertEquals(
            listOf<RcPlayerEvent>(
              RcPlayerEvent.HostAction(if (visibility == VISIBLE) top else BOTTOM_ACTION),
            ),
            events,
            "nested=$nested visibility=$visibility",
          )
        }
      }
    }
  }

  test("visible to invisible fades in place and keeps the space") {
    runSkikoComposeUiTest(size = Size(ROW_WIDTH, ROW_HEIGHT), density = Density(1f)) {
      setContent { RcComposePlayer(rowDocument()) }
      waitForIdle()
      mainClock.autoAdvance = false
      assertEquals(1f, frame().alphaAt(COMPONENT_X), "shown before the change")
      press(TO_INVISIBLE_X)
      mainClock.advanceTimeBy(FADE_MILLIS / 2)
      val mid = frame()
      val alpha = mid.alphaAt(COMPONENT_X)
      assertTrue(alpha in 0.2f..0.8f, "half way through the fade, alpha $alpha")
      assertTrue(mid.isBlue(SIBLING_X), "the sibling stays where it was")
      mainClock.advanceTimeBy(FADE_MILLIS * 2)
      val done = frame()
      assertEquals(0f, done.alphaAt(COMPONENT_X), "faded out")
      assertTrue(done.isBlue(SIBLING_X), "the component keeps its space")
      // And back: VISIBLE fades in, in the same place.
      press(TO_VISIBLE_X)
      mainClock.advanceTimeBy(FADE_MILLIS / 2)
      val back = frame().alphaAt(COMPONENT_X)
      assertTrue(back in 0.2f..0.8f, "half way through the fade in, alpha $back")
      mainClock.advanceTimeBy(FADE_MILLIS * 2)
      assertEquals(1f, frame().alphaAt(COMPONENT_X), "faded in")
    }
  }

  test("a fade out turned back mid way reverses from where it was") {
    runSkikoComposeUiTest(size = Size(ROW_WIDTH, ROW_HEIGHT), density = Density(1f)) {
      setContent { RcComposePlayer(rowDocument()) }
      waitForIdle()
      mainClock.autoAdvance = false
      press(TO_INVISIBLE_X)
      mainClock.advanceTimeBy(FADE_MILLIS / 2)
      val mid = frame().alphaAt(COMPONENT_X)
      assertTrue(mid in 0.2f..0.8f, "half way through the fade out, alpha $mid")
      // Back to VISIBLE before the fade out has finished: the fade turns round where it is, as
      // AndroidX's presence track restarts from the presented alpha, rather than snapping.
      // Compose's
      // Transition makes the interrupted target its current state, so the presence never reads
      // as settled while it turns round.
      press(TO_VISIBLE_X)
      mainClock.advanceTimeByFrame()
      val turned = frame().alphaAt(COMPONENT_X)
      assertTrue(turned in mid - 0.15f..mid + 0.15f, "turned round at $mid, alpha $turned")
      mainClock.advanceTimeBy(FADE_MILLIS / 4)
      val rising = frame().alphaAt(COMPONENT_X)
      assertTrue(rising > turned && rising < 1f, "fading back in from $turned, alpha $rising")
      mainClock.advanceTimeBy(FADE_MILLIS * 2)
      assertEquals(1f, frame().alphaAt(COMPONENT_X), "faded back in")
    }
  }

  test("a fade in turned back mid way reverses from where it was") {
    runSkikoComposeUiTest(size = Size(ROW_WIDTH, ROW_HEIGHT), density = Density(1f)) {
      setContent { RcComposePlayer(rowDocument()) }
      waitForIdle()
      mainClock.autoAdvance = false
      press(TO_INVISIBLE_X)
      mainClock.advanceTimeBy(FADE_MILLIS * 2)
      assertEquals(0f, frame().alphaAt(COMPONENT_X), "faded out")
      press(TO_VISIBLE_X)
      mainClock.advanceTimeBy(FADE_MILLIS / 2)
      val mid = frame().alphaAt(COMPONENT_X)
      assertTrue(mid in 0.2f..0.8f, "half way through the fade in, alpha $mid")
      // Back to INVISIBLE before the fade in has finished: it fades out from where it was.
      press(TO_INVISIBLE_X)
      mainClock.advanceTimeByFrame()
      val turned = frame().alphaAt(COMPONENT_X)
      assertTrue(turned in mid - 0.15f..mid + 0.15f, "turned round at $mid, alpha $turned")
      mainClock.advanceTimeBy(FADE_MILLIS / 4)
      val falling = frame().alphaAt(COMPONENT_X)
      assertTrue(falling < turned && falling > 0f, "fading back out from $turned, alpha $falling")
      mainClock.advanceTimeBy(FADE_MILLIS * 2)
      assertEquals(0f, frame().alphaAt(COMPONENT_X), "faded back out")
    }
  }

  test("invisible to gone lets the space go at once") {
    runSkikoComposeUiTest(size = Size(ROW_WIDTH, ROW_HEIGHT), density = Density(1f)) {
      setContent { RcComposePlayer(rowDocument(initial = INVISIBLE, holdExit = true)) }
      waitForIdle()
      mainClock.autoAdvance = false
      assertTrue(frame().isBlue(SIBLING_X), "the sibling after the invisible component's space")
      press(TO_GONE_X)
      mainClock.advanceTimeByFrame()
      mainClock.advanceTimeByFrame()
      val frame = frame()
      // No exit plays for what was not shown: the space is gone on the next frame, though the exit
      // the spec names would hold it until it had played.
      assertTrue(frame.isBlue(COMPONENT_X), "the sibling has moved into the space at once")
    }
  }
}

@OptIn(ExperimentalTestApi::class) private const val GONE = 0

@OptIn(ExperimentalTestApi::class) private const val VISIBLE = 1

@OptIn(ExperimentalTestApi::class) private const val INVISIBLE = 2

@OptIn(ExperimentalTestApi::class) private const val VISIBILITY = 50

@OptIn(ExperimentalTestApi::class) private const val BOTTOM_ACTION = 1

@OptIn(ExperimentalTestApi::class) private const val TOP_ACTION = 2

@OptIn(ExperimentalTestApi::class) private const val NESTED_ACTION = 3

@OptIn(ExperimentalTestApi::class) private const val STACK = 100f

@OptIn(ExperimentalTestApi::class) private const val FADE_MILLIS = 400L

@OptIn(ExperimentalTestApi::class) private const val BUTTON = 10f

@OptIn(ExperimentalTestApi::class) private const val TO_INVISIBLE_X = 5f

@OptIn(ExperimentalTestApi::class) private const val TO_VISIBLE_X = 15f

@OptIn(ExperimentalTestApi::class) private const val TO_GONE_X = 25f

@OptIn(ExperimentalTestApi::class) private const val COMPONENT_X = 45f

@OptIn(ExperimentalTestApi::class) private const val SIBLING_X = 75f

@OptIn(ExperimentalTestApi::class) private const val ROW_WIDTH = 120f

@OptIn(ExperimentalTestApi::class) private const val ROW_HEIGHT = 20f

@OptIn(ExperimentalTestApi::class) private val END = RcNoArg(RcOpcodes.CONTAINER_END)

private fun size(width: Float, height: Float): List<RcOperation> =
  listOf(
    RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(width)),
    RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(height)),
  )

private fun background(red: Float, green: Float, blue: Float) =
  RcBackgroundModifier(
    flags = 0,
    colorId = 0,
    reserved1 = 0,
    reserved2 = 0,
    red = RcFloatWord.literal(red),
    green = RcFloatWord.literal(green),
    blue = RcFloatWord.literal(blue),
    alpha = RcFloatWord.literal(1f),
    shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
  )

private fun click(vararg actions: RcOperation): List<RcOperation> =
  listOf(RcClickModifier) + actions + END

/** A box: its modifiers, then its content (children), each closed. */
private fun box(id: Int, modifiers: List<RcOperation>, children: List<RcOperation> = emptyList()) =
  listOf(RcBoxLayout(id, -1, 1, 4)) + modifiers + RcLayoutContent(id + 1) + children + END + END

/**
 * Two 100px boxes stacked in a box: the lower one sends [BOTTOM_ACTION]; the upper one, of
 * [visibility], sends [TOP_ACTION] itself or, when [nested], holds a child that sends
 * [NESTED_ACTION].
 */
private fun stackDocument(visibility: Int, nested: Boolean): RcDocument {
  val bottom = box(10, size(STACK, STACK) + click(RcHostAction(BOTTOM_ACTION)))
  val top =
    if (nested) {
      box(
        20,
        size(STACK, STACK) + RcVisibilityModifier(VISIBILITY),
        box(30, size(STACK, STACK) + click(RcHostAction(NESTED_ACTION))),
      )
    } else {
      box(
        20,
        size(STACK, STACK) + RcVisibilityModifier(VISIBILITY) + click(RcHostAction(TOP_ACTION)),
      )
    }
  return RcDocument(
    RcHeader(
      RcVersion(1, 0, 0),
      legacyWidth = STACK.toInt(),
      legacyHeight = STACK.toInt(),
      modern = false,
    ),
    listOf(RcIntegerConstant(VISIBILITY, visibility), RcRootLayout(1)) +
      box(2, size(STACK, STACK), bottom + top) +
      END,
  )
}

/**
 * A row: three 10px buttons setting the component's visibility to INVISIBLE, VISIBLE and GONE; the
 * 30px red component, fading over [FADE_MILLIS] (its exit holding its space until played, with
 * [holdExit]); and a 20px blue sibling that does not animate, so where it is drawn is where the row
 * lays it out.
 */
private fun rowDocument(initial: Int = VISIBLE, holdExit: Boolean = false): RcDocument {
  fun button(id: Int, to: Int) =
    box(id, size(BUTTON, ROW_HEIGHT) + click(RcValueIntegerChangeAction(VISIBILITY, to)))
  val fade =
    RcAnimationSpec(
      animationId = -1,
      motionDurationMillis = RcFloatWord.literal(FADE_MILLIS.toFloat()),
      motionEasingType = LINEAR,
      visibilityDurationMillis = RcFloatWord.literal(FADE_MILLIS.toFloat()),
      visibilityEasingType = LINEAR,
      enterAnimation = RcLayoutAnimation.FadeIn,
      exitAnimation =
        if (holdExit) RcLayoutAnimation.FadeOut.sequenced(RcAnimationSequence.Before)
        else RcLayoutAnimation.FadeOut,
    )
  val still =
    RcAnimationSpec(
      animationId = -1,
      motionDurationMillis = RcFloatWord.literal(0f),
      motionEasingType = LINEAR,
      visibilityDurationMillis = RcFloatWord.literal(0f),
      visibilityEasingType = LINEAR,
      enterAnimation = RcLayoutAnimation.FadeIn,
      exitAnimation = RcLayoutAnimation.FadeOut,
    )
  val children =
    button(10, INVISIBLE) +
      button(20, VISIBLE) +
      button(30, GONE) +
      box(
        40,
        listOf(fade) +
          size(30f, ROW_HEIGHT) +
          background(1f, 0f, 0f) +
          RcVisibilityModifier(VISIBILITY),
      ) +
      box(50, listOf(still) + size(20f, ROW_HEIGHT) + background(0f, 0f, 1f))
  return RcDocument(
    RcHeader(
      RcVersion(1, 0, 0),
      legacyWidth = ROW_WIDTH.toInt(),
      legacyHeight = ROW_HEIGHT.toInt(),
      modern = false,
    ),
    listOf(RcIntegerConstant(VISIBILITY, initial), RcRootLayout(1), RcLayoutContent(2)) +
      listOf(RcRowLayout(3, -1, 1, 4, RcFloatWord.literal(0f)), RcLayoutContent(4)) +
      children +
      END +
      END +
      END +
      END,
  )
}

/** `Easing.CUBIC_LINEAR`. */
private const val LINEAR = 4

private fun SkikoComposeUiTest.press(x: Float) {
  onRoot().performTouchInput {
    down(Offset(x, ROW_HEIGHT / 2))
    up()
  }
  mainClock.advanceTimeByFrame()
}

private fun SkikoComposeUiTest.frame(): PixelMap = onRoot().captureToImage().toPixelMap()

private fun PixelMap.alphaAt(x: Float): Float = this[x.toInt(), (ROW_HEIGHT / 2).toInt()].alpha

private fun PixelMap.isBlue(x: Float): Boolean =
  this[x.toInt(), (ROW_HEIGHT / 2).toInt()].let {
    it.alpha > .9f && it.blue > .9f && it.red < .1f
  }
