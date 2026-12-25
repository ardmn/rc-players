package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.geometry.Offset

private const val NEAR_DISTANCE = 3f

private const val FAR_DISTANCE = 30f

/**
 * The click a finger landing at [down] chooses (S2) among the first [count], as its index; a point
 * outside the component counts as the nearest point inside.
 */
internal fun Scene.chosenClick(down: Offset, count: Int = clicks, moved: Boolean = false): Int {
  val boxes = clickBoxes(moved = moved).take(count)
  val point = down.inside(componentBox(moved = moved))
  return boxes.indices.lastOrNull { it > 0 && boxes[it].holds(point) } ?: 0
}

/**
 * Where a finger leaving the chosen box toward [side] goes: [past] px beyond the edge that cancels.
 * A box with no bottom edge is left to the right instead.
 */
private fun Scene.leavingPoint(past: Float = 1f): Offset {
  val down = downPoint()
  val own = ownClickBoxes()[chosenClick(down, clicksAtDown)]
  val edge = if (gesture.mouse) own else own.grownToTouchTarget()
  return when (side) {
    Side.LEFT -> Offset(edge.left - past, down.y)
    Side.TOP -> Offset(down.x, edge.top - past)
    Side.RIGHT -> Offset(edge.right + past, down.y)
    Side.BOTTOM ->
      if (edge.bottom < FAR / 2) Offset(down.x, edge.bottom + past)
      else Offset(edge.right + past, down.y)
  }
}

/** The first finger's positions, in the component's coordinates. */
internal fun Scene.fingerPath(): List<Offset> {
  val down = downPoint()
  return when (gesture) {
    Gesture.LEAVE,
    Gesture.MOUSE_LEAVE -> listOf(down, leavingPoint())
    Gesture.LEAVE_ONTO_EDGE,
    Gesture.MOUSE_STAYS -> listOf(down, leavingPoint(past = 0f))
    Gesture.LEAVE_AND_RETURN -> listOf(down, leavingPoint(), down)
    Gesture.DRIFT -> listOf(down, down + Offset(1f, 0f))
    Gesture.LEAVE_TO_CUT_OFF -> listOfNotNull(down, cutOffPoint())
    else -> listOf(down)
  }
}

/**
 * A point of the component in a cut-off part of the chosen inner box, past the grown visible box: a
 * press leaving for it cancels only if the cut box is judged. `null` if there is none.
 */
internal fun Scene.cutOffPoint(): Offset? {
  val down = downPoint()
  val chosen = chosenClick(down, clicksAtDown)
  if (chosen == 0) return null
  val visible = clickBoxes()[chosen].grownToTouchTarget()
  val candidates =
    listOf(
      Offset(visible.right + 1, down.y),
      Offset(visible.left - 1, down.y),
      Offset(down.x, visible.bottom + 1),
      Offset(down.x, visible.top - 1),
    )
  return candidates.firstOrNull { point ->
    listOf(NARROWEST_INSET, WIDEST_INSET).all { rounded ->
      componentBox(rounded).holds(point) &&
        ownClickBoxes(rounded)[chosen].holds(point) &&
        !clickBoxes(rounded)[chosen].grownToTouchTarget().holds(point)
    }
  }
}

internal fun Scene.downPoint(): Offset {
  val box = clickBoxes()[pointBox % clicks]
  // Outside points stand past the widest box a rounding allows.
  val widest = clickBoxes(rounded = WIDEST_INSET)[pointBox % clicks]
  val center = box.center
  return when (point) {
    Point.CENTRE -> center
    Point.LEFT_IN -> Offset(box.left + 1, center.y)
    Point.LEFT_OUT -> Offset(widest.left - 1, center.y)
    Point.TOP_IN -> Offset(center.x, box.top + 1)
    Point.TOP_OUT -> Offset(center.x, widest.top - 1)
    Point.RIGHT_IN -> Offset(box.right - 1, center.y)
    Point.RIGHT_OUT -> Offset(widest.right + 1, center.y)
    Point.BOTTOM_IN -> Offset(center.x, box.bottom - 1)
    Point.BOTTOM_OUT -> Offset(center.x, widest.bottom + 1)
    Point.OUT_3 -> outside(NEAR_DISTANCE)
    Point.OUT_30 -> outside(FAR_DISTANCE)
  }
}

private fun Scene.outside(distance: Float): Offset =
  when (side) {
    Side.LEFT -> Offset(-distance, RcClickChainTestBase.BOX_SIDE / 2)
    Side.TOP -> Offset(RcClickChainTestBase.BOX_SIDE / 2, -distance)
    Side.RIGHT ->
      Offset(RcClickChainTestBase.BOX_SIDE + distance, RcClickChainTestBase.BOX_SIDE / 2)
    Side.BOTTOM ->
      Offset(RcClickChainTestBase.BOX_SIDE / 2, RcClickChainTestBase.BOX_SIDE + distance)
  }

/** Where the second finger lands, in the scene: the centre of one of [pressed]'s boxes. */
internal fun Scene.secondPoint(): Offset {
  val boxes = clickBoxes()
  return boxes[secondBox % boxes.size].center + originOf(pressed)
}
