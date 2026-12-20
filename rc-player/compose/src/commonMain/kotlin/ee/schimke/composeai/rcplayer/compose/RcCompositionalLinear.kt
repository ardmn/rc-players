package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.IntrinsicMeasurable
import androidx.compose.ui.layout.Measurable
import androidx.compose.ui.layout.MeasureResult
import androidx.compose.ui.layout.MeasureScope
import androidx.compose.ui.layout.ParentDataModifier
import androidx.compose.ui.layout.Placeable
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import ee.schimke.composeai.rcplayer.protocol.RcAlignByModifier
import ee.schimke.composeai.rcplayer.runtime.roundHalfUpToInt

/**
 * The measure version 5 row, column and collapsible layouts: AndroidX `remote-core`'s
 * `CompositionalLinearMeasure`, which follows Compose's `RowColumnMeasurePolicy`.
 *
 * Compose's own `Row` and `Column` get most of it right, but count every child they hold, and a
 * component this player keeps composed while GONE (a collapsible's children, or the zero-size node
 * a GONE component publishes under inspection) is not a child of the reference's layout at all: it
 * takes no gap and no share. So the children say which wire child they are ([rcLinearChild]), and a
 * measurable that says nothing is placed at the origin and otherwise ignored.
 */
internal class RcLinearChild(
  /** What the child's measurable is marked with ([rcLinearChild]): its component id. */
  val key: Int,
  /** The main-axis `WEIGHT`, or 0 for an unweighted child (`getMainWeight`). */
  val weight: Float,
  val alignBy: RcAlignByModifier?,
  /** The child's collapsible priority on the container's axis; [Float.MAX_VALUE] for none. */
  val priority: Float = Float.MAX_VALUE,
  /** What a weighted child needs at least on the main axis (`computeExplicitMinCost`). */
  val minimumCost: Float = 0f,
  /** A collapsible on the container's own axis: probed with the space left, not unbounded. */
  val sameAxisCollapsible: Boolean = false,
  /** GONE by its own visibility: no gap, no share, nothing kept. */
  val gone: Boolean = false,
)

/**
 * Which wire child of a measure version 5 linear layout a measurable is, by its component id rather
 * than its place, so inserting a child does not change every later child's modifier and recompose
 * it. Equal by [key] for the same reason.
 */
private class RcLinearChildKey(val key: Int) : ParentDataModifier {
  override fun Density.modifyParentData(parentData: Any?): Any = this@RcLinearChildKey

  override fun equals(other: Any?): Boolean = other is RcLinearChildKey && other.key == key

  override fun hashCode(): Int = key
}

/** Marks the measurable of the wire child [RcLinearChild.key] [key] of a linear layout. */
internal fun Modifier.rcLinearChild(key: Int): Modifier = this then RcLinearChildKey(key)

/**
 * The wire index of each of [measurables], or null for one that is no wire child. They come in
 * composition order, which is wire order, so a component id that two children share is matched
 * occurrence by occurrence.
 */
private fun wireIndices(
  measurables: List<IntrinsicMeasurable>,
  children: List<RcLinearChild>,
): List<Int?> {
  val byKey = HashMap<Int, ArrayDeque<Int>>()
  children.forEachIndexed { index, child ->
    byKey.getOrPut(child.key) { ArrayDeque() }.addLast(index)
  }
  return measurables.map { measurable ->
    (measurable.parentData as? RcLinearChildKey)?.let { byKey[it.key]?.removeFirstOrNull() }
  }
}

private class RcLinearEntry(
  val measurable: Measurable,
  val child: RcLinearChild,
  var placeable: Placeable?,
)

private fun axisConstraints(
  horizontal: Boolean,
  mainMin: Int,
  mainMax: Int,
  crossMin: Int,
  crossMax: Int,
): Constraints =
  if (horizontal) Constraints(mainMin, mainMax, crossMin, crossMax)
  else Constraints(crossMin, crossMax, mainMin, mainMax)

private fun Placeable.main(horizontal: Boolean): Int = if (horizontal) width else height

private fun Placeable.cross(horizontal: Boolean): Int = if (horizontal) height else width

/** The spacing measure version 5 measures with: none under a SPACE_* arrangement. */
private fun effectiveSpacing(mainPositioning: Int, spacing: Int): Int =
  if (isSpaceArrangement(mainPositioning)) 0 else spacing.coerceAtLeast(0)

/**
 * `CompositionalLinearMeasure.measureLinear` and `placeLinear` over [measurables], the children
 * [children] describes by wire index.
 */
internal fun MeasureScope.rcCompositionalLinear(
  measurables: List<Measurable>,
  constraints: Constraints,
  horizontal: Boolean,
  mainPositioning: Int,
  crossPositioning: Int,
  spacing: Int,
  children: List<RcLinearChild>,
  alignLine: (RcAlignByModifier, Placeable) -> Float,
): MeasureResult {
  val entries = ArrayList<RcLinearEntry>(measurables.size)
  val others = ArrayList<Measurable>()
  val indices = wireIndices(measurables, children)
  measurables.forEachIndexed { position, measurable ->
    val child = indices[position]?.let(children::getOrNull)
    if (child == null || child.gone) others += measurable
    else entries += RcLinearEntry(measurable, child, null)
  }
  return linear(
    entries,
    others,
    constraints,
    horizontal,
    mainPositioning,
    crossPositioning,
    spacing,
    alignLine,
  )
}

/**
 * `CompositionalLinearMeasure.computeLinearIntrinsic`: a measure version 5 row's or column's
 * intrinsic size on [queryHorizontal], given [cross] on the other axis ([Constraints.Infinity] for
 * none). [max] picks the children's maximum intrinsics rather than their minimum.
 *
 * Along the layout's own axis a weighted child is not simply added: it asks for the space that
 * would give *it* its intrinsic size at its share, so the weighted children together need the
 * largest `intrinsic / weight` times the total weight — Compose's `RowColumnMeasurePolicy` sums
 * them the same way. Across the axis each unweighted child is asked at its intrinsic main size, and
 * each weighted one at its share of what the unweighted children and the gaps leave of [cross].
 *
 * A GONE child, and a measurable that is no wire child, is no part of the layout here either: no
 * size, no gap.
 */
internal fun rcCompositionalLinearIntrinsic(
  measurables: List<IntrinsicMeasurable>,
  children: List<RcLinearChild>,
  horizontal: Boolean,
  mainPositioning: Int,
  spacing: Int,
  queryHorizontal: Boolean,
  max: Boolean,
  cross: Int,
): Int {
  val sp = effectiveSpacing(mainPositioning, spacing)
  val indices = wireIndices(measurables, children)
  val active =
    measurables.indices.mapNotNull { position ->
      val child = indices[position]?.let(children::getOrNull)
      if (child == null || child.gone) null else measurables[position] to child
    }
  val gaps = if (active.size > 1) sp * (active.size - 1) else 0
  if (horizontal == queryHorizontal) {
    var fixedMain = 0
    var weightUnit = 0f
    var totalWeight = 0f
    active.forEach { (measurable, child) ->
      val size = measurable.intrinsic(queryHorizontal, max, cross)
      if (child.weight > 0f) {
        totalWeight += child.weight
        weightUnit = maxOf(weightUnit, size / child.weight)
      } else {
        fixedMain += size
      }
    }
    return fixedMain + (weightUnit * totalWeight).roundHalfUpToInt() + gaps
  }

  var fixedMain = 0
  var maxCross = 0
  var totalWeight = 0f
  active.forEach { (measurable, child) ->
    if (child.weight > 0f) {
      totalWeight += child.weight
      return@forEach
    }
    val main = measurable.intrinsic(horizontal, max, Constraints.Infinity)
    fixedMain += main
    maxCross = maxOf(maxCross, measurable.intrinsic(queryHorizontal, max, main))
  }
  if (totalWeight > 0f) {
    val bounded = cross != Constraints.Infinity
    val remaining = if (bounded) (cross - fixedMain - gaps).coerceAtLeast(0) else 0
    active.forEach { (measurable, child) ->
      if (child.weight <= 0f) return@forEach
      val share =
        if (bounded) (remaining * child.weight / totalWeight).roundHalfUpToInt()
        else Constraints.Infinity
      maxCross = maxOf(maxCross, measurable.intrinsic(queryHorizontal, max, share))
    }
  }
  return maxCross
}

/** The [max] or minimum intrinsic size on [horizontal], given [cross] on the other axis. */
private fun IntrinsicMeasurable.intrinsic(horizontal: Boolean, max: Boolean, cross: Int): Int =
  when {
    horizontal && max -> maxIntrinsicWidth(cross)
    horizontal -> minIntrinsicWidth(cross)
    max -> maxIntrinsicHeight(cross)
    else -> minIntrinsicHeight(cross)
  }

/**
 * A measure version 5 collapsible row or column: `CompositionalLinearMeasure.measureCollapsible`.
 * Children are probed in priority order and kept while they fit, gaps included; a weighted child
 * costs only its explicit minimum. The survivors are then laid out as a row or column.
 *
 * [dropped] is told which wire children did not fit, and [collapsed] whether none did.
 */
internal fun MeasureScope.rcCompositionalCollapsible(
  measurables: List<Measurable>,
  constraints: Constraints,
  horizontal: Boolean,
  mainPositioning: Int,
  crossPositioning: Int,
  spacing: Int,
  children: List<RcLinearChild>,
  alignLine: (RcAlignByModifier, Placeable) -> Float,
  dropped: (index: Int, dropped: Boolean) -> Unit,
  collapsed: (Boolean) -> Unit,
): MeasureResult {
  val sp = effectiveSpacing(mainPositioning, spacing)
  val mainMax = if (horizontal) constraints.maxWidth else constraints.maxHeight
  val crossMax = if (horizontal) constraints.maxHeight else constraints.maxWidth
  val bounded = mainMax != Constraints.Infinity
  val candidates = ArrayList<Pair<Int, RcLinearEntry>>()
  val others = ArrayList<Measurable>()
  val indices = wireIndices(measurables, children)
  measurables.forEachIndexed { position, measurable ->
    val index = indices[position]
    val child = index?.let(children::getOrNull)
    if (index == null || child == null || child.gone) {
      others += measurable
      if (index != null) dropped(index, false)
    } else candidates += index to RcLinearEntry(measurable, child, null)
  }
  // A stable sort, highest priority first, compared as floats (`CollapsiblePriority.sortInto`).
  val ordered = candidates.sortedByDescending { it.second.child.priority }
  var used = 0f
  var kept = 0
  var overflow = false
  val keptIndices = HashSet<Int>()
  for ((index, entry) in ordered) {
    if (overflow) {
      dropped(index, true)
      continue
    }
    val gap = if (kept > 0) sp else 0
    val remaining = if (bounded) (mainMax - used - gap).coerceAtLeast(0f) else Float.MAX_VALUE
    val cost: Float
    if (entry.child.weight > 0f) {
      cost = entry.child.minimumCost
    } else if (entry.child.sameAxisCollapsible) {
      val probe =
        entry.measurable.measure(
          axisConstraints(
            horizontal,
            0,
            if (bounded) remaining.toInt() else Constraints.Infinity,
            0,
            crossMax,
          ),
        )
      entry.placeable = probe
      // A nested collapsible that kept nothing measures nothing (`goneWhenCollapsed`).
      if (probe.main(horizontal) == 0 && probe.cross(horizontal) == 0) {
        dropped(index, true)
        overflow = true
        continue
      }
      cost = probe.main(horizontal).toFloat()
    } else {
      val probe =
        entry.measurable.measure(
          axisConstraints(horizontal, 0, Constraints.Infinity, 0, crossMax),
        )
      entry.placeable = probe
      cost = probe.main(horizontal).toFloat()
    }
    val next = used + gap + cost
    if (bounded && next > mainMax) {
      dropped(index, true)
      overflow = true
    } else {
      dropped(index, false)
      used = next
      kept++
      keptIndices += index
    }
  }
  collapsed(kept == 0)
  if (kept == 0) {
    return layout(constraints.minWidth, constraints.minHeight) {}
  }
  val survivors = candidates.filter { it.first in keptIndices }.map { it.second }
  return linear(
    survivors,
    others,
    constraints,
    horizontal,
    mainPositioning,
    crossPositioning,
    spacing,
    alignLine,
    placeOthers = false,
  )
}

private fun MeasureScope.linear(
  entries: List<RcLinearEntry>,
  others: List<Measurable>,
  constraints: Constraints,
  horizontal: Boolean,
  mainPositioning: Int,
  crossPositioning: Int,
  spacing: Int,
  alignLine: (RcAlignByModifier, Placeable) -> Float,
  placeOthers: Boolean = true,
): MeasureResult {
  val line = measureLine(entries, constraints, horizontal, mainPositioning, spacing, alignLine)
  val width = if (horizontal) line.main else line.cross
  val height = if (horizontal) line.cross else line.main
  val unplaced = if (placeOthers) others.map { it.measure(Constraints()) } else emptyList()
  val rtl = layoutDirection == LayoutDirection.Rtl
  return layout(width, height) {
    unplaced.forEach { it.place(0, 0) }
    placeLine(line, line.main, line.cross, 0, horizontal, mainPositioning, crossPositioning, rtl)
  }
}

/** One measured row or column: `measureLinear`'s result, ready for `placeLinear`. */
private class RcMeasuredLine(
  val entries: List<RcLinearEntry>,
  val placeables: List<Placeable>,
  /** The line's main-axis size, gaps included, within the constraints. */
  val main: Int,
  /** The line's cross-axis size, within the constraints. */
  val cross: Int,
  val spacing: Int,
  val lines: FloatArray,
  val alignedBefore: Float,
)

/** `CompositionalLinearMeasure.measureLinear`. A child measured already keeps its placeable. */
private fun measureLine(
  entries: List<RcLinearEntry>,
  constraints: Constraints,
  horizontal: Boolean,
  mainPositioning: Int,
  spacing: Int,
  alignLine: (RcAlignByModifier, Placeable) -> Float,
): RcMeasuredLine {
  val sp = effectiveSpacing(mainPositioning, spacing)
  val mainMin = if (horizontal) constraints.minWidth else constraints.minHeight
  val mainMax = if (horizontal) constraints.maxWidth else constraints.maxHeight
  val crossMin = if (horizontal) constraints.minHeight else constraints.minWidth
  val crossMax = if (horizontal) constraints.maxHeight else constraints.maxWidth
  val bounded = mainMax != Constraints.Infinity

  // Pass 1: every unweighted child, within what the ones before it and their gaps left.
  var fixedMain = 0
  var fixedCount = 0
  var remaining = mainMax
  var totalWeight = 0f
  var weightedCount = 0
  entries.forEach { entry ->
    if (entry.child.weight > 0f) {
      totalWeight += entry.child.weight
      weightedCount++
      return@forEach
    }
    val placeable =
      entry.placeable
        ?: entry.measurable
          .measure(
            axisConstraints(
              horizontal,
              0,
              if (bounded) remaining.coerceAtLeast(0) else Constraints.Infinity,
              0,
              crossMax,
            ),
          )
          .also { entry.placeable = it }
    val size = placeable.main(horizontal)
    fixedMain += size
    fixedCount++
    if (bounded) remaining = (remaining - size - sp).coerceAtLeast(0)
  }

  // Pass 2: the weighted children share what is left of the maximum (the minimum when the axis
  // is unbounded), gaps taken first, each share rounded and the remainder handed out a pixel at a
  // time as Compose's rows do.
  if (weightedCount > 0) {
    val active = fixedCount + weightedCount
    val gaps = if (active > 1) sp * (active - 1) else 0
    val target = if (bounded) mainMax else mainMin
    val free = (target - fixedMain - gaps).coerceAtLeast(0)
    val unit = if (totalWeight > 0f) free / totalWeight else 0f
    var remainder =
      free -
        entries.sumOf {
          if (it.child.weight > 0f) (unit * it.child.weight).roundHalfUpToInt() else 0
        }
    entries.forEach { entry ->
      if (entry.child.weight <= 0f) return@forEach
      val step = remainder.coerceIn(-1, 1)
      remainder -= step
      val share = ((unit * entry.child.weight).roundHalfUpToInt() + step).coerceAtLeast(0)
      entry.placeable =
        entry.measurable.measure(axisConstraints(horizontal, share, share, 0, crossMax))
    }
  }

  val placeables = entries.map { requireNotNull(it.placeable) }
  var sumMain = 0
  var maxUnalignedCross = 0
  var hasAlignBy = false
  var alignedBefore = 0f
  var alignedAfter = 0f
  val lines = FloatArray(entries.size)
  entries.forEachIndexed { index, entry ->
    val placeable = placeables[index]
    sumMain += placeable.main(horizontal)
    val alignBy = entry.child.alignBy
    if (alignBy != null) {
      val line = alignLine(alignBy, placeable)
      lines[index] = line
      val after = placeable.cross(horizontal) - line
      if (!hasAlignBy) {
        hasAlignBy = true
        alignedBefore = line
        alignedAfter = after
      } else {
        alignedBefore = maxOf(alignedBefore, line)
        alignedAfter = maxOf(alignedAfter, after)
      }
    } else {
      maxUnalignedCross = maxOf(maxUnalignedCross, placeable.cross(horizontal))
    }
  }
  val totalGaps = if (entries.size > 1) sp * (entries.size - 1) else 0
  val alignedSpan =
    if (hasAlignBy) (alignedBefore + alignedAfter).coerceAtLeast(0f).roundHalfUpToInt() else 0
  return RcMeasuredLine(
    entries = entries,
    placeables = placeables,
    main = (sumMain + totalGaps).coerceIn(mainMin, mainMax),
    cross = maxOf(maxUnalignedCross, alignedSpan).coerceIn(crossMin, crossMax),
    spacing = sp,
    lines = lines,
    alignedBefore = alignedBefore,
  )
}

/**
 * `CompositionalLinearMeasure.placeLinear`: [line] arranged along [main] and positioned across
 * [cross], starting [crossOffset] down the cross axis.
 */
private fun Placeable.PlacementScope.placeLine(
  line: RcMeasuredLine,
  main: Int,
  cross: Int,
  crossOffset: Int,
  horizontal: Boolean,
  mainPositioning: Int,
  crossPositioning: Int,
  rtl: Boolean,
) {
  val placeables = line.placeables
  val sizes = IntArray(placeables.size) { placeables[it].main(horizontal) }
  val positions =
    arrangeCompositional(main, sizes, mainPositioning, line.spacing, reverse = horizontal && rtl)
  line.entries.forEachIndexed { index, entry ->
    val placeable = placeables[index]
    val crossSize = placeable.cross(horizontal)
    var crossPosition =
      // AndroidX places at the float `alignedBefore - line`: round that delta once.
      if (entry.child.alignBy != null) (line.alignedBefore - line.lines[index]).roundHalfUpToInt()
      else
        when (crossPositioning) {
          2 -> ((cross - crossSize) / 2f).roundHalfUpToInt()
          3,
          5 -> cross - crossSize
          else -> 0
        }
    if (!horizontal && rtl) crossPosition = cross - crossPosition - crossSize
    crossPosition += crossOffset
    if (horizontal) placeable.place(positions[index], crossPosition)
    else placeable.place(crossPosition, positions[index])
  }
}

/**
 * A measure version 5 flow: AndroidX `FlowLayout`'s `measureInnerCompositional` and
 * `placeChildrenCompositional`.
 *
 * The children are split into rows in wire order: a row wraps when the next child would overflow
 * the width (gap included) or the row already holds `maxItemsInEachRow`. A weighted child is costed
 * by its `widthIn` minimum or minimum intrinsic width rather than measured. Once a row would pass
 * `maxLines` or the height, that child and every one after it are GONE: [overflowed] is told which
 * wire children those are, and they are neither measured nor placed. Each row is then measured as a
 * measure version 5 row, and placed across the flow's whole width.
 */
internal fun MeasureScope.rcCompositionalFlow(
  measurables: List<Measurable>,
  constraints: Constraints,
  mainPositioning: Int,
  crossPositioning: Int,
  spacing: Int,
  maxItemsInEachRow: Int,
  maxLines: Int,
  children: List<RcLinearChild>,
  alignLine: (RcAlignByModifier, Placeable) -> Float,
  overflowed: (index: Int, overflowed: Boolean) -> Unit,
): MeasureResult {
  val gap = effectiveSpacing(mainPositioning, spacing)
  val maxWidth = constraints.maxWidth
  val maxHeight = constraints.maxHeight
  val unboundedW = maxWidth == Constraints.Infinity
  val unboundedH = maxHeight == Constraints.Infinity
  val others = ArrayList<Measurable>()
  val indices = wireIndices(measurables, children)
  val rows = ArrayList<ArrayList<RcLinearEntry>>()
  var currentRow = ArrayList<RcLinearEntry>().also(rows::add)
  var currentWidth = 0
  var currentRowMaxHeight = 0
  var currentTotalHeight = 0
  var overflow = false
  measurables.forEachIndexed { position, measurable ->
    val index = indices[position]
    val child = index?.let(children::getOrNull)
    if (index == null || child == null || child.gone) {
      others += measurable
      if (index != null) overflowed(index, false)
      return@forEachIndexed
    }
    if (overflow) {
      overflowed(index, true)
      return@forEachIndexed
    }
    val entry = RcLinearEntry(measurable, child, null)
    val componentWidth: Int
    val componentHeight: Int
    if (child.weight > 0f) {
      componentWidth =
        maxOf(child.minimumCost.roundHalfUpToInt(), measurable.safeMinIntrinsicWidth())
      componentHeight = measurable.safeMinIntrinsicHeight()
    } else {
      val placeable =
        measurable.measure(
          Constraints(
            0,
            maxWidth,
            0,
            maxHeight,
          ),
        )
      entry.placeable = placeable
      componentWidth = placeable.width
      componentHeight = placeable.height
    }
    val candidateWidth =
      if (currentRow.isEmpty()) componentWidth else currentWidth + gap + componentWidth
    val needsWrap =
      currentRow.isNotEmpty() &&
        ((!unboundedW && candidateWidth > maxWidth) || currentRow.size >= maxItemsInEachRow)
    if (needsWrap) {
      val exceedsVertical =
        !unboundedH && currentTotalHeight + currentRowMaxHeight + componentHeight > maxHeight
      if (rows.size >= maxLines || exceedsVertical) {
        overflow = true
        overflowed(index, true)
        return@forEachIndexed
      }
      currentTotalHeight += currentRowMaxHeight
      currentRow = ArrayList<RcLinearEntry>().also(rows::add)
      currentWidth = 0
      currentRowMaxHeight = 0
    } else if (
      currentRow.isEmpty() &&
        (maxLines <= 0 ||
          maxItemsInEachRow <= 0 ||
          (!unboundedH && currentTotalHeight + componentHeight > maxHeight))
    ) {
      overflow = true
      overflowed(index, true)
      return@forEachIndexed
    }
    currentWidth = if (currentRow.isEmpty()) componentWidth else currentWidth + gap + componentWidth
    currentRow += entry
    currentRowMaxHeight = maxOf(currentRowMaxHeight, componentHeight)
    overflowed(index, false)
  }
  val rowConstraints = Constraints(0, maxWidth, 0, maxHeight)
  val measured =
    rows
      .filter { it.isNotEmpty() }
      .map { row -> measureLine(row, rowConstraints, true, mainPositioning, spacing, alignLine) }
  val width = (measured.maxOfOrNull { it.main } ?: 0).coerceIn(constraints.minWidth, maxWidth)
  val rowsHeight = measured.sumOf { it.cross }
  val height = rowsHeight.coerceIn(constraints.minHeight, maxHeight)
  val unplaced = others.map { it.measure(Constraints()) }
  val rtl = layoutDirection == LayoutDirection.Rtl
  return layout(width, height) {
    unplaced.forEach { it.place(0, 0) }
    var y =
      when (crossPositioning) {
        2 -> ((height - rowsHeight) * 0.5f).roundHalfUpToInt()
        5 -> height - rowsHeight
        else -> 0
      }
    measured.forEach { row ->
      placeLine(row, width, row.cross, y, true, mainPositioning, crossPositioning, rtl)
      y += row.cross
    }
  }
}

/**
 * A minimum intrinsic size, or 0 from a measurable that cannot answer intrinsic queries (a
 * `SubcomposeLayout`, such as a `FitBox`).
 */
private fun Measurable.safeMinIntrinsicWidth(): Int =
  try {
    minIntrinsicWidth(Constraints.Infinity)
  } catch (_: IllegalStateException) {
    0
  }

private fun Measurable.safeMinIntrinsicHeight(): Int =
  try {
    minIntrinsicHeight(Constraints.Infinity)
  } catch (_: IllegalStateException) {
    0
  }
