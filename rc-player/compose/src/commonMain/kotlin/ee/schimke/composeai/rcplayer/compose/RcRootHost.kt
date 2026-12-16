package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.Measurable
import androidx.compose.ui.layout.MeasureResult
import androidx.compose.ui.layout.MeasureScope
import androidx.compose.ui.node.LayoutModifierNode
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.constrainHeight
import androidx.compose.ui.unit.constrainWidth

/**
 * The minimum size the host pins the player to, handed from the layout the root sits in to the root
 * itself.
 *
 * AndroidX's `RootLayoutComponent` is always the size of its view. A root that took its size from
 * its content instead reported the size of whatever the document laid out under it: a pass-through
 * `StateLayout` (120x80 in a 300x200 player) or a `CollapsibleColumn` that kept none of its
 * children, and so went GONE (0x0). The root therefore takes the host's minimum on every axis it
 * does not size itself — which, for a host that pins the player (`min == max`, `fillMaxSize()`), is
 * the whole viewport — and still wraps under a host that leaves it free.
 *
 * It cannot simply receive the host's constraints: the root's bounds animation sits outside this
 * minimum, and an animated size below a minimum would be coerced up to it and centred. So the host
 * relaxes the minimum for the root's chain, as a `Box` does, and the root re-applies it *inside*
 * the animation, which then eases toward the filled size like any other component's.
 *
 * Snapshot state, so a host whose minimum changes while its maximum does not still remeasures the
 * root: the child's constraints alone would not change, and Compose would keep its measurement.
 */
internal class RcHostMinimum {
  var width by mutableIntStateOf(0)
  var height by mutableIntStateOf(0)
}

internal val LocalRcHostMinimum = staticCompositionLocalOf<RcHostMinimum?> { null }

/**
 * Places [content] at the origin, measured with the host's minimum relaxed, and records that
 * minimum in [minimum] for the root to take back (see [RcHostMinimum]). Otherwise a `Box`: as large
 * as the largest child, within the host's constraints.
 */
@Composable
internal fun RcRootHost(
  modifier: Modifier,
  minimum: RcHostMinimum,
  content: @Composable () -> Unit,
) {
  Layout(content, modifier) { measurables, constraints ->
    minimum.width = constraints.minWidth
    minimum.height = constraints.minHeight
    val relaxed = constraints.copy(minWidth = 0, minHeight = 0)
    val placeables = measurables.map { it.measure(relaxed) }
    val width = constraints.constrainWidth(placeables.maxOfOrNull { it.width } ?: 0)
    val height = constraints.constrainHeight(placeables.maxOfOrNull { it.height } ?: 0)
    layout(width, height) { placeables.forEach { it.place(0, 0) } }
  }
}

/**
 * Raises the incoming minimum to the host's [minimum] on the axes the root does not size itself, so
 * a root with no width of its own fills a host that pins its width, as AndroidX's root fills its
 * view.
 */
internal fun Modifier.fillRcHostMinimum(
  minimum: RcHostMinimum?,
  fillWidth: Boolean,
  fillHeight: Boolean,
): Modifier =
  if (minimum == null || (!fillWidth && !fillHeight)) this
  else this.then(RcFillHostMinimumElement(minimum, fillWidth, fillHeight))

/** The constraints [fillRcHostMinimum] measures the root under. */
internal fun Constraints.withHostMinimum(
  minWidth: Int,
  minHeight: Int,
  fillWidth: Boolean,
  fillHeight: Boolean,
): Constraints =
  copy(
    minWidth =
      if (fillWidth) maxOf(this.minWidth, minWidth.coerceAtMost(maxWidth)) else this.minWidth,
    minHeight =
      if (fillHeight) maxOf(this.minHeight, minHeight.coerceAtMost(maxHeight)) else this.minHeight,
  )

private data class RcFillHostMinimumElement(
  val minimum: RcHostMinimum,
  val fillWidth: Boolean,
  val fillHeight: Boolean,
) : ModifierNodeElement<RcFillHostMinimumNode>() {
  override fun create() = RcFillHostMinimumNode(minimum, fillWidth, fillHeight)

  override fun update(node: RcFillHostMinimumNode) {
    node.minimum = minimum
    node.fillWidth = fillWidth
    node.fillHeight = fillHeight
  }
}

private class RcFillHostMinimumNode(
  var minimum: RcHostMinimum,
  var fillWidth: Boolean,
  var fillHeight: Boolean,
) : Modifier.Node(), LayoutModifierNode {
  override fun MeasureScope.measure(
    measurable: Measurable,
    constraints: Constraints,
  ): MeasureResult {
    val placeable =
      measurable.measure(
        constraints.withHostMinimum(minimum.width, minimum.height, fillWidth, fillHeight),
      )
    return layout(placeable.width, placeable.height) { placeable.place(0, 0) }
  }
}
