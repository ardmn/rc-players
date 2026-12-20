package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntSize
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatFunctionDefine
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcLayoutAnimation
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcStateLayout
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcLayoutModifiers
import ee.schimke.composeai.rcplayer.runtime.RcLayoutNode
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * A `StateLayout` switch is a transition, not a swap — ported from AndroidX's embedded player (
 * "Support StateLayout shared element animations in RC embedded player", androidx-main
 * `3d97be4c888`).
 *
 * Two things are pinned here, because they are the two the port is for: the branches cross-fade
 * over the layout's own `AnimationSpec` duration, and a component that carries the same animation
 * id in both branches *morphs* between its two sizes rather than the outgoing one vanishing at its
 * old size while the incoming one appears at its new one.
 */
class RcStateLayoutTransitionTest {
  private val end = RcNoArg(RcOpcodes.CONTAINER_END)
  private val indexId = 20

  @Test
  fun nestedDuplicateAnimationIdsSelectOnlyTheLastComponent() {
    val inner = boxNode(componentId = 13, animationId = SHARED_ID)
    val middle =
      boxNode(
        componentId = 12,
        animationId = SHARED_ID,
        children = listOf(inner),
      )
    val outer =
      boxNode(
        componentId = 10,
        animationId = SHARED_ID,
        children = listOf(middle),
      )

    assertEquals(mapOf(SHARED_ID to inner.componentId), outer.sharedElementComponents())
  }

  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun switchingBranchesCrossFadesOverTheAnimationSpecDuration() =
    runSkikoComposeUiTest(size = Size(60f, 60f), density = Density(1f)) {
      mainClock.autoAdvance = false
      val document =
        stateLayoutDocument(
          canvas(componentId = 5, animationId = 0, size = 60f, color = RED),
          canvas(componentId = 6, animationId = 0, size = 60f, color = BLUE),
        )
      setContent { RcComposePlayer(document) }
      mainClock.advanceTimeByFrame()
      waitForIdle()

      assertEquals(RED, onRoot().captureToImage().toPixelMap()[30, 30].toArgb())

      onNode(hasClickAction()).performTouchInput { click() }
      mainClock.advanceTimeBy(150)
      waitForIdle()
      val halfway = onRoot().captureToImage().toPixelMap()[30, 30]
      assertTrue(halfway.red > 0.05f, "outgoing branch still fading out, was $halfway")
      assertTrue(halfway.blue > 0.05f, "incoming branch already fading in, was $halfway")

      mainClock.advanceTimeBy(1000)
      waitForIdle()
      // Exact: a click draws no press indication, as in AndroidX, so nothing washes the settled
      // branch.
      assertEquals(BLUE, onRoot().captureToImage().toPixelMap()[30, 30].toArgb())
    }

  /**
   * At the instant of a switch the outgoing branch is still drawn at full opacity, laid out where
   * it was, as AndroidX keeps the outgoing pane VISIBLE at its box. It used to be published twice:
   * by the cross-fade that draws it, and by a gone, zero-sized placeholder every hidden branch gets
   * so component-value expressions can read its ids. A reader of the tree, or of a component value,
   * then saw the branch vanish on the frame it was still on screen. The placeholder now waits until
   * the switcher has let the branch go.
   */
  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun theOutgoingBranchIsPublishedOnceAtItsBoxWhileItFadesOut() =
    runSkikoComposeUiTest(size = Size(60f, 60f), density = Density(1f)) {
      mainClock.autoAdvance = false
      val document =
        stateLayoutDocument(
          canvas(componentId = 5, animationId = 0, size = 60f, color = RED),
          canvas(componentId = 6, animationId = 0, size = 60f, color = BLUE),
        )
      setContent {
        CompositionLocalProvider(LocalRcInspection provides true) { RcComposePlayer(document) }
      }
      mainClock.advanceTimeByFrame()
      waitForIdle()

      onNode(hasClickAction()).performTouchInput { click() }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      val fading = componentNodes(5)
      assertEquals(1, fading.size, "the outgoing branch is published once, was ${fading.size}")
      val node = fading.single()
      assertTrue(node.layoutInfo.isPlaced, "and it is placed")
      assertEquals(IntSize(60, 60), node.size, "at the box it is drawn in")
      assertEquals(1, node.config.getOrElseNullable(RcComponentVisibilityKey) { 1 })

      mainClock.advanceTimeBy(1000)
      waitForIdle()
      // Once it has faded out, the branch is hidden like any other: one gone placeholder.
      val gone = componentNodes(5).single()
      assertEquals(IntSize.Zero, gone.size)
      assertEquals(0, gone.config.getOrElseNullable(RcComponentVisibilityKey) { 1 })
    }

  @OptIn(ExperimentalTestApi::class)
  private fun ComposeUiTest.componentNodes(componentId: Int): List<SemanticsNode> =
    onAllNodes(SemanticsMatcher.expectValue(RcComponentIdKey, componentId), useUnmergedTree = true)
      .fetchSemanticsNodes()

  /**
   * A disabled spec (`animationId == 0`, `RemoteModifier.animationSpec(enabled = false)`) swaps the
   * branch at once, as AndroidX `Component` and the embedded player's switcher
   * (androidx/androidx@cffb71595) do. Reading only its duration cross-faded it for 300 ms.
   */
  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun aDisabledAnimationSpecSwitchesBranchesAtOnce() =
    runSkikoComposeUiTest(size = Size(60f, 60f), density = Density(1f)) {
      mainClock.autoAdvance = false
      val document =
        stateLayoutDocument(
          canvas(componentId = 5, animationId = 0, size = 60f, color = RED),
          canvas(componentId = 6, animationId = 0, size = 60f, color = BLUE),
          specAnimationId = 0,
        )
      setContent { RcComposePlayer(document) }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      assertEquals(RED, onRoot().captureToImage().toPixelMap()[30, 30].toArgb())

      onNode(hasClickAction()).performTouchInput { click() }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      assertEquals(BLUE, onRoot().captureToImage().toPixelMap()[30, 30].toArgb())
    }

  @Test
  fun aComponentSharedByBothBranchesMorphsBetweenItsTwoPositions() =
    assertMorphs(componentAnimationId = SHARED_ID)

  /**
   * The creation library names a shared element on its `AnimationSpec` modifier alone —
   * `RemoteModifier.animationSpec(id, true)` leaves the component's own id at -1 — and AndroidX
   * `LayoutComponent.inflate` takes the component's id from that spec. Reading only the component's
   * id cross-faded every Kotlin-authored shared element instead of moving it.
   */
  @Test fun anElementNamedOnlyByItsAnimationSpecMorphs() = assertMorphs(componentAnimationId = -1)

  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  private fun assertMorphs(componentAnimationId: Int) =
    runSkikoComposeUiTest(size = Size(60f, 60f), density = Density(1f)) {
      mainClock.autoAdvance = false
      // The same animation id on both sides is what makes this one element rather than two: a 20px
      // square in the top-left corner of the first branch and in the bottom-right of the second.
      val document =
        stateLayoutDocument(
          branch(componentId = 5, horizontal = 1, vertical = 4, componentAnimationId),
          branch(componentId = 6, horizontal = 3, vertical = 5, componentAnimationId),
        )
      setContent { RcComposePlayer(document) }
      mainClock.advanceTimeByFrame()
      waitForIdle()

      val before = onRoot().captureToImage().toPixelMap()
      assertTrue(before[10, 10].red > 0.5f, "the element starts in the top-left corner")
      assertTrue(before[30, 30].red < 0.05f, "and nowhere else")

      onNode(hasClickAction()).performTouchInput { click() }
      mainClock.advanceTimeBy(150)
      waitForIdle()
      // The morph is the point: halfway through, one square is halfway across the box. A plain
      // cross-fade would instead show two squares in the two corners, each at half opacity, and
      // nothing in the middle.
      val halfway = onRoot().captureToImage().toPixelMap()
      assertTrue(halfway[30, 30].red > 0.05f, "the element is mid-flight, was ${halfway[30, 30]}")
      assertTrue(halfway[5, 5].red < 0.05f, "it has left the corner it started in")
      assertTrue(
        halfway[55, 55].red < 0.05f,
        "and has not arrived at the one it is going to",
      )

      mainClock.advanceTimeBy(1000)
      waitForIdle()
      val after = onRoot().captureToImage().toPixelMap()
      assertTrue(after[55, 55].red > 0.5f, "and it settles in the bottom-right corner")
      assertTrue(after[10, 10].red < 0.05f, "with nothing left behind")
    }

  /**
   * A component whose own spec names a slide plays it as its branch comes in, rather than only
   * fading with the branch: halfway through the switch the square is still on its way in from the
   * right, so its first columns are empty and the columns past its final edge are not.
   */
  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun aComponentSlidesInWithItsBranchWhenItsSpecSaysSo() =
    runSkikoComposeUiTest(size = Size(60f, 60f), density = Density(1f)) {
      mainClock.autoAdvance = false
      val document =
        stateLayoutDocument(
          canvas(componentId = 5, animationId = 0, size = 60f, color = BLUE),
          slidingSquare(componentId = 6),
        )
      setContent { RcComposePlayer(document) }
      mainClock.advanceTimeByFrame()
      waitForIdle()

      onNode(hasClickAction()).performTouchInput { click() }
      mainClock.advanceTimeBy(150)
      waitForIdle()
      val halfway = onRoot().captureToImage().toPixelMap()
      assertTrue(
        halfway[2, 10].red < 0.05f,
        "the square has not reached x=2 yet, ${halfway[2, 10]}",
      )
      assertTrue(halfway[24, 10].red > 0.05f, "it is on its way in, ${halfway[24, 10]}")

      mainClock.advanceTimeBy(1000)
      waitForIdle()
      val after = onRoot().captureToImage().toPixelMap()
      assertTrue(after[2, 10].red > 0.5f, "and it lands in the corner")
      assertTrue(after[24, 10].red < 0.05f, "at its own size")
    }

  /**
   * `ROTATE` in turns the component as it scales in, on the branch's clock. Codex caught the branch
   * path playing only `rcEnterTransition`'s fade and scale, without the turn
   * [RcVisibilityTransition] adds.
   */
  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun aComponentRotatesInWithItsBranchWhenItsSpecSaysSo() =
    runSkikoComposeUiTest(size = Size(60f, 60f), density = Density(1f)) {
      mainClock.autoAdvance = false
      val document =
        stateLayoutDocument(
          canvas(componentId = 5, animationId = 0, size = 60f, color = BLUE),
          enteringBar(componentId = 6, enter = RcLayoutAnimation.Rotate),
        )
      setContent { RcComposePlayer(document) }
      mainClock.advanceTimeByFrame()
      waitForIdle()

      onNode(hasClickAction()).performTouchInput { click() }
      // The bar's red width per frame. Scaling in alone only ever widens it; a turn narrows it
      // again as the bar swings upright (clipped to its own bounds), then widens as it comes round.
      val widths =
        List(30) {
          mainClock.advanceTimeByFrame()
          val pixels = onRoot().captureToImage().toPixelMap()
          (0 until 60).count { x -> (0 until 10).any { y -> pixels[x, y].red > 0.2f } }
        }
      val widest = widths.indices.maxBy { widths.take(it + 1).max() - widths[it] }
      assertTrue(
        widths.take(widest + 1).max() - widths[widest] > 4,
        "the bar turns as it comes in, widths $widths",
      )
      assertEquals(40, widths.last(), "and lands flat at its own size, widths $widths")
    }

  /**
   * A `CUSTOM` enter runs its function on the branch's clock: halfway through the switch the
   * function's wipe has uncovered the bar's left end and not yet its right. Without it the bar
   * would paint nothing until the switch ended, as an unknown enter does.
   */
  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun aComponentRunsItsCustomEnterWithItsBranch() =
    runSkikoComposeUiTest(size = Size(60f, 60f), density = Density(1f)) {
      mainClock.autoAdvance = false
      val reference = { id: Int -> RcFloatWord(0x7fc00000 or id) }
      // wipe(progress 701, width 702, height 703, x 704, y 705): clip to x .. x + width * progress.
      val wipe =
        listOf(
          RcFloatFunctionDefine(700, listOf(701, 702, 703, 704, 705)),
          RcFloatExpression(706, listOf(reference(702), reference(701), MUL), null),
          RcFloatExpression(707, listOf(reference(704), reference(706), ADD), null),
          RcFloatExpression(708, listOf(reference(705), reference(703), ADD), null),
          RcDraw4(
            RcOpcodes.CLIP_RECT,
            reference(704),
            reference(705),
            reference(707),
            reference(708),
          ),
          RcNoArg(RcOpcodes.DRAW_CONTENT),
          end,
        )
      val document =
        stateLayoutDocument(
          canvas(componentId = 5, animationId = 0, size = 60f, color = BLUE),
          enteringBar(componentId = 6, enter = RcLayoutAnimation.Custom, enterFunctionId = 700),
          preamble = wipe,
        )
      setContent { RcComposePlayer(document) }
      mainClock.advanceTimeByFrame()
      waitForIdle()

      onNode(hasClickAction()).performTouchInput { click() }
      mainClock.advanceTimeBy(150)
      waitForIdle()
      val halfway = onRoot().captureToImage().toPixelMap()
      assertTrue(halfway[2, 5].red > 0.05f, "the left end is uncovered, ${halfway[2, 5]}")
      assertTrue(halfway[36, 5].red < 0.05f, "the right end is not yet, ${halfway[36, 5]}")

      mainClock.advanceTimeBy(1000)
      waitForIdle()
      val after = onRoot().captureToImage().toPixelMap()
      assertTrue(after[36, 5].red > 0.5f, "and the whole bar is there once it has entered")
    }

  /** A full-size box parking a 40x10 red bar top-left, entering the way [enter] names. */
  private fun enteringBar(
    componentId: Int,
    enter: RcLayoutAnimation,
    enterFunctionId: Int = -1,
  ): List<RcOperation> =
    listOf(
      RcBoxLayout(componentId, 0, horizontalPositioning = 1, verticalPositioning = 4),
      RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(60f)),
      RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(60f)),
      RcLayoutContent(componentId * 100),
      RcCanvasLayout(componentId * 100 + 1, -1),
      RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(40f)),
      RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(10f)),
      animationSpec(-1).copy(enterAnimation = enter, enterFunctionId = enterFunctionId),
      RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
      RcPaintData(listOf(4, RED)),
      RcDraw4(
        RcOpcodes.DRAW_RECT,
        RcFloatWord.literal(0f),
        RcFloatWord.literal(0f),
        RcFloatWord.literal(40f),
        RcFloatWord.literal(10f),
      ),
      end,
      end,
      end,
      end,
    )

  /** A full-size box parking a 20px red square top-left, the square sliding in from the right. */
  private fun slidingSquare(componentId: Int): List<RcOperation> =
    listOf(
      RcBoxLayout(componentId, 0, horizontalPositioning = 1, verticalPositioning = 4),
      RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(60f)),
      RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(60f)),
      RcLayoutContent(componentId * 100),
      RcCanvasLayout(componentId * 100 + 1, -1),
      RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
      RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
      animationSpec(-1).copy(enterAnimation = RcLayoutAnimation.SlideLeft),
      RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
      RcPaintData(listOf(4, RED)),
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
    )

  private fun stateLayoutDocument(
    first: List<RcOperation>,
    second: List<RcOperation>,
    specAnimationId: Int = 30,
    preamble: List<RcOperation> = emptyList(),
  ): RcDocument {
    val operations =
      preamble +
        listOf<RcOperation>(
          RcIntegerConstant(indexId, 0),
          RcRootLayout(1),
          RcLayoutContent(2),
          RcStateLayout(
            componentId = 3,
            animationId = 30,
            horizontalPositioning = 1,
            verticalPositioning = 4,
            indexId = indexId,
          ),
          RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(60f)),
          RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(60f)),
          animationSpec(specAnimationId),
          RcClickModifier,
          RcValueIntegerChangeAction(indexId, 1),
          end,
          RcLayoutContent(4),
        ) +
        first +
        second +
        List(4) { end }
    return RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = 60, legacyHeight = 60, modern = false),
      operations,
    )
  }

  private fun boxNode(
    componentId: Int,
    animationId: Int,
    children: List<RcLayoutNode> = emptyList(),
  ): RcLayoutNode.Box =
    RcLayoutNode.Box(
      operation =
        RcBoxLayout(
          componentId = componentId,
          animationId = animationId,
          horizontalPositioning = 1,
          verticalPositioning = 4,
        ),
      modifiers = RcLayoutModifiers(),
      content =
        if (children.isNotEmpty()) {
          RcLayoutNode.Content(
            componentId = componentId * 100,
            modifiers = RcLayoutModifiers(),
            children = children,
            operations = emptyList(),
          )
        } else {
          null
        },
      canvasOperations = null,
    )

  /** One branch: a box carrying [animationId], around a canvas of [size] that fills it. */
  private fun canvas(
    componentId: Int,
    animationId: Int,
    size: Float,
    color: Int,
  ): List<RcOperation> =
    listOf(
      RcBoxLayout(componentId, animationId, horizontalPositioning = 1, verticalPositioning = 4),
      RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(size)),
      RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(size)),
      animationSpec(animationId),
      RcLayoutContent(componentId * 100),
      RcCanvasLayout(componentId * 100 + 1, 0),
      RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(size)),
      RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(size)),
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
      end,
      end,
      end,
    )

  /**
   * One branch of the shared-element test: a full-size box that parks a 20px square in the corner
   * [horizontal] / [vertical] names. The square — not the box — carries the shared animation id, so
   * what the transition has to interpolate is its position.
   */
  private fun branch(
    componentId: Int,
    horizontal: Int,
    vertical: Int,
    componentAnimationId: Int,
  ): List<RcOperation> =
    listOf(
      RcBoxLayout(
        componentId,
        0,
        horizontalPositioning = horizontal,
        verticalPositioning = vertical,
      ),
      RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(60f)),
      RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(60f)),
      RcLayoutContent(componentId * 100),
      RcCanvasLayout(componentId * 100 + 1, componentAnimationId),
      RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
      RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
      animationSpec(SHARED_ID),
      RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
      RcPaintData(listOf(4, RED)),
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
    )

  private fun animationSpec(animationId: Int) =
    RcAnimationSpec(
      animationId = animationId,
      motionDurationMillis = RcFloatWord.literal(300f),
      motionEasingType = 4,
      visibilityDurationMillis = RcFloatWord.literal(300f),
      visibilityEasingType = 4,
      enterAnimation = RcLayoutAnimation.FadeIn,
      exitAnimation = RcLayoutAnimation.FadeOut,
    )

  private companion object {
    const val RED = 0xffff0000.toInt()
    const val BLUE = 0xff0000ff.toInt()
    const val SHARED_ID = 500
    // AndroidX `AnimatedFloatExpression` operators, NaN-boxed.
    val ADD = RcFloatWord(0xffb10001.toInt())
    val MUL = RcFloatWord(0xffb10003.toInt())
  }
}
