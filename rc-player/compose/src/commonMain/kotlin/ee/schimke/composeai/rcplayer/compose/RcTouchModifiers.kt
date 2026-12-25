package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.PressInteraction
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.PointerEvent
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerId
import androidx.compose.ui.input.pointer.PointerInputChange
import androidx.compose.ui.input.pointer.changedToDownIgnoreConsumed
import androidx.compose.ui.input.pointer.changedToUpIgnoreConsumed
import androidx.compose.ui.node.CompositionLocalConsumerModifierNode
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.node.PointerInputModifierNode
import androidx.compose.ui.node.SemanticsModifierNode
import androidx.compose.ui.node.currentValueOf
import androidx.compose.ui.node.invalidateSemantics
import androidx.compose.ui.platform.InspectorInfo
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalViewConfiguration
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsPropertyReceiver
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.text
import androidx.compose.ui.unit.IntSize
import ee.schimke.composeai.rcplayer.protocol.RcClickArea
import ee.schimke.composeai.rcplayer.protocol.RcHapticType
import ee.schimke.composeai.rcplayer.protocol.RcRootContentBehavior
import ee.schimke.composeai.rcplayer.runtime.RcClickActionBlock
import ee.schimke.composeai.rcplayer.runtime.RcClickActionType
import ee.schimke.composeai.rcplayer.runtime.RcLayoutModifiers
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.RcTouchActionBlock
import ee.schimke.composeai.rcplayer.runtime.RcTouchActionType
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Publishes the pointer position to the document, as AndroidX does on every touch event. */
internal data class RcTouchPositionElement(
  val state: RcPlayerState,
  val documentWidth: Float,
  val documentHeight: Float,
  val onRepaint: () -> Unit,
) : ModifierNodeElement<RcTouchPositionNode>() {
  override fun create(): RcTouchPositionNode =
    RcTouchPositionNode(state, documentWidth, documentHeight, onRepaint)

  override fun update(node: RcTouchPositionNode) {
    node.state = state
    node.documentWidth = documentWidth
    node.documentHeight = documentHeight
    node.onRepaint = onRepaint
  }

  override fun InspectorInfo.inspectableProperties() {
    name = "androidXTouchPosition"
  }
}

/**
 * Observes, and never consumes: runs on the initial pass so a component that handles the same
 * pointer still sees it, and the position is already published when its actions read it.
 *
 * Stops for the rest of a gesture once something outside the player takes it — a scrolling list the
 * player sits in, dragging it, whether it consumes the moves on its own initial pass (before the
 * player sees them) or on the main pass (after the document has). AndroidX's View player gets
 * `ACTION_CANCEL` at that point and no further events, so the document keeps the last position it
 * saw; publishing on would recompose the player on every frame of the scroll.
 */
internal class RcTouchPositionNode(
  var state: RcPlayerState,
  var documentWidth: Float,
  var documentHeight: Float,
  var onRepaint: () -> Unit,
) : Modifier.Node(), PointerInputModifierNode {
  /** An ancestor consumed a move of the current gesture. */
  private var cancelled = false

  /** Whether the event was already consumed when the initial pass reached the player. */
  private var consumedAbove = false

  /**
   * Whether the document's own components consumed the event: they see it on the main pass before
   * the player does, and after every ancestor's initial pass.
   */
  private var consumedWithin = false

  override fun onPointerEvent(pointerEvent: PointerEvent, pass: PointerEventPass, bounds: IntSize) {
    when (pass) {
      PointerEventPass.Initial -> {
        // Every pointer down for the first time: a new gesture.
        if (pointerEvent.changes.none { it.previousPressed }) cancelled = false
        // An ancestor can take the gesture on its own initial pass, as a scrolling list does once
        // it is dragging: every move then reaches the player already consumed.
        consumedAbove = pointerEvent.changes.any { it.isConsumed }
        if (pointerEvent.changes.any { it.movedAndConsumed() }) cancelled = true
        if (!cancelled) publish(pointerEvent, bounds)
      }
      PointerEventPass.Main ->
        consumedWithin = !consumedAbove && pointerEvent.changes.any { it.isConsumed }
      PointerEventPass.Final ->
        if (!consumedWithin && pointerEvent.changes.any { it.movedAndConsumed() }) {
          cancelled = true
        }
    }
  }

  private fun PointerInputChange.movedAndConsumed(): Boolean =
    pressed && isConsumed && position != previousPosition

  private fun publish(pointerEvent: PointerEvent, bounds: IntSize) {
    val change =
      pointerEvent.changes.firstOrNull { it.pressed || it.changedToUpIgnoreConsumed() } ?: return
    val transform =
      computeRootTransform(
        documentWidth = documentWidth,
        documentHeight = documentHeight,
        viewportWidth = bounds.width.toFloat(),
        viewportHeight = bounds.height.toFloat(),
        behavior = state.rootContentBehavior,
      )
    val x = (change.position.x - transform.translateX) / transform.scaleX
    val y = (change.position.y - transform.translateY) / transform.scaleY
    if (state.publishTouchPosition(x, y)) onRepaint()
  }

  override fun onCancelPointerInput() = Unit
}

internal fun Modifier.applyAndroidXClickAreas(
  areas: List<RcClickArea>,
  state: RcPlayerState,
  documentWidth: Float,
  documentHeight: Float,
  rootContentBehavior: RcRootContentBehavior?,
): Modifier =
  if (areas.isEmpty()) this
  else then(RcClickAreasElement(areas, state, documentWidth, documentHeight, rootContentBehavior))

private data class RcClickAreasElement(
  val areas: List<RcClickArea>,
  val state: RcPlayerState,
  val documentWidth: Float,
  val documentHeight: Float,
  val rootContentBehavior: RcRootContentBehavior?,
) : ModifierNodeElement<RcClickAreasNode>() {
  override fun create(): RcClickAreasNode =
    RcClickAreasNode(areas, state, documentWidth, documentHeight, rootContentBehavior)

  override fun update(node: RcClickAreasNode) {
    node.areas = areas
    node.state = state
    node.documentWidth = documentWidth
    node.documentHeight = documentHeight
    node.rootContentBehavior = rootContentBehavior
    node.invalidateSemantics()
  }

  override fun InspectorInfo.inspectableProperties() {
    name = "androidXClickAreas"
  }
}

private class RcClickAreasNode(
  var areas: List<RcClickArea>,
  var state: RcPlayerState,
  var documentWidth: Float,
  var documentHeight: Float,
  var rootContentBehavior: RcRootContentBehavior?,
) :
  Modifier.Node(),
  PointerInputModifierNode,
  SemanticsModifierNode,
  CompositionLocalConsumerModifierNode {
  private var pressed = false
  private var longPressed = false
  private var downPosition = Offset.Zero
  private var pendingClickPosition = Offset.Zero
  private var waitingForSecondClick = false
  private var longPressJob: Job? = null
  private var singleClickJob: Job? = null

  override fun onPointerEvent(pointerEvent: PointerEvent, pass: PointerEventPass, bounds: IntSize) {
    if (pass != PointerEventPass.Main) return
    val down = pointerEvent.changes.firstOrNull { it.changedToDownIgnoreConsumed() }
    if (!pressed && down != null) {
      pressed = true
      longPressed = false
      downPosition = down.position
      longPressJob?.cancel()
      longPressJob = coroutineScope.launch {
        delay(currentValueOf(LocalViewConfiguration).longPressTimeoutMillis)
        if (pressed) {
          pressed = false
          longPressed = true
          waitingForSecondClick = false
          singleClickJob?.cancel()
        }
      }
    }
    if (
      pressed &&
        pointerEvent.changes.any {
          it.pressed &&
            (it.position - downPosition).getDistance() >
              currentValueOf(LocalViewConfiguration).touchSlop
        }
    ) {
      pressed = false
      longPressJob?.cancel()
    }
    if (pressed && pointerEvent.changes.isNotEmpty() && pointerEvent.changes.all { !it.pressed }) {
      pressed = false
      longPressJob?.cancel()
      val up = pointerEvent.changes.firstOrNull { it.changedToUpIgnoreConsumed() }
      if (!longPressed && up != null) completeClick(up.position, bounds)
    }
  }

  override fun onCancelPointerInput() {
    pressed = false
    longPressJob?.cancel()
  }

  override fun onDetach() {
    pressed = false
    waitingForSecondClick = false
    longPressJob?.cancel()
    singleClickJob?.cancel()
  }

  override fun SemanticsPropertyReceiver.applySemantics() {
    val descriptions = areas.mapNotNull { state.text(it.contentDescriptionId) }
    if (descriptions.isNotEmpty()) contentDescription = descriptions.joinToString(", ")
    role = Role.Button
    areas.firstOrNull()?.let { first ->
      onClick {
        state.executeClickArea(first)
        true
      }
    }
    customActions = areas.map { area ->
      CustomAccessibilityAction(
        label = state.text(area.contentDescriptionId).orEmpty(),
        action = {
          state.executeClickArea(area)
          true
        },
      )
    }
  }

  private fun completeClick(position: Offset, bounds: IntSize) {
    if (waitingForSecondClick) {
      waitingForSecondClick = false
      singleClickJob?.cancel()
      return
    }
    waitingForSecondClick = true
    val transform =
      computeRootTransform(
        documentWidth = documentWidth,
        documentHeight = documentHeight,
        viewportWidth = bounds.width.toFloat(),
        viewportHeight = bounds.height.toFloat(),
        behavior = rootContentBehavior,
      )
    pendingClickPosition =
      Offset(
        (position.x - transform.translateX) / transform.scaleX,
        (position.y - transform.translateY) / transform.scaleY,
      )
    singleClickJob = coroutineScope.launch {
      delay(currentValueOf(LocalViewConfiguration).doubleTapTimeoutMillis)
      if (waitingForSecondClick) {
        waitingForSecondClick = false
        state.executeClickAreasAt(pendingClickPosition.x, pendingClickPosition.y)
      }
    }
  }
}

/** AndroidX player-view's 21-entry haptic table mapped to the portable CMP vocabulary. */
internal fun HapticFeedback.performAndroidXHaptic(type: RcHapticType) {
  val composeType =
    when (type.wireValue % 21) {
      0 -> null
      1 -> HapticFeedbackType.LongPress
      2 -> HapticFeedbackType.VirtualKey
      3 -> HapticFeedbackType.KeyboardTap
      4 -> HapticFeedbackType.SegmentTick
      5 -> HapticFeedbackType.ContextClick
      6,
      7 -> HapticFeedbackType.KeyboardTap
      8 -> HapticFeedbackType.VirtualKey
      9 -> HapticFeedbackType.TextHandleMove
      10 -> HapticFeedbackType.GestureThresholdActivate
      11 -> HapticFeedbackType.GestureEnd
      12 -> HapticFeedbackType.Confirm
      13 -> HapticFeedbackType.Reject
      14 -> HapticFeedbackType.ToggleOn
      15 -> HapticFeedbackType.ToggleOff
      16 -> HapticFeedbackType.GestureThresholdActivate
      17 -> HapticFeedbackType.GestureEnd
      18 -> HapticFeedbackType.GestureThresholdActivate
      19 -> HapticFeedbackType.SegmentTick
      20 -> HapticFeedbackType.SegmentFrequentTick
      else -> error("Negative AndroidX haptic type ${type.wireValue}")
    }
  if (composeType != null) performHapticFeedback(composeType)
}

/**
 * `MultiClickModifier`s: one recogniser for every block of a component, so single, long and double
 * clicks cannot compete, with `CLICK` blocks running as the single click.
 *
 * This stays hand-rolled rather than `combinedClickable`, which was tried and broke two binding
 * conformance checks (`interactivity_multi_click_types`): `combinedClickable` ignores a second tap
 * that lands within `doubleTapMinTimeMillis` of the first, and treats a press that starts inside
 * the double-tap window as a second-tap candidate that can no longer long-press. The reference
 * player has neither rule. Press feedback still goes through Compose: presses are emitted into
 * [interactionSource], which drives the ripple `Indication` when the document asks for one.
 */
@Composable
internal fun Modifier.applyAndroidXMultiClick(
  blocks: List<RcClickActionBlock>,
  state: RcPlayerState,
  interactionSource: MutableInteractionSource?,
): Modifier {
  val hapticFeedback = LocalHapticFeedback.current
  return then(RcMultiClickElement(blocks, state, hapticFeedback, interactionSource))
}

private data class RcMultiClickElement(
  val blocks: List<RcClickActionBlock>,
  val state: RcPlayerState,
  val hapticFeedback: HapticFeedback,
  val interactionSource: MutableInteractionSource?,
) : ModifierNodeElement<RcMultiClickNode>() {
  override fun create(): RcMultiClickNode =
    RcMultiClickNode(blocks, state, hapticFeedback, interactionSource)

  override fun update(node: RcMultiClickNode) {
    node.blocks = blocks
    node.state = state
    node.hapticFeedback = hapticFeedback
    if (node.interactionSource != interactionSource) {
      node.cancelPress()
      node.interactionSource = interactionSource
    }
    node.invalidateSemantics()
  }

  override fun InspectorInfo.inspectableProperties() {
    name = "androidXMultiClick"
  }
}

private class RcMultiClickNode(
  var blocks: List<RcClickActionBlock>,
  var state: RcPlayerState,
  var hapticFeedback: HapticFeedback,
  var interactionSource: MutableInteractionSource?,
) :
  Modifier.Node(),
  PointerInputModifierNode,
  SemanticsModifierNode,
  CompositionLocalConsumerModifierNode {
  private var pressed = false
  private var longPressDispatched = false
  private var downPosition = Offset.Zero
  private var waitingForSecondClick = false
  private var longPressJob: Job? = null
  private var singleClickJob: Job? = null
  private var press: PressInteraction.Press? = null

  override fun onPointerEvent(pointerEvent: PointerEvent, pass: PointerEventPass, bounds: IntSize) {
    if (pass != PointerEventPass.Main) return
    val down = pointerEvent.changes.firstOrNull { it.changedToDownIgnoreConsumed() }
    if (!pressed && down != null) {
      pressed = true
      longPressDispatched = false
      downPosition = down.position
      startPress(down.position)
      longPressJob?.cancel()
      if (longActions.isNotEmpty()) {
        longPressJob = coroutineScope.launch {
          delay(currentValueOf(LocalViewConfiguration).longPressTimeoutMillis)
          if (pressed) {
            pressed = false
            longPressDispatched = true
            waitingForSecondClick = false
            singleClickJob?.cancel()
            endPress()
            dispatch(longActions)
            hapticFeedback.performHapticFeedback(HapticFeedbackType.LongPress)
          }
        }
      }
    }
    if (
      pressed &&
        pointerEvent.changes.any {
          it.pressed &&
            (it.position - downPosition).getDistance() >
              currentValueOf(LocalViewConfiguration).touchSlop
        }
    ) {
      pressed = false
      longPressJob?.cancel()
      cancelPress()
    }
    if (pressed && pointerEvent.changes.isNotEmpty() && pointerEvent.changes.all { !it.pressed }) {
      pressed = false
      longPressJob?.cancel()
      endPress()
      if (!longPressDispatched && pointerEvent.changes.all { it.changedToUpIgnoreConsumed() }) {
        completeClick()
      }
    }
  }

  override fun onCancelPointerInput() {
    pressed = false
    longPressJob?.cancel()
    cancelPress()
  }

  override fun onDetach() {
    longPressJob?.cancel()
    singleClickJob?.cancel()
    pressed = false
    waitingForSecondClick = false
    cancelPress()
  }

  private fun startPress(position: Offset) {
    cancelPress()
    val source = interactionSource ?: return
    press = PressInteraction.Press(position).also(source::tryEmit)
  }

  private fun endPress() {
    press?.let { interactionSource?.tryEmit(PressInteraction.Release(it)) }
    press = null
  }

  fun cancelPress() {
    press?.let { interactionSource?.tryEmit(PressInteraction.Cancel(it)) }
    press = null
  }

  override fun SemanticsPropertyReceiver.applySemantics() {
    role = Role.Button
    onClick {
      dispatch(singleActions)
      performSingleHaptic()
      true
    }
    if (longActions.isNotEmpty()) {
      onLongClick {
        dispatch(longActions)
        hapticFeedback.performHapticFeedback(HapticFeedbackType.LongPress)
        true
      }
    }
  }

  private fun completeClick() {
    if (doubleActions.isEmpty()) {
      dispatch(singleActions)
      performSingleHaptic()
    } else if (waitingForSecondClick) {
      waitingForSecondClick = false
      singleClickJob?.cancel()
      dispatch(doubleActions)
      hapticFeedback.performHapticFeedback(HapticFeedbackType.KeyboardTap)
    } else {
      waitingForSecondClick = true
      singleClickJob = coroutineScope.launch {
        delay(currentValueOf(LocalViewConfiguration).doubleTapTimeoutMillis)
        if (waitingForSecondClick) {
          waitingForSecondClick = false
          dispatch(singleActions)
          performSingleHaptic()
        }
      }
    }
  }

  private fun dispatch(actions: List<RcClickActionBlock>) {
    actions.forEach(state::executeClick)
  }

  private fun performSingleHaptic() {
    if (singleActions.any { it.type == RcClickActionType.SINGLE }) {
      hapticFeedback.performHapticFeedback(HapticFeedbackType.KeyboardTap)
    }
  }

  private val singleActions: List<RcClickActionBlock>
    get() = blocks.filter {
      it.type == RcClickActionType.CLICK || it.type == RcClickActionType.SINGLE
    }

  private val longActions: List<RcClickActionBlock>
    get() = blocks.filter { it.type == RcClickActionType.LONG }

  private val doubleActions: List<RcClickActionBlock>
    get() = blocks.filter { it.type == RcClickActionType.DOUBLE }
}

internal fun Modifier.applyAndroidXTouchActions(
  modifiers: RcLayoutModifiers,
  state: RcPlayerState,
  componentIds: List<Int>,
): Modifier = then(RcTouchActionsElement(modifiers.touchActions, state, componentIds))

private data class RcTouchActionsElement(
  val actions: List<RcTouchActionBlock>,
  val state: RcPlayerState,
  val componentIds: List<Int>,
) : ModifierNodeElement<RcTouchActionsNode>() {
  override fun create(): RcTouchActionsNode = RcTouchActionsNode(actions, state, componentIds)

  override fun update(node: RcTouchActionsNode) {
    if (node.actions != actions || node.state !== state) node.onCancelPointerInput()
    node.actions = actions
    node.state = state
    node.componentIds = componentIds
  }

  override fun InspectorInfo.inspectableProperties() {
    name = "androidXTouchActions"
  }
}

private class RcTouchActionsNode(
  var actions: List<RcTouchActionBlock>,
  var state: RcPlayerState,
  var componentIds: List<Int>,
) : Modifier.Node(), PointerInputModifierNode {
  private var pointer: PointerId? = null

  override fun onPointerEvent(pointerEvent: PointerEvent, pass: PointerEventPass, bounds: IntSize) {
    if (pass == PointerEventPass.Initial && pointer == null) {
      pointerEvent.changes
        .firstOrNull { it.changedToDownIgnoreConsumed() }
        ?.let {
          pointer = it.id
          dispatch(RcTouchActionType.DOWN)
        }
    }
    if (pass != PointerEventPass.Final) return
    val change = pointerEvent.changes.firstOrNull { it.id == pointer } ?: return
    when {
      change.changedToUpIgnoreConsumed() -> finish(RcTouchActionType.UP)
      !change.pressed -> finish(RcTouchActionType.CANCEL)
      // A drag a child or a scroll took cancels; one the component's own touch expression took (a
      // slider) is still this component's touch, and releases with UP as in AndroidX.
      change.isConsumed &&
        change.position != change.previousPosition &&
        !isOwnTouchExpressionDrag(change.id, componentIds) -> finish(RcTouchActionType.CANCEL)
    }
  }

  override fun onCancelPointerInput() {
    finish(RcTouchActionType.CANCEL)
  }

  override fun onDetach() {
    finish(RcTouchActionType.CANCEL)
  }

  private fun finish(type: RcTouchActionType) {
    if (pointer == null) return
    pointer = null
    dispatch(type)
  }

  private fun dispatch(type: RcTouchActionType) {
    actions.filter { it.type == type }.forEach(state::executeTouch)
  }
}
