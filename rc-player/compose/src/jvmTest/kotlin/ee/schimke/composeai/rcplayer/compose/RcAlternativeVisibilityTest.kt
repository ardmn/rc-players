package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSequence
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcFitBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderProperty
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcLayoutAnimation
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.jetbrains.skia.Bitmap

/**
 * How a component that is leaving reports and draws, and how a `FitBox` hands over between its
 * alternatives, as AndroidX's `ComponentAnimation` and `FitBoxLayout` do.
 */
class RcAlternativeVisibilityTest {
  private val end = RcNoArg(RcOpcodes.CONTAINER_END)

  /**
   * AndroidX keeps a component VISIBLE, where it was, while it plays its exit, and reports it GONE
   * only once the exit has played. The tree used to report it GONE from the frame it was hidden,
   * while it was still being drawn fading out.
   */
  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun aComponentPlayingItsExitIsReportedVisibleUntilItHasPlayed() =
    runSkikoComposeUiTest(size = Size(20f, 20f), density = Density(1f)) {
      mainClock.autoAdvance = false
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0), legacyWidth = 20, legacyHeight = 20, modern = false),
          listOf(
            RcIntegerConstant(10, 1),
            RcRootLayout(1),
            RcLayoutContent(2),
            RcCanvasLayout(3, 30),
            RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
            RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
            fade(animationId = 1, visibilityMillis = 300f),
            RcVisibilityModifier(10),
            RcClickModifier,
            RcValueIntegerChangeAction(10, 0),
            end,
          ) + square(20f, RED) + listOf(end, end, end),
        )
      setContent {
        CompositionLocalProvider(LocalRcInspection provides true) {
          RcComposePlayer(document, Modifier.fillMaxSize())
        }
      }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      mainClock.advanceTimeBy(350)
      waitForIdle()

      onNode(hasClickAction()).performTouchInput { click() }
      mainClock.advanceTimeBy(150)
      waitForIdle()
      assertEquals(1, reportedVisibility(3), "hidden, but still playing its exit")
      assertTrue(onRoot().captureToImage().toPixelMap()[10, 10].alpha > 0f, "and still drawn")

      mainClock.advanceTimeBy(400)
      waitForIdle()
      assertEquals(0, reportedVisibility(3), "the exit has played")
    }

  /** remote-core's `FitBoxLayout` is GONE, and so is every alternative, when none of them fits. */
  @Test
  fun aFitBoxNoAlternativeOfWhichFitsDrawsNothing() {
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 120, legacyHeight = 120, modern = false),
        listOf<RcOperation>(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcFitBoxLayout(3, 30, horizontalPositioning = 2, verticalPositioning = 2),
          RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(100f)),
          RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(100f)),
          solidBackground(0f, 0f, 1f),
          RcLayoutContent(4),
        ) +
          canvas(componentId = 5, width = 200f, color = RED) +
          canvas(componentId = 6, width = 150f, color = GREEN) +
          listOf(end, end, end, end),
      )
    val scene =
      ImageComposeScene(width = 120, height = 120, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(120, 120) }
      check(scene.render().readPixels(bitmap))

      // The smallest alternative used to be drawn, clipped, over the box's own background.
      assertEquals(0, bitmap.getColor(50, 50), "a FitBox nothing fits in drew something")
      assertEquals(0, bitmap.getColor(5, 5), "a FitBox nothing fits in drew its background")
    } finally {
      scene.close()
    }
  }

  /**
   * Under measure version 5 remote-core's `FitBoxLayout.measureInnerCompositional` skips an
   * alternative its own visibility modifier makes GONE: it is no candidate, so the next one that
   * fits is shown. It used to be chosen anyway, the FitBox overriding its visibility as measure
   * version 4 does.
   */
  @OptIn(ExperimentalTestApi::class)
  @Test
  fun aCompositionalFitBoxSkipsAnAlternativeThatIsGoneByItsOwnVisibility() =
    runSkikoComposeUiTest(size = Size(120f, 60f), density = Density(1f)) {
      setContent {
        CompositionLocalProvider(LocalRcInspection provides true) {
          RcComposePlayer(ownVisibilityFitBox(firstVisibility = GONE), Modifier.fillMaxSize())
        }
      }
      waitForIdle()
      assertEquals(0, goneOrVisibility(7), "the alternative hidden by its own modifier")
      assertEquals(1, reportedVisibility(8), "the next one that fits")
      assertEquals(Size(50f, 60f), reportedBounds(8))
      val pixels = onRoot().captureToImage().toPixelMap()
      assertEquals(GREEN_COLOR, pixels[20, 30], "the alternative shown")
      assertEquals(0f, pixels[80, 30].alpha, "the hidden one is not drawn")
    }

  /**
   * Under measure version 5 an INVISIBLE alternative keeps its visibility when it is chosen
   * (`measureInnerCompositional`: "Preserve base visibility"): it takes its space and draws
   * nothing. It used to be drawn, made VISIBLE by the FitBox.
   */
  @OptIn(ExperimentalTestApi::class)
  @Test
  fun aCompositionalFitBoxKeepsAnInvisibleAlternativeInvisible() =
    runSkikoComposeUiTest(size = Size(120f, 60f), density = Density(1f)) {
      setContent {
        CompositionLocalProvider(LocalRcInspection provides true) {
          RcComposePlayer(ownVisibilityFitBox(firstVisibility = INVISIBLE), Modifier.fillMaxSize())
        }
      }
      waitForIdle()
      assertEquals(2, reportedVisibility(7), "the chosen alternative stays INVISIBLE")
      assertEquals(Size(100f, 60f), reportedBounds(7))
      assertEquals(0, goneOrVisibility(8), "the one after it is not chosen")
      val pixels = onRoot().captureToImage().toPixelMap()
      assertEquals(0f, pixels[20, 30].alpha, "an INVISIBLE alternative draws nothing")
    }

  /**
   * A FitBox whose only alternative is GONE by its own visibility has nothing to show, so under
   * measure version 5 it is GONE itself, as `fitbox_child_visibility` has it.
   */
  @OptIn(ExperimentalTestApi::class)
  @Test
  fun aCompositionalFitBoxWhoseOnlyAlternativeIsGoneIsGone() =
    runSkikoComposeUiTest(size = Size(120f, 60f), density = Density(1f)) {
      setContent {
        CompositionLocalProvider(LocalRcInspection provides true) {
          RcComposePlayer(
            ownVisibilityFitBox(firstVisibility = GONE, second = false),
            Modifier.fillMaxSize(),
          )
        }
      }
      waitForIdle()
      assertEquals(0, goneOrVisibility(5), "the FitBox")
      assertEquals(0, goneOrVisibility(7), "its alternative")
      assertEquals(0f, onRoot().captureToImage().toPixelMap()[20, 30].alpha)
    }

  /**
   * Measure version 4 is unchanged: the FitBox overrides its alternatives' own visibility
   * (`computeSizePriorityFix` adds `OVERRIDE_VISIBLE` to the one it chooses).
   */
  @OptIn(ExperimentalTestApi::class)
  @Test
  fun aMeasureVersion4FitBoxOverridesItsAlternativesOwnVisibility() =
    runSkikoComposeUiTest(size = Size(120f, 60f), density = Density(1f)) {
      setContent {
        CompositionLocalProvider(LocalRcInspection provides true) {
          RcComposePlayer(
            ownVisibilityFitBox(firstVisibility = GONE, measureVersion = 4),
            Modifier.fillMaxSize(),
          )
        }
      }
      waitForIdle()
      assertEquals(1, reportedVisibility(7), "chosen and made VISIBLE by the FitBox")
      assertEquals(RED_COLOR, onRoot().captureToImage().toPixelMap()[20, 30])
    }

  /**
   * A 120 px FitBox: a 100 px red alternative whose own visibility reads [firstVisibility], then a
   * 50 px green one.
   */
  private fun ownVisibilityFitBox(
    firstVisibility: Int,
    second: Boolean = true,
    measureVersion: Int? = null,
  ): RcDocument =
    RcDocument(
      RcHeader(
        RcVersion(1, 0, 0),
        properties =
          listOfNotNull(
            RcHeaderProperty(RcHeader.DOC_WIDTH, RcHeaderValue.IntValue(120)),
            RcHeaderProperty(RcHeader.DOC_HEIGHT, RcHeaderValue.IntValue(60)),
            measureVersion?.let {
              RcHeaderProperty(RcHeader.FEATURE_MEASURE_VERSION, RcHeaderValue.IntValue(it))
            },
          ),
      ),
      listOf<RcOperation>(
        RcIntegerConstant(10, firstVisibility),
        RcRootLayout(1),
        RcLayoutContent(2),
        RcFitBoxLayout(5, 0, horizontalPositioning = 1, verticalPositioning = 4),
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(120f)),
        RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(60f)),
        RcLayoutContent(6),
      ) +
        listOf(
          RcCanvasLayout(7, 70),
          RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(100f)),
          RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(60f)),
          RcVisibilityModifier(10),
        ) +
        square(100f, RED) +
        listOf(end) +
        (if (second) canvas(8, width = 50f, color = GREEN) else emptyList()) +
        listOf(end, end, end, end),
    )

  /**
   * A `FitBox` whose own spec does not animate hands over like AndroidX's: the alternative it gives
   * up plays its own fade out, at the size and place it had, and the one it takes its own fade in.
   * It used to swap the two at once.
   */
  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun aFitBoxAlternativeGivenUpPlaysItsOwnExit() =
    runSkikoComposeUiTest(size = Size(120f, 60f), density = Density(1f)) {
      mainClock.autoAdvance = false
      val document = fitBoxSwap()
      setContent { RcComposePlayer(document, Modifier.fillMaxSize()) }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      mainClock.advanceTimeBy(350)
      waitForIdle()
      val before = onRoot().captureToImage().toPixelMap()
      assertEquals(RED_COLOR, before[60, 30], "the wide alternative fits at first")

      onNode(hasClickAction()).performTouchInput { click() }
      mainClock.advanceTimeBy(150)
      waitForIdle()
      val leaving = onRoot().captureToImage().toPixelMap()
      // Past the narrow alternative's 50 px and inside the box's 70.
      assertTrue(
        leaving[60, 30].red == 1f && leaving[60, 30].alpha in 0.1f..0.9f,
        "the wide alternative is fading out where it was, got ${leaving[60, 30]}",
      )
      // Past the box's new 70 px too: the alternative fades at its own 100 px, not cut to the box.
      assertTrue(
        leaving[90, 30].red == 1f && leaving[90, 30].alpha in 0.1f..0.9f,
        "the wide alternative fades whole, got ${leaving[90, 30]}",
      )

      mainClock.advanceTimeBy(400)
      waitForIdle()
      val after = onRoot().captureToImage().toPixelMap()
      assertEquals(0f, after[60, 30].alpha, "the wide alternative has left")
      assertEquals(GREEN_COLOR, after[20, 30], "the narrow one has arrived")
    }

  /**
   * The `FitBox` takes the size of the alternative it chose from the first frame, as AndroidX's
   * measures only that child: the one still fading out takes no space. It used to be as tall as the
   * taller of the two until the exit had played.
   */
  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun aFitBoxIsTheSizeOfTheAlternativeItChoseWhileTheOtherLeaves() =
    runSkikoComposeUiTest(size = Size(120f, 60f), density = Density(1f)) {
      mainClock.autoAdvance = false
      val document = fitBoxSwap(wideHeight = 60f, narrowHeight = 30f)
      setContent {
        CompositionLocalProvider(LocalRcInspection provides true) {
          RcComposePlayer(document, Modifier.fillMaxSize())
        }
      }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      mainClock.advanceTimeBy(350)
      waitForIdle()
      assertEquals(60f, reportedBounds(5)?.height, "as tall as the wide alternative at first")

      onNode(hasClickAction()).performTouchInput { click() }
      mainClock.advanceTimeBy(150)
      waitForIdle()
      assertEquals(
        30f,
        reportedBounds(5)?.height,
        "as tall as the narrow one while the wide leaves",
      )
      assertEquals(70f, reportedBounds(5)?.width, "and as wide as it is given")
    }

  /**
   * An alternative whose own spec slides it out travels its own width once: the switcher plays only
   * its fade, and the alternative's root its slide, as a state layout's branches do. Both used to
   * apply the slide, so it travelled twice as far.
   */
  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun aFitBoxAlternativeSlidesOutOnce() =
    runSkikoComposeUiTest(size = Size(120f, 60f), density = Density(1f)) {
      mainClock.autoAdvance = false
      val slide = fade(7, 300f).copy(exitAnimation = RcLayoutAnimation.SlideRight)
      val document = fitBoxSwap(wideSpec = slide, narrowSpec = null)
      setContent { RcComposePlayer(document, Modifier.fillMaxSize()) }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      mainClock.advanceTimeBy(350)
      waitForIdle()

      onNode(hasClickAction()).performTouchInput { click() }
      mainClock.advanceTimeBy(150)
      waitForIdle()
      val sliding = onRoot().captureToImage().toPixelMap()
      // About half way, so the 100 px alternative spans roughly 50 to 150: past the narrow one's
      // 50 px it still covers 60. Twice the distance it would start past 90.
      assertEquals(RED_COLOR, sliding[60, 30], "the wide alternative has slid half its width")
      assertEquals(GREEN_COLOR, sliding[20, 30], "the narrow one is in at once")
    }

  /**
   * Under every alignment, the alternative given up fades where it was, at its whole size, while
   * the box shrinks on both axes; the one taken arrives aligned in the box's new size.
   * remote-core's `AnimateMeasure` keeps a component going GONE at its original bounds. One
   * `AnimatedContent` used to re-align the outgoing alternative to the switcher's new offset, so a
   * centred or end-aligned one jumped before it faded.
   */
  @Test
  fun aFitBoxAlternativeGivenUpFadesAtItsOwnBoundsUnderEveryAlignment() {
    val failures = mutableListOf<String>()
    for (horizontal in listOf(1, 2, 3)) {
      for (vertical in listOf(4, 2, 5)) {
        failures += alignedSwapFailures(horizontal, vertical)
      }
    }
    assertTrue(failures.isEmpty(), failures.joinToString("\n"))
  }

  /** Where `start`/`centre`/`end` puts [size] in [space], by the FitBox positioning code. */
  private fun aligned(code: Int, size: Int, space: Int): Int =
    when (code) {
      2 -> (space - size) / 2
      3,
      5 -> space - size
      else -> 0
    }

  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  private fun alignedSwapFailures(horizontal: Int, vertical: Int): List<String> {
    val failures = mutableListOf<String>()
    val name = "h=$horizontal v=$vertical"
    runSkikoComposeUiTest(size = Size(120f, 120f), density = Density(1f)) {
      mainClock.autoAdvance = false
      setContent { RcComposePlayer(alignedSwap(horizontal, vertical), Modifier.fillMaxSize()) }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      mainClock.advanceTimeBy(350)
      waitForIdle()
      // The wide alternative's bounds in the 120 px box: 100 px, aligned.
      val x = aligned(horizontal, 100, 120)
      val y = aligned(vertical, 100, 120)
      val before = onRoot().captureToImage().toPixelMap()
      if (before[x + 95, y + 95] != RED_COLOR) failures += "$name: red not at ($x, $y) at first"

      onNode(hasClickAction()).performTouchInput { click() }
      mainClock.advanceTimeBy(150)
      waitForIdle()
      val leaving = onRoot().captureToImage().toPixelMap()
      // Its far corner, clear of the narrow alternative's 50 px wherever that is aligned in 70.
      val corner = leaving[x + 95, y + 95]
      if (corner.red != 1f || corner.alpha !in 0.1f..0.9f) {
        failures += "$name: red not fading at its far corner, got $corner"
      }
      // Nothing of it past its old bounds.
      if (x + 100 < 120 && leaving[x + 100, y + 95].red > 0.5f) {
        failures += "$name: red past its old right edge"
      }
      if (y + 100 < 120 && leaving[x + 95, y + 100].red > 0.5f) {
        failures += "$name: red past its old bottom edge"
      }
      if (x > 0 && leaving[x - 1, y + 95].red > 0.5f) failures += "$name: red past its old left"
      if (y > 0 && leaving[x + 95, y - 1].red > 0.5f) failures += "$name: red past its old top"

      mainClock.advanceTimeBy(400)
      waitForIdle()
      val after = onRoot().captureToImage().toPixelMap()
      // The narrow one, aligned in the box's new 70 px.
      val gx = aligned(horizontal, 50, 70)
      val gy = aligned(vertical, 50, 70)
      if (after[gx + 25, gy + 25] != GREEN_COLOR) {
        failures += "$name: green not at ($gx, $gy) after, got ${after[gx + 25, gy + 25]}"
      }
      if (after[x + 95, y + 95].alpha != 0f) failures += "$name: red still drawn after"
    }
    return failures
  }

  /**
   * A 120 px box; clicking it shrinks the `FitBox` inside from 120 to 70 px both ways, from a red
   * 100 px alternative to a green 50 px one, each with its own fade.
   */
  private fun alignedSwap(horizontal: Int, vertical: Int): RcDocument =
    RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = 120, legacyHeight = 120, modern = false),
      listOf<RcOperation>(
        RcFloatConstant(20, RcFloatWord.literal(120f)),
        RcRootLayout(1),
        RcLayoutContent(2),
        RcBoxLayout(3, 0, 1, 4),
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(120f)),
        RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(120f)),
        RcClickModifier,
        RcValueFloatChangeAction(20, RcFloatWord.literal(70f)),
        end,
        RcLayoutContent(4),
        RcFitBoxLayout(5, 0, horizontalPositioning = horizontal, verticalPositioning = vertical),
        fade(animationId = 0, visibilityMillis = 0f),
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord(0x7fc00014)),
        RcHeightModifier(RcDimensionType.EXACT, RcFloatWord(0x7fc00014)),
        RcLayoutContent(6),
      ) +
        canvas(7, width = 100f, color = RED, spec = fade(7, 300f), height = 100f) +
        canvas(8, width = 50f, color = GREEN, spec = fade(8, 300f), height = 50f) +
        listOf(end, end, end, end, end, end),
    )

  /**
   * An alternative whose slide out is sequenced `AFTER` waits the motion duration before it moves,
   * as a plain fade does and as remote-core's `AnimateMeasure` does, painting where it was
   * meanwhile. The slide is its root's, and that used to run it at once.
   */
  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun anAfterSequencedSlideOutWaitsBeforeItMoves() =
    runSkikoComposeUiTest(size = Size(120f, 60f), density = Density(1f)) {
      mainClock.autoAdvance = false
      val after =
        fade(7, 300f)
          .copy(exitAnimation = RcLayoutAnimation.SlideLeft.sequenced(RcAnimationSequence.After))
      setContent {
        RcComposePlayer(fitBoxSwap(wideSpec = after, narrowSpec = null), Modifier.fillMaxSize())
      }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      mainClock.advanceTimeBy(350)
      waitForIdle()

      onNode(hasClickAction()).performTouchInput { click() }
      mainClock.advanceTimeBy(150)
      waitForIdle()
      // Still where it was, past the narrow one's 50 px. Sliding at once it would be at about -50,
      // clear of 60.
      assertEquals(RED_COLOR, onRoot().captureToImage().toPixelMap()[60, 30], "red waits in place")

      mainClock.advanceTimeBy(800)
      waitForIdle()
      assertEquals(0f, onRoot().captureToImage().toPixelMap()[60, 30].alpha, "then it has gone")
    }

  /**
   * An alternative whose slide in is sequenced `AFTER` is not painted until the motion duration is
   * over, then slides in, as remote-core's `AnimateMeasure` paints nothing of an `AFTER` enter
   * before then. It used to slide in at once.
   */
  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun anAfterSequencedSlideInWaitsUnpainted() =
    runSkikoComposeUiTest(size = Size(120f, 60f), density = Density(1f)) {
      mainClock.autoAdvance = false
      val after =
        fade(8, 300f)
          .copy(enterAnimation = RcLayoutAnimation.SlideLeft.sequenced(RcAnimationSequence.After))
      setContent { RcComposePlayer(fitBoxSwap(narrowSpec = after), Modifier.fillMaxSize()) }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      mainClock.advanceTimeBy(350)
      waitForIdle()

      onNode(hasClickAction()).performTouchInput { click() }
      mainClock.advanceTimeBy(150)
      waitForIdle()
      val waiting = onRoot().captureToImage().toPixelMap()[30, 30]
      assertTrue(waiting.green < 0.5f, "green not painted while it waits, got $waiting")

      mainClock.advanceTimeBy(800)
      waitForIdle()
      assertEquals(GREEN_COLOR, onRoot().captureToImage().toPixelMap()[20, 30], "green is in")
    }

  /**
   * The alternative a FitBox started with plays its own enter when it is chosen again after it has
   * left, as any other does: only the FitBox's first composition shows an alternative at once. It
   * used to come back at full alpha, with no fade.
   */
  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun theFirstAlternativeChosenAgainPlaysItsEnter() =
    runSkikoComposeUiTest(size = Size(120f, 80f), density = Density(1f)) {
      mainClock.autoAdvance = false
      setContent { RcComposePlayer(fitBoxBackAndForth(), Modifier.fillMaxSize()) }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      mainClock.advanceTimeBy(350)
      waitForIdle()
      assertEquals(RED_COLOR, onRoot().captureToImage().toPixelMap()[60, 30], "red at first")

      onRoot().performTouchInput { click(Offset(30f, 70f)) }
      mainClock.advanceTimeBy(600)
      waitForIdle()
      assertEquals(0f, onRoot().captureToImage().toPixelMap()[60, 30].alpha, "red has left")

      onRoot().performTouchInput { click(Offset(90f, 70f)) }
      mainClock.advanceTimeBy(150)
      waitForIdle()
      val entering = onRoot().captureToImage().toPixelMap()[60, 30]
      assertTrue(
        entering.red == 1f && entering.alpha in 0.1f..0.9f,
        "red fades back in, got $entering",
      )
      mainClock.advanceTimeBy(400)
      waitForIdle()
      assertEquals(RED_COLOR, onRoot().captureToImage().toPixelMap()[60, 30], "red is back")
    }

  /**
   * An alternative chosen again while it is still leaving turns round from where its fade had got
   * to: it neither jumps back to full alpha nor starts its enter from nothing.
   */
  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun anAlternativeChosenAgainMidExitTurnsRound() =
    runSkikoComposeUiTest(size = Size(120f, 80f), density = Density(1f)) {
      mainClock.autoAdvance = false
      setContent { RcComposePlayer(fitBoxBackAndForth(), Modifier.fillMaxSize()) }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      mainClock.advanceTimeBy(350)
      waitForIdle()

      onRoot().performTouchInput { click(Offset(30f, 70f)) }
      mainClock.advanceTimeBy(150)
      waitForIdle()
      val leaving = onRoot().captureToImage().toPixelMap()[60, 30].alpha
      assertTrue(leaving in 0.1f..0.9f, "red is half way out, got $leaving")

      onRoot().performTouchInput { click(Offset(90f, 70f)) }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      val turned = onRoot().captureToImage().toPixelMap()[60, 30].alpha
      assertTrue(turned in 0.1f..0.9f, "red turns round from part way, got $turned")
      mainClock.advanceTimeBy(75)
      waitForIdle()
      val returning = onRoot().captureToImage().toPixelMap()[60, 30].alpha
      assertTrue(returning > turned, "red comes back in, $turned then $returning")
      mainClock.advanceTimeBy(500)
      waitForIdle()
      assertEquals(RED_COLOR, onRoot().captureToImage().toPixelMap()[60, 30], "red is back")
    }

  /**
   * [fitBoxSwap]'s box above two buttons: the left one narrows the `FitBox` to 70 px, the right one
   * widens it back to 120.
   */
  private fun fitBoxBackAndForth(): RcDocument =
    RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = 120, legacyHeight = 80, modern = false),
      listOf<RcOperation>(
        RcFloatConstant(20, RcFloatWord.literal(120f)),
        RcRootLayout(1),
        RcLayoutContent(2),
        RcColumnLayout(9, -1, 1, 4, RcFloatWord.literal(0f)),
        RcLayoutContent(10),
        RcBoxLayout(3, 0, 1, 4),
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(120f)),
        RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(60f)),
        RcLayoutContent(4),
        RcFitBoxLayout(5, 0, horizontalPositioning = 1, verticalPositioning = 4),
        fade(animationId = 0, visibilityMillis = 0f),
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord(0x7fc00014)),
        RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(60f)),
        RcLayoutContent(6),
      ) +
        canvas(7, width = 100f, color = RED, spec = fade(7, 300f)) +
        canvas(8, width = 50f, color = GREEN, spec = fade(8, 300f)) +
        listOf(end, end, end, end) +
        listOf(RcRowLayout(11, -1, 1, 4, RcFloatWord.literal(0f)), RcLayoutContent(12)) +
        button(13, 70f) +
        button(14, 120f) +
        listOf(end, end, end, end, end, end),
    )

  /** A 60×20 canvas whose click sets the `FitBox` width to [width]. */
  private fun button(componentId: Int, width: Float): List<RcOperation> =
    listOf(
      RcCanvasLayout(componentId, componentId * 10),
      RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(60f)),
      RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
      RcClickModifier,
      RcValueFloatChangeAction(20, RcFloatWord.literal(width)),
      end,
    ) + square(20f, 0xff0000ff.toInt()) + listOf(end)

  @OptIn(ExperimentalTestApi::class)
  private fun SkikoComposeUiTest.reportedBounds(componentId: Int) =
    onAllNodes(SemanticsMatcher.expectValue(RcComponentIdKey, componentId), useUnmergedTree = true)
      .fetchSemanticsNodes()
      .firstOrNull { it.layoutInfo.isPlaced }
      ?.size
      ?.let { Size(it.width.toFloat(), it.height.toFloat()) }

  @OptIn(ExperimentalTestApi::class)
  private fun SkikoComposeUiTest.reportedVisibility(componentId: Int): Int? =
    onAllNodes(SemanticsMatcher.expectValue(RcComponentIdKey, componentId), useUnmergedTree = true)
      .fetchSemanticsNodes()
      .firstOrNull { it.layoutInfo.isPlaced }
      ?.visibility()

  /** [reportedVisibility], with a component that is not placed at all reported GONE. */
  @OptIn(ExperimentalTestApi::class)
  private fun SkikoComposeUiTest.goneOrVisibility(componentId: Int): Int =
    reportedVisibility(componentId) ?: 0

  private fun SemanticsNode.visibility(): Int =
    if (!layoutInfo.isPlaced) 0 else config.getOrElseNullable(RcComponentVisibilityKey) { 1 } ?: 1

  /** A 120 px box; clicking it narrows the `FitBox` inside from 120 to 70 px. */
  private fun fitBoxSwap(
    wideHeight: Float = 60f,
    narrowHeight: Float = 60f,
    wideSpec: RcAnimationSpec? = fade(7, 300f),
    narrowSpec: RcAnimationSpec? = fade(8, 300f),
  ): RcDocument =
    RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = 120, legacyHeight = 60, modern = false),
      listOf<RcOperation>(
        RcFloatConstant(20, RcFloatWord.literal(120f)),
        RcRootLayout(1),
        RcLayoutContent(2),
        RcBoxLayout(3, 0, 1, 4),
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(120f)),
        RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(60f)),
        RcClickModifier,
        RcValueFloatChangeAction(20, RcFloatWord.literal(70f)),
        end,
        RcLayoutContent(4),
        RcFitBoxLayout(5, 0, horizontalPositioning = 1, verticalPositioning = 4),
        // The FitBox's own spec does not animate: the alternatives' own specs do.
        fade(animationId = 0, visibilityMillis = 0f),
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord(0x7fc00014)),
        RcHeightModifier(RcDimensionType.WRAP, RcFloatWord.literal(0f)),
        RcLayoutContent(6),
      ) +
        canvas(7, width = 100f, color = RED, spec = wideSpec, height = wideHeight) +
        canvas(8, width = 50f, color = GREEN, spec = narrowSpec, height = narrowHeight) +
        listOf(end, end, end, end, end, end),
    )

  private fun canvas(
    componentId: Int,
    width: Float,
    color: Int,
    spec: RcAnimationSpec? = null,
    height: Float = 60f,
  ): List<RcOperation> =
    listOfNotNull(
      RcCanvasLayout(componentId, componentId * 10),
      RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(width)),
      RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(height)),
      spec,
    ) + square(width, color) + listOf(end)

  private fun square(size: Float, color: Int): List<RcOperation> =
    listOf(
      RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
      RcPaintData(listOf(4, color)),
      RcDraw4(
        RcOpcodes.DRAW_RECT,
        RcFloatWord.literal(0f),
        RcFloatWord.literal(0f),
        RcFloatWord.literal(size),
        RcFloatWord.literal(size),
      ),
      end,
    )

  private fun solidBackground(red: Float, green: Float, blue: Float) =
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

  private fun fade(animationId: Int, visibilityMillis: Float) =
    RcAnimationSpec(
      animationId = animationId,
      motionDurationMillis = RcFloatWord.literal(visibilityMillis),
      motionEasingType = 4,
      visibilityDurationMillis = RcFloatWord.literal(visibilityMillis),
      visibilityEasingType = 4,
      enterAnimation = RcLayoutAnimation.FadeIn,
      exitAnimation = RcLayoutAnimation.FadeOut,
    )

  private companion object {
    const val RED = 0xffff0000.toInt()
    const val GREEN = 0xff00ff00.toInt()
    const val GONE = 0
    const val INVISIBLE = 2
    val RED_COLOR = androidx.compose.ui.graphics.Color(RED)
    val GREEN_COLOR = androidx.compose.ui.graphics.Color(GREEN)
  }
}
