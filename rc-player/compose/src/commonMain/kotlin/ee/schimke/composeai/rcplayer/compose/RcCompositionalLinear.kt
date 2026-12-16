package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.Modifier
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
private fun wireIndices(measurables: List<Measurable>, children: List<RcLinearChild>): List<Int?> {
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
  val main = (sumMain + totalGaps).coerceIn(mainMin, mainMax)
  val cross = maxOf(maxUnalignedCross, alignedSpan).coerceIn(crossMin, crossMax)
  val sizes = IntArray(entries.size) { placeables[it].main(horizontal) }
  val rtl = layoutDirection == LayoutDirection.Rtl
  val positions =
    arrangeCompositional(main, sizes, mainPositioning, sp, reverse = horizontal && rtl)
  val width = if (horizontal) main else cross
  val height = if (horizontal) cross else main
  val unplaced = if (placeOthers) others.map { it.measure(Constraints()) } else emptyList()
  return layout(width, height) {
    unplaced.forEach { it.place(0, 0) }
    entries.forEachIndexed { index, entry ->
      val placeable = placeables[index]
      val crossSize = placeable.cross(horizontal)
      var crossPosition =
        // AndroidX places at the float `alignedBefore - line`: round that delta once.
        if (entry.child.alignBy != null) (alignedBefore - lines[index]).roundHalfUpToInt()
        else
          when (crossPositioning) {
            2 -> ((cross - crossSize) / 2f).roundHalfUpToInt()
            3,
            5 -> cross - crossSize
            else -> 0
          }
      if (!horizontal && rtl) crossPosition = cross - crossPosition - crossSize
      if (horizontal) placeable.place(positions[index], crossPosition)
      else placeable.place(crossPosition, positions[index])
    }
  }
}
