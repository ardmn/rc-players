@file:OptIn(ExperimentalTestApi::class)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.PixelMap
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcMarqueeModifier
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.test.assertEquals

/**
 * A 40 px marquee row over a red then a blue 40 px canvas, as AndroidX's Compose player draws it
 * with `basicMarquee` (remote-player-compose `embedded/modifier/MarqueeModifier.kt:43-52` passes
 * the signed velocity): [SPEED] dp/s moves the content 30 px in [SWEEP_MILLIS].
 */
val RcMarqueeVelocityRenderTest by testSuite {
  test("a negative velocity runs the content backwards") {
    runSkikoComposeUiTest(size = Size(WINDOW_WIDTH, SIDE), density = Density(1f)) {
      showMarquee(velocity = -SPEED)

      val swept = pixelsAfterSweep()

      // basicMarquee's reverse window (BasicMarquee.kt:337-340) starts on the second copy and
      // slides left, so the first copy's blue tail enters at the left edge.
      assertEquals(BLUE, swept[LEFT_PROBE_X, PROBE_Y].toArgb(), "blue tail at the left edge")
      assertEquals(RED, swept[RIGHT_PROBE_X, PROBE_Y].toArgb(), "second copy's red on the right")
    }
  }

  test("a positive velocity runs the content forwards") {
    runSkikoComposeUiTest(size = Size(WINDOW_WIDTH, SIDE), density = Density(1f)) {
      showMarquee(velocity = SPEED)

      val swept = pixelsAfterSweep()

      assertEquals(RED, swept[LEFT_PROBE_X, PROBE_Y].toArgb(), "red still at the left edge")
      assertEquals(BLUE, swept[RIGHT_PROBE_X, PROBE_Y].toArgb(), "blue entering on the right")
    }
  }

  testSuite("a velocity that cannot sweep holds the content still") {
    val velocities = listOf(Float.NaN, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY, 0f)

    for (velocity in velocities) {
      test("$velocity") {
        runSkikoComposeUiTest(size = Size(WINDOW_WIDTH, SIDE), density = Density(1f)) {
          showMarquee(velocity = velocity)

          val swept = pixelsAfterSweep()

          assertEquals(RED, swept[LEFT_PROBE_X, PROBE_Y].toArgb(), "velocity $velocity")
          assertEquals(RED, swept[RIGHT_PROBE_X, PROBE_Y].toArgb(), "velocity $velocity")
        }
      }
    }
  }
}

/** The marquee row and each canvas: a 40 px square. */
private const val SIDE = 40f

/** Twice the row, so the probes sit inside the window. */
private const val WINDOW_WIDTH = 80f

@OptIn(ExperimentalTestApi::class) private const val SPEED = 40f

/** `MarqueeModifierOperation`'s -1 iterations: repeat forever. */
private const val REPEAT_FOREVER = -1

/** 750 ms at [SPEED] dp/s and density 1. */
private const val SWEEP_MILLIS = 750L

/**
 * Either side of the 30 px swept: forwards shows red at the left probe and blue at the right one,
 * backwards the reverse, and still red at both.
 */
private const val LEFT_PROBE_X = 5

@OptIn(ExperimentalTestApi::class) private const val RIGHT_PROBE_X = 35

@OptIn(ExperimentalTestApi::class) private const val PROBE_Y = 20

@OptIn(ExperimentalTestApi::class) private const val RED = 0xffff0000.toInt()

@OptIn(ExperimentalTestApi::class) private const val BLUE = 0xff0000ff.toInt()

/** `PaintBundle.COLOR`: the paint field a canvas fills with. */
private const val PAINT_COLOR = 4

/** AndroidX `RowLayout.START` and `RowLayout.TOP`. */
private const val ROW_START = 1

@OptIn(ExperimentalTestApi::class) private const val ROW_TOP = 4

/** The root, its content, the row and the row's content are still open after the canvases. */
private const val OPEN_CONTAINERS = 4

/** A canvas's animation id: its component id times this, so the two never collide. */
private const val ANIMATION_ID_SCALE = 10

@OptIn(ExperimentalTestApi::class) private const val ROOT_ID = 1

@OptIn(ExperimentalTestApi::class) private const val ROOT_CONTENT_ID = 2

@OptIn(ExperimentalTestApi::class) private const val ROW_ID = 3

@OptIn(ExperimentalTestApi::class) private const val ROW_ANIMATION_ID = 30

@OptIn(ExperimentalTestApi::class) private const val ROW_CONTENT_ID = 4

@OptIn(ExperimentalTestApi::class) private const val RED_CANVAS_ID = 5

@OptIn(ExperimentalTestApi::class) private const val BLUE_CANVAS_ID = 6

private fun SkikoComposeUiTest.showMarquee(velocity: Float) {
  mainClock.autoAdvance = false
  setContent { RcComposePlayer(marqueeOverRedThenBlue(velocity), Modifier.fillMaxSize()) }
  mainClock.advanceTimeByFrame()
}

private fun SkikoComposeUiTest.pixelsAfterSweep(): PixelMap {
  mainClock.advanceTimeBy(SWEEP_MILLIS)
  return onRoot().captureToImage().toPixelMap()
}

private fun marqueeOverRedThenBlue(velocity: Float) =
  RcDocument(
    RcHeader(
      RcVersion(1, 0, 0),
      legacyWidth = WINDOW_WIDTH.toInt(),
      legacyHeight = SIDE.toInt(),
      modern = false,
    ),
    listOf(
      RcRootLayout(ROOT_ID),
      RcLayoutContent(ROOT_CONTENT_ID),
      RcRowLayout(
        componentId = ROW_ID,
        animationId = ROW_ANIMATION_ID,
        horizontalPositioning = ROW_START,
        verticalPositioning = ROW_TOP,
        spacedBy = RcFloatWord.literal(0f),
      ),
      exactWidth(SIDE),
      exactHeight(SIDE),
      RcMarqueeModifier(
        iterations = REPEAT_FOREVER,
        animationMode = 0,
        repeatDelayMillis = RcFloatWord.literal(0f),
        initialDelayMillis = RcFloatWord.literal(0f),
        spacing = RcFloatWord.literal(0f),
        velocity = RcFloatWord.literal(velocity),
      ),
      RcLayoutContent(ROW_CONTENT_ID),
    ) +
      filledSquare(RED_CANVAS_ID, RED) +
      filledSquare(BLUE_CANVAS_ID, BLUE) +
      List(OPEN_CONTAINERS) { RcNoArg(RcOpcodes.CONTAINER_END) },
  )

private fun filledSquare(componentId: Int, color: Int): List<RcOperation> =
  listOf(
    RcCanvasLayout(componentId = componentId, animationId = componentId * ANIMATION_ID_SCALE),
    exactWidth(SIDE),
    exactHeight(SIDE),
    RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
    RcPaintData(listOf(PAINT_COLOR, color)),
    RcDraw4(
      RcOpcodes.DRAW_RECT,
      RcFloatWord.literal(0f),
      RcFloatWord.literal(0f),
      RcFloatWord.literal(SIDE),
      RcFloatWord.literal(SIDE),
    ),
    RcNoArg(RcOpcodes.CONTAINER_END),
    RcNoArg(RcOpcodes.CONTAINER_END),
  )

private fun exactWidth(value: Float) =
  RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(value))

private fun exactHeight(value: Float) =
  RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(value))
