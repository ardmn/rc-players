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
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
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
 * Sizes Compose cannot hold (NaN, past `Constraints` or `Int`, the infinities) lay out the same on
 * the flattened path as on the per-component one, and as AndroidX measures them.
 */
class RcFlatLayoutSizeEdgeTest {
  /**
   * A NaN exact size (a host's value, or 0 / 0) is no size, as `width(NaN.dp)` is on the
   * per-component path: the box wraps its content and the box below it moves down.
   */
  @Test
  fun aNaNExactSizeWrapsAsOnThePerComponentPath() {
    for (type in listOf(RcDimensionType.EXACT, RcDimensionType.EXACT_DP)) {
      val nanSizedBox =
        wrapper(
          id = OUTER_ID,
          width = RcWidthModifier(type, COMPUTED_NAN),
          height = RcHeightModifier(type, COMPUTED_NAN),
          content = box(INNER_ID, RED_BOX, BOX_WIDTH, BOX_HEIGHT),
        )
      val document =
        column(
          nanSizedBox,
          box(BELOW_ID, GREEN_BOX, BOX_WIDTH, BOX_HEIGHT),
          constants = listOf(RcFloatExpression(NOT_A_NUMBER_ID, RC_NAN_EXPRESSION, null)),
        )

      assertTrue(OUTER_ID in RcPreparedDocument(document).plainComponents, "not flattened")
      assertSameBothWays(document, width = SCENE_WIDTH, height = SCENE_HEIGHT)
    }
  }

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
      // Neither path shows ink in this scene; what matters is that both lay it out, alike.
      for (unboundedHeight in listOf(false, true)) {
        assertSameBothWays(
          document,
          width = SCENE_WIDTH,
          height = SCENE_HEIGHT,
          unboundedHeight = unboundedHeight,
          drawsSomething = false,
        )
      }
    }
  }

  /**
   * An exact width `roundToPx` cannot hold (past `Int`, either infinity) takes the space there is,
   * as AndroidX's `min(maxWidth, size)` does (LegacyMeasurePolicy.java:45-46); -inf is no width.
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
   * A required minimum width past `Int` or infinite takes the space there is, from the left edge,
   * as an exact one does (min(maxWidth, size), LegacyMeasurePolicy.java:45).
   */
  @Test
  fun aRequiredMinimumWidthPastIntOrInfiniteTakesTheSpaceThereIs() {
    for (minimum in listOf(PAST_INT_FLOAT, Float.POSITIVE_INFINITY)) {
      val required =
        RcDimensionConstraintsModifier(
          RcDimensionConstraintsModifier.REQUIRED_HORIZONTAL,
          literal(minimum),
          literal(UNSET),
        )
      // A start-aligned wrapper: its small green box starts at x = 0 when the wrapper does.
      val requiredWrapper =
        wrapper(
          id = OUTER_ID,
          width = RcWidthModifier(RcDimensionType.WRAP, literal(0f)),
          height = RcHeightModifier(RcDimensionType.EXACT, literal(BOX_HEIGHT)),
          content = box(INNER_ID, GREEN_BOX, SMALL_BOX_WIDTH, BOX_HEIGHT),
          leading = listOf(required),
        )
      val document = column(requiredWrapper)
      val smallBoxPx = SMALL_BOX_WIDTH.toInt()

      assertEquals(
        BOTH_PATHS.associateWith { smallBoxPx },
        BOTH_PATHS.associateWith {
          pixelsInFirstRow(document, flatten = it, color = GREEN, inFirst = smallBoxPx)
        },
        "minimum $minimum, by flatten",
      )
    }
  }

  /**
   * A FitBox takes an alternative whose exact width is infinite: AndroidX checks only `widthIn`'s
   * minimum (FitBoxLayout.java:136-150), and the child measures min(maxWidth, inf).
   */
  @Test
  fun aFitBoxTakesAnAlternativeWithAnInfiniteExactWidth() {
    val document =
      document(
        RcFitBoxLayout(3, -1, LAYOUT_START, LAYOUT_TOP),
        listOf(
          box(INNER_ID, RED_BOX, Float.POSITIVE_INFINITY, BOX_HEIGHT),
          box(BELOW_ID, GREEN_BOX, SMALL_BOX_WIDTH, BOX_HEIGHT),
        ),
      )

    val redPixels = redPixelsInFirstRow(document, flatten = false)

    assertEquals(SCENE_WIDTH, redPixels)
  }

  /** A start-aligned column filling the width, holding [children] after [constants]. */
  private fun column(
    vararg children: List<RcOperation>,
    constants: List<RcOperation> = emptyList(),
  ): RcDocument =
    document(
      RcColumnLayout(3, -1, LAYOUT_START, LAYOUT_TOP, literal(0f)),
      children.toList(),
      constants,
    )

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
    const val NOT_A_NUMBER_ID = 45
    val COMPUTED_NAN = rcFloatReference(NOT_A_NUMBER_ID)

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

    /**
     * 2^18 - 1, the first size a Compose `Constraints` cannot hold on either axis; 2^20; and 2^24,
     * past which a float skips integers.
     */
    val SIZES_PAST_CONSTRAINTS =
      listOf(
          (1 shl CONSTRAINTS_SIZE_BITS) - 1,
          1 shl (CONSTRAINTS_SIZE_BITS + 2),
          1 shl FLOAT_SIGNIFICAND_BITS,
        )
        .map { it.toFloat() }

    fun literal(value: Float) = RcFloatWord.literal(value)
  }
}
