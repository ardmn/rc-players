package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.input.pointer.PointerEvent
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerId
import androidx.compose.ui.input.pointer.PointerInputChange
import androidx.compose.ui.input.pointer.changedToDownIgnoreConsumed
import androidx.compose.ui.input.pointer.changedToUp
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

/**
 * Which of a component's nested clicks a press is in, told by the box each is written around. Only
 * the events of the press and the layout of the clicks change it.
 */
internal class RcPressedClick {
  /** The clicks written inside the first one, by their index among the clicks. */
  private val innerClicks = HashMap<Int, RcInnerClickNode>()

  /** The insets of the inner clicks in the flat layout, which knows them only once it measures. */
  private var flatInsets: List<IntRect> = emptyList()

  /** The index of the click the press started in, until its pointer leaves that click's box. */
  private var index: Int? = null

  /** Only while the `clickable` handles an up event, until its click: others have no point. */
  private var releasing = false

  fun add(inner: RcInnerClickNode, index: Int) {
    innerClicks[index] = inner
  }

  /** Only its own entry: another click may have taken the index already. */
  fun remove(inner: RcInnerClickNode, index: Int) {
    if (innerClicks[index] === inner) innerClicks.remove(index)
  }

  fun placeFlat(insets: List<IntRect>) {
    flatInsets = insets
  }

  fun flatInset(index: Int): IntRect = flatInsets.getOrElse(index - 1) { IntRect.Zero }

  /** Starts a press at [position] in the innermost of [clickCount] clicks under it. */
  fun start(position: Offset, clickCount: Int, clickable: LayoutCoordinates) {
    index = (0 until clickCount).last { holds(it, position, clickable) }
  }

  /** Ends the press when its pointer has left the click it started in, even if it comes back. */
  fun move(change: PointerInputChange, clickable: LayoutCoordinates, leastTarget: Size) {
    if (index?.let { keeps(it, change, clickable, leastTarget) } == false) index = null
  }

  /** A click that is gone loses its press, even if one comes back at its place. */
  fun changeClickCount(clickCount: Int) {
    if (index?.let { it >= clickCount } == true) index = null
  }

  /** Called right before the `clickable` handles an event, by [RcReleaseNode]. */
  fun beginEvent(isRelease: Boolean) {
    releasing = isRelease
  }

  /** Called right after it, by [RcPressedClickNode]. */
  fun endEvent() {
    releasing = false
  }

  /**
   * Whether the click at [index] is under [position], in the space of the [clickable]. All of the
   * `clickable` is the first click's, as it is the only click's of a component with one.
   */
  private fun holds(index: Int, position: Offset, clickable: LayoutCoordinates): Boolean {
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
  private fun keeps(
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

  /**
   * The pressed one of [clicks] when all are `CLICK`; other kinds have no box and all run. A
   * release answers once: a click the host makes from its action has no point.
   */
  fun takeClicksToRun(clicks: List<RcClickActionBlock>): List<RcClickActionBlock> =
    when {
      clicks.any { it.type != RcClickActionType.CLICK } -> clicks
      releasing -> {
        releasing = false
        listOfNotNull(index?.let(clicks::getOrNull))
      }
      else -> clicks.clicksWithoutPoint()
    }
}

/**
 * The one `clickable` of a component, which hands [run] those of [clicks] its press or a click
 * without a point runs. [pressed] can tell the two apart only with its nodes on both sides of it.
 */
internal fun Modifier.innermostClickable(
  clicks: List<RcClickActionBlock>,
  pressed: RcPressedClick,
  interactionSource: MutableInteractionSource?,
  run: (RcClickActionBlock) -> Unit,
): Modifier =
  then(RcPressedClickElement(clicks.size, pressed))
    .clickable(interactionSource = interactionSource, indication = null) {
      pressed.takeClicksToRun(clicks).forEach(run)
    }
    .then(RcReleaseElement(pressed))

/**
 * Marks where the click at [index] is in the chain, its box [inset] from what is laid out there, or
 * by [RcPressedClick.flatInset] when null.
 */
internal data class RcInnerClickElement(
  val index: Int,
  val inset: IntRect?,
  val pressed: RcPressedClick,
) : ModifierNodeElement<RcInnerClickNode>() {
  override fun create(): RcInnerClickNode = RcInnerClickNode(this)

  override fun update(node: RcInnerClickNode) = node.replace(this)

  override fun InspectorInfo.inspectableProperties() {
    name = "androidXInnerClick"
  }
}

/** The box of one inner click, for [RcPressedClick]; it lays nothing out. */
internal class RcInnerClickNode(private var click: RcInnerClickElement) : Modifier.Node() {
  override fun onAttach() = click.pressed.add(this, click.index)

  override fun onDetach() = click.pressed.remove(this, click.index)

  fun replace(next: RcInnerClickElement) {
    click.pressed.remove(this, click.index)
    click = next
    next.pressed.add(this, next.index)
  }

  private fun placedInset(): IntRect = click.inset ?: click.pressed.flatInset(click.index)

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
  override fun create(): RcPressedClickNode = RcPressedClickNode(this)

  override fun update(node: RcPressedClickNode) = node.replace(this)

  override fun InspectorInfo.inspectableProperties() {
    name = "androidXPressedClick"
  }
}

/**
 * Observes the press and never consumes it: the component's one `clickable`, written right after
 * this, makes the click.
 */
internal class RcPressedClickNode(private var clicks: RcPressedClickElement) :
  Modifier.Node(), PointerInputModifierNode, CompositionLocalConsumerModifierNode {
  /** The first pointer of the press, the only one that chooses a click. */
  private var pointer: PointerId? = null

  fun replace(next: RcPressedClickElement) {
    clicks = next
    next.pressed.changeClickCount(next.clickCount)
  }

  override fun onPointerEvent(pointerEvent: PointerEvent, pass: PointerEventPass, bounds: IntSize) {
    when (pass) {
      PointerEventPass.Initial -> followPress(pointerEvent.changes)
      PointerEventPass.Main -> clicks.pressed.endEvent()
      PointerEventPass.Final -> Unit
    }
  }

  private fun followPress(changes: List<PointerInputChange>) {
    val pressed = clicks.pressed
    if (changes.all { it.changedToDownIgnoreConsumed() }) {
      val down = changes.first()
      pointer = down.id
      pressed.start(
        position = down.position,
        clickCount = clicks.clickCount,
        clickable = requireLayoutCoordinates(),
      )
    } else {
      // Only when the finger moves: the box may move from under one that rests.
      changes
        .firstOrNull { it.id == pointer && it.pressed && it.positionChangedIgnoreConsumed() }
        ?.let {
          pressed.move(
            change = it,
            clickable = requireLayoutCoordinates(),
            leastTarget = leastTarget(),
          )
        }
    }
  }

  private fun leastTarget(): Size {
    val leastTarget = currentValueOf(LocalViewConfiguration).minimumTouchTargetSize
    return with(requireDensity()) { leastTarget.toSize() }
  }

  // Nothing to reset: the next down chooses again.
  override fun onCancelPointerInput() = Unit
}

/** Tells [pressed] of an up event right before the `clickable` this is written right after. */
internal data class RcReleaseElement(val pressed: RcPressedClick) :
  ModifierNodeElement<RcReleaseNode>() {
  override fun create(): RcReleaseNode = RcReleaseNode(pressed)

  override fun update(node: RcReleaseNode) = node.replace(pressed)

  override fun InspectorInfo.inspectableProperties() {
    name = "androidXClickRelease"
  }
}

/** The main pass goes from the inside out, so this is the last to see an event before it. */
internal class RcReleaseNode(private var pressed: RcPressedClick) :
  Modifier.Node(), PointerInputModifierNode {
  fun replace(next: RcPressedClick) {
    pressed = next
  }

  override fun onPointerEvent(pointerEvent: PointerEvent, pass: PointerEventPass, bounds: IntSize) {
    if (pass != PointerEventPass.Main) return

    pressed.beginEvent(isRelease = pointerEvent.changes.all { it.changedToUp() })
  }

  // Nothing to reset: a cancelled press has no up event.
  override fun onCancelPointerInput() = Unit
}
