package ee.schimke.composeai.rcplayer.compose

import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionScope
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.AbsoluteAlignment
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.layout.AlignmentLine
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.FirstBaseline
import androidx.compose.ui.layout.IntrinsicMeasurable
import androidx.compose.ui.layout.IntrinsicMeasureScope
import androidx.compose.ui.layout.LastBaseline
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.Measurable
import androidx.compose.ui.layout.MeasurePolicy
import androidx.compose.ui.layout.MeasureResult
import androidx.compose.ui.layout.MeasureScope
import androidx.compose.ui.layout.Placeable
import androidx.compose.ui.layout.layout
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.constrainHeight
import androidx.compose.ui.unit.constrainWidth
import androidx.compose.ui.unit.dp
import ee.schimke.composeai.rcplayer.protocol.RcAlignByModifier
import ee.schimke.composeai.rcplayer.protocol.RcCollapsiblePriorityModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionConstraintsModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightInModifier
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcWidthInModifier
import ee.schimke.composeai.rcplayer.runtime.RcLayoutNode
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.roundHalfUpToInt
import kotlin.math.max

@Composable
private fun RcLayoutChild(
  child: RcLayoutNode,
  state: RcPlayerState,
  textMeasurer: TextMeasurer,
  images: MutableMap<Int, ImageBitmap>,
  theme: Int,
  modifier: Modifier = Modifier,
) {
  Layout(
    modifier = modifier,
    content = {
      RenderLayoutNode(
        child,
        state = state,
        textMeasurer = textMeasurer,
        images = images,
        theme = theme,
      )
    },
  ) { measurables, constraints ->
    // Measured with the incoming constraints rather than a relaxed copy: the collapsible layout's
    // weight pass hands a weighted child exact constraints on the main axis, and the child's own
    // measure is what turns those into its painted size. Callers that want a preferred-size
    // measurement already pass relaxed constraints (`loose` / `childConstraints`).
    val placeable = measurables.singleOrNull()?.measure(constraints)
    val alignmentLines =
      buildMap<AlignmentLine, Int> {
        placeable
          ?.get(FirstBaseline)
          ?.takeUnless { it == AlignmentLine.Unspecified }
          ?.let { put(FirstBaseline, it) }
        placeable
          ?.get(LastBaseline)
          ?.takeUnless { it == AlignmentLine.Unspecified }
          ?.let { put(LastBaseline, it) }
      }
    layout(placeable?.width ?: 0, placeable?.height ?: 0, alignmentLines = alignmentLines) {
      placeable?.place(0, 0)
    }
  }
}

/**
 * A measure version 5 row or column: see [rcCompositionalLinear]. Each child is marked with its
 * wire index, so the zero-size node a GONE child publishes under inspection is no child of the
 * layout.
 */
@Composable
internal fun RcCompositionalLinearLayout(
  children: List<RcLayoutNode>,
  horizontal: Boolean,
  mainPositioning: Int,
  crossPositioning: Int,
  spacedBy: RcFloatWord,
  modifier: Modifier,
  state: RcPlayerState,
  textMeasurer: TextMeasurer,
  images: MutableMap<Int, ImageBitmap>,
  theme: Int,
) {
  val density = androidx.compose.ui.platform.LocalDensity.current
  val spacing = state.dpTypedPixels(state.resolve(spacedBy), density).finiteOr(0f)
  // A child's GONE is left to whether it is composed: one leaving through its visibility
  // transition still holds its place until it has gone.
  val specs = children.map { it.linearChild(horizontal, state, density, ownVisibility = false) }
  Layout(
    content = {
      children.forEachIndexed { index, child ->
        key(rcStableKey(child.componentId)) {
          RenderLayoutNode(
            child,
            modifier = Modifier.rcLinearChild(child.componentId),
            state = state,
            textMeasurer = textMeasurer,
            images = images,
            theme = theme,
          )
        }
      }
    },
    modifier = modifier,
    measurePolicy =
      object : MeasurePolicy {
        override fun MeasureScope.measure(
          measurables: List<Measurable>,
          constraints: Constraints,
        ): MeasureResult =
          rcCompositionalLinear(
            measurables,
            constraints,
            horizontal,
            mainPositioning,
            crossPositioning,
            spacing.roundHalfUpToInt(),
            specs,
            alignLine = { alignBy, placeable -> rcAlignByLine(alignBy, state) { placeable[it] } },
          )

        // Compose's default intrinsics measure every child at its own intrinsic size, which adds
        // weighted children up rather than sizing them by their shares.
        private fun intrinsic(
          measurables: List<IntrinsicMeasurable>,
          queryHorizontal: Boolean,
          max: Boolean,
          cross: Int,
        ): Int =
          rcCompositionalLinearIntrinsic(
            measurables,
            specs,
            horizontal,
            mainPositioning,
            spacing.roundHalfUpToInt(),
            queryHorizontal,
            max,
            cross,
          )

        override fun IntrinsicMeasureScope.minIntrinsicWidth(
          measurables: List<IntrinsicMeasurable>,
          height: Int,
        ): Int = intrinsic(measurables, queryHorizontal = true, max = false, cross = height)

        override fun IntrinsicMeasureScope.maxIntrinsicWidth(
          measurables: List<IntrinsicMeasurable>,
          height: Int,
        ): Int = intrinsic(measurables, queryHorizontal = true, max = true, cross = height)

        override fun IntrinsicMeasureScope.minIntrinsicHeight(
          measurables: List<IntrinsicMeasurable>,
          width: Int,
        ): Int = intrinsic(measurables, queryHorizontal = false, max = false, cross = width)

        override fun IntrinsicMeasureScope.maxIntrinsicHeight(
          measurables: List<IntrinsicMeasurable>,
          width: Int,
        ): Int = intrinsic(measurables, queryHorizontal = false, max = true, cross = width)
      },
  )
}

/**
 * A measure version 5 flow: see [rcCompositionalFlow]. Each child is marked with its component id,
 * as in [RcCompositionalLinearLayout], and sits behind a placement gate the flow's measure shuts
 * when the child overflows its last line, so a child that is not placed also takes no taps.
 */
@Composable
internal fun RcCompositionalFlowLayout(
  node: RcLayoutNode.Flow,
  modifier: Modifier,
  state: RcPlayerState,
  textMeasurer: TextMeasurer,
  images: MutableMap<Int, ImageBitmap>,
  theme: Int,
) {
  val children = node.content.children
  val density = androidx.compose.ui.platform.LocalDensity.current
  val spacing = state.dpTypedPixels(state.resolve(node.operation.spacedBy), density).finiteOr(0f)
  val specs = children.map { it.linearChild(true, state, density, ownVisibility = false) }
  val parentGate = LocalRcPlacementGate.current
  val gates =
    remember(children.size, parentGate) { List(children.size) { RcPlacementGate(parentGate) } }
  Layout(
    content = {
      children.forEachIndexed { index, child ->
        key(rcStableKey(child.componentId)) {
          CompositionLocalProvider(LocalRcPlacementGate provides gates[index]) {
            RenderLayoutNode(
              child,
              modifier = Modifier.rcLinearChild(child.componentId),
              state = state,
              textMeasurer = textMeasurer,
              images = images,
              theme = theme,
            )
          }
        }
      }
    },
    modifier = modifier,
  ) { measurables, constraints ->
    rcCompositionalFlow(
      measurables,
      constraints,
      mainPositioning = androidXRowMainPosition(node.operation.horizontalPositioning),
      crossPositioning = androidXVerticalPosition(node.operation.verticalPositioning),
      spacing = spacing.roundHalfUpToInt(),
      maxItemsInEachRow = node.operation.maxItemsInEachRow,
      maxLines = node.operation.maxLines,
      children = specs,
      alignLine = { alignBy, placeable -> rcAlignByLine(alignBy, state) { placeable[it] } },
      overflowed = { index, overflowed -> gates.getOrNull(index)?.drop(this, overflowed) },
    )
  }
}

/** What a measure version 5 linear layout needs to know of its child [this]. */
private fun RcLayoutNode.linearChild(
  horizontal: Boolean,
  state: RcPlayerState,
  density: Density,
  ownVisibility: Boolean,
): RcLinearChild {
  val type = if (horizontal) modifiers.width?.type else modifiers.height?.type
  val value = if (horizontal) modifiers.width?.value else modifiers.height?.value
  val weight =
    if (type == RcDimensionType.WEIGHT && value != null) {
      state.resolve(value).let { if (it > 0f && it.isFinite()) it else 0f }
    } else 0f
  val priority =
    modifiers.collapsiblePriority
      ?.takeIf {
        it.orientation ==
          if (horizontal) RcCollapsiblePriorityModifier.HORIZONTAL
          else RcCollapsiblePriorityModifier.VERTICAL
      }
      ?.let { state.resolve(it.priority) } ?: Float.MAX_VALUE
  val gone =
    ownVisibility &&
      modifiers.visibility?.let { androidXVisibility(state.integer(it.visibilityId) ?: 0) == 0 } ==
        true
  return RcLinearChild(
    key = componentId,
    weight = weight,
    alignBy = modifiers.alignBy,
    priority = priority,
    minimumCost = if (weight > 0f) explicitMinimumCost(horizontal, state, density) else 0f,
    sameAxisCollapsible =
      if (horizontal) this is RcLayoutNode.CollapsibleRow
      else this is RcLayoutNode.CollapsibleColumn,
    gone = gone,
  )
}

/**
 * `CompositionalLinearMeasure.computeExplicitMinCost`: the main-axis space a weighted child asks
 * for outright, its paddings plus its largest `widthIn`/`heightIn`/`required*` minimum.
 */
private fun RcLayoutNode.explicitMinimumCost(
  horizontal: Boolean,
  state: RcPlayerState,
  density: Density,
): Float {
  fun constraintPixels(word: RcFloatWord): Float {
    val value = state.resolve(word)
    if (!(value >= 0f) || !value.isFinite()) return 0f
    return rcDimensionConstraintDp(value, density.density, state.document.header.densityBehavior) *
      density.density
  }
  var minimum = 0f
  modifiers.ordered.asReversed().forEach { operation ->
    when (operation) {
      is RcPaddingModifier -> {
        val (first, second) =
          if (horizontal) operation.left to operation.right else operation.top to operation.bottom
        minimum +=
          state.dpTypedPixels(state.resolve(first), density).coerceAtLeast(0f) +
            state.dpTypedPixels(state.resolve(second), density).coerceAtLeast(0f)
      }
      is RcWidthInModifier ->
        if (horizontal) minimum = maxOf(minimum, constraintPixels(operation.minimum))
      is RcHeightInModifier ->
        if (!horizontal) minimum = maxOf(minimum, constraintPixels(operation.minimum))
      is RcDimensionConstraintsModifier -> {
        val matches =
          if (horizontal)
            operation.type == RcDimensionConstraintsModifier.HORIZONTAL ||
              operation.type == RcDimensionConstraintsModifier.REQUIRED_HORIZONTAL
          else
            operation.type == RcDimensionConstraintsModifier.VERTICAL ||
              operation.type == RcDimensionConstraintsModifier.REQUIRED_VERTICAL
        if (matches) minimum = maxOf(minimum, constraintPixels(operation.minimum))
      }
      else -> Unit
    }
  }
  return minimum
}

private fun resolveAlignByAnchor(
  modifier: RcAlignByModifier?,
  placeable: androidx.compose.ui.layout.Placeable,
  state: RcPlayerState,
): Float =
  when (modifier?.line?.referencedId) {
    null -> modifier?.line?.value ?: 0f
    RcAlignByModifier.FIRST_BASELINE_ID ->
      placeable[FirstBaseline].takeUnless { it == AlignmentLine.Unspecified }?.toFloat() ?: 0f
    RcAlignByModifier.LAST_BASELINE_ID ->
      placeable[LastBaseline].takeUnless { it == AlignmentLine.Unspecified }?.toFloat() ?: 0f
    else -> state.resolve(modifier.line)
  }

/** AndroidX RowLayout aligns all children, including unanchored ones, to the maximum anchor. */
internal fun alignByCrossPositions(
  totalSize: Int,
  maximumChildSize: Int,
  verticalPositioning: Int,
  anchors: List<Float>,
): IntArray {
  val maximumAnchor = anchors.maxOrNull() ?: 0f
  val base =
    when (androidXVerticalPosition(verticalPositioning)) {
      2 -> (totalSize - maximumChildSize) / 2f
      5 -> (totalSize - maximumChildSize).toFloat()
      else -> 0f
    }
  return IntArray(anchors.size) { index ->
    (base + maximumAnchor - anchors[index]).roundHalfUpToInt()
  }
}

internal enum class RcCollapseOrientation {
  Horizontal,
  Vertical,
}

@Composable
internal fun RcCollapsibleLayout(
  children: List<RcLayoutNode>,
  orientation: RcCollapseOrientation,
  collapse: RcCollapse,
  mainPositioning: Int,
  crossPositioning: Int,
  spacing: Int,
  modifier: Modifier,
  state: RcPlayerState,
  textMeasurer: TextMeasurer,
  images: MutableMap<Int, ImageBitmap>,
  theme: Int,
) {
  // One gate per child, which this layout's measure opens or shuts: a child it drops stays
  // composed (and measured) but is not placed.
  val parentGate = LocalRcPlacementGate.current
  val gates =
    remember(children.size, parentGate) { List(children.size) { RcPlacementGate(parentGate) } }
  // Measure version 5: `CompositionalLinearMeasure.measureCollapsible`.
  val compositional = state.compositionalMeasure()
  val density = androidx.compose.ui.platform.LocalDensity.current
  val specs =
    if (compositional) {
      children.map {
        it.linearChild(
          orientation == RcCollapseOrientation.Horizontal,
          state,
          density,
          ownVisibility = true,
        )
      }
    } else emptyList()
  Layout(
    content = {
      children.forEachIndexed { index, child ->
        key(rcStableKey(child.componentId)) {
          CompositionLocalProvider(LocalRcPlacementGate provides gates[index]) {
            // Keep one measurable per wire child even when its visibility modifier resolves to
            // gone.
            RcLayoutChild(
              child,
              state,
              textMeasurer,
              images,
              theme,
              modifier = if (compositional) Modifier.rcLinearChild(child.componentId) else Modifier,
            )
          }
        }
      }
    },
    modifier = modifier,
  ) { measurables, constraints ->
    if (compositional) {
      return@Layout rcCompositionalCollapsible(
        measurables,
        constraints,
        horizontal = orientation == RcCollapseOrientation.Horizontal,
        mainPositioning,
        crossPositioning,
        spacing,
        specs,
        alignLine = { alignBy, placeable -> rcAlignByLine(alignBy, state) { placeable[it] } },
        dropped = { index, dropped -> gates.getOrNull(index)?.drop(this, dropped) },
        collapsed = { collapse.collapse(this, it) },
      )
    }
    val childConstraints = constraints.copy(minWidth = 0, minHeight = 0)
    val weights = children.map { child ->
      val weightWord =
        if (orientation == RcCollapseOrientation.Horizontal) {
          child.modifiers.width?.takeIf { it.type == RcDimensionType.WEIGHT }?.value
        } else {
          child.modifiers.height?.takeIf { it.type == RcDimensionType.WEIGHT }?.value
        }
      // A weight that does not resolve to a number leaves the child unweighted (0 here), as in
      // a row or column; see [rcChildWeight].
      weightWord?.let { state.resolve(it).finiteOr(0f).coerceAtLeast(0f) } ?: 0f
    }
    // AndroidX measures an unweighted child before the fit test and leaves a weighted one
    // unmeasured — zero on the main axis — until the leftover space is distributed, so a weight
    // can never push an unweighted sibling out of the container.
    //
    // The fit test is against the child's *natural* size, so it measures with the main axis
    // unbounded — `computeVisibleChildren` passes `Float.MAX_VALUE` there. Measuring within the
    // container instead clamps an oversized child to exactly the space available, so it always
    // "fits": a 100 px child in a 60 px row was kept and drawn squeezed to 60 rather than dropped.
    // A kept child fits by construction, so its unbounded measurement is also its final one.
    val fitConstraints =
      if (orientation == RcCollapseOrientation.Horizontal) {
        childConstraints.copy(maxWidth = Constraints.Infinity)
      } else {
        childConstraints.copy(maxHeight = Constraints.Infinity)
      }
    val placeables = arrayOfNulls<Placeable>(measurables.size)
    measurables.forEachIndexed { index, measurable ->
      if (weights[index] <= 0f) placeables[index] = measurable.measure(fitConstraints)
    }
    val mainSizes = placeables.map {
      when {
        it == null -> 0
        orientation == RcCollapseOrientation.Horizontal -> it.width
        else -> it.height
      }
    }
    val priorities = children.map { child ->
      val priority = child.modifiers.collapsiblePriority
      val expectedOrientation =
        if (orientation == RcCollapseOrientation.Horizontal) {
          RcCollapsiblePriorityModifier.HORIZONTAL
        } else {
          RcCollapsiblePriorityModifier.VERTICAL
        }
      if (priority?.orientation == expectedOrientation) state.resolve(priority.priority)
      else Float.MAX_VALUE
    }
    val maximumMain =
      if (orientation == RcCollapseOrientation.Horizontal) constraints.maxWidth
      else constraints.maxHeight
    val retained = selectCollapsibleChildren(mainSizes, priorities, maximumMain)
    gates.forEachIndexed { index, gate -> gate.drop(this, !retained[index]) }
    val retainedIndices = retained.indices.filter { retained[it] }
    // A GONE child measures zero on the main axis, so it always "fits" and is always retained; it
    // still shows nothing. The container collapses when nothing it kept is visible.
    collapse.collapse(
      this,
      retainedIndices.none { index ->
        val visibility = children[index].modifiers.visibility
        visibility == null || androidXVisibility(state.integer(visibility.visibilityId) ?: 0) != 0
      },
    )
    // Distribute the main-axis space the retained unweighted children left, in proportion to each
    // retained weighted child's weight, and measure those children at their share.
    val totalWeight =
      retainedIndices.fold(0f) { total, index ->
        if (weights[index] > 0f) total + weights[index] else total
      }
    if (totalWeight > 0f) {
      // The gaps are laid out between the retained children, so they come out of the space the
      // weights divide — the vendored reference charges `neededSpacing` into `usedUnweighted` the
      // same way. Without this the shares fill the whole axis, the container constrains the result,
      // and the last child is clipped by exactly the total gap.
      val gaps = spacing * (retainedIndices.size - 1).coerceAtLeast(0)
      val usedUnweighted =
        retainedIndices.fold(gaps) { used, index ->
          if (weights[index] <= 0f) used + mainSizes[index] else used
        }
      val remaining = (maximumMain - usedUnweighted).coerceAtLeast(0)
      retainedIndices.forEach { index ->
        if (weights[index] <= 0f) return@forEach
        val share = (remaining * (weights[index] / totalWeight)).toInt().coerceAtLeast(0)
        placeables[index] =
          measurables[index].measure(
            if (orientation == RcCollapseOrientation.Horizontal) {
              childConstraints.copy(minWidth = share, maxWidth = share)
            } else {
              childConstraints.copy(minHeight = share, maxHeight = share)
            },
          )
      }
    }
    val retainedMainSizes =
      retainedIndices
        .map { index ->
          val placeable = requireNotNull(placeables[index])
          if (orientation == RcCollapseOrientation.Horizontal) placeable.width else placeable.height
        }
        .toIntArray()
    val retainedCrossSize =
      retainedIndices.maxOfOrNull { index ->
        val placeable = requireNotNull(placeables[index])
        if (orientation == RcCollapseOrientation.Horizontal) placeable.height else placeable.width
      } ?: 0
    val naturalMain =
      retainedMainSizes.sum() + spacing * (retainedMainSizes.size - 1).coerceAtLeast(0)
    val width =
      constraints.constrainWidth(
        if (orientation == RcCollapseOrientation.Horizontal) naturalMain else retainedCrossSize,
      )
    val height =
      constraints.constrainHeight(
        if (orientation == RcCollapseOrientation.Horizontal) retainedCrossSize else naturalMain,
      )
    val mainAvailable = if (orientation == RcCollapseOrientation.Horizontal) width else height
    val mainPositions =
      arrangeLinear(
        mainAvailable,
        retainedMainSizes,
        mainPositioning,
        spacing,
        reverse =
          orientation == RcCollapseOrientation.Horizontal && layoutDirection == LayoutDirection.Rtl,
      )
    val alignedCrossPositions =
      if (
        orientation == RcCollapseOrientation.Horizontal &&
          retainedIndices.any { children[it].modifiers.alignBy != null }
      ) {
        val retainedAnchors = retainedIndices.map { index ->
          resolveAlignByAnchor(
            children[index].modifiers.alignBy,
            requireNotNull(placeables[index]),
            state,
          )
        }
        alignByCrossPositions(height, retainedCrossSize, crossPositioning, retainedAnchors)
      } else {
        null
      }
    layout(width, height) {
      retainedIndices.forEachIndexed { retainedIndex, childIndex ->
        val placeable = requireNotNull(placeables[childIndex])
        val crossAvailable = if (orientation == RcCollapseOrientation.Horizontal) height else width
        val crossSize =
          if (orientation == RcCollapseOrientation.Horizontal) placeable.height else placeable.width
        val crossPosition =
          alignedCrossPositions?.get(retainedIndex)
            ?: arrangeLinear(
              crossAvailable,
              intArrayOf(crossSize),
              crossPositioning,
              spacing = 0,
              reverse =
                orientation == RcCollapseOrientation.Vertical &&
                  layoutDirection == LayoutDirection.Rtl,
            )[0]
        if (orientation == RcCollapseOrientation.Horizontal) {
          placeable.place(mainPositions[retainedIndex], crossPosition)
        } else {
          placeable.place(crossPosition, mainPositions[retainedIndex])
        }
      }
    }
  }
}

/** Whether a collapsible layout kept none of its children on its last measure. */
internal class RcCollapse {
  /** The verdict of the last measure pass that was not a lookahead: what composition reads. */
  var collapsed by mutableStateOf(false)
    private set

  /**
   * The verdict of the last lookahead measure. A plain field: only the lookahead pass of
   * [goneWhenCollapsed] reads it, straight after the measure that writes it.
   */
  var lookaheadCollapsed = false
    private set

  /**
   * Records the verdict of a measure in [scope]'s pass. The lookahead and the approach pass measure
   * at different sizes while the bounds animate, and can disagree: writing both into one state
   * invalidated each pass from the other, and the two re-measured each other without end.
   */
  fun collapse(scope: androidx.compose.ui.layout.IntrinsicMeasureScope, collapsed: Boolean) {
    if (scope.isLookingAhead) lookaheadCollapsed = collapsed else this.collapsed = collapsed
  }

  /** The verdict for a measure in [scope]'s pass. */
  fun collapsedIn(scope: androidx.compose.ui.layout.IntrinsicMeasureScope): Boolean =
    if (scope.isLookingAhead) lookaheadCollapsed else collapsed
}

/**
 * Whether a collapsible layout's child is dropped: still composed and measured, but not placed, so
 * nothing in it can be tapped. Written by that layout's measure, read where a click is reported.
 */
internal class RcPlacementGate(private val parent: RcPlacementGate?) {
  var dropped by mutableStateOf(false)
    private set

  /**
   * Records whether a measure in [scope]'s pass dropped the child. Only a pass that is not a
   * lookahead counts: it is what is placed, and so what can be tapped (see [RcCollapse.collapse]).
   */
  fun drop(scope: androidx.compose.ui.layout.IntrinsicMeasureScope, dropped: Boolean) {
    if (!scope.isLookingAhead) this.dropped = dropped
  }

  /** Dropped here or by an enclosing collapsible layout. */
  val hidden: Boolean
    get() = dropped || parent?.hidden == true
}

internal val LocalRcPlacementGate = compositionLocalOf<RcPlacementGate?> { null }

/**
 * Makes a collapsible layout that kept nothing GONE: no space in its parent and nothing drawn,
 * background included.
 *
 * AndroidX's `computeVisibleChildren` marks the container itself GONE when no child fits, so it
 * contributes nothing to its parent and paints nothing. Only the collapsible's own measure knows
 * that, and it runs *inside* the size and decoration modifiers — an exact `width(60)` outside it
 * would still claim 60 px and the background would still paint across them. This sits outside the
 * whole chain: it measures the component, which is where the verdict is written, and then declines
 * to place it at all.
 */
internal fun Modifier.goneWhenCollapsed(collapse: RcCollapse): Modifier =
  layout { measurable, constraints ->
    val placeable = measurable.measure(constraints)
    if (collapse.collapsedIn(this)) layout(0, 0) {}
    else layout(placeable.width, placeable.height) { placeable.place(0, 0) }
  }

/** AndroidX alpha18 priority sort and first-overflow cutoff; spacing is deliberately excluded. */
internal fun selectCollapsibleChildren(
  mainSizes: List<Int>,
  priorities: List<Float>,
  maximumMain: Int,
): BooleanArray {
  require(mainSizes.size == priorities.size)
  val retained = BooleanArray(mainSizes.size)
  val ranked =
    mainSizes.indices.sortedWith { left, right -> (priorities[right] - priorities[left]).toInt() }
  var used = 0
  for (index in ranked) {
    if (used + mainSizes[index] > maximumMain) break
    retained[index] = true
    used += mainSizes[index]
  }
  return retained
}

internal fun RcTextLayout.composeTextAlign(): TextAlign = androidXTextAlign(textAlign)

internal fun androidXTextAlign(alignmentAndFlags: Int): TextAlign =
  when (val alignment = RcTextLayout.alignmentOf(alignmentAndFlags)) {
    RcTextLayout.ALIGN_LEFT -> TextAlign.Left
    RcTextLayout.ALIGN_RIGHT -> TextAlign.Right
    RcTextLayout.ALIGN_CENTER -> TextAlign.Center
    // AndroidPaintContext maps this alignment field to ALIGN_NORMAL. CoreText's property 17 is
    // the independent switch that enables inter-word/inter-character justification.
    RcTextLayout.ALIGN_JUSTIFY -> TextAlign.Start
    RcTextLayout.ALIGN_END -> TextAlign.End
    // ALIGN_START, and any value AndroidX does not name (the Lean oracle golds write 0): CoreText's
    // alignment switch falls through to its default, which places the run at the start.
    else -> TextAlign.Start
  }

internal fun RcTextLayout.composeTextOverflow(): TextOverflow = androidXTextOverflow(overflow)

internal fun androidXTextOverflow(value: Int): TextOverflow =
  when (value) {
    RcTextLayout.OVERFLOW_VISIBLE -> TextOverflow.Visible
    RcTextLayout.OVERFLOW_ELLIPSIS -> TextOverflow.Ellipsis
    RcTextLayout.OVERFLOW_START_ELLIPSIS -> TextOverflow.StartEllipsis
    RcTextLayout.OVERFLOW_MIDDLE_ELLIPSIS -> TextOverflow.MiddleEllipsis
    // OVERFLOW_CLIP, and any value AndroidX does not name (the Lean oracle golds write 0):
    // CoreText clips whatever is not VISIBLE or an ellipsis.
    else -> TextOverflow.Clip
  }

internal fun androidXMaxLines(overflow: Int, maxLines: Int): Int =
  if (
    maxLines > 1 &&
      (overflow == RcTextLayout.OVERFLOW_CLIP || overflow == RcTextLayout.OVERFLOW_VISIBLE)
  ) {
    Int.MAX_VALUE
  } else {
    maxLines
  }

// A `CoreText` composes and measures through a couple of dozen of these lookups. Each scans the
// style list from the end in place: `filterIsInstance` first would allocate a filtered copy of the
// list per lookup, on every recomposition and measure of every text.
private inline fun <reified T : RcTextStyleProperty> List<RcTextStyleProperty>.lastProperty(
  id: Int,
): T? = lastOrNull { it is T && it.id == id } as T?

/**
 * How a shared element's copies fit its moving bounds while a version transition morphs it. A
 * container is laid out again at each size in between, so what it holds reflows. A text keeps its
 * own size, anchored as it is aligned: laid out again in between, a text whose words differ in the
 * two versions (a slide's title, a counter) wraps or clips at each width it passes and reads as
 * neither.
 */
@OptIn(ExperimentalSharedTransitionApi::class)
internal fun RcLayoutNode.sharedResizeMode(): SharedTransitionScope.ResizeMode {
  val align =
    when (this) {
      is RcLayoutNode.Text -> androidXTextAlign(operation.textAlign)
      is RcLayoutNode.CoreText ->
        androidXTextAlign(resolvedStyle.intProperty(9, RcTextLayout.ALIGN_LEFT))
      else -> return SharedTransitionScope.ResizeMode.RemeasureToBounds
    }
  val alignment =
    when (align) {
      TextAlign.Center -> Alignment.Center
      TextAlign.Right -> AbsoluteAlignment.CenterRight
      TextAlign.Left -> AbsoluteAlignment.CenterLeft
      TextAlign.End -> Alignment.CenterEnd
      else -> Alignment.CenterStart
    }
  return SharedTransitionScope.ResizeMode.scaleToBounds(ContentScale.None, alignment)
}

internal fun List<RcTextStyleProperty>.intProperty(id: Int, default: Int): Int =
  lastProperty<RcTextStyleProperty.IntValue>(id)?.value ?: default

internal fun List<RcTextStyleProperty>.floatProperty(id: Int, default: Float): RcFloatWord =
  lastProperty<RcTextStyleProperty.FloatValue>(id)?.value ?: RcFloatWord.literal(default)

internal fun List<RcTextStyleProperty>.booleanProperty(id: Int, default: Boolean): Boolean =
  lastProperty<RcTextStyleProperty.BooleanValue>(id)?.value ?: default

internal fun List<RcTextStyleProperty>.intArrayProperty(id: Int): List<Int> =
  lastProperty<RcTextStyleProperty.IntArrayValue>(id)?.values.orEmpty()

internal fun List<RcTextStyleProperty>.floatArrayProperty(id: Int): List<RcFloatWord> =
  lastProperty<RcTextStyleProperty.FloatArrayValue>(id)?.values.orEmpty()

/** Mirrors Component.Visibility, including the override-bit precedence used by AndroidX. */
internal fun androidXVisibility(value: Int): Int =
  when {
    value and 32 == 32 -> 1
    value and 16 == 16 -> 0
    value and 64 == 64 -> 2
    value == 1 -> 1
    value == 2 -> 2
    else -> 0
  }

/**
 * AndroidX's horizontal cross-axis switch: `BoxLayout`, `FitBoxLayout` and `ColumnLayout` handle
 * START (1), CENTER (2) and END (3), and every other value — 0 for "unset", or anything a newer or
 * odder producer writes — falls to the switch's default, which leaves the child at x = 0. The
 * player resolves those to START rather than refusing the document.
 */
internal fun androidXHorizontalPosition(value: Int): Int = if (value in 1..3) value else 1

/**
 * AndroidX's vertical cross-axis switch: `BoxLayout`, `FitBoxLayout`, `RowLayout` and `FlowLayout`
 * handle TOP (4), CENTER (2) and BOTTOM (5); every other value — including 0 and END (3), which is
 * a horizontal constant — falls to the default, y = 0. Resolved to TOP.
 */
internal fun androidXVerticalPosition(value: Int): Int =
  if (value == 2 || value == 4 || value == 5) value else 4

/**
 * `RowLayout`'s main-axis switch handles START, CENTER, END and the three SPACE_ values; TOP (4),
 * BOTTOM (5) and anything else fall to the default, tx = 0, which is START.
 */
internal fun androidXRowMainPosition(value: Int): Int =
  if (value in 1..3 || value in 6..8) value else 1

/**
 * `ColumnLayout`'s main-axis switch handles TOP, CENTER, BOTTOM and the three SPACE_ values; START
 * (1), END (3) and anything else fall to the default, ty = 0, which is TOP.
 */
internal fun androidXColumnMainPosition(value: Int): Int =
  if (value == 2 || value in 4..8) value else 4

internal fun boxAlignment(horizontal: Int, vertical: Int): Alignment =
  // Out-of-table values, 0 ("unset") included, resolve to the start/top that AndroidX's
  // `BoxLayout.internalLayoutMeasure` switch defaults leave a child at. See
  // [androidXHorizontalPosition] and [androidXVerticalPosition].
  when (androidXHorizontalPosition(horizontal) to androidXVerticalPosition(vertical)) {
    1 to 4 -> Alignment.TopStart
    2 to 4 -> Alignment.TopCenter
    3 to 4 -> Alignment.TopEnd
    1 to 2 -> Alignment.CenterStart
    2 to 2 -> Alignment.Center
    3 to 2 -> Alignment.CenterEnd
    1 to 5 -> Alignment.BottomStart
    2 to 5 -> Alignment.BottomCenter
    else -> Alignment.BottomEnd
  }

internal fun rowAlignment(vertical: Int): Alignment.Vertical =
  when (androidXVerticalPosition(vertical)) {
    2 -> Alignment.CenterVertically
    5 -> Alignment.Bottom
    else -> Alignment.Top
  }

internal fun columnAlignment(horizontal: Int): Alignment.Horizontal =
  when (androidXHorizontalPosition(horizontal)) {
    2 -> Alignment.CenterHorizontally
    3 -> Alignment.End
    else -> Alignment.Start
  }

internal class RcHorizontalArrangement(
  private val positioning: Int,
  private val visualSpacing: Dp,
  override val spacing: Dp = visualSpacing,
) : Arrangement.Horizontal {
  override fun Density.arrange(
    totalSize: Int,
    sizes: IntArray,
    layoutDirection: LayoutDirection,
    outPositions: IntArray,
  ) {
    arrangeLinear(
      totalSize,
      sizes,
      positioning,
      visualSpacing.roundToPx(),
      reverse = layoutDirection == LayoutDirection.Rtl,
      outPositions = outPositions,
    )
  }
}

internal class RcVerticalArrangement(private val positioning: Int, override val spacing: Dp) :
  Arrangement.Vertical {
  override fun Density.arrange(totalSize: Int, sizes: IntArray, outPositions: IntArray) {
    arrangeLinear(
      totalSize,
      sizes,
      positioning,
      spacing.roundToPx(),
      reverse = false,
      outPositions = outPositions,
    )
  }
}

/** Whether [positioning] is AndroidX's SPACE_BETWEEN, SPACE_EVENLY or SPACE_AROUND. */
internal fun isSpaceArrangement(positioning: Int): Boolean = positioning in 6..8

/**
 * The spacing a measure version 5 row or column measures and places with: `spacedBy`, except under
 * a SPACE_* arrangement, which distributes the free space instead (`CompositionalLinearMeasure
 * .effectiveMeasureSpacing`).
 */
internal fun compositionalSpacing(positioning: Int, spacing: Dp): Dp =
  if (isSpaceArrangement(positioning) || !(spacing.value > 0f)) 0.dp else spacing

/**
 * AndroidX `CompositionalLinearMeasure.placeLinear` main-axis positions, which follow Compose's
 * `Arrangement`: [spacing] is the measured gap (none under SPACE_*), SPACE_BETWEEN with one child
 * starts it, and the SPACE_* gaps never go negative.
 */
internal fun arrangeCompositional(
  totalSize: Int,
  sizes: IntArray,
  positioning: Int,
  spacing: Int,
  reverse: Boolean,
  outPositions: IntArray = IntArray(sizes.size),
): IntArray {
  require(outPositions.size >= sizes.size)
  if (sizes.isEmpty()) return outPositions
  val count = sizes.size
  val sum = sizes.sum().toFloat()
  val gap = if (isSpaceArrangement(positioning)) 0f else spacing.coerceAtLeast(0).toFloat()
  val gaps = gap * (count - 1)
  val free = (totalSize - sum).coerceAtLeast(0f)
  var step = gap
  val start =
    when (positioning) {
      2 -> (totalSize - (sum + gaps)) / 2f
      3,
      5 -> totalSize - (sum + gaps)
      6 -> {
        step = if (count > 1) free / (count - 1) else 0f
        0f
      }
      7 -> {
        step = free / (count + 1)
        step
      }
      8 -> {
        step = free / count
        step / 2f
      }
      else -> 0f
    }
  var current = start
  sizes.forEachIndexed { index, size ->
    val position = current.roundHalfUpToInt()
    outPositions[index] = if (reverse) totalSize - position - size else position
    current += size + step
  }
  return outPositions
}

/** AndroidX fields that are pixels in LEGACY/PIXELS documents and dp in DP documents. */
internal fun rcDpTypedPixels(value: Float, density: Float, densityBehavior: Int): Float =
  if (densityBehavior == RcHeader.DENSITY_BEHAVIOR_DP) value * density else value

/**
 * A `CoreText` / `TextLayout` font size, as remote-core's `updateVariables` resolves it: a literal
 * is dp-typed in a DP document and scaled by the host density, while a variable is taken as the
 * pixels it evaluates to. A size `Paint` ignores is Android's default ([rcTextSizePixels]).
 */
internal fun rcTextFontSizePixels(
  word: RcFloatWord,
  resolved: Float,
  density: Float,
  densityBehavior: Int,
): Float {
  val pixels =
    if (word.isNaNEncoded) resolved else rcDpTypedPixels(resolved, density, densityBehavior)
  return rcTextSizePixels(pixels)
}

internal fun RcPlayerState.textFontSizePixels(word: RcFloatWord, density: Density): Float =
  rcTextFontSizePixels(word, resolve(word), density.density, document.header.densityBehavior)

internal fun RcPlayerState.dpTypedPixels(value: Float, density: Density): Float =
  rcDpTypedPixels(value, density.density, document.header.densityBehavior)

internal fun RcPlayerState.dpTypedDp(value: Float, density: Density): Dp =
  with(density) { dpTypedPixels(value, density).toDp() }

/** DimensionIn is the exception: AndroidX treats LEGACY and DP as dp, PIXELS as pixels. */
internal fun rcDimensionConstraintDp(value: Float, density: Float, densityBehavior: Int): Float =
  if (densityBehavior == RcHeader.DENSITY_BEHAVIOR_PIXELS) value / density else value

/** AndroidX RowLayout/ColumnLayout positioning, including its additive spacedBy behaviour. */
internal fun arrangeLinear(
  totalSize: Int,
  sizes: IntArray,
  positioning: Int,
  spacing: Int,
  reverse: Boolean,
  outPositions: IntArray = IntArray(sizes.size),
): IntArray {
  require(outPositions.size >= sizes.size)
  if (sizes.isEmpty()) return outPositions
  val childSize = sizes.sum().toFloat()
  val contentSize = childSize + spacing * (sizes.size - 1)
  var distributedGap = 0f
  var current =
    when (positioning) {
      // 0 is "unset": a container that states no positioning preference arranges from the start,
      // the same as the explicit start value (1 horizontally, 4 vertically).
      0,
      1,
      4 -> 0f
      2 -> (totalSize - contentSize) / 2f
      3,
      5 -> totalSize - contentSize
      6 -> {
        if (sizes.size > 1) distributedGap = (totalSize - childSize) / (sizes.size - 1)
        if (sizes.size == 1) (totalSize - contentSize) / 2f else 0f
      }
      7 -> {
        distributedGap = (totalSize - childSize) / (sizes.size + 1)
        distributedGap
      }
      8 -> {
        distributedGap = (totalSize - childSize) / sizes.size
        distributedGap / 2f
      }
      // Callers resolve out-of-table values per axis first (see [androidXRowMainPosition] and
      // [androidXColumnMainPosition]); anything still unknown starts at the origin, as AndroidX's
      // switch default does.
      else -> 0f
    }
  sizes.forEachIndexed { index, size ->
    val position = current.roundHalfUpToInt()
    outPositions[index] = if (reverse) totalSize - position - size else position
    current += size + spacing
    if (positioning in 6..8) current += distributedGap
  }
  return outPositions
}
