package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * A minimum past what a Compose `Constraints` holds takes the space there is, as AndroidX's
 * `min(maxWidth, size)` does (`LegacyMeasurePolicy.java:45-48` at androidx 4cd983e99fe1), so it
 * measures as Compose's `fillMaxWidth` / `fillMaxHeight`.
 */
class RcSizePastConstraintsTest : RcSizeLayoutTest() {
  @Test
  fun aRequiredMinimumWidthPastConstraintsTakesTheIncomingMaximum() =
    with(density) {
      assertConstraints(
        incomingConstraints = INCOMING,
        modifier = Modifier.rcRequiredWidthIn(min = PAST_CONSTRAINTS_PX.toDp()),
        expectedConstraints = INCOMING.copy(minWidth = INCOMING.maxWidth),
      )
    }

  @Test
  fun aRequiredMinimumHeightPastConstraintsTakesTheIncomingMaximum() =
    with(density) {
      assertConstraints(
        incomingConstraints = INCOMING,
        modifier = Modifier.rcRequiredHeightIn(min = PAST_CONSTRAINTS_PX.toDp()),
        expectedConstraints = INCOMING.copy(minHeight = INCOMING.maxHeight),
      )
    }

  @Test
  fun aMinimumWidthPastConstraintsSizesAsFillMaxWidthUnderIntrinsicSize() =
    with(density) {
      val minimum = PAST_CONSTRAINTS_PX.toDp()
      for (intrinsic in IntrinsicSize.entries) {
        val fill = sizeUnderIntrinsicWidth(intrinsic, Modifier.fillMaxWidth())

        assertEquals(fill, sizeUnderIntrinsicWidth(intrinsic, Modifier.rcWidthIn(min = minimum)))
        assertEquals(
          fill,
          sizeUnderIntrinsicWidth(intrinsic, Modifier.rcRequiredWidthIn(min = minimum)),
        )
      }
    }

  @Test
  fun aMinimumHeightPastConstraintsSizesAsFillMaxHeightUnderIntrinsicSize() =
    with(density) {
      val minimum = PAST_CONSTRAINTS_PX.toDp()
      for (intrinsic in IntrinsicSize.entries) {
        val fill = sizeUnderIntrinsicHeight(intrinsic, Modifier.fillMaxHeight())

        assertEquals(fill, sizeUnderIntrinsicHeight(intrinsic, Modifier.rcHeightIn(min = minimum)))
        assertEquals(
          fill,
          sizeUnderIntrinsicHeight(intrinsic, Modifier.rcRequiredHeightIn(min = minimum)),
        )
      }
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
    /** 2^20 px: past the 2^18 a `Constraints` axis holds, and well within an `Int`. */
    const val PAST_CONSTRAINTS_PX = 1 shl (CONSTRAINTS_SIZE_BITS + 2)

    /** Bounded incoming constraints, smaller than the scene. */
    val INCOMING = Constraints(maxWidth = 300, maxHeight = 400)

    val CHILD_SIDE = 10.dp
  }
}
