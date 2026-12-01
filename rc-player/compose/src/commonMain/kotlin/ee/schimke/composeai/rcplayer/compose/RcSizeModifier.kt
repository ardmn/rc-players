/*
 * Copyright 2019 The Android Open Source Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

// Ported from Compose's SizeNode, which throws on a size Constraints can't hold:
// https://cs.android.com/androidx/platform/frameworks/support/+/66ea9cc404a4:compose/foundation/foundation-layout/src/commonMain/kotlin/androidx/compose/foundation/layout/Size.kt

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.IntrinsicMeasurable
import androidx.compose.ui.layout.IntrinsicMeasureScope
import androidx.compose.ui.layout.Measurable
import androidx.compose.ui.layout.MeasureResult
import androidx.compose.ui.layout.MeasureScope
import androidx.compose.ui.node.LayoutModifierNode
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.constrainHeight
import androidx.compose.ui.unit.constrainWidth
import androidx.compose.ui.unit.isSpecified

/**
 * Compose's `width`, `height`, `widthIn`, `heightIn` and `required` forms for any size, as
 * AndroidX's default EnforceConstraintsMeasurePolicy measures it (4cd983e99fe1
 * BaseModernMeasurePolicy.java:57-73, 349-357).
 */
internal fun Modifier.rcSize(
  minWidth: Dp = Dp.Unspecified,
  maxWidth: Dp = Dp.Unspecified,
  minHeight: Dp = Dp.Unspecified,
  maxHeight: Dp = Dp.Unspecified,
  enforceIncoming: Boolean = true,
): Modifier =
  this.then(
    RcSizeElement(
      minWidth = minWidth,
      maxWidth = maxWidth,
      minHeight = minHeight,
      maxHeight = maxHeight,
      enforceIncoming = enforceIncoming,
    ),
  )

/** Compose's `width(width)`: an exact width of any size. */
internal fun Modifier.rcExactWidth(width: Dp): Modifier = rcSize(minWidth = width, maxWidth = width)

/** Compose's `height(height)`: an exact height of any size. */
internal fun Modifier.rcExactHeight(height: Dp): Modifier =
  rcSize(minHeight = height, maxHeight = height)

/**
 * `Constraints` as near the bounds as Compose can hold: the width, or with [heightFirst] the
 * height, keeps up to 262,142 px and the other axis what is left (8,190 px at the least). Bounds it
 * can hold come back as they are.
 */
internal fun rcConstraints(
  minWidth: Int,
  maxWidth: Int,
  minHeight: Int,
  maxHeight: Int,
  heightFirst: Boolean = false,
): Constraints =
  if (heightFirst) {
    Constraints.fitPrioritizingHeight(
      minWidth = minWidth,
      maxWidth = maxWidth,
      minHeight = minHeight,
      maxHeight = maxHeight,
    )
  } else {
    Constraints.fitPrioritizingWidth(
      minWidth = minWidth,
      maxWidth = maxWidth,
      minHeight = minHeight,
      maxHeight = maxHeight,
    )
  }

private data class RcSizeElement(
  val minWidth: Dp,
  val maxWidth: Dp,
  val minHeight: Dp,
  val maxHeight: Dp,
  val enforceIncoming: Boolean,
) : ModifierNodeElement<RcSizeNode>() {
  val setsWidth: Boolean
    get() = minWidth.isSpecified || maxWidth.isSpecified

  val setsHeight: Boolean
    get() = minHeight.isSpecified || maxHeight.isSpecified

  /** Only a height is set, so the height keeps the bits when both cannot fit a `Constraints`. */
  val setsOnlyHeight: Boolean
    get() = !setsWidth

  override fun create() = RcSizeNode(this)

  override fun update(node: RcSizeNode) {
    node.element = this
  }
}

/**
 * A size's bounds in pixels, [Constraints.Infinity] for none: `SizeNode.targetConstraints`, with a
 * min past what `Constraints` holds (from 262,143 px, +inf) at the largest it holds.
 */
private class RcSizeBounds(
  val minWidth: Int,
  val maxWidth: Int,
  val minHeight: Int,
  val maxHeight: Int,
) {
  val hasFixedWidth: Boolean
    get() = minWidth == maxWidth

  val hasFixedHeight: Boolean
    get() = minHeight == maxHeight

  fun constrainWidth(width: Int) = width.coerceIn(minimumValue = minWidth, maximumValue = maxWidth)

  fun constrainHeight(height: Int) =
    height.coerceIn(minimumValue = minHeight, maximumValue = maxHeight)
}

/**
 * These constraints with the width fixed at [width] within them; past what they hold (+inf reads as
 * Int.MAX_VALUE) it is the largest width they hold.
 */
internal fun Constraints.rcFixWidth(width: Int): Constraints {
  val fixedWidth =
    constrainWidth(width.coerceIn(minimumValue = 0, maximumValue = LARGEST_CONSTRAINT_PIXELS))
  return rcConstraints(
    minWidth = fixedWidth,
    maxWidth = fixedWidth,
    minHeight = minHeight,
    maxHeight = maxHeight,
    heightFirst = keepsHeightFirst(sizeSetsOnlyHeight = false),
  )
}

/** [rcFixWidth] for the height. */
internal fun Constraints.rcFixHeight(height: Int): Constraints {
  val fixedHeight =
    constrainHeight(height.coerceIn(minimumValue = 0, maximumValue = LARGEST_CONSTRAINT_PIXELS))
  return rcConstraints(
    minWidth = minWidth,
    maxWidth = maxWidth,
    minHeight = fixedHeight,
    maxHeight = fixedHeight,
    heightFirst = keepsHeightFirst(sizeSetsOnlyHeight = true),
  )
}

/**
 * Whether the height keeps its bits when both axes can't fit one `Constraints`: an axis these
 * incoming constraints fix comes first, else the axis the size sets. A fixed axis the size
 * overrides ([widthOverridden], [heightOverridden]) never reaches the child, so it doesn't count.
 * So a size past what fits beside a fixed height is clipped on its own axis (the node is laid out
 * at that height); AndroidX clips neither axis.
 */
private fun Constraints.keepsHeightFirst(
  sizeSetsOnlyHeight: Boolean,
  widthOverridden: Boolean = false,
  heightOverridden: Boolean = false,
): Boolean =
  when {
    hasFixedWidth && !widthOverridden -> false
    hasFixedHeight && !heightOverridden -> true
    else -> sizeSetsOnlyHeight
  }

/** The largest size a `Constraints` holds on one axis. */
private val LARGEST_CONSTRAINT_PIXELS =
  rcConstraints(
      minWidth = Constraints.Infinity - 1,
      maxWidth = Constraints.Infinity - 1,
      minHeight = 0,
      maxHeight = 0,
    )
    .maxWidth

private class RcSizeNode(element: RcSizeElement) : Modifier.Node(), LayoutModifierNode {
  var element: RcSizeElement = element

  private fun Density.boundsInPixels(): RcSizeBounds {
    // `roundToPx` reads -inf as Constraints.Infinity too, so a negative size is 0 first.
    fun Dp.pixels(): Int? =
      when {
        !isSpecified -> null
        value < 0f -> 0
        else -> roundToPx()
      }
    // A range max past what Constraints holds is none, as +inf is; an exact size (min == max) stays
    // a bound at the largest it holds, though `roundToPx` reads +inf and 2^31 px as Infinity.
    fun Dp.maxPixels(min: Dp): Int {
      val pixels = pixels() ?: return Constraints.Infinity
      return when {
        this == min -> pixels.coerceAtMost(LARGEST_CONSTRAINT_PIXELS)
        pixels > LARGEST_CONSTRAINT_PIXELS -> Constraints.Infinity
        else -> pixels
      }
    }
    val maxWidth = element.maxWidth.maxPixels(min = element.minWidth)
    val maxHeight = element.maxHeight.maxPixels(min = element.minHeight)
    // Compose's SizeNode drops an unbounded min; here it is the largest Constraints holds, which
    // a required size keeps past the incoming max, as AndroidX's required min wins over that max.
    val minWidth = element.minWidth.pixels()?.coerceIn(minimumValue = 0, maximumValue = maxWidth)
    val minHeight = element.minHeight.pixels()?.coerceIn(minimumValue = 0, maximumValue = maxHeight)
    return RcSizeBounds(
      minWidth = minWidth?.coerceAtMost(LARGEST_CONSTRAINT_PIXELS) ?: 0,
      maxWidth = maxWidth,
      minHeight = minHeight?.coerceAtMost(LARGEST_CONSTRAINT_PIXELS) ?: 0,
      maxHeight = maxHeight,
    )
  }

  override fun MeasureScope.measure(
    measurable: Measurable,
    constraints: Constraints,
  ): MeasureResult {
    val target = boundsInPixels()
    val heightFirst =
      constraints.keepsHeightFirst(
        sizeSetsOnlyHeight = element.setsOnlyHeight,
        widthOverridden = !element.enforceIncoming && element.setsWidth,
        heightOverridden = !element.enforceIncoming && element.setsHeight,
      )
    val childConstraints =
      if (element.enforceIncoming) {
        // `Constraints.constrain`: the size, within the incoming bounds.
        rcConstraints(
          minWidth = constraints.constrainWidth(target.minWidth),
          maxWidth = constraints.constrainWidth(target.maxWidth),
          minHeight = constraints.constrainHeight(target.minHeight),
          maxHeight = constraints.constrainHeight(target.maxHeight),
          heightFirst = heightFirst,
        )
      } else {
        fun ownIfSpecified(sizeBound: Dp, ownPixels: Int, incomingPixels: Int) =
          if (sizeBound.isSpecified) ownPixels else incomingPixels
        rcConstraints(
          minWidth =
            ownIfSpecified(
              sizeBound = element.minWidth,
              ownPixels = target.minWidth,
              incomingPixels = constraints.minWidth.coerceAtMost(target.maxWidth),
            ),
          maxWidth =
            ownIfSpecified(
              sizeBound = element.maxWidth,
              ownPixels = target.maxWidth,
              incomingPixels = constraints.maxWidth.coerceAtLeast(target.minWidth),
            ),
          minHeight =
            ownIfSpecified(
              sizeBound = element.minHeight,
              ownPixels = target.minHeight,
              incomingPixels = constraints.minHeight.coerceAtMost(target.maxHeight),
            ),
          maxHeight =
            ownIfSpecified(
              sizeBound = element.maxHeight,
              ownPixels = target.maxHeight,
              incomingPixels = constraints.maxHeight.coerceAtLeast(target.minHeight),
            ),
          heightFirst = heightFirst,
        )
      }
    val placeable = measurable.measure(childConstraints)
    return layout(width = placeable.width, height = placeable.height) {
      placeable.placeRelative(x = 0, y = 0)
    }
  }

  override fun IntrinsicMeasureScope.minIntrinsicWidth(
    measurable: IntrinsicMeasurable,
    height: Int,
  ): Int {
    val target = boundsInPixels()
    if (target.hasFixedWidth) return target.maxWidth
    val childHeight = if (element.enforceIncoming) height else target.constrainHeight(height)
    return target.constrainWidth(measurable.minIntrinsicWidth(childHeight))
  }

  override fun IntrinsicMeasureScope.maxIntrinsicWidth(
    measurable: IntrinsicMeasurable,
    height: Int,
  ): Int {
    val target = boundsInPixels()
    if (target.hasFixedWidth) return target.maxWidth
    val childHeight = if (element.enforceIncoming) height else target.constrainHeight(height)
    return target.constrainWidth(measurable.maxIntrinsicWidth(childHeight))
  }

  override fun IntrinsicMeasureScope.minIntrinsicHeight(
    measurable: IntrinsicMeasurable,
    width: Int,
  ): Int {
    val target = boundsInPixels()
    if (target.hasFixedHeight) return target.maxHeight
    val childWidth = if (element.enforceIncoming) width else target.constrainWidth(width)
    return target.constrainHeight(measurable.minIntrinsicHeight(childWidth))
  }

  override fun IntrinsicMeasureScope.maxIntrinsicHeight(
    measurable: IntrinsicMeasurable,
    width: Int,
  ): Int {
    val target = boundsInPixels()
    if (target.hasFixedHeight) return target.maxHeight
    val childWidth = if (element.enforceIncoming) width else target.constrainWidth(width)
    return target.constrainHeight(measurable.maxIntrinsicHeight(childWidth))
  }
}
