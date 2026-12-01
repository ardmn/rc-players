package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.width
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import ee.schimke.composeai.rcplayer.compose.RcFlatLayoutFixture.assertSameBothWays
import ee.schimke.composeai.rcplayer.compose.RcFlatLayoutFixture.box
import ee.schimke.composeai.rcplayer.compose.RcFlatLayoutFixture.document
import ee.schimke.composeai.rcplayer.compose.RcFlatLayoutFixture.end
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionConstraintsModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFitBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcWidthInModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.jetbrains.skia.Bitmap

/**
 * Sizes Compose cannot hold (past `Constraints` or `Int`, the infinities) lay out the same on the
 * flattened path as on the per-component one, and as AndroidX measures them.
 */
class RcFlatLayoutSizeEdgeTest {
  /**
   * An exact size past what a Compose `Constraints` holds lays out as on the per-component path: up
   * to the space there is.
   */
  @Test
  fun anExactSizePastComposeConstraintsLaysOutAsOnThePerComponentPath() {
    for (size in SIZES_PAST_CONSTRAINTS) {
      val hugeBox =
        wrapper(
          id = OUTER_ID,
          width = RcWidthModifier(RcDimensionType.EXACT, literal(size)),
          height = RcHeightModifier(RcDimensionType.EXACT, literal(size)),
          content = box(INNER_ID, RED_BOX, BOX_WIDTH, BOX_HEIGHT),
        )
      val document = column(box(BELOW_ID, GREEN_BOX, BOX_WIDTH, BOX_HEIGHT), hugeBox)

      assertTrue(OUTER_ID in RcPreparedDocument(document).plainComponents, "not flattened")
      for (unboundedHeight in listOf(false, true)) {
        assertSameBothWays(
          document,
          width = SCENE_WIDTH,
          height = SCENE_HEIGHT,
          unboundedHeight = unboundedHeight,
        )
      }
    }
  }

  /**
   * An exact width `roundToPx` cannot hold (past `Int`, either infinity) takes the space there is,
   * as AndroidX's `min(maxWidth, size)` does (BaseModernMeasurePolicy.java:57-58); -inf is no
   * width.
   */
  @Test
  fun anExactWidthPastIntOrInfiniteTakesTheSpaceThereIs() {
    val expectedRedByWidth =
      mapOf(
        PAST_INT_FLOAT to SCENE_WIDTH,
        Float.POSITIVE_INFINITY to SCENE_WIDTH,
        Float.NEGATIVE_INFINITY to 0,
      )

    for ((boxWidth, expectedRed) in expectedRedByWidth) {
      val document = column(box(INNER_ID, RED_BOX, boxWidth, BOX_HEIGHT))

      assertEquals(
        BOTH_PATHS.associateWith { expectedRed },
        BOTH_PATHS.associateWith { redPixelsInFirstRow(document, flatten = it) },
        "width $boxWidth, by flatten",
      )
    }
  }

  /**
   * A negative `widthIn` maximum other than [UNSET] leaves no width: AndroidX's default measure
   * policy takes min(maxWidth, max) unchecked (BaseModernMeasurePolicy.java:71-73, 111-112).
   */
  @Test
  fun aNegativeWidthInMaximumLeavesNoWidth() {
    val boxWidth = BOX_WIDTH
    val expectedRedByMaximum =
      mapOf(
        Float.NEGATIVE_INFINITY to 0,
        NEGATIVE_MAXIMUM to 0,
        UNSET to boxWidth.toInt(),
        Float.POSITIVE_INFINITY to boxWidth.toInt(),
      )

    for ((maximum, expectedRed) in expectedRedByMaximum) {
      val widthIn = RcWidthInModifier(literal(UNSET), literal(maximum))
      val document = column(box(INNER_ID, RED_BOX, boxWidth, BOX_HEIGHT, leading = listOf(widthIn)))

      assertEquals(
        BOTH_PATHS.associateWith { expectedRed },
        BOTH_PATHS.associateWith { redPixelsInFirstRow(document, flatten = it) },
        "maximum $maximum, by flatten",
      )
    }
  }

  /**
   * A required minimum width past `Constraints`, past `Int` or infinite overflows as the largest
   * one `Constraints` holds does: AndroidX's required minimum wins over the incoming maximum
   * (BaseModernMeasurePolicy.java:349-356, DimensionConstraintsModifierOperation.java:52-53).
   */
  @Test
  fun aRequiredMinimumWidthPastConstraintsOverflowsAsTheLargestOne() {
    val largest = greenPixelsBesideARequiredMinimum(LARGEST_CONSTRAINTS_FLOAT)

    for (minimum in listOf(PAST_CONSTRAINTS_FLOAT, PAST_INT_FLOAT, Float.POSITIVE_INFINITY)) {
      assertEquals(largest, greenPixelsBesideARequiredMinimum(minimum), "minimum $minimum")
    }
  }

  /**
   * A FitBox chooses as it does for the largest exact width `Constraints` holds when an
   * alternative's exact width is infinite.
   */
  @Test
  fun aFitBoxTreatsAnInfiniteExactWidthAsTheLargestOne() {
    fun fitBoxWithAlternativeOfWidth(width: Float) =
      document(
        RcFitBoxLayout(3, -1, LAYOUT_START, LAYOUT_TOP),
        listOf(
          box(INNER_ID, RED_BOX, width, BOX_HEIGHT),
          box(BELOW_ID, GREEN_BOX, SMALL_BOX_WIDTH, BOX_HEIGHT),
        ),
      )
    val largest = fitBoxWithAlternativeOfWidth(LARGEST_CONSTRAINTS_FLOAT)
    val infinite = fitBoxWithAlternativeOfWidth(Float.POSITIVE_INFINITY)

    assertEquals(
      redPixelsInFirstRow(largest, flatten = false),
      redPixelsInFirstRow(infinite, flatten = false),
    )
  }

  /** A start-aligned column filling the width, holding [children]. */
  private fun column(vararg children: List<RcOperation>): RcDocument =
    document(RcColumnLayout(3, -1, LAYOUT_START, LAYOUT_TOP, literal(0f)), children.toList())

  /**
   * A box [id] sized by [width] and [height], with [leading] modifiers first, holding [content].
   */
  private fun wrapper(
    id: Int,
    width: RcOperation,
    height: RcOperation,
    content: List<RcOperation>,
    leading: List<RcOperation> = emptyList(),
  ): List<RcOperation> =
    listOf(RcBoxLayout(id, -1, 1, 1)) +
      leading +
      listOf(width, height, RcLayoutContent(id + 1)) +
      content +
      listOf(end, end)

  /**
   * By flatten, the green pixels in the first row of a start-aligned wrapper holding a small green
   * box, with a required [minimum] width.
   */
  private fun greenPixelsBesideARequiredMinimum(minimum: Float): Map<Boolean, Int> {
    val required =
      RcDimensionConstraintsModifier(
        RcDimensionConstraintsModifier.REQUIRED_HORIZONTAL,
        literal(minimum),
        literal(UNSET),
      )
    val requiredWrapper =
      wrapper(
        id = OUTER_ID,
        width = RcWidthModifier(RcDimensionType.WRAP, literal(0f)),
        height = RcHeightModifier(RcDimensionType.EXACT, literal(BOX_HEIGHT)),
        content = box(INNER_ID, GREEN_BOX, SMALL_BOX_WIDTH, BOX_HEIGHT),
        leading = listOf(required),
      )
    val document = column(requiredWrapper)
    return BOTH_PATHS.associateWith { pixelsInFirstRow(document, flatten = it, color = GREEN) }
  }

  private fun redPixelsInFirstRow(document: RcDocument, flatten: Boolean): Int =
    pixelsInFirstRow(document, flatten, RED)

  /** How many of the first [inFirst] pixels of the scene's row 1 are [color]. */
  private fun pixelsInFirstRow(
    document: RcDocument,
    flatten: Boolean,
    color: Int,
    inFirst: Int = SCENE_WIDTH,
  ): Int {
    val scene =
      ImageComposeScene(width = SCENE_WIDTH, height = SCENE_HEIGHT, density = Density(1f)) {
        CompositionLocalProvider(LocalRcFlattenLayout provides flatten) {
          RcComposePlayer(RcPreparedDocument(document), Modifier.width(SCENE_WIDTH.dp))
        }
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(SCENE_WIDTH, SCENE_HEIGHT) }
      check(scene.render(0L).readPixels(bitmap))
      return (0 until inFirst).count { bitmap.getColor(it, 1) == color }
    } finally {
      scene.close()
    }
  }

  private companion object {
    const val SCENE_WIDTH = 100
    const val SCENE_HEIGHT = 60

    /** The two layout paths, by `LocalRcFlattenLayout`: per component, then flattened. */
    val BOTH_PATHS = listOf(false, true)

    const val OUTER_ID = 10
    const val INNER_ID = 20
    const val BELOW_ID = 30

    /** [box]'s `red` for a red box and for a green one. */
    const val RED_BOX = 1f
    const val GREEN_BOX = 0f
    const val RED = 0xffff0000.toInt()
    const val GREEN = 0xff00ff00.toInt()

    /** A box narrower than the scene, so a width that took all of it shows. */
    const val BOX_WIDTH = 30f
    const val BOX_HEIGHT = 20f
    const val SMALL_BOX_WIDTH = 10f

    /** AndroidX's "no bound" for `widthIn` and dimension constraints. */
    const val UNSET = -1f
    const val NEGATIVE_MAXIMUM = -5f

    /** 2^18 - 2 px: the largest size a `Constraints` axis holds; 2^18 - 1 throws. */
    val LARGEST_CONSTRAINTS_FLOAT = ((1 shl CONSTRAINTS_SIZE_BITS) - 2).toFloat()

    /** 2^20 px: past what a `Constraints` holds, well within an `Int`. */
    val PAST_CONSTRAINTS_FLOAT = (1 shl (CONSTRAINTS_SIZE_BITS + 2)).toFloat()

    /**
     * 2^18 - 1, the first size a Compose `Constraints` cannot hold on either axis; 2^20; 2^24, past
     * which a float skips integers; and sizes `roundToPx` cannot hold.
     */
    val SIZES_PAST_CONSTRAINTS =
      listOf(
        ((1 shl CONSTRAINTS_SIZE_BITS) - 1).toFloat(),
        PAST_CONSTRAINTS_FLOAT,
        (1 shl FLOAT_SIGNIFICAND_BITS).toFloat(),
        PAST_INT_FLOAT,
        Float.POSITIVE_INFINITY,
      )

    fun literal(value: Float) = RcFloatWord.literal(value)
  }
}
