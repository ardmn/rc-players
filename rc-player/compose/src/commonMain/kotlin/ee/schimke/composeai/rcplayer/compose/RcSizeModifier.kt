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
// https://cs.android.com/androidx/platform/frameworks/support/+/1bfc7665b7c6:compose/foundation/foundation-layout/src/commonMain/kotlin/androidx/compose/foundation/layout/Size.kt
// Changed: Constraints come from rcConstraints, a min past Constraints fills, a negative size is 0.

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
import androidx.compose.ui.unit.isSpecified

/**
 * Compose's `width`, `height`, `widthIn`, `heightIn` and their `required` forms for any size: a
 * size past what `Constraints` holds takes the space there is, as AndroidX's `min(maxWidth, size)`
 * does: `remote-core/.../managers/policies/LegacyMeasurePolicy.java:45-48` at androidx
 * 4cd983e99fe1.
 */
internal fun Modifier.rcSize(
  minWidth: Dp = Dp.Unspecified,
  maxWidth: Dp = Dp.Unspecified,
  minHeight: Dp = Dp.Unspecified,
  maxHeight: Dp = Dp.Unspecified,
  enforceIncoming: Boolean = true,
): Modifier = this.then(RcSizeElement(minWidth, maxWidth, minHeight, maxHeight, enforceIncoming))

/** Compose's `width(width)`: an exact width of any size. */
internal fun Modifier.rcExactWidth(width: Dp): Modifier = rcSize(minWidth = width, maxWidth = width)

/** Compose's `height(height)`: an exact height of any size. */
internal fun Modifier.rcExactHeight(height: Dp): Modifier =
  rcSize(minHeight = height, maxHeight = height)

/**
 * `Constraints` as near the bounds as Compose can hold, the width first: one axis keeps up to
 * 262,142 px and the other what is left (8,190 px when the width needs all of it). Bounds it can
 * hold come back as they are.
 */
internal fun rcConstraints(minWidth: Int, maxWidth: Int, minHeight: Int, maxHeight: Int) =
  Constraints.fitPrioritizingWidth(minWidth, maxWidth, minHeight, maxHeight)

private data class RcSizeElement(
  val minWidth: Dp,
  val maxWidth: Dp,
  val minHeight: Dp,
  val maxHeight: Dp,
  val enforceIncoming: Boolean,
) : ModifierNodeElement<RcSizeNode>() {
  override fun create() = RcSizeNode(this)

  override fun update(node: RcSizeNode) {
    node.element = this
  }
}

/**
 * A size's bounds in pixels, [Constraints.Infinity] for none: `SizeNode.targetConstraints`. A min
 * past what `Constraints` holds (from 262,143 px, +inf) is 0 here and [fillsWidth] / [fillsHeight]:
 * it takes the space there is, as AndroidX's `min(maxWidth, size)` does.
 */
private class RcSizeBounds(
  val minWidth: Int,
  val maxWidth: Int,
  val minHeight: Int,
  val maxHeight: Int,
  val fillsWidth: Boolean,
  val fillsHeight: Boolean,
) {
  val hasFixedWidth: Boolean
    get() = !fillsWidth && minWidth == maxWidth

  val hasFixedHeight: Boolean
    get() = !fillsHeight && minHeight == maxHeight

  /** The min to measure with: the incoming max for a filling one, while that is bounded. */
  fun measureMinWidth(incoming: Constraints): Int =
    if (fillsWidth) fillPixels(incoming.maxWidth, maxWidth) else minWidth

  fun measureMinHeight(incoming: Constraints): Int =
    if (fillsHeight) fillPixels(incoming.maxHeight, maxHeight) else minHeight

  fun constrainWidth(width: Int) = width.coerceIn(minWidth, maxWidth)

  fun constrainHeight(height: Int) = height.coerceIn(minHeight, maxHeight)
}

/** The largest size a `Constraints` holds on one axis; a larger min fills. */
private val LARGEST_CONSTRAINT_PIXELS =
  rcConstraints(Constraints.Infinity - 1, Constraints.Infinity - 1, 0, 0).maxWidth

/**
 * A filling min: the incoming [incomingMax] within the size's own [max]; in unbounded space (a
 * scroll) the largest a `Constraints` holds, as large as it can be and still finite.
 */
private fun fillPixels(incomingMax: Int, max: Int): Int =
  minOf(incomingMax, max).takeIf { it != Constraints.Infinity } ?: LARGEST_CONSTRAINT_PIXELS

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
    val maxWidth = element.maxWidth.pixels() ?: Constraints.Infinity
    val maxHeight = element.maxHeight.pixels() ?: Constraints.Infinity
    // Compose's SizeNode drops an unbounded min; here it fills (RcSizeBounds).
    val minWidth = element.minWidth.pixels()?.coerceIn(0, maxWidth) ?: 0
    val minHeight = element.minHeight.pixels()?.coerceIn(0, maxHeight) ?: 0
    val fillsWidth = minWidth > LARGEST_CONSTRAINT_PIXELS
    val fillsHeight = minHeight > LARGEST_CONSTRAINT_PIXELS
    return RcSizeBounds(
      minWidth = if (fillsWidth) 0 else minWidth,
      maxWidth = maxWidth,
      minHeight = if (fillsHeight) 0 else minHeight,
      maxHeight = maxHeight,
      fillsWidth = fillsWidth,
      fillsHeight = fillsHeight,
    )
  }

  override fun MeasureScope.measure(
    measurable: Measurable,
    constraints: Constraints,
  ): MeasureResult {
    val target = boundsInPixels()
    val minWidth = target.measureMinWidth(constraints)
    val minHeight = target.measureMinHeight(constraints)
    val childConstraints =
      if (element.enforceIncoming) {
        // `Constraints.constrain`: the size, within the incoming bounds.
        rcConstraints(
          minWidth.coerceIn(constraints.minWidth, constraints.maxWidth),
          target.maxWidth.coerceIn(constraints.minWidth, constraints.maxWidth),
          minHeight.coerceIn(constraints.minHeight, constraints.maxHeight),
          target.maxHeight.coerceIn(constraints.minHeight, constraints.maxHeight),
        )
      } else {
        fun ownIfSpecified(dp: Dp, own: Int, incoming: Int) = if (dp.isSpecified) own else incoming
        rcConstraints(
          ownIfSpecified(
            element.minWidth,
            minWidth,
            constraints.minWidth.coerceAtMost(target.maxWidth),
          ),
          ownIfSpecified(
            element.maxWidth,
            target.maxWidth,
            constraints.maxWidth.coerceAtLeast(target.minWidth),
          ),
          ownIfSpecified(
            element.minHeight,
            minHeight,
            constraints.minHeight.coerceAtMost(target.maxHeight),
          ),
          ownIfSpecified(
            element.maxHeight,
            target.maxHeight,
            constraints.maxHeight.coerceAtLeast(target.minHeight),
          ),
        )
      }
    val placeable = measurable.measure(childConstraints)
    return layout(placeable.width, placeable.height) { placeable.placeRelative(0, 0) }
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
