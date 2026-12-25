package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.toRect
import androidx.compose.ui.input.pointer.PointerEvent
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.changedToDownIgnoreConsumed
import androidx.compose.ui.input.pointer.changedToUpIgnoreConsumed
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.node.PointerInputModifierNode
import androidx.compose.ui.platform.InspectorInfo
import androidx.compose.ui.unit.IntSize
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

/** Which click of a component the press being released belongs to. */
internal class RcPressedClick {
  /** The innermost region the press started in, until it leaves it. */
  var region: RcClickRegionNode? = null

  /** Only while an up event is dispatched: a click from a key or a service has no point. */
  var releasing = false

  /** The pressed click, or every one of [clicks] for a click without a point. */
  fun clicksToRun(clicks: List<RcClickActionBlock>): List<RcClickActionBlock> =
    if (releasing) listOfNotNull(region?.block) else clicks.clicksWithoutPoint()
}

/**
 * The box of one click in the chain, so that one `clickable` can tell which of them was pressed.
 */
internal data class RcClickRegionElement(
  val block: RcClickActionBlock?,
  val pressed: RcPressedClick,
  val isClickable: Boolean,
) : ModifierNodeElement<RcClickRegionNode>() {
  override fun create(): RcClickRegionNode = RcClickRegionNode(block, pressed, isClickable)

  override fun update(node: RcClickRegionNode) {
    if (node.block != block) node.leave()
    node.block = block
    node.pressed = pressed
    node.isClickable = isClickable
  }

  override fun InspectorInfo.inspectableProperties() {
    name = "androidXClickRegion"
  }
}

/** Observes the press and never consumes it: the component's one `clickable` makes the click. */
internal class RcClickRegionNode(
  var block: RcClickActionBlock?,
  var pressed: RcPressedClick,
  /** Its box is the `clickable`'s own, which decides itself what is outside. */
  var isClickable: Boolean,
) : Modifier.Node(), PointerInputModifierNode {
  override fun onPointerEvent(pointerEvent: PointerEvent, pass: PointerEventPass, bounds: IntSize) {
    val changes = pointerEvent.changes
    when (pass) {
      // The initial pass goes outside in, so the innermost region is the last to write.
      PointerEventPass.Initial -> {
        val isInside = isClickable || changes.all { it.position in bounds.toSize().toRect() }
        if (isInside && changes.all { it.changedToDownIgnoreConsumed() }) pressed.region = this
        if (!isInside) leave()
        pressed.releasing = changes.all { it.changedToUpIgnoreConsumed() }
      }
      PointerEventPass.Main -> Unit
      PointerEventPass.Final -> pressed.releasing = false
    }
  }

  override fun onCancelPointerInput() {
    pressed.releasing = false
  }

  override fun onDetach() = leave()

  fun leave() {
    if (pressed.region === this) pressed.region = null
  }
}
