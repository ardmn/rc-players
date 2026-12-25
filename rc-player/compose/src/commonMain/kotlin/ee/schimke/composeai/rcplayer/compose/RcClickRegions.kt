package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.input.pointer.PointerEvent
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerId
import androidx.compose.ui.input.pointer.changedToDownIgnoreConsumed
import androidx.compose.ui.input.pointer.changedToUpIgnoreConsumed
import androidx.compose.ui.input.pointer.positionChangedIgnoreConsumed
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.node.CompositionLocalConsumerModifierNode
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.node.PointerInputModifierNode
import androidx.compose.ui.node.currentValueOf
import androidx.compose.ui.node.requireDensity
import androidx.compose.ui.node.requireLayoutCoordinates
import androidx.compose.ui.platform.InspectorInfo
import androidx.compose.ui.platform.LocalViewConfiguration
import androidx.compose.ui.unit.IntSize
import ee.schimke.composeai.rcplayer.runtime.RcClickActionBlock
import ee.schimke.composeai.rcplayer.runtime.RcClickActionType
import ee.schimke.composeai.rcplayer.runtime.RcLayoutModifiers

/** The clicks a press picks one of by where it lands: two or more, every one a `CLICK`. */
internal fun RcLayoutModifiers.nestedClicks(): List<RcClickActionBlock> =
  if (clicks.size > 1 && clicks.all { it.type == RcClickActionType.CLICK }) clicks else emptyList()

/**
 * The blocks a click without a point runs: every `CLICK` and `SINGLE`, in wire order, or innermost
 * first when all are `CLICK` (AndroidX `ComponentModifiers.onClick`).
 */
internal fun List<RcClickActionBlock>.clicksWithoutPoint(): List<RcClickActionBlock> =
  if (all { it.type == RcClickActionType.CLICK }) asReversed()
  else filter { it.type == RcClickActionType.CLICK || it.type == RcClickActionType.SINGLE }

/** Which of a component's nested clicks a press is in, told by the box each is written around. */
internal class RcPressedClick {
  /** The boxes of the clicks written inside the first one, by their index among the clicks. */
  private val innerBoxes = HashMap<Int, LayoutCoordinates>()

  /** The index of the click the press started in, until its pointer leaves that click's box. */
  var index: Int? = null

  /** Only while an up event is dispatched: a click from a key or a service has no point. */
  var releasing = false

  fun place(index: Int, box: LayoutCoordinates) {
    innerBoxes[index] = box
  }

  /**
   * Whether the click at [index] is under [position], in the space of the [clickable]. All of the
   * `clickable` is the first click's, as it is the only click's of a component with one.
   */
  fun holds(index: Int, position: Offset, clickable: LayoutCoordinates): Boolean {
    if (index == 0) return true
    val box = placedBox(index) ?: return false
    return position.nearestIn(clickable) in clickable.localBoundingBoxOf(box)
  }

  /**
   * Whether a finger that moved to [position] is still in the click at [index]: as for a
   * `clickable`, its whole box counts, clipped or not, and at least [leastTarget] of it.
   */
  fun keeps(
    index: Int,
    position: Offset,
    clickable: LayoutCoordinates,
    leastTarget: Size,
  ): Boolean {
    if (index == 0) return true
    val box = placedBox(index) ?: return false
    val bounds = clickable.localBoundingBoxOf(box, clipBounds = false)
    val reachX = ((leastTarget.width - bounds.width) / 2).coerceAtLeast(0f)
    val reachY = ((leastTarget.height - bounds.height) / 2).coerceAtLeast(0f)
    val target =
      Rect(
        left = bounds.left - reachX,
        top = bounds.top - reachY,
        right = bounds.right + reachX,
        bottom = bounds.bottom + reachY,
      )
    return position.nearestIn(clickable) in target
  }

  private fun placedBox(index: Int): LayoutCoordinates? =
    innerBoxes[index]?.takeIf { it.isAttached }

  /** A press the touch target takes from outside belongs to the nearest edge. */
  private fun Offset.nearestIn(clickable: LayoutCoordinates): Offset =
    Offset(
      x = x.coerceIn(0f, (clickable.size.width - 1f).coerceAtLeast(0f)),
      y = y.coerceIn(0f, (clickable.size.height - 1f).coerceAtLeast(0f)),
    )

  /** The pressed one of [clicks], or every one of them for a click without a point. */
  fun clicksToRun(clicks: List<RcClickActionBlock>): List<RcClickActionBlock> =
    if (releasing) listOfNotNull(index?.let(clicks::getOrNull)) else clicks.clicksWithoutPoint()
}

/** Tells [pressed] which of [clicks] a press on the component's one `clickable` is in. */
internal data class RcPressedClickElement(
  val clicks: List<RcClickActionBlock>,
  val pressed: RcPressedClick,
) : ModifierNodeElement<RcPressedClickNode>() {
  override fun create(): RcPressedClickNode = RcPressedClickNode(clicks, pressed)

  override fun update(node: RcPressedClickNode) {
    node.clicks = clicks
    node.pressed = pressed
  }

  override fun InspectorInfo.inspectableProperties() {
    name = "androidXPressedClick"
  }
}

/** Observes the press and never consumes it: the component's one `clickable` makes the click. */
internal class RcPressedClickNode(
  var clicks: List<RcClickActionBlock>,
  var pressed: RcPressedClick,
) : Modifier.Node(), PointerInputModifierNode, CompositionLocalConsumerModifierNode {
  /** The first pointer of the press, the only one that chooses a click. */
  private var pointer: PointerId? = null

  override fun onPointerEvent(pointerEvent: PointerEvent, pass: PointerEventPass, bounds: IntSize) {
    if (pass == PointerEventPass.Final) pressed.releasing = false
    if (pass != PointerEventPass.Initial) return

    val changes = pointerEvent.changes
    if (changes.all { it.changedToDownIgnoreConsumed() }) {
      val down = changes.first()
      pointer = down.id
      pressed.index =
        clicks.indices.last {
          pressed.holds(it, down.position, clickable = requireLayoutCoordinates())
        }
    } else {
      // Only when the finger moves: the box may move from under one that rests.
      val moved = changes.firstOrNull {
        it.id == pointer && it.pressed && it.positionChangedIgnoreConsumed()
      }
      if (moved != null && pressed.index?.let { keeps(it, moved.position) } == false) {
        pressed.index = null
      }
    }
    pressed.releasing = changes.all { it.changedToUpIgnoreConsumed() }
  }

  private fun keeps(index: Int, position: Offset): Boolean {
    val leastTarget = currentValueOf(LocalViewConfiguration).minimumTouchTargetSize
    return pressed.keeps(
      index = index,
      position = position,
      clickable = requireLayoutCoordinates(),
      leastTarget = with(requireDensity()) { leastTarget.toSize() },
    )
  }

  // Nothing to reset: the next down chooses again.
  override fun onCancelPointerInput() = Unit
}
