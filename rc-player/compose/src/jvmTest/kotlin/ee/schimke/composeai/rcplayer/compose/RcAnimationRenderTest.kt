package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcLayoutAnimation
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.test.Test
import kotlin.test.assertTrue

class RcAnimationRenderTest {
  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun boundsAndSiblingPlacementApproachTheAndroidXTargetTogether() =
    runSkikoComposeUiTest(size = Size(60f, 20f), density = Density(1f)) {
      mainClock.autoAdvance = false
      val end = RcNoArg(RcOpcodes.CONTAINER_END)
      val animation =
        RcAnimationSpec(
          animationId = 1,
          motionDurationMillis = RcFloatWord.literal(300f),
          motionEasingType = 4,
          visibilityDurationMillis = RcFloatWord.literal(300f),
          visibilityEasingType = 4,
          enterAnimation = RcLayoutAnimation.FadeIn,
          exitAnimation = RcLayoutAnimation.FadeOut,
        )
      val operations = mutableListOf<ee.schimke.composeai.rcplayer.protocol.RcOperation>()
      operations += RcFloatConstant(20, RcFloatWord.literal(20f))
      operations += RcRootLayout(1)
      operations += RcLayoutContent(2)
      operations += RcRowLayout(3, 30, 1, 4, RcFloatWord.literal(0f))
      operations += RcLayoutContent(4)
      operations += RcCanvasLayout(5, 50)
      operations += RcWidthModifier(RcDimensionType.EXACT, RcFloatWord(0x7fc00014))
      operations += RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f))
      operations += animation
      operations += RcClickModifier
      operations += RcValueFloatChangeAction(20, RcFloatWord.literal(40f))
      operations += end
      operations += RcNoArg(RcOpcodes.CANVAS_OPERATIONS)
      operations += RcPaintData(listOf(4, 0xffff0000.toInt()))
      operations +=
        RcDraw4(
          RcOpcodes.DRAW_RECT,
          RcFloatWord.literal(0f),
          RcFloatWord.literal(0f),
          RcFloatWord.literal(60f),
          RcFloatWord.literal(20f),
        )
      operations += end
      operations += end
      operations += RcCanvasLayout(6, 60)
      operations += RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f))
      operations += RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f))
      operations += animation
      operations += RcNoArg(RcOpcodes.CANVAS_OPERATIONS)
      operations += RcPaintData(listOf(4, 0xff0000ff.toInt()))
      operations +=
        RcDraw4(
          RcOpcodes.DRAW_RECT,
          RcFloatWord.literal(0f),
          RcFloatWord.literal(0f),
          RcFloatWord.literal(20f),
          RcFloatWord.literal(20f),
        )
      operations += end
      operations += end
      repeat(4) { operations += end }
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0), legacyWidth = 60, legacyHeight = 20, modern = false),
          operations,
        )
      setContent { RcComposePlayer(document) }
      mainClock.advanceTimeByFrame()
      waitForIdle()

      onNode(hasClickAction()).performTouchInput { click() }
      mainClock.advanceTimeBy(150)
      waitForIdle()
      val halfway = onRoot().captureToImage().toPixelMap()
      assertTrue(halfway[25, 10].toArgb() == 0xffff0000.toInt())
      assertTrue(halfway[35, 10].toArgb() == 0xff0000ff.toInt())

      mainClock.advanceTimeBy(200)
      waitForIdle()
      val complete = onRoot().captureToImage().toPixelMap()
      assertTrue(complete[35, 10].toArgb() == 0xffff0000.toInt())
      assertTrue(complete[45, 10].toArgb() == 0xff0000ff.toInt())
    }

  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun fadeOutUsesTheAndroidXVisibilityDurationOnTheManualFrameClock() =
    runSkikoComposeUiTest(size = Size(20f, 20f), density = Density(1f)) {
      mainClock.autoAdvance = false
      val events = mutableListOf<RcPlayerEvent>()
      val end = RcNoArg(RcOpcodes.CONTAINER_END)
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0), legacyWidth = 20, legacyHeight = 20, modern = false),
          listOf(
            RcIntegerConstant(10, 1),
            RcTextData(100, "visibility"),
            RcRootLayout(1),
            RcLayoutContent(2),
            RcCanvasLayout(3, 30),
            RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
            RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
            RcAnimationSpec(
              animationId = 1,
              motionDurationMillis = RcFloatWord.literal(300f),
              motionEasingType = 4,
              visibilityDurationMillis = RcFloatWord.literal(300f),
              visibilityEasingType = 4,
              enterAnimation = RcLayoutAnimation.FadeIn,
              exitAnimation = RcLayoutAnimation.FadeOut,
            ),
            RcVisibilityModifier(10),
            RcClickModifier,
            RcValueIntegerChangeAction(10, 0),
            RcHostAction(77),
            RcHostNamedAction(100, RcHostNamedActionValue.IntegerValue(10)),
            end,
            RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
            RcPaintData(listOf(4, 0xffff0000.toInt())),
            RcDraw4(
              RcOpcodes.DRAW_RECT,
              RcFloatWord.literal(0f),
              RcFloatWord.literal(0f),
              RcFloatWord.literal(20f),
              RcFloatWord.literal(20f),
            ),
            end,
            end,
            end,
            end,
          ),
        )
      // Pinned like a real host: a bare player wraps its height, and collapses as the content
      // exits.
      setContent { RcComposePlayer(document, Modifier.fillMaxSize(), onEvent = events::add) }
      // The data operation is applied during the first frame; let its initial enter settle.
      mainClock.advanceTimeByFrame()
      waitForIdle()
      mainClock.advanceTimeBy(350)
      waitForIdle()
      val initialAlpha = onRoot().captureToImage().toPixelMap()[10, 10].alpha
      assertTrue(initialAlpha > .95f, "expected opaque initial frame, got $initialAlpha")

      onNode(hasClickAction()).performTouchInput { click() }
      assertTrue(RcPlayerEvent.HostAction(77) in events, "click action did not execute")
      assertTrue(
        RcPlayerEvent.HostNamedAction(
          "visibility",
          ee.schimke.composeai.rcplayer.runtime.RcHostActionValue.IntegerValue(0),
        ) in events,
        "visibility mutation was not retained: $events",
      )
      mainClock.advanceTimeBy(150)
      waitForIdle()
      val halfwayAlpha = onRoot().captureToImage().toPixelMap()[10, 10].alpha
      assertTrue(halfwayAlpha in .35f..65f, "expected half opacity, got $halfwayAlpha")

      mainClock.advanceTimeBy(200)
      mainClock.advanceTimeByFrame()
      waitForIdle()
      onNode(hasClickAction()).assertDoesNotExist()
      val finalColor = onRoot().captureToImage().toPixelMap()[10, 10]
      assertTrue(
        finalColor.green > .95f || finalColor.red < .05f,
        "expected the red component to be gone, got $finalColor",
      )
    }

  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun anInvisibleComponentThatTurnsGoneExitsUnpainted() =
    runSkikoComposeUiTest(size = Size(20f, 20f), density = Density(1f)) {
      mainClock.autoAdvance = false
      setContent {
        RcComposePlayer(
          visibilityDocument(
            initialVisibility = 2,
            enter = RcLayoutAnimation.FadeIn,
            exit = RcLayoutAnimation.SlideLeft,
            redWidth = 20f,
            clickOnParent = true,
          ),
          Modifier.fillMaxSize(),
        )
      }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      mainClock.advanceTimeBy(350)
      waitForIdle()
      assertTrue(onRoot().captureToImage().toPixelMap()[10, 10].red < .05f, "starts invisible")

      onNode(hasClickAction()).performTouchInput { click() }
      for (step in 1..6) {
        mainClock.advanceTimeBy(50)
        waitForIdle()
        val pixels = onRoot().captureToImage().toPixelMap()
        for (x in listOf(2, 10, 18)) {
          assertTrue(pixels[x, 10].red < .05f, "painted ${step * 50}ms into its exit")
        }
      }
    }

  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun aRotateEnterDoesNotTurnBackDuringTheExit() =
    runSkikoComposeUiTest(size = Size(20f, 20f), density = Density(1f)) {
      mainClock.autoAdvance = false
      // Red on the left half only, so a turn shows up as red on the right.
      setContent {
        RcComposePlayer(
          visibilityDocument(
            initialVisibility = 1,
            enter = RcLayoutAnimation.Rotate,
            exit = RcLayoutAnimation.FadeOut,
            redWidth = 10f,
          ),
          Modifier.fillMaxSize(),
        )
      }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      mainClock.advanceTimeBy(350)
      waitForIdle()

      onNode(hasClickAction()).performTouchInput { click() }
      for (step in 1..2) {
        mainClock.advanceTimeBy(50)
        waitForIdle()
        val pixels = onRoot().captureToImage().toPixelMap()
        val at = "${step * 50}ms into the exit"
        assertTrue(pixels[5, 10].alpha > .1f, "the left half is still fading out $at")
        for (y in 0 until 20) {
          val right = pixels[15, y]
          assertTrue(
            right.alpha < .1f || right.red < .05f,
            "turned into the right half at y=$y, $at",
          )
        }
      }
    }

  private fun visibilityDocument(
    initialVisibility: Int,
    enter: RcLayoutAnimation,
    exit: RcLayoutAnimation,
    redWidth: Float,
    clickOnParent: Boolean = false,
  ): RcDocument {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val hide = listOf(RcClickModifier, RcValueIntegerChangeAction(10, 0), end)
    // An INVISIBLE component takes no press, so a test that hides one from there taps its parent.
    val parent =
      if (clickOnParent) {
        listOf(
          RcBoxLayout(5, -1, 1, 4),
          RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
          RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
        ) + hide + RcLayoutContent(6)
      } else emptyList()
    return RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = 20, legacyHeight = 20, modern = false),
      listOf(
        RcIntegerConstant(10, initialVisibility),
        RcRootLayout(1),
        RcLayoutContent(2),
      ) +
        parent +
        listOf(
          RcCanvasLayout(3, 30),
          RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
          RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
          RcAnimationSpec(
            animationId = 1,
            motionDurationMillis = RcFloatWord.literal(300f),
            motionEasingType = 4,
            visibilityDurationMillis = RcFloatWord.literal(300f),
            visibilityEasingType = 4,
            enterAnimation = enter,
            exitAnimation = exit,
          ),
          RcVisibilityModifier(10),
        ) +
        (if (clickOnParent) emptyList() else hide) +
        listOf(
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          RcPaintData(listOf(4, 0xffff0000.toInt())),
          RcDraw4(
            RcOpcodes.DRAW_RECT,
            RcFloatWord.literal(0f),
            RcFloatWord.literal(0f),
            RcFloatWord.literal(redWidth),
            RcFloatWord.literal(20f),
          ),
          end,
          end,
        ) +
        (if (clickOnParent) listOf(end, end) else emptyList()) +
        listOf(end, end),
    )
  }
}
