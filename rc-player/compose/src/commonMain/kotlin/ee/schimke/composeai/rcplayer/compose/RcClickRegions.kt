package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.input.pointer.PointerEvent
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerId
import androidx.compose.ui.input.pointer.PointerInputChange
import androidx.compose.ui.input.pointer.changedToDownIgnoreConsumed
import androidx.compose.ui.input.pointer.changedToUpIgnoreConsumed
import androidx.compose.ui.input.pointer.isOutOfBounds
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
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.toOffset
import androidx.compose.ui.unit.toSize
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
  /** The clicks written inside the first one, by their index among the clicks. */
  val innerClicks = HashMap<Int, RcInnerClickNode>()

  /** The insets of the inner clicks in the flat layout, which knows them only once it measures. */
  var flatInsets: List<IntRect> = emptyList()

  /** The index of the click the press started in, until its pointer leaves that click's box. */
  var index: Int? = null

  /** Only while an up event is dispatched: a click from a key or a service has no point. */
  var releasing = false

  /**
   * Whether the click at [index] is under [position], in the space of the [clickable]. All of the
   * `clickable` is the first click's, as it is the only click's of a component with one.
   */
  fun holds(index: Int, position: Offset, clickable: LayoutCoordinates): Boolean {
    if (index == 0) return true
    val inner = innerClicks[index] ?: return false
    // A press the touch target takes from outside belongs to the nearest edge.
    val nearest =
      Offset(
        x = position.x.coerceIn(0f, (clickable.size.width - 1f).coerceAtLeast(0f)),
        y = position.y.coerceIn(0f, (clickable.size.height - 1f).coerceAtLeast(0f)),
      )
    val visible = clickable.localBoundingBoxOf(inner.requireLayoutCoordinates())
    return nearest in visible &&
      inner.positionInBox(nearest, clickable) in Rect(Offset.Zero, inner.boxSize().toSize())
  }

  /**
   * Whether the pointer of [change] is still in the click at [index], by the rule that cancels a
   * `clickable` of that box. A box smaller than [leastTarget] reaches past its edges for a finger.
   */
  fun keeps(
    index: Int,
    change: PointerInputChange,
    clickable: LayoutCoordinates,
    leastTarget: Size,
  ): Boolean {
    if (index == 0) return true
    val inner = innerClicks[index] ?: return false
    val size = inner.boxSize()
    val touchPadding =
      Size(
        width = ((leastTarget.width - size.width) / 2).coerceAtLeast(0f),
        height = ((leastTarget.height - size.height) / 2).coerceAtLeast(0f),
      )
    val changeInBox = change.copy(currentPosition = inner.positionInBox(change.position, clickable))
    return !changeInBox.isOutOfBounds(size = size, extendedTouchPadding = touchPadding)
  }

  /** The pressed one of [clicks] when all are `CLICK`; other kinds have no box and all run. */
  fun clicksToRun(clicks: List<RcClickActionBlock>): List<RcClickActionBlock> =
    when {
      clicks.any { it.type != RcClickActionType.CLICK } -> clicks
      releasing -> listOfNotNull(index?.let(clicks::getOrNull))
      else -> clicks.clicksWithoutPoint()
    }
}

/**
 * Marks where the click at [index] is in the chain, its box [inset] from what is laid out there, or
 * by its [RcPressedClick.flatInsets] when null.
 */
internal data class RcInnerClickElement(
  val index: Int,
  val inset: IntRect?,
  val pressed: RcPressedClick,
) : ModifierNodeElement<RcInnerClickNode>() {
  override fun create(): RcInnerClickNode = RcInnerClickNode(index, inset, pressed)

  override fun update(node: RcInnerClickNode) {
    node.leave()
    node.index = index
    node.inset = inset
    node.pressed = pressed
    node.enter()
  }

  override fun InspectorInfo.inspectableProperties() {
    name = "androidXInnerClick"
  }
}

/** The box of one inner click, for [RcPressedClick]; it lays nothing out. */
internal class RcInnerClickNode(
  var index: Int,
  var inset: IntRect?,
  var pressed: RcPressedClick,
) : Modifier.Node() {
  override fun onAttach() = enter()

  override fun onDetach() = leave()

  fun enter() {
    pressed.innerClicks[index] = this
  }

  /** Only its own entry: another click may have taken the index already. */
  fun leave() {
    if (pressed.innerClicks[index] === this) pressed.innerClicks.remove(index)
  }

  private fun placedInset(): IntRect =
    inset ?: pressed.flatInsets.getOrElse(index - 1) { IntRect.Zero }

  fun boxSize(): IntSize {
    val laidOut = requireLayoutCoordinates().size
    val inset = placedInset()
    return IntSize(
      width = (laidOut.width - inset.left - inset.right).coerceAtLeast(0),
      height = (laidOut.height - inset.top - inset.bottom).coerceAtLeast(0),
    )
  }

  /** [position], in the space of [clickable], from the top left corner of the box. */
  fun positionInBox(position: Offset, clickable: LayoutCoordinates): Offset =
    requireLayoutCoordinates().localPositionOf(clickable, position) -
      placedInset().topLeft.toOffset()
}

/** Tells [pressed] which of [clickCount] clicks a press on the one `clickable` is in. */
internal data class RcPressedClickElement(
  val clickCount: Int,
  val pressed: RcPressedClick,
) : ModifierNodeElement<RcPressedClickNode>() {
  override fun create(): RcPressedClickNode = RcPressedClickNode(clickCount, pressed)

  override fun update(node: RcPressedClickNode) {
    node.clickCount = clickCount
    node.pressed = pressed
    // A click that is gone loses its press, even if one comes back at its place.
    if (pressed.index?.let { it >= clickCount } == true) pressed.index = null
  }

  override fun InspectorInfo.inspectableProperties() {
    name = "androidXPressedClick"
  }
}

/** Observes the press and never consumes it: the component's one `clickable` makes the click. */
internal class RcPressedClickNode(
  var clickCount: Int,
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
        (0 until clickCount).last {
          pressed.holds(it, down.position, clickable = requireLayoutCoordinates())
        }
    } else {
      // Only when the finger moves: the box may move from under one that rests.
      val moved = changes.firstOrNull {
        it.id == pointer && it.pressed && it.positionChangedIgnoreConsumed()
      }
      if (moved != null && pressed.index?.let { keeps(it, moved) } == false) {
        pressed.index = null
      }
    }
    pressed.releasing = changes.all { it.changedToUpIgnoreConsumed() }
  }

  private fun keeps(index: Int, change: PointerInputChange): Boolean {
    val leastTarget = currentValueOf(LocalViewConfiguration).minimumTouchTargetSize
    return pressed.keeps(
      index = index,
      change = change,
      clickable = requireLayoutCoordinates(),
      leastTarget = with(requireDensity()) { leastTarget.toSize() },
    )
  }

  // Nothing to reset: the next down chooses again.
  override fun onCancelPointerInput() = Unit
}
