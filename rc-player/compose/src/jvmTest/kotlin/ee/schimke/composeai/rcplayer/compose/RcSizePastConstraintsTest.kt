package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.requiredHeightIn
import androidx.compose.foundation.layout.requiredWidthIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.layout.IntrinsicMeasurable
import androidx.compose.ui.layout.IntrinsicMeasureScope
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.Measurable
import androidx.compose.ui.layout.MeasurePolicy
import androidx.compose.ui.layout.MeasureResult
import androidx.compose.ui.layout.MeasureScope
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * A size past what a Compose `Constraints` holds measures as the largest size it holds would, as
 * AndroidX's default measure policy is continuous in the size (BaseModernMeasurePolicy.java:57-73,
 * 349-357 at androidx 4cd983e99fe1).
 */
class RcSizePastConstraintsTest : RcSizeLayoutTest() {
  @Test
  fun aMinimumWidthPastConstraintsTakesTheIncomingMaximum() =
    with(density) {
      assertConstraints(
        incomingConstraints = INCOMING,
        modifier = Modifier.rcWidthIn(min = PAST_CONSTRAINTS_PX.toDp()),
        expectedConstraints = INCOMING.copy(minWidth = INCOMING.maxWidth),
      )
    }

  @Test
  fun aRequiredMinimumWidthPastConstraintsOverflowsAsFarAsConstraintsHold() =
    with(density) {
      assertConstraints(
        incomingConstraints = INCOMING,
        modifier = Modifier.rcRequiredWidthIn(min = PAST_CONSTRAINTS_PX.toDp()),
        expectedConstraints =
          INCOMING.copy(minWidth = LARGEST_CONSTRAINTS_PX, maxWidth = LARGEST_CONSTRAINTS_PX),
      )
    }

  @Test
  fun aRequiredMinimumHeightPastConstraintsOverflowsAsFarAsConstraintsHold() =
    with(density) {
      assertConstraints(
        incomingConstraints = INCOMING,
        modifier = Modifier.rcRequiredHeightIn(min = PAST_CONSTRAINTS_PX.toDp()),
        expectedConstraints =
          INCOMING.copy(minHeight = LARGEST_CONSTRAINTS_PX, maxHeight = LARGEST_CONSTRAINTS_PX),
      )
    }

  @Test
  fun anExactHeightKeepsItsHeightBesideAWideIncomingWidth() =
    with(density) {
      val childConstraints =
        constraintsFor(
          incoming = Constraints(maxWidth = WIDE_INCOMING_PX),
          modifier = Modifier.rcExactHeight(TALL_HEIGHT_PX.toDp()),
        )

      assertEquals(expected = TALL_HEIGHT_PX, actual = childConstraints.minHeight)
      assertEquals(expected = TALL_HEIGHT_PX, actual = childConstraints.maxHeight)
    }

  @Test
  fun aFlatFixedHeightKeepsItsHeightBesideAWideIncomingWidth() {
    val fixed = Constraints(maxWidth = WIDE_INCOMING_PX).rcFixHeight(TALL_HEIGHT_PX)

    assertEquals(expected = TALL_HEIGHT_PX, actual = fixed.minHeight)
    assertEquals(expected = TALL_HEIGHT_PX, actual = fixed.maxHeight)
  }

  @Test
  fun aFlatFixedHeightKeepsAWidthTheParentFixed() {
    val fixed = Constraints.fixedWidth(WIDE_INCOMING_PX).rcFixHeight(TALL_HEIGHT_PX)

    assertEquals(expected = WIDE_INCOMING_PX, actual = fixed.minWidth)
    assertEquals(expected = WIDE_INCOMING_PX, actual = fixed.maxWidth)
  }

  @Test
  fun aWideIncomingWidthAParentFixedKeepsItsWidthBesideAnExactHeight() =
    with(density) {
      val incoming = Constraints.fixedWidth(WIDE_INCOMING_PX)

      val childConstraints =
        constraintsFor(
          incoming = incoming,
          modifier = Modifier.rcExactHeight(TALL_HEIGHT_PX.toDp()),
        )

      assertEquals(expected = WIDE_INCOMING_PX, actual = childConstraints.minWidth)
      assertEquals(expected = WIDE_INCOMING_PX, actual = childConstraints.maxWidth)
    }

  @Test
  fun anExactSizePastIntOrInfiniteMeasuresAsTheLargestOneInUnboundedSpace() =
    with(density) {
      val unbounded = Constraints()
      val largest = LARGEST_CONSTRAINTS_PX.toDp()
      for (size in listOf(PAST_INT_FLOAT.dp, Dp.Infinity)) {
        assertEquals(
          expected = constraintsFor(incoming = unbounded, modifier = Modifier.width(largest)),
          actual = constraintsFor(incoming = unbounded, modifier = Modifier.rcExactWidth(size)),
          message = "width $size",
        )
        assertEquals(
          expected = constraintsFor(incoming = unbounded, modifier = Modifier.height(largest)),
          actual = constraintsFor(incoming = unbounded, modifier = Modifier.rcExactHeight(size)),
          message = "height $size",
        )
      }
    }

  @Test
  fun aRequiredWidthRangeMaximumPastConstraintsKeepsABoundedHeight() =
    with(density) {
      val incoming = Constraints(maxHeight = TALL_FIXED_HEIGHT_PX)

      val childConstraints =
        constraintsFor(
          incoming = incoming,
          modifier = Modifier.rcRequiredWidthIn(max = PAST_CONSTRAINTS_PX.toDp()),
        )

      assertEquals(expected = TALL_FIXED_HEIGHT_PX, actual = childConstraints.maxHeight)
    }

  @Test
  fun anExactWidthPastConstraintsKeepsAHeightTheParentFixed() =
    with(density) {
      val incoming = Constraints(minHeight = TALL_FIXED_HEIGHT_PX, maxHeight = TALL_FIXED_HEIGHT_PX)

      val childConstraints =
        constraintsFor(
          incoming = incoming,
          modifier = Modifier.rcExactWidth(PAST_CONSTRAINTS_PX.toDp()),
        )
      val flatConstraints = incoming.rcFixWidth(PAST_CONSTRAINTS_PX)

      assertEquals(expected = TALL_FIXED_HEIGHT_PX, actual = childConstraints.maxHeight)
      assertEquals(expected = TALL_FIXED_HEIGHT_PX, actual = flatConstraints.maxHeight)
    }

  @Test
  fun anExactWidthPastConstraintsClipsToWhatBesideAHeightTheParentFixed() =
    with(density) {
      val incoming = Constraints.fixedHeight(TALL_FIXED_HEIGHT_PX)

      val childConstraints =
        constraintsFor(
          incoming = incoming,
          modifier = Modifier.rcExactWidth(WIDTH_PAST_BESIDE_TALL_HEIGHT_PX.toDp()),
        )
      val flatConstraints = incoming.rcFixWidth(WIDTH_PAST_BESIDE_TALL_HEIGHT_PX)

      for (constraints in listOf(childConstraints, flatConstraints)) {
        assertEquals(expected = WIDTH_BESIDE_TALL_HEIGHT_PX, actual = constraints.minWidth)
        assertEquals(expected = WIDTH_BESIDE_TALL_HEIGHT_PX, actual = constraints.maxWidth)
        assertEquals(expected = TALL_FIXED_HEIGHT_PX, actual = constraints.minHeight)
        assertEquals(expected = TALL_FIXED_HEIGHT_PX, actual = constraints.maxHeight)
      }
    }

  @Test
  fun aRequiredWidthPastConstraintsKeepsAHeightTheParentFixedBesideAFixedWidth() =
    with(density) {
      val incoming = Constraints.fixed(width = PARENT_FIXED_WIDTH_PX, height = TALL_FIXED_HEIGHT_PX)

      val childConstraints =
        constraintsFor(
          incoming = incoming,
          modifier = Modifier.rcRequiredWidthIn(min = PAST_CONSTRAINTS_PX.toDp()),
        )

      assertEquals(expected = WIDTH_BESIDE_TALL_HEIGHT_PX, actual = childConstraints.minWidth)
      assertEquals(expected = WIDTH_BESIDE_TALL_HEIGHT_PX, actual = childConstraints.maxWidth)
      assertEquals(expected = TALL_FIXED_HEIGHT_PX, actual = childConstraints.minHeight)
      assertEquals(expected = TALL_FIXED_HEIGHT_PX, actual = childConstraints.maxHeight)
    }

  @Test
  fun aFlatFixedSizePastIntMeasuresAsTheLargestOneInUnboundedSpace() =
    with(density) {
      val unbounded = Constraints()
      val largest = LARGEST_CONSTRAINTS_PX.toDp()

      assertEquals(
        expected = constraintsFor(incoming = unbounded, modifier = Modifier.width(largest)),
        actual = unbounded.rcFixWidth(ROUNDED_PAST_INT_PX),
      )
      assertEquals(
        expected = constraintsFor(incoming = unbounded, modifier = Modifier.height(largest)),
        actual = unbounded.rcFixHeight(ROUNDED_PAST_INT_PX),
      )
    }

  @Test
  fun anExactWidthPastConstraintsReportsTheLargestIntrinsicWidth() =
    with(density) {
      val past = PAST_CONSTRAINTS_PX.toDp()
      val largest = LARGEST_CONSTRAINTS_PX.toDp()
      val intrinsicsOf = { modifier: Modifier ->
        var widths: Pair<Int, Int>? = null
        testIntrinsics(layout = { Box(modifier) { ContentWiderThanConstraints() } }) {
          minWidth,
          _,
          maxWidth,
          _ ->
          widths = minWidth(0) to maxWidth(0)
        }
        checkNotNull(widths)
      }

      assertEquals(
        expected = intrinsicsOf(Modifier.width(largest)),
        actual = intrinsicsOf(Modifier.rcExactWidth(past)),
      )
    }

  /** Content whose intrinsic width is [PAST_CONSTRAINTS_PX], more than a `Constraints` holds. */
  @Composable
  private fun ContentWiderThanConstraints() =
    Layout(
      content = {},
      measurePolicy =
        object : MeasurePolicy {
          override fun MeasureScope.measure(
            measurables: List<Measurable>,
            constraints: Constraints,
          ): MeasureResult = layout(width = constraints.minWidth, height = 0) {}

          override fun IntrinsicMeasureScope.minIntrinsicWidth(
            measurables: List<IntrinsicMeasurable>,
            height: Int,
          ) = PAST_CONSTRAINTS_PX

          override fun IntrinsicMeasureScope.maxIntrinsicWidth(
            measurables: List<IntrinsicMeasurable>,
            height: Int,
          ) = PAST_CONSTRAINTS_PX
        },
    )

  @Test
  fun aMinimumWidthPastConstraintsSizesAsTheLargestOneUnderIntrinsicSize() =
    with(density) {
      val past = PAST_CONSTRAINTS_PX.toDp()
      val largest = LARGEST_CONSTRAINTS_PX.toDp()
      for (intrinsic in IntrinsicSize.entries) {
        assertEquals(
          expected = sizeUnderIntrinsicWidth(intrinsic, Modifier.widthIn(min = largest)),
          actual = sizeUnderIntrinsicWidth(intrinsic, Modifier.rcWidthIn(min = past)),
          message = "widthIn under width($intrinsic)",
        )
        assertEquals(
          expected = sizeUnderIntrinsicWidth(intrinsic, Modifier.requiredWidthIn(min = largest)),
          actual = sizeUnderIntrinsicWidth(intrinsic, Modifier.rcRequiredWidthIn(min = past)),
          message = "requiredWidthIn under width($intrinsic)",
        )
      }
    }

  @Test
  fun aMinimumHeightPastConstraintsSizesAsTheLargestOneUnderIntrinsicSize() =
    with(density) {
      val past = PAST_CONSTRAINTS_PX.toDp()
      val largest = LARGEST_CONSTRAINTS_PX.toDp()
      for (intrinsic in IntrinsicSize.entries) {
        assertEquals(
          expected = sizeUnderIntrinsicHeight(intrinsic, Modifier.heightIn(min = largest)),
          actual = sizeUnderIntrinsicHeight(intrinsic, Modifier.rcHeightIn(min = past)),
          message = "heightIn under height($intrinsic)",
        )
        assertEquals(
          expected = sizeUnderIntrinsicHeight(intrinsic, Modifier.requiredHeightIn(min = largest)),
          actual = sizeUnderIntrinsicHeight(intrinsic, Modifier.rcRequiredHeightIn(min = past)),
          message = "requiredHeightIn under height($intrinsic)",
        )
      }
    }

  /** The constraints [modifier] hands its content when measured with [incoming]. */
  private fun constraintsFor(incoming: Constraints, modifier: Modifier): Constraints {
    val handed = Recorded<Constraints>()
    show {
      Layout(
        content = {
          Layout(modifier) { _, constraints ->
            handed.recorded = constraints
            layout(0, 0) {}
          }
        },
      ) { measurables, _ ->
        measurables.first().measure(incoming)
        layout(width = 0, height = 0) {}
      }
    }
    return checkNotNull(handed.recorded)
  }

  /** The size of a box with [modifier], holding a small box, in a parent of [intrinsic] width. */
  private fun sizeUnderIntrinsicWidth(intrinsic: IntrinsicSize, modifier: Modifier): IntSize =
    sizeInParent(parentModifier = Modifier.width(intrinsic), modifier = modifier)

  /** The size of a box with [modifier], holding a small box, in a parent of [intrinsic] height. */
  private fun sizeUnderIntrinsicHeight(intrinsic: IntrinsicSize, modifier: Modifier): IntSize =
    sizeInParent(parentModifier = Modifier.height(intrinsic), modifier = modifier)

  private fun sizeInParent(parentModifier: Modifier, modifier: Modifier): IntSize {
    val size = Recorded<IntSize>()
    show {
      Box(parentModifier) {
        Box(modifier.saveLayoutInfo(size = size, position = Recorded<Offset>())) {
          Box(Modifier.size(CHILD_SIDE))
        }
      }
    }
    return checkNotNull(size.recorded)
  }

  private companion object {
    /** Taller than the 8,190 px a `Constraints` leaves beside a width that needs 18 bits. */
    const val TALL_FIXED_HEIGHT_PX = 9_000

    /**
     * Constraints.kt packs the two sizes into 13/18, 15/16, 16/15 or 18/13 bits.
     * [TALL_FIXED_HEIGHT_PX] needs 15 (past 2^13 - 2), so the width beside it gets 16.
     */
    const val WIDTH_BITS_BESIDE_TALL_HEIGHT = 16

    /** 2^16 - 2 px: the widest a `Constraints` holds beside [TALL_FIXED_HEIGHT_PX]. */
    const val WIDTH_BESIDE_TALL_HEIGHT_PX = (1 shl WIDTH_BITS_BESIDE_TALL_HEIGHT) - 2

    /** Wider than [WIDTH_BESIDE_TALL_HEIGHT_PX], within what a width alone holds. */
    const val WIDTH_PAST_BESIDE_TALL_HEIGHT_PX = 100_000

    /** A width the parent fixes that a required width overrides, so it never reaches the child. */
    const val PARENT_FIXED_WIDTH_PX = 500

    /** What `roundToInt` makes of +inf or 3e9 px on the flattened path. */
    const val ROUNDED_PAST_INT_PX = Int.MAX_VALUE

    /** Bounded incoming constraints, smaller than the scene. */
    val INCOMING = Constraints(maxWidth = 300, maxHeight = 400)

    /** A width that needs 15 bits, leaving a `Constraints` 16 bits (65,534 px) of height. */
    const val WIDE_INCOMING_PX = 20_000

    /**
     * Past the 65,534 px [WIDE_INCOMING_PX] leaves the height, within what a height alone holds.
     */
    const val TALL_HEIGHT_PX = 100_000

    val CHILD_SIDE = 10.dp
  }
}
