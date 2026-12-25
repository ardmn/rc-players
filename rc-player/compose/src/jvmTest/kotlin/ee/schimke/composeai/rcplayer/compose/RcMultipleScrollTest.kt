@file:OptIn(ExperimentalTestApi::class)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * A component with `verticalScroll -> horizontalScroll` scrolls both axes, as AndroidX's
 * compositional measure applies every scroll modifier in the chain. This player once kept only the
 * last one; and with both applied, each wrote the other's viewport axis on every measure, so the
 * layout never settled and `waitForIdle` never returned.
 *
 * The 40px box holds a 120px square, so each axis scrolls `0..80`.
 */
val RcMultipleScrollTest by testSuite {
  test("both scrolls of one component scroll their axis") {
    runSkikoComposeUiTest(size = Size(SIZE, SIZE), density = Density(1f)) {
      setContent {
        CompositionLocalProvider(LocalRcInspection provides true) {
          RcComposePlayer(
            document(RcScrollModifier.VERTICAL, RcScrollModifier.HORIZONTAL),
            Modifier.fillMaxSize(),
          )
        }
      }
      waitForIdle()
      assertEquals(Offset.Zero, scrollOffset())

      drag(Offset(-DRAG, 0f))
      drag(Offset(0f, -DRAG))
      val offset = scrollOffset()
      // Each drag moves its own axis by about its length; the slop it starts with is not exact.
      assertTrue(offset.x < -DRAG / 2, "the horizontal scroll did not move: $offset")
      assertTrue(offset.y < -DRAG / 2, "the vertical scroll did not move: $offset")
    }
  }

  /**
   * Two vertical scrolls: the outer one sets the viewport a `fillParentMaxHeight` reads, and the
   * inner one, unbounded by it, leaves it alone. The child is half the 40px viewport high; were the
   * inner scroll to write the axis too, the viewport would be lost, and the two writes would keep
   * invalidating each other's measure.
   */
  test("two scrolls on one axis keep the outermost viewport") {
    runSkikoComposeUiTest(size = Size(SIZE, SIZE), density = Density(1f)) {
      setContent {
        CompositionLocalProvider(LocalRcInspection provides true) {
          RcComposePlayer(
            document(
              RcScrollModifier.VERTICAL,
              RcScrollModifier.VERTICAL,
              childHeight =
                RcHeightModifier(RcDimensionType.FILL_PARENT_MAX_HEIGHT, RcFloatWord.literal(0.5f)),
            ),
            Modifier.fillMaxSize(),
          )
        }
      }
      waitForIdle()
      val child =
        onNode(SemanticsMatcher.expectValue(RcComponentIdKey, CHILD_ID), useUnmergedTree = true)
          .fetchSemanticsNode()
      assertEquals(SIZE.toInt() / 2, child.size.height)
    }
  }

  /**
   * `verticalScroll -> fillParentMaxWidth(0.5) -> horizontalScroll`: the fill reads the width
   * viewport from above the component (here the 40px scene), not the one the horizontal scroll
   * inside it measures. Reading that one halved the width again on every measure.
   */
  test("a fill between two scrolls reads the viewport above it") {
    runSkikoComposeUiTest(size = Size(SIZE, SIZE), density = Density(1f)) {
      setContent {
        CompositionLocalProvider(LocalRcInspection provides true) {
          RcComposePlayer(
            document(
              RcScrollModifier.VERTICAL,
              RcScrollModifier.HORIZONTAL,
              width = RcWidthModifier(RcDimensionType.WRAP, RcFloatWord.literal(0f)),
              betweenScrolls =
                listOf(
                  RcWidthModifier(RcDimensionType.FILL_PARENT_MAX_WIDTH, RcFloatWord.literal(0.5f)),
                ),
            ),
            Modifier.fillMaxSize(),
          )
        }
      }
      waitForIdle()
      val box =
        onNode(SemanticsMatcher.expectValue(RcComponentIdKey, BOX_ID), useUnmergedTree = true)
          .fetchSemanticsNode()
      assertEquals(SIZE.toInt() / 2, box.size.width)
    }
  }

  /**
   * `verticalScroll -> height(20) -> verticalScroll` in the 40px scene: the outer scroll's viewport
   * is the scene's 40px, and the exact height bounds the inner scroll again, so it sets a 20px
   * viewport for what is inside it and a `fillParentMaxHeight(0.5)` child is 10px. A scroll sets
   * the viewport on its axis exactly when its incoming maximum there is bounded, as AndroidX's
   * compositional measure does.
   *
   * The box's own height is left to wrap: written as an exact 40 it would also fix the minimum,
   * which a scroll keeps (AndroidX's `KIND_SCROLL` and Compose's `verticalScroll` lift only the
   * maximum), and the inner `height(20)` would then come out at 40 in both.
   */
  test("a scroll bounded again sets the viewport inside it") {
    runSkikoComposeUiTest(size = Size(SIZE, SIZE), density = Density(1f)) {
      setContent {
        CompositionLocalProvider(LocalRcInspection provides true) {
          RcComposePlayer(
            document(
              RcScrollModifier.VERTICAL,
              RcScrollModifier.VERTICAL,
              childHeight =
                RcHeightModifier(RcDimensionType.FILL_PARENT_MAX_HEIGHT, RcFloatWord.literal(0.5f)),
              height = RcHeightModifier(RcDimensionType.WRAP, RcFloatWord.literal(0f)),
              betweenScrolls =
                listOf(RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(SIZE / 2))),
            ),
            Modifier.fillMaxSize(),
          )
        }
      }
      waitForIdle()
      val child =
        onNode(SemanticsMatcher.expectValue(RcComponentIdKey, CHILD_ID), useUnmergedTree = true)
          .fetchSemanticsNode()
      assertEquals(SIZE.toInt() / 4, child.size.height)
    }
  }
}

@OptIn(ExperimentalTestApi::class) private const val SIZE = 40f

@OptIn(ExperimentalTestApi::class) private const val CONTENT = 120f

@OptIn(ExperimentalTestApi::class) private const val DRAG = 30f

@OptIn(ExperimentalTestApi::class) private const val CHILD_ID = 5

@OptIn(ExperimentalTestApi::class) private const val BOX_ID = 3

private fun SkikoComposeUiTest.drag(by: Offset) {
  onRoot().performTouchInput {
    val slop = viewConfiguration.touchSlop
    val start = Offset(SIZE - 2f, SIZE - 2f)
    val travel = Offset(by.x - if (by.x < 0f) slop else 0f, by.y - if (by.y < 0f) slop else 0f)
    down(start)
    // Slowly, so the release does not fling.
    val steps = 20
    for (step in 1..steps) moveTo(start + travel * (step / steps.toFloat()), delayMillis = 50)
    advanceEventTime(500)
    up()
  }
  waitForIdle()
}

private fun SkikoComposeUiTest.scrollOffset(): Offset =
  onNode(SemanticsMatcher.keyIsDefined(RcScrollOffsetKey), useUnmergedTree = true)
    .fetchSemanticsNode()
    .config[RcScrollOffsetKey]

private fun document(
  outer: Int,
  inner: Int,
  childHeight: RcHeightModifier =
    RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(CONTENT)),
  width: RcWidthModifier = RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(SIZE)),
  height: RcHeightModifier = RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(SIZE)),
  betweenScrolls: List<RcOperation> = emptyList(),
): RcDocument {
  val end = RcNoArg(RcOpcodes.CONTAINER_END)
  fun scroll(direction: Int) =
    RcScrollModifier(
      direction,
      RcFloatWord.literal(0f),
      RcFloatWord.literal(0f),
      RcFloatWord.literal(0f),
    )
  fun exact(size: Float) = RcFloatWord.literal(size)
  return RcDocument(
    RcHeader(
      RcVersion(1, 0, 0),
      legacyWidth = SIZE.toInt(),
      legacyHeight = SIZE.toInt(),
      modern = false,
    ),
    listOf(
      RcRootLayout(1),
      RcLayoutContent(2),
      RcBoxLayout(3, 30, 1, 1),
      width,
      height,
      scroll(outer),
      end,
    ) +
      betweenScrolls +
      listOf(
        scroll(inner),
        end,
        RcLayoutContent(4),
        RcCanvasLayout(CHILD_ID, 50),
        RcWidthModifier(RcDimensionType.EXACT, exact(CONTENT)),
        childHeight,
        RcBackgroundModifier(
          flags = 0,
          colorId = 0,
          reserved1 = 0,
          reserved2 = 0,
          red = RcFloatWord.literal(0f),
          green = RcFloatWord.literal(0f),
          blue = RcFloatWord.literal(1f),
          alpha = RcFloatWord.literal(1f),
          shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
        ),
        end,
        end,
        end,
        end,
      ),
  )
}
