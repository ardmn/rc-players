package ee.schimke.composeai.rcplayer.compose

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.IndicationNodeFactory
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.indication
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.PressInteraction
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredHeightIn
import androidx.compose.foundation.layout.requiredWidthIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.CornerSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.foundation.text.modifiers.TextAutoSizeLayoutScope
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.ProvidedValue
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.center
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.inset
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.AlignmentLine
import androidx.compose.ui.layout.FirstBaseline
import androidx.compose.ui.layout.IntrinsicMeasureScope
import androidx.compose.ui.layout.LastBaseline
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.Measurable
import androidx.compose.ui.layout.MeasureResult
import androidx.compose.ui.layout.MeasureScope
import androidx.compose.ui.layout.findRootCoordinates
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.node.CompositionLocalConsumerModifierNode
import androidx.compose.ui.node.DelegatableNode
import androidx.compose.ui.node.DrawModifierNode
import androidx.compose.ui.node.LayoutModifierNode
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.node.currentValueOf
import androidx.compose.ui.node.invalidatePlacement
import androidx.compose.ui.platform.InspectorInfo
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsPropertyReceiver
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.text
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.constrainHeight
import androidx.compose.ui.unit.constrainWidth
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.offset
import androidx.compose.ui.zIndex
import ee.schimke.composeai.rcplayer.protocol.RcAccessibilitySemantics
import ee.schimke.composeai.rcplayer.protocol.RcAlignByModifier
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBorderModifier
import ee.schimke.composeai.rcplayer.protocol.RcClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionConstraintsModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerAttribute
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightInModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutCompute
import ee.schimke.composeai.rcplayer.protocol.RcMarqueeModifier
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRippleModifier
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthInModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.protocol.RcZIndexModifier
import ee.schimke.composeai.rcplayer.runtime.RcClickActionBlock
import ee.schimke.composeai.rcplayer.runtime.RcClickActionType
import ee.schimke.composeai.rcplayer.runtime.RcComponentGeometry
import ee.schimke.composeai.rcplayer.runtime.RcLayoutModifiers
import ee.schimke.composeai.rcplayer.runtime.RcLayoutNode
import ee.schimke.composeai.rcplayer.runtime.RcLinkedNode
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.roundHalfUpToInt
import ee.schimke.composeai.rcplayer.trace.RcTraceCategory
import ee.schimke.composeai.rcplayer.trace.rcTrace
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlinx.coroutines.launch

@Composable
internal fun Modifier.applyComponentModifiers(
  modifiers: RcLayoutModifiers,
  state: RcPlayerState,
  geometryComponentIds: List<Int>,
  fillMissingDimensions: Boolean,
  canvasOperations: List<RcLinkedNode>?,
  textMeasurer: TextMeasurer,
  images: MutableMap<Int, ImageBitmap>,
  theme: Int,
  modulateAlphaLayer: RcModulateAlphaLayer?,
  appliesSemantics: Boolean = true,
): Modifier {
  val density = androidx.compose.ui.platform.LocalDensity.current
  val offscreenTargets = LocalRcOffscreenTargets.current
  val captures = LocalRcComponentCaptures.current
  val typefaces = LocalRcTypefaces.current
  val documentFonts = LocalRcFonts.current
  val drawObserver = LocalRcDrawObserver.current
  val extensionSessions = LocalRcExtensionSessions.current
  val frameTime = LocalRcFrameTime.current
  val paintVersion = LocalRcPaintVersion.current
  // A `RippleModifier` is an `Indication` at its wire position, driven by the presses of the
  // component's clickable through this shared source (see `applyAndroidXRipple`).
  val rippleInteractions =
    if (modifiers.ordered.any { it is RcRippleModifier }) remember { MutableInteractionSource() }
    else null
  // The press handlers sit outside the component's padding and inside the offsets written before
  // them (see `applyPressHandlers`); the ripple is inside whatever padding and offset precede it.
  val pressInteractions =
    rcInsetPresses(
      rippleInteractions,
      if (rippleInteractions == null) Offset.Zero
      else rcRippleInset(modifiers, state, density, LocalLayoutDirection.current),
    )
  var result =
    if (modifiers.layoutComputes.isEmpty()) this
    else {
      val computeBase =
        if (modifiers.layoutComputes.any { it.operation.type == RcLayoutCompute.MEASURE }) {
          this.clipToBounds()
        } else {
          this
        }
      computeBase.applyLayoutComputes(modifiers, state)
    }
  // Measure version 5 evaluates the whole chain in declaration order, as Compose does: a
  // `widthIn` after a `width` narrows nothing the width has already fixed, and a second `width`
  // intersects with the first. Earlier versions apply the constraints first and the first
  // dimension of each axis only.
  val compositional = state.compositionalMeasure()
  // The viewport a `fillParentMax*` reads (measure version 5): the one the nearest scroll above
  // set, less the paddings applied since. Kept per chain position, as AndroidX's
  // `CompositionalMeasurePolicy` passes `vpW` and `vpH` down the chain: each scroll has a viewport
  // of
  // its own, which sets its axis to the incoming maximum when that is bounded and otherwise keeps
  // the one before it, and keeps the one before it on the other axis. A scroll's viewport is
  // written only in its own measure, before anything that reads it, so no two writers alternate and
  // no reader measures what it depends on: `verticalScroll -> fillParentMaxWidth ->
  // horizontalScroll` reads the width above, and `height(40) -> verticalScroll -> height(20) ->
  // verticalScroll` gives what is inside the 20px. The component's last scroll's viewport is the
  // one its children read.
  val viewportLocal = if (compositional) LocalRcViewport.current else null
  val ownViewport = viewportLocal?.takeIf { it.modifiers === modifiers }
  val scrollViewports =
    if (ownViewport == null) emptyList()
    else
      remember(ownViewport, modifiers.scrolls.size) {
        List(modifiers.scrolls.size) { index ->
          if (index == modifiers.scrolls.lastIndex) ownViewport
          else RcViewport(modifiers, ownViewport.parent)
        }
      }
  var chainViewport = if (ownViewport != null) ownViewport.parent else viewportLocal
  var viewportPaddingWidth = 0f
  var viewportPaddingHeight = 0f
  fun Modifier.applyViewport(index: Int): Modifier {
    val own = scrollViewports.getOrNull(index) ?: return this
    val vertical = modifiers.scrolls[index].operation.direction == RcScrollModifier.VERTICAL
    val before = chainViewport
    val paddingWidth = viewportPaddingWidth
    val paddingHeight = viewportPaddingHeight
    chainViewport = own
    viewportPaddingWidth = 0f
    viewportPaddingHeight = 0f
    fun kept(value: Int?, padding: Float): Int =
      if (value == null || value < 0) -1 else (value - padding).roundHalfUpToInt().coerceAtLeast(0)
    return layout { measurable, constraints ->
      own.set(
        this,
        width =
          if (!vertical && constraints.hasBoundedWidth) constraints.maxWidth
          else kept(before?.width(this), paddingWidth),
        height =
          if (vertical && constraints.hasBoundedHeight) constraints.maxHeight
          else kept(before?.height(this), paddingHeight),
      )
      val placeable = measurable.measure(constraints)
      layout(placeable.width, placeable.height) { placeable.place(0, 0) }
    }
  }
  if (!compositional) {
    modifiers.dimensionConstraints.forEach { constraint ->
      result = result.applyDimensionConstraint(constraint, state, density)
    }
  }
  if (fillMissingDimensions && modifiers.width == null) result = result.fillMaxWidth()
  if (fillMissingDimensions && modifiers.height == null) result = result.fillMaxHeight()
  var appliedWidth = false
  var appliedHeight = false
  var appliedCanvasOperations = false
  var graphicsLayerApplied = false
  var clipLayerApplied = false
  // The `ModulateAlpha` layer an offset is drawn into depends on where it is in the chain: before
  // the component's own graphics layer it is the enclosing one, after it the component's own, or
  // none once a clip layer (`RcClipRectModifier` / `RcRoundedClipRectModifier`) has been applied
  // or when the component's own layer has another strategy (see [RcModulateAlphaLayer]).
  val ownModulateAlphaLayer = modulateAlphaLayer.ownedBy(modifiers.graphicsLayer)
  // The paddings applied so far, in the whole pixels the chain applies them in: the canvas stream
  // undoes them (see [applyCanvasOperations]).
  var insetStart = 0
  var insetTop = 0
  var insetEnd = 0
  var insetBottom = 0

  /**
   * Appends the component's graphics layer the first time something that draws asks for it.
   *
   * Wire order puts the layer after the component's size and background modifiers, and a layer
   * appended there composites nothing: the background's `drawBehind` has already painted to the
   * parent canvas. Deferring it to just before the first drawing modifier puts the background, the
   * border and the canvas stream *inside* the layer, which is what the reference does — its layer
   * covers the component as a whole.
   */
  @Composable
  fun applyPendingGraphicsLayer(modifier: Modifier): Modifier {
    val layer = modifiers.graphicsLayer ?: return modifier
    if (graphicsLayerApplied) return modifier
    graphicsLayerApplied = true
    return modifier.applyGraphicsLayer(layer, state, ownModulateAlphaLayer)
  }

  val documentFunctions = LocalRcVisibilityFunctions.current?.definitions.orEmpty()

  val gateClockDraws = LocalRcGateClockDraws.current

  fun DrawScope.drawCanvasOperations(
    operations: List<RcLinkedNode>,
    clockGate: RcClockDrawGate,
    drawContent: DrawScope.() -> Unit,
  ) {
    run {
      clockGate.follow(frameTime) // Redraw with the clock; see [RcClockDrawGate].
      paintVersion?.intValue // And with repainted geometry; see [LocalRcPaintVersion].
      clockGate.observe(state) {
        rcTrace(RcTraceCategory.FRAME, "rc:drawCanvas") {
          drawOperations(
            operations,
            state,
            RcPaintState(typefaces, drawObserver, documentFonts, extensionSessions),
            mutableMapOf(),
            textMeasurer,
            images,
            RcFloatFunctionRuntime(documentFunctions),
            theme,
            filterTheme = true,
            offscreenTargets = offscreenTargets,
            drawContent = { drawContent() },
            active =
              geometryComponentIds.firstOrNull()?.let {
                RcActiveComponent(it, size, drawSelf = { drawContent() })
              },
            captures = captures,
          )
        }
      }
    }
  }
  fun Modifier.drawCanvas(operations: List<RcLinkedNode>, clockGate: RcClockDrawGate): Modifier =
    drawWithContent {
      val content = this
      drawCanvasOperations(operations, clockGate) { content.drawContent() }
    }

  /**
   * The component's canvas stream, as the reference paints `CanvasOperations`: after every modifier
   * decoration (backgrounds, borders, clips), so above them and inside the clips, and at the
   * component's full bounds, every padding undone. Applied last in the chain, it undoes the
   * paddings with a negative inset, and puts them back around the content it draws.
   */
  fun applyCanvasOperations(modifier: Modifier): Modifier {
    val operations = canvasOperations ?: return modifier
    appliedCanvasOperations = true
    val clockGate = RcClockDrawGate(gateClockDraws)
    val start = insetStart
    val top = insetTop
    val end = insetEnd
    val bottom = insetBottom
    if (start == 0 && top == 0 && end == 0 && bottom == 0)
      return modifier.drawCanvas(operations, clockGate)
    return modifier.drawWithContent {
      val ltr = layoutDirection == LayoutDirection.Ltr
      val left = (if (ltr) start else end).toFloat()
      val right = (if (ltr) end else start).toFloat()
      val content = this
      inset(-left, -top.toFloat(), -right, -bottom.toFloat()) {
        drawCanvasOperations(operations, clockGate) {
          inset(left, top.toFloat(), right, bottom.toFloat()) { content.drawContent() }
        }
      }
    }
  }

  val nestedClicks = modifiers.nestedClicks()
  val pressedClick = if (modifiers.clicks.isEmpty()) null else remember { RcPressedClick() }
  var pressHandlersApplied = false
  val pressProbe = LocalRcPressProbe.current?.takeIf { it.modifiers === modifiers }
  val clicksDeclined = LocalRcClicksDeclined.current

  /**
   * Appends the component's click and touch-action handlers, once, where the first of them is
   * written ([RcLayoutModifiers.pressHandlerPosition]), as Compose applies a `clickable` or
   * `pointerInput`: its hit area is the box of the chain at that point. A padding written before
   * the handler is outside it and takes no presses, one written after it is inside it and does; an
   * offset written before it moves where it is pressed and one written after it does not; a clip
   * written before it cuts it.
   *
   * `remote-core` differs on padding: it hit-tests the component's whole box whatever the order
   * (`Component.onClick` / `onTouchDown` test `contains(x, y)` against the layout box), and hands
   * the handler coordinates that leave out only the padding preceding it. This player does what
   * Compose UI does instead (`RC_CONFORMANCE_PUSHBACK.md` §27).
   *
   * The caller puts the graphics layer on first, so a press is transformed as the component is
   * drawn.
   */
  @Composable
  fun applyPressHandlers(modifier: Modifier): Modifier {
    if (pressHandlersApplied) return modifier
    pressHandlersApplied = true
    var handled =
      pressProbe?.let { probe -> modifier.onGloballyPositioned { probe.press = it } } ?: modifier
    // No indication on the clickable itself: AndroidX draws no press feedback unless the document
    // asks for a ripple, and Compose's default indication would wash the component on press, hover
    // and focus. When it does ask, the clickable's presses reach the ripple's `Indication` through
    // `pressInteractions`.
    if (clicksDeclined) {
      // Not visible, itself or through an ancestor: AndroidX's click modifiers decline the press
      // (`ClickModifierOperation.onClick` returns false unless `component.isVisible()`), and it
      // falls through to whatever is below. No handler at all, so Compose's hit test passes the
      // press on to the next sibling down rather than stopping at a disabled one.
    } else if (modifiers.clicks.any { it.type != RcClickActionType.CLICK }) {
      handled = handled.applyAndroidXMultiClick(modifiers.clicks, state, pressInteractions)
    } else if (pressedClick != null) {
      // One click is observed too: a new document may give it an inner one under the finger.
      handled =
        handled
          .then(RcPressedClickElement(modifiers.clicks.size, pressedClick))
          .clickable(interactionSource = pressInteractions, indication = null) {
            pressedClick.takeClicksToRun(modifiers.clicks).forEach(state::executeClick)
          }
          .then(RcReleaseElement(pressedClick))
    }
    if (modifiers.touchActions.isNotEmpty()) {
      handled = handled.applyAndroidXTouchActions(modifiers, state, geometryComponentIds)
    }
    return handled
  }

  // The first click's box is the `clickable`'s.
  var nestedClicksPlaced = 1
  var scrollsApplied = 0

  val rtl = nestedClicks.isNotEmpty() && LocalLayoutDirection.current == LayoutDirection.Rtl

  /** Whether the next inner click is written at [position] and before the next scroll. */
  fun nestedClickAt(position: Int): Boolean =
    nestedClicks.getOrNull(nestedClicksPlaced)?.let {
      it.position == position && it.scrollsBefore <= scrollsApplied
    } ?: false

  /**
   * Marks the box of each inner click at [position], [inset] from what is laid out here: a click
   * between two paddings is inside a run of them that is laid out as one.
   */
  fun placeNestedClicksAt(position: Int, inset: IntRect = IntRect.Zero) {
    if (clicksDeclined || pressedClick == null) return
    while (nestedClickAt(position)) {
      result = result.then(RcInnerClickElement(nestedClicksPlaced++, inset, pressedClick))
    }
  }

  /** The `ModulateAlpha` layer an offset appended now is drawn into, if any. */
  fun offsetDrawnInto(): RcModulateAlphaLayer? =
    if (clipLayerApplied) null
    else
      modulateAlphaLayer.drawnIntoOffset(modifiers.graphicsLayer, afterLayer = graphicsLayerApplied)

  // Every scroll at its place in the chain, as AndroidX's compositional measure applies each:
  // `verticalScroll -> horizontalScroll` scrolls both axes. Under inspection each reports the
  // offset it draws its content under, and the component publishes their sum.
  val scrollOffsets = if (LocalRcInspection.current) mutableListOf<State<Offset>>() else null
  fun scrollsAt(position: Int): Boolean =
    scrollsApplied < modifiers.scrolls.size &&
      modifiers.scrollPositions.getOrElse(scrollsApplied) { position } <= position

  @Composable
  fun applyScrollsAt(position: Int) {
    while (scrollsAt(position)) {
      // A layer still to come goes inside the scroll, and these boxes inside the layer.
      if (graphicsLayerApplied || modifiers.graphicsLayer == null) placeNestedClicksAt(position)
      val index = scrollsApplied++
      val scroll = modifiers.scrolls[index]
      result =
        result
          .applyViewport(index)
          .applyAndroidXScroll(scroll, state, geometryComponentIds, scrollOffsets)
      clipLayerApplied = true
      // Published once, where the first scroll sits; read when the semantics are, by which time
      // every later scroll has added its own offset.
      if (scrollsApplied == 1 && scrollOffsets != null) {
        result = result.semantics {
          rcScrollOffset = scrollOffsets.map { it.value }.reduce { sum, offset -> sum + offset }
        }
      }
    }
  }
  var operationIndex = 0
  while (operationIndex < modifiers.ordered.size) {
    if (scrollsAt(operationIndex)) applyScrollsAt(operationIndex)
    // The handlers at their wire position (see `applyPressHandlers`). Written at the same place as
    // a scroll, they go inside it, where the chain has always put them.
    if (modifiers.pressHandlerPosition == operationIndex) {
      result = applyPressHandlers(applyPendingGraphicsLayer(result))
    }
    placeNestedClicksAt(operationIndex)
    val operation = modifiers.ordered[operationIndex]
    if (operation is RcPaddingModifier && modifiers.pressHandlerPosition != null) {
      // The layer goes on outside the component's first padding when it has handlers, where it
      // went while the handlers did: a padding written before them must not move it inside.
      result = applyPendingGraphicsLayer(result)
    }
    result =
      when (operation) {
        is RcWidthModifier ->
          if (appliedWidth && !compositional) result
          else {
            appliedWidth = true
            if (compositional && operation.type == RcDimensionType.FILL_PARENT_MAX_WIDTH) {
              result.rcFillParentMax(
                horizontal = true,
                state.fillFraction(operation.value),
                chainViewport,
                viewportPaddingWidth,
              )
            } else if (compositional && operation.type == RcDimensionType.INTRINSIC_MIN) {
              // Measure version 5 fixes the width at what the rest of the chain asks for: Compose's
              // own intrinsic width (`CompositionalMeasurePolicy.evalIntrinsicChain`).
              result.rcIntrinsicSize(horizontal = true, max = false)
            } else if (compositional && operation.type == RcDimensionType.INTRINSIC_MAX) {
              result.rcIntrinsicSize(horizontal = true, max = true)
            } else result.applyWidth(operation, state, density)
          }
        is RcHeightModifier ->
          if (appliedHeight && !compositional) result
          else {
            appliedHeight = true
            if (compositional && operation.type == RcDimensionType.FILL_PARENT_MAX_HEIGHT) {
              result.rcFillParentMax(
                horizontal = false,
                state.fillFraction(operation.value),
                chainViewport,
                viewportPaddingHeight,
              )
            } else if (compositional && operation.type == RcDimensionType.INTRINSIC_MIN) {
              result.rcIntrinsicSize(horizontal = false, max = false)
            } else if (compositional && operation.type == RcDimensionType.INTRINSIC_MAX) {
              result.rcIntrinsicSize(horizontal = false, max = true)
            } else result.applyHeight(operation, state, density)
          }
        is RcWidthInModifier,
        is RcHeightInModifier,
        is RcDimensionConstraintsModifier ->
          if (compositional) result.applyDimensionConstraint(operation, state, density) else result
        is RcPaddingModifier -> {
          var left = 0f
          var top = 0f
          var right = 0f
          var bottom = 0f
          var next = operationIndex
          while (next < modifiers.ordered.size) {
            if (next > operationIndex && modifiers.breaksPaddingRunAt(next)) break
            val padding = modifiers.ordered[next] as? RcPaddingModifier ?: break
            if (next > operationIndex && nestedClickAt(next)) {
              placeNestedClicksAt(next, rcPaddingInset(left, top, right, bottom, rtl))
            }
            left += state.dpTypedPixels(state.resolve(padding.left), density)
            top += state.dpTypedPixels(state.resolve(padding.top), density)
            right += state.dpTypedPixels(state.resolve(padding.right), density)
            bottom += state.dpTypedPixels(state.resolve(padding.bottom), density)
            next++
          }
          operationIndex = next - 1
          viewportPaddingWidth += left.coerceAtLeast(0f) + right.coerceAtLeast(0f)
          viewportPaddingHeight += top.coerceAtLeast(0f) + bottom.coerceAtLeast(0f)
          insetStart += rcPaddingStartPixels(left)
          insetTop += rcPaddingStartPixels(top)
          insetEnd += rcPaddingEndPixels(left, right)
          insetBottom += rcPaddingEndPixels(top, bottom)
          result.rcPaddingPixels(left = left, top = top, right = right, bottom = bottom, density)
        }
        is RcOffsetModifier ->
          result.rcOffset(offsetDrawnInto()) { rcOffsetPixels(listOf(operation), state, density) }
        is RcZIndexModifier -> result.zIndex(state.resolve(operation.value))
        is RcBackgroundModifier,
        is RcBorderModifier ->
          applyPendingGraphicsLayer(result).applyPaintDecorator(operation, state)
        is RcClipRectModifier,
        is RcRoundedClipRectModifier -> {
          clipLayerApplied = true
          applyPendingGraphicsLayer(result).applyPaintDecorator(operation, state)
        }
        is RcRippleModifier ->
          applyPendingGraphicsLayer(result)
            .applyAndroidXRipple(
              interactions = checkNotNull(rippleInteractions),
              emitOwnPresses = modifiers.clicks.isEmpty(),
            )
        is RcGraphicsLayerModifier -> result
        is RcMarqueeModifier -> result.applyAndroidXMarquee(operation, state)
        is RcNoArg ->
          // The stream draws after every modifier (see [applyCanvasOperations]), not here.
          result
        else -> result
      }
    operationIndex++
  }
  if (scrollsAt(modifiers.ordered.size)) applyScrollsAt(modifiers.ordered.size)
  if (!appliedCanvasOperations) {
    // The layer goes on first so the canvas stream is drawn *inside* it: a component whose paint
    // arrives as canvas operations — `modifier_graphics_layer`'s scaled rect, the translation
    // tween's block — has nothing else for the layer to transform, and a layer applied after the
    // stream leaves the drawing untransformed.
    result = applyCanvasOperations(applyPendingGraphicsLayer(result))
  }
  // Handlers written after every modifier: around the content, inside the whole chain.
  if (
    !pressHandlersApplied && (modifiers.clicks.isNotEmpty() || modifiers.touchActions.isNotEmpty())
  ) {
    result = applyPressHandlers(applyPendingGraphicsLayer(result))
  }
  placeNestedClicksAt(modifiers.ordered.size)
  LocalRcContentInsetProbe.current
    ?.takeIf { it.modifiers === modifiers }
    ?.let { probe -> result = result.onPlaced { probe.inner = it } }
  if (appliesSemantics)
    modifiers.accessibility.forEach { semantics ->
      result =
        result.applyAccessibilitySemantics(
          semantics,
          state,
          hasClickAction = modifiers.clicks.isNotEmpty(),
        )
    }
  return result
}

/**
 * Compose's lambda `Modifier.offset`, placing its content with a layer of its own as that does,
 * except while [drawnInto] is a `ModulateAlpha` layer whose child layers miss its alpha
 * ([RcModulateAlphaLayer.childLayersMissAlpha]): then the content is placed without one, so the
 * alpha reaches it. That is decided each time the content is placed, so a layer whose alpha or blur
 * changes re-places it.
 *
 * The layer is what lets an animated offset move, or the content redraw, without redrawing what is
 * around it. Without it, a child that redraws often (a clock-driven canvas, say) records the whole
 * `ModulateAlpha` layer again each time; that is the price of fading it.
 *
 * [offset] is read when the content is placed, so a change re-places it without recomposing or
 * measuring; a new lambda instance only invalidates placement, as `OffsetPxNode`'s does. The start
 * edge mirrors in RTL either way.
 */
private fun Modifier.rcOffset(
  drawnInto: RcModulateAlphaLayer?,
  offset: Density.() -> IntOffset,
): Modifier = this then RcOffsetElement(offset, drawnInto)

private class RcOffsetElement(
  val offset: Density.() -> IntOffset,
  val drawnInto: RcModulateAlphaLayer?,
) : ModifierNodeElement<RcOffsetNode>() {
  override fun create(): RcOffsetNode = RcOffsetNode(offset, drawnInto)

  override fun update(node: RcOffsetNode) = node.update(offset, drawnInto)

  override fun equals(other: Any?): Boolean =
    other is RcOffsetElement && offset === other.offset && drawnInto === other.drawnInto

  override fun hashCode(): Int = 31 * offset.hashCode() + drawnInto.hashCode()

  override fun InspectorInfo.inspectableProperties() {
    name = "rcOffset"
    properties["insideModulateAlphaLayer"] = drawnInto != null
  }
}

private class RcOffsetNode(
  var offset: Density.() -> IntOffset,
  var drawnInto: RcModulateAlphaLayer?,
) : LayoutModifierNode, Modifier.Node() {
  override val shouldAutoInvalidate: Boolean = false

  fun update(offset: Density.() -> IntOffset, drawnInto: RcModulateAlphaLayer?) {
    if (this.offset !== offset || this.drawnInto !== drawnInto) invalidatePlacement()
    this.offset = offset
    this.drawnInto = drawnInto
  }

  override fun MeasureScope.measure(
    measurable: Measurable,
    constraints: Constraints,
  ): MeasureResult {
    val placeable = measurable.measure(constraints)
    return layout(placeable.width, placeable.height) {
      val value = offset()
      if (drawnInto?.childLayersMissAlpha == true) placeable.placeRelative(value.x, value.y)
      else placeable.placeRelativeWithLayer(value.x, value.y)
    }
  }
}

/** The whole pixels [offsets] move a component by, each rounded as its own modifier rounds it. */
private fun rcOffsetPixels(
  offsets: List<RcOffsetModifier>,
  state: RcPlayerState,
  density: Density,
): IntOffset {
  var x = 0
  var y = 0
  for (offset in offsets) {
    x += state.dpTypedPixels(state.resolve(offset.x), density).roundHalfUpToInt()
    y += state.dpTypedPixels(state.resolve(offset.y), density).roundHalfUpToInt()
  }
  return IntOffset(x, y)
}

/**
 * How far the component's ripple sits from its press handlers, which is what a press has to be
 * moved by to land in the ripple's own space.
 *
 * Both sit at their wire positions in the chain ([applyComponentModifiers]'s `applyPressHandlers`),
 * so this is where the chain puts the ripple less where it puts the handlers ([rcChainOrigin]): in
 * by the padding between them and moved by the offsets between them, either way round. Zero when
 * the component has no handler, and the ripple takes its own presses.
 */
private fun rcRippleInset(
  modifiers: RcLayoutModifiers,
  state: RcPlayerState,
  density: Density,
  layoutDirection: LayoutDirection,
): Offset {
  val ripple = modifiers.ordered.indexOfFirst { it is RcRippleModifier }
  val handler = modifiers.pressHandlerPosition
  if (ripple < 0 || handler == null) return Offset.Zero
  val rippleAt = rcChainOrigin(modifiers, ripple, state, density, layoutDirection)
  val handlerAt = rcChainOrigin(modifiers, handler, state, density, layoutDirection)
  return Offset((rippleAt.x - handlerAt.x).toFloat(), (rippleAt.y - handlerAt.y).toFloat())
}

/**
 * Where the chain of [modifiers] puts what it applies after its first [end] operations, from the
 * component's top left corner, in physical whole pixels: the start and top of each run of padding
 * before it and each offset before it, summed and rounded as the chain applies them.
 *
 * A press is physical and the chain is not: it applies the wire's left and right padding as start
 * and end, and `Modifier.offset` runs its x from the start edge. So under [LayoutDirection.Rtl] the
 * padding on the left is each run's *end*, and an offset moves the other way. [end] is a place a
 * run of padding ends at: an operation that is not padding, or where the chain breaks the run
 * ([breaksPaddingRunAt]).
 */
private fun rcChainOrigin(
  modifiers: RcLayoutModifiers,
  end: Int,
  state: RcPlayerState,
  density: Density,
  layoutDirection: LayoutDirection,
): IntOffset {
  val rtl = layoutDirection == LayoutDirection.Rtl
  var x = 0
  var y = 0
  var index = 0
  while (index < end) {
    val operation = modifiers.ordered[index]
    if (operation is RcPaddingModifier) {
      var left = 0f
      var top = 0f
      var right = 0f
      var next = index
      while (next < end) {
        if (next > index && modifiers.breaksPaddingRunAt(next)) break
        val padding = modifiers.ordered[next] as? RcPaddingModifier ?: break
        left += state.dpTypedPixels(state.resolve(padding.left), density)
        top += state.dpTypedPixels(state.resolve(padding.top), density)
        right += state.dpTypedPixels(state.resolve(padding.right), density)
        next++
      }
      x += if (rtl) rcPaddingEndPixels(left, right) else rcPaddingStartPixels(left)
      y += rcPaddingStartPixels(top)
      index = next
      continue
    }
    if (operation is RcOffsetModifier) {
      val shift = rcOffsetPixels(listOf(operation), state, density)
      x += if (rtl) -shift.x else shift.x
      y += shift.y
    }
    index++
  }
  return IntOffset(x, y)
}

/**
 * Whether the chain ends a run of padding before operation [index]: where the scroll or the press
 * handlers go on, which sit between the paddings on either side of them.
 */
internal fun RcLayoutModifiers.breaksPaddingRunAt(index: Int): Boolean =
  index in scrollPositions || pressHandlerPosition == index

/**
 * An interaction source whose presses reach [target] moved by [inset]: the presses of a handler in
 * the component's space, for an indication [inset] inside it. [target] itself when there is nothing
 * to move.
 */
@Composable
private fun rcInsetPresses(
  target: MutableInteractionSource?,
  inset: Offset,
): MutableInteractionSource? {
  if (target == null || inset == Offset.Zero) return target
  val source = remember(target) { MutableInteractionSource() }
  val currentInset by rememberUpdatedState(inset)
  LaunchedEffect(source, target) {
    val presses = mutableMapOf<PressInteraction.Press, PressInteraction.Press>()
    source.interactions.collect { interaction ->
      when (interaction) {
        is PressInteraction.Press -> {
          val moved = PressInteraction.Press(interaction.pressPosition - currentInset)
          presses[interaction] = moved
          target.emit(moved)
        }
        is PressInteraction.Release ->
          presses.remove(interaction.press)?.let { target.emit(PressInteraction.Release(it)) }
        is PressInteraction.Cancel ->
          presses.remove(interaction.press)?.let { target.emit(PressInteraction.Cancel(it)) }
        else -> target.emit(interaction)
      }
    }
  }
  return source
}

/**
 * Compose's `padding`, fed whole-pixel edges.
 *
 * AndroidX keeps padding in physical pixels until measure, then rounds the combined inset on each
 * axis. Compose's Dp padding rounds each edge independently, which adds a pixel whenever both wire
 * edges end in .5 (for example 31.5px + 31.5px must occupy 63px, not 64px). So the start edge is
 * rounded on its own and the end edge takes the rest of the rounded total. Whole pixels survive the
 * Dp round trip exactly, and the combined inset matches AndroidX.
 */
internal fun Modifier.rcPaddingPixels(
  left: Float,
  top: Float,
  right: Float,
  bottom: Float,
  density: Density,
): Modifier {
  val start = rcPaddingStartPixels(left)
  val topEdge = rcPaddingStartPixels(top)
  val end = rcPaddingEndPixels(left, right)
  val bottomEdge = rcPaddingEndPixels(top, bottom)
  return with(density) {
    this@rcPaddingPixels.padding(
      start = start.toDp(),
      top = topEdge.toDp(),
      end = end.toDp(),
      bottom = bottomEdge.toDp(),
    )
  }
}

/**
 * The whole pixels [rcPaddingPixels] insets each side by, the left and right ones as drawn: the
 * wire's left is the start, so in right-to-left layout it is the physical right.
 */
internal fun rcPaddingInset(
  left: Float,
  top: Float,
  right: Float,
  bottom: Float,
  rtl: Boolean,
): IntRect {
  val start = rcPaddingStartPixels(left)
  val end = rcPaddingEndPixels(left, right)
  return IntRect(
    left = if (rtl) end else start,
    top = rcPaddingStartPixels(top),
    right = if (rtl) start else end,
    bottom = rcPaddingEndPixels(top, bottom),
  )
}

/** The leading edge (start, or top) of a padding run, in the whole pixels the chain applies. */
internal fun rcPaddingStartPixels(first: Float): Int = rcPaddingEdge(first).roundHalfUpToInt()

/** The trailing edge (end, or bottom): what the rounded total leaves after the leading edge. */
internal fun rcPaddingEndPixels(first: Float, second: Float): Int =
  rcCombinedPaddingPixels(first, second) - rcPaddingStartPixels(first)

internal fun rcCombinedPaddingPixels(first: Float, second: Float): Int =
  (rcPaddingEdge(first) + rcPaddingEdge(second)).roundHalfUpToInt()

/** A padding edge in pixels, a negative or NaN one as none: Compose rounds a NaN `Dp` to 0 px. */
private fun rcPaddingEdge(pixels: Float): Float = if (pixels > 0f) pixels else 0f

internal fun RcLayoutNode.geometryComponentIds(): List<Int> =
  when (this) {
    is RcLayoutNode.Root ->
      listOf(componentId) + children.filterIsInstance<RcLayoutNode.Content>().map { it.componentId }
    is RcLayoutNode.Canvas -> listOfNotNull(componentId, content?.componentId)
    is RcLayoutNode.CanvasContent -> listOf(componentId)
    is RcLayoutNode.Box -> listOfNotNull(componentId, content?.componentId)
    is RcLayoutNode.Row -> listOf(componentId, content.componentId)
    is RcLayoutNode.Column -> listOf(componentId, content.componentId)
    is RcLayoutNode.Flow -> listOf(componentId, content.componentId)
    is RcLayoutNode.State -> listOf(componentId)
    is RcLayoutNode.CollapsibleRow -> listOf(componentId, content.componentId)
    is RcLayoutNode.CollapsibleColumn -> listOf(componentId, content.componentId)
    is RcLayoutNode.FitBox -> listOf(componentId, content.componentId)
    is RcLayoutNode.Content -> emptyList() // Its layout manager publishes the wrapper geometry.
    is RcLayoutNode.Image -> listOfNotNull(componentId, contentComponentId)
    is RcLayoutNode.EmbeddedDoc -> listOfNotNull(componentId, contentComponentId)
    is RcLayoutNode.Text -> listOfNotNull(componentId, contentComponentId)
    is RcLayoutNode.CoreText -> listOfNotNull(componentId, contentComponentId)
    is RcLayoutNode.Custom -> listOf(componentId)
  }

internal fun Modifier.trackComponentGeometry(
  componentIds: List<Int>,
  state: RcPlayerState,
  probe: RcGeometryProbe?,
  playerRoot: RcPlayerRoot?,
  /**
   * Publish each measured size from the measure pass too, before anything is placed or drawn: for a
   * document that reads its geometry only at paint time and so does not settle, this is what puts a
   * circle clip's radius in place for the first frame. See [RcPreparedDocument.settlesFirstLayout].
   */
  publishSizeOnMeasure: Boolean = false,
  /** Asks the player to recompose and redraw, for a size that changes after the first layout. */
  invalidate: () -> Unit = {},
): Modifier {
  val tracked = componentIds.distinct().filter(state::hasComponentValues)
  if (tracked.isEmpty()) return this
  // A component whose size alone the document reads, at paint time (the creation library's rounded
  // and circle clips): its size from the measure pass is all it needs. No positioning callback,
  // which
  // a scrolling list would otherwise run for every such component on every frame. A later resize
  // invalidates, as the positioning callback's publish would have.
  if (probe == null && publishSizeOnMeasure && tracked.all(state::readsComponentSizeOnly)) {
    val published = booleanArrayOf(false)
    return layout { measurable, constraints ->
      val placeable = measurable.measure(constraints)
      val width = placeable.width.toFloat()
      val height = placeable.height.toFloat()
      // After the first layout a change is announced: drawn again when only drawing reads it,
      // recomposed when layout does (`publishComponentSizeChange`).
      if (published[0])
        tracked.forEach { id -> state.publishComponentSizeChange(id, width, height) }
      else tracked.forEach { id -> state.publishComponentSize(id, width, height) }
      published[0] = true
      layout(placeable.width, placeable.height) { placeable.place(0, 0) }
    }
  }
  // A settling pass is measured and thrown away, never placed, so it publishes the one thing a
  // measure pass knows. The size is the node's own from this point of the chain inward — the same
  // size `coordinates.size` reports below — so the pass the player keeps measures against it.
  if (probe != null) {
    return layout { measurable, constraints ->
      val placeable = measurable.measure(constraints)
      tracked.forEach { id ->
        probe.onPublished(
          state.publishComponentSize(id, placeable.width.toFloat(), placeable.height.toFloat()),
        )
      }
      layout(placeable.width, placeable.height) { placeable.place(0, 0) }
    }
  }
  val measured =
    if (probe == null && publishSizeOnMeasure) {
      layout { measurable, constraints ->
        val placeable = measurable.measure(constraints)
        tracked.forEach { id ->
          state.publishComponentSize(id, placeable.width.toFloat(), placeable.height.toFloat())
        }
        layout(placeable.width, placeable.height) { placeable.place(0, 0) }
      }
    } else this
  return measured.onGloballyPositioned { coordinates ->
    val local = coordinates.positionInParent()
    // The document's root, as AndroidX measures ROOT_X / ROOT_Y, not the host window's: a player in
    // a scrolling list would otherwise publish a new position on every frame of the scroll, and a
    // changed value refreshes every expression and recomposes the whole player.
    val root =
      playerRoot?.coordinates?.takeIf { it.isAttached }?.localPositionOf(coordinates, Offset.Zero)
        ?: coordinates.positionInRoot()
    val geometry =
      RcComponentGeometry(
        width = coordinates.size.width.toFloat(),
        height = coordinates.size.height.toFloat(),
        localX = local.x,
        localY = local.y,
        rootX = root.x,
        rootY = root.y,
      )
    tracked.forEach { state.publishComponentGeometry(it, geometry) }
  }
}

/**
 * Publishes this component's identity onto the semantics tree, when inspection is on.
 *
 * The sibling of [trackComponentGeometry], and deliberately separate from it. That one feeds the
 * *document* — it publishes only the components a `ComponentValue` binds, because that is all a
 * document can read — and widening it to every node would make every document pay for an
 * observation only a harness wants.
 *
 * No geometry is written here, and that is the point: a semantics node already exposes
 * `positionInRoot`, `size` and `boundsInRoot`, read from the layout node on demand. Pushing
 * geometry instead would mean an `onGloballyPositioned` per component, firing after every layout
 * pass of the whole tree, to deliver numbers the reader could have pulled.
 *
 * Returns the receiver untouched when inspection is off, so no semantics modifier is added and the
 * chain is byte-for-byte what it was before this existed.
 */

/** Drops padding, for the layouts whose reference sizes to its content rather than to a chain. */
internal fun RcLayoutModifiers.withoutPadding(): RcLayoutModifiers {
  if (padding.isEmpty()) return this
  return removingOrdered { it is RcPaddingModifier }.copy(padding = emptyList())
}

/**
 * This component's modifiers with every width and height dropped, so it wraps its content.
 *
 * Only `StateLayout` uses this, and only because AndroidX's own state container does: its `measure`
 * is overridden to measure the branch it is showing and take that branch's size, and never applies
 * its own dimension modifiers — a fill *or* an exact size. Dropping only fills left
 * `interaction_click_button`'s `height(100)` state container at 100 where AndroidX reports the
 * shown branch's 40. Dropping the modifier from both `ordered` and the resolved `width`/`height`
 * matters — `applyComponentModifiers` walks the ordered list to preserve AndroidX's order-sensitive
 * modifier semantics and consults the resolved fields separately, so removing it from one and not
 * the other would apply half of it.
 */
internal fun RcLayoutModifiers.withoutDimensions(): RcLayoutModifiers {
  if (width == null && height == null) return this
  return removingOrdered { it is RcWidthModifier || it is RcHeightModifier }
    .copy(width = null, height = null)
}

/**
 * Drops the operations [predicate] selects from `ordered`, moving
 * [RcLayoutModifiers.scrollPositions] with them.
 *
 * Each of `scrollPositions` counts the operations that precede the scroll in wire order, so it is
 * an index into `ordered` — filtering an operation out from in front of it leaves the index
 * pointing at the wrong place. `padding -> scroll -> offset` became `[offset]` with the position
 * still at 1, and `applyComponentModifiers` then never matched it and appended scrolling *after*
 * the offset, reversing the two.
 */
internal fun RcLayoutModifiers.removingOrdered(
  predicate: (RcOperation) -> Boolean,
): RcLayoutModifiers {
  val droppedBefore =
    ordered.runningFold(0) { dropped, operation ->
      if (predicate(operation)) dropped + 1 else dropped
    }
  fun moved(position: Int) = position - droppedBefore[position]
  // The deprecated `scrollPosition` is the last of `scrollPositions`, so it moves with them.
  return copy(
    ordered = ordered.filterNot(predicate),
    scrolls = scrolls,
    scrollPositions = scrollPositions.map(::moved),
    pressHandlerPosition = pressHandlerPosition?.let(::moved),
    clicks =
      clicks.map {
        RcClickActionBlock(
          children = it.children,
          type = it.type,
          position = moved(it.position),
          scrollsBefore = it.scrollsBefore,
        )
      },
  )
}

/**
 * Greedy word wrap on character counts — the closed-form Ahem model (`CONFORMANCE_FORMAT.md` §2.3).
 */
/** The latest text layout of one text component, written during its own measure pass. */
internal class RcTextLines {
  var result: TextLayoutResult? = null
}

/**
 * Sizes a text component to its lines, as AndroidX's `CoreText` does, rather than to the width it
 * was allowed.
 *
 * Compose lays a paragraph out across the whole available width and reports that width as soon as
 * the text wraps, so a wrapped `CoreText` measured 200 px where AndroidX reports its widest line,
 * 144 — which moves anything aligned against it and widens its background. This keeps the paragraph
 * as laid out and narrows the node to the span its lines cover, shifting it so that centred and
 * end-aligned lines keep their positions within that span. It never goes below the incoming
 * minimum, so an explicit width still wins.
 *
 * Truncated text keeps the full width — it was cut because it did not fit — unless [truncatedWidth]
 * says how a truncated run is sized.
 */
internal fun Modifier.fitToLines(
  lines: RcTextLines,
  truncatedBlock: ((maxWidth: Float, fontSize: Float) -> Size)? = null,
): Modifier = layout { measurable, constraints ->
  val placeable = measurable.measure(constraints)
  val result = lines.result
  if (result != null && result.hasVisualOverflow && truncatedBlock != null) {
    // The size the paragraph was laid out at, which autosize chose.
    val laidOutFontSize = with(this) { result.layoutInput.style.fontSize.toPx() }
    val block = truncatedBlock(placeable.width.toFloat(), laidOutFontSize)
    val width =
      constraints
        .constrainWidth(ceil(block.width - LINE_EXTENT_EPSILON).toInt())
        .coerceAtMost(placeable.width)
    val height =
      constraints
        .constrainHeight(ceil(block.height - LINE_EXTENT_EPSILON).toInt())
        .coerceAtMost(placeable.height)
    return@layout layout(width, height) { placeable.place(0, 0) }
  }
  if (result == null || result.lineCount == 0 || result.hasVisualOverflow) {
    return@layout layout(placeable.width, placeable.height) { placeable.place(0, 0) }
  }
  var left = Float.MAX_VALUE
  var right = 0f
  for (line in 0 until result.lineCount) {
    left = minOf(left, result.getLineLeft(line))
    right = maxOf(right, result.getLineRight(line))
  }
  // A line's extent is a float sum of advances, so a run of whole-pixel glyphs can land a hair
  // above an integer; rounding that hair up reported 229 for a 228 px line.
  val span = ceil(right - left - LINE_EXTENT_EPSILON).toInt()
  val width = constraints.constrainWidth(span).coerceAtMost(placeable.width)
  val shift = if (width < placeable.width) -left.roundHalfUpToInt() else 0
  layout(width, placeable.height) { placeable.place(shift, 0) }
}

internal const val LINE_EXTENT_EPSILON = 0.01f

/** What a document's reads of the clock ask for, in rising order: see `clockReads`. */
internal fun rcAhemWrap(text: String, availableWidthPx: Float, fontSizePx: Float): List<String> {
  if (fontSizePx <= 0f || availableWidthPx <= 0f) return listOf(text)
  val perLine = floor(availableWidthPx / fontSizePx).toInt().coerceAtLeast(1)
  val lines = mutableListOf<String>()
  text.split('\n').forEach { paragraph ->
    if (paragraph.isEmpty()) {
      lines += ""
      return@forEach
    }
    var line = ""
    paragraph.split(' ').forEach { word ->
      if (line.isNotEmpty() && line.length + 1 + word.length <= perLine) {
        line = "$line $word"
        return@forEach
      }
      if (line.isNotEmpty()) lines += line
      // A word longer than a line is cut into line-sized pieces; the last piece, if it is short,
      // starts the next line rather than taking one of its own.
      val pieces = word.chunked(perLine).ifEmpty { listOf("") }
      lines += pieces.dropLast(1)
      line = pieces.last()
      if (line.length == perLine && pieces.size > 1) {
        lines += line
        line = ""
      }
    }
    if (line.isNotEmpty()) lines += line
  }
  return lines
}

/**
 * The block a truncated run fills under the closed-form Ahem model (`CONFORMANCE_FORMAT.md` §2.3):
 * greedy word wrap, the first [maxLines] lines kept and, for an [ellipsis], `"..."` appended to the
 * last kept line — cutting it back to three short of a full line when the dots would not fit. As
 * wide as the widest kept line and as tall as the kept lines, one font size a character and a line.
 */
internal fun rcAhemTruncatedBlock(
  text: String,
  availableWidthPx: Float,
  fontSizePx: Float,
  maxLines: Int,
  ellipsis: Boolean = true,
): Size {
  val perLine = floor(availableWidthPx / fontSizePx).toInt().coerceAtLeast(1)
  val wrapped = rcAhemWrap(text, availableWidthPx, fontSizePx)
  val kept = wrapped.take(maxLines.coerceAtLeast(1)).toMutableList()
  if (ellipsis && wrapped.size > kept.size && kept.isNotEmpty()) {
    val last = kept.last()
    kept[kept.lastIndex] =
      if (last.length + ELLIPSIS.length <= perLine) last + ELLIPSIS
      else last.take((perLine - ELLIPSIS.length).coerceAtLeast(0)) + ELLIPSIS
  }
  return Size((kept.maxOfOrNull { it.length } ?: 0) * fontSizePx, kept.size * fontSizePx)
}

private const val ELLIPSIS = "..."

/**
 * Autosize under the closed-form Ahem model, resolved where Compose resolves it.
 *
 * `TextAutoSize.getFontSize` is handed the incoming [Constraints] — the one place the available
 * space is visible at the moment the size is chosen. Earlier attempts at this tried to obtain that
 * space by wrapping `CoreText` in a `BoxWithConstraints` or a `SubcomposeLayout`; both reported the
 * host's size rather than the text run's. No host is needed.
 *
 * The search is the reference harness's own (`CoreText.computeWrapSize` over its Ahem text layout):
 * bisect `[minFontSize, maxFontSize]` on whether the block is *strictly* shorter than the box, snap
 * down to the half-point grid, then take one half-step more if that still fits. The block is the
 * first `maxLines` lines of [rcAhemWrap] — the declared cap, whatever the overflow — and width
 * never enters it: a word too long for a line is cut into more lines, which is what makes a narrow
 * box pick a smaller size.
 *
 * Every line is one em tall (`0.8em` ascent + `0.2em` descent), so a block is `lines × size`.
 */
internal class RcAhemAutoSize(
  private val minPx: Float,
  private val maxPx: Float,
  private val maxLines: Int,
  private val stepPx: Float = 0.5f,
) : TextAutoSize {
  override fun TextAutoSizeLayoutScope.getFontSize(
    constraints: Constraints,
    text: AnnotatedString,
  ): TextUnit {
    val width = constraints.maxWidth.toFloat()
    val height = constraints.maxHeight.toFloat()
    fun fits(size: Float): Boolean =
      rcAhemWrap(text.text, width, size).take(maxLines).size * size < height
    // A bisection on height alone, then one half-step up if that still fits — the reference's
    // `CoreText.computeWrapSize`. Width never enters it: a word too long for a line is cut into
    // more lines, which is what makes a narrow box choose a smaller size.
    var low = minPx
    var high = maxPx
    while (high - low >= stepPx) {
      val current = (low + high) / 2f
      if (fits(current)) low = current else high = current
    }
    var size = floor((low - minPx) / stepPx) * stepPx + minPx
    if (size + stepPx < maxPx && fits(size + stepPx)) size += stepPx
    return with(this) { size.coerceAtLeast(minPx).toSp() }
  }

  override fun equals(other: Any?): Boolean =
    other is RcAhemAutoSize &&
      minPx == other.minPx &&
      maxPx == other.maxPx &&
      maxLines == other.maxLines &&
      stepPx == other.stepPx

  override fun hashCode(): Int =
    ((minPx.hashCode() * 31 + maxPx.hashCode()) * 31 + maxLines) * 31 + stepPx.hashCode()
}

/** Reports this component's coordinates to a host listener; nothing at all when there is none. */
internal fun Modifier.reportComponentCoordinates(
  componentId: Int?,
  listener: RcComponentCoordinatesListener?,
): Modifier =
  if (listener == null || componentId == null) this
  else onGloballyPositioned { listener.onPositioned(componentId, it) }

/**
 * Reports a text component's layout and content box to a host listener, each time it is placed;
 * nothing when there is none. Only from placement, which follows every re-layout of a text that is
 * shown, so a report always describes where the text is. A text its collapsible parent dropped is
 * not placed, and reports nothing, however often it re-lays out.
 */
internal fun Modifier.reportTextLayout(
  componentId: Int?,
  listener: RcComponentCoordinatesListener?,
  lines: RcTextLines,
): Modifier =
  if (listener == null || componentId == null) this
  else
    onGloballyPositioned { coordinates ->
      lines.result?.let { listener.onTextLaidOut(componentId, coordinates, it) }
    }

/**
 * Hands a host listener this component's click and single-click actions as one runnable click, once
 * this composition of it has been placed, and takes that click back when it leaves; nothing at all
 * when there is no listener or no click.
 *
 * "Placed" because some compositions only measure: a `FitBox` composes every alternative to probe
 * its size, and only the one it picks is placed and can be tapped. The returned modifier is what
 * notices the placement. A collapsible layout that drops the component, or one of its ancestors,
 * later takes the click back ([RcPlacementGate]).
 */
@Composable
internal fun reportClickAction(
  node: RcLayoutNode,
  state: RcPlayerState,
  listener: RcComponentCoordinatesListener?,
  collapse: RcCollapse?,
): Modifier {
  if (listener == null) return Modifier
  val clicks = node.modifiers.clicks.clicksWithoutPoint()
  if (clicks.isEmpty()) return Modifier
  val componentId = node.componentId
  val haptics = LocalHapticFeedback.current
  var placed by remember { mutableStateOf(false) }
  // Placed once is not placed now: a collapsible layout that kept this component can drop it on a
  // later measure, and a collapsible that kept nothing is not placed itself. An INVISIBLE one is
  // placed, but AndroidX runs no click of a component that is not visible, a programmatic one
  // included.
  val hidden =
    LocalRcPlacementGate.current?.hidden == true ||
      collapse?.collapsed == true ||
      LocalRcClicksDeclined.current
  if (placed && !hidden) {
    DisposableEffect(listener, componentId, clicks, state, haptics) {
      // What a tap runs, feedback included: a single-click block taps the keyboard haptic.
      val click = {
        clicks.forEach(state::executeClick)
        if (clicks.any { it.type == RcClickActionType.SINGLE }) {
          haptics.performHapticFeedback(HapticFeedbackType.KeyboardTap)
        }
      }
      listener.onClickActionAdded(componentId, click)
      onDispose { listener.onClickActionRemoved(componentId, click) }
    }
  }
  return Modifier.onPlaced { placed = true }
}

/**
 * Under inspection, the components inside a GONE one, each reported GONE where it is nested.
 * AndroidX keeps a GONE component's subtree in its tree, unmeasured and unplaced, and reports every
 * component in it as GONE, whatever its own visibility; this player does not compose the subtree,
 * so it publishes the same nodes, at zero size, without rendering anything of them.
 */
@Composable
internal fun RcGoneDescendantsReport(node: RcLayoutNode) {
  node.goneSubtreeChildren().forEach { child ->
    val id = child.componentId
    val kind = child.androidXComponentKind()
    if (kind == null) {
      RcGoneDescendantsReport(child)
    } else {
      key(rcStableKey(id)) {
        Layout(
          content = { RcGoneDescendantsReport(child) },
          modifier =
            Modifier.semantics {
              rcComponentId = id
              rcComponentKind = kind
              rcComponentVisibility = 0
            },
        ) { measurables, _ ->
          val placeables = measurables.map { it.measure(Constraints.fixed(0, 0)) }
          layout(0, 0) { placeables.forEach { it.place(0, 0) } }
        }
      }
    }
  }
}

/**
 * Under inspection, whether a component encloses this one that is INVISIBLE. AndroidX reports every
 * component inside an INVISIBLE one as INVISIBLE, whatever its own visibility short of GONE, as it
 * reports those inside a GONE one GONE ([RcGoneDescendantsReport]). This player draws nothing of
 * them either way, through the INVISIBLE component's own alpha; only what the tree reports changes.
 * Always false outside inspection.
 */
internal val LocalRcInvisibleAncestor = compositionLocalOf { false }

/**
 * Whether this component, or one enclosing it, is INVISIBLE, so its click handlers take no press.
 * AndroidX's click modifiers run only for a visible component (`Component.isVisible()`, which reads
 * the component's own visibility and its ancestors'), and a press they decline goes on to the
 * component below, as View's `INVISIBLE` does. A component fading out keeps taking presses until it
 * has gone: AndroidX holds it VISIBLE for its exit. Unlike [LocalRcInvisibleAncestor] this is not
 * an inspection seam: it changes what a press does.
 */
internal val LocalRcClicksDeclined = compositionLocalOf { false }

/**
 * The composition locals a component's body provides: each of the five only when it differs from
 * the value the enclosing component left (`...Above`), since an equal one changes nothing a reader
 * sees. The probes compare by identity, as their readers match them by their modifiers; [viewport]
 * is the component's own scroll viewport, null to keep the enclosing one.
 */
internal fun rcChangedLocals(
  insetProbe: RcContentInsetProbe?,
  insetProbeAbove: RcContentInsetProbe?,
  pressProbe: RcPressProbe?,
  pressProbeAbove: RcPressProbe?,
  viewport: RcViewport?,
  viewportAbove: RcViewport?,
  invisibleAncestor: Boolean,
  invisibleAncestorAbove: Boolean,
  clicksDeclined: Boolean,
  clicksDeclinedAbove: Boolean,
): Array<ProvidedValue<*>> {
  var count = 0
  if (insetProbe !== insetProbeAbove) count++
  if (pressProbe !== pressProbeAbove) count++
  if (viewport != null && viewport !== viewportAbove) count++
  if (invisibleAncestor != invisibleAncestorAbove) count++
  if (clicksDeclined != clicksDeclinedAbove) count++
  if (count == 0) return NoRcChangedLocals
  val values = ArrayList<ProvidedValue<*>>(count)
  if (insetProbe !== insetProbeAbove) values += LocalRcContentInsetProbe provides insetProbe
  if (pressProbe !== pressProbeAbove) values += LocalRcPressProbe provides pressProbe
  if (viewport != null && viewport !== viewportAbove) values += LocalRcViewport provides viewport
  if (invisibleAncestor != invisibleAncestorAbove) {
    values += LocalRcInvisibleAncestor provides invisibleAncestor
  }
  if (clicksDeclined != clicksDeclinedAbove) values += LocalRcClicksDeclined provides clicksDeclined
  return values.toTypedArray()
}

private val NoRcChangedLocals: Array<ProvidedValue<*>> = emptyArray()

/** The children a GONE component's subtree holds, its content nodes included. */
private fun RcLayoutNode.goneSubtreeChildren(): List<RcLayoutNode> =
  when (this) {
    is RcLayoutNode.Canvas -> listOfNotNull(content)
    is RcLayoutNode.Custom -> children
    else -> layoutChildren()
  }

internal fun Modifier.inspectComponent(
  node: RcLayoutNode,
  visibility: Int,
  inspecting: Boolean,
  contentInset: Offset,
  insetProbe: RcContentInsetProbe? = null,
  pressProbe: RcPressProbe? = null,
): Modifier {
  if (!inspecting) return this
  val id = node.componentId ?: return this
  val kind = node.androidXComponentKind() ?: return this
  val insetProbed = insetProbe?.let { probe -> onPlaced { probe.outer = it }.then(this) } ?: this
  val probed =
    pressProbe?.let { probe -> onGloballyPositioned { probe.outer = it }.then(insetProbed) }
      ?: insetProbed
  // A clickable merges what it holds, and a node that merges takes its bounds from its outermost
  // merging modifier: the clickable's, which is inside any padding written before it. Merging here
  // too keeps the component's reported box its outer one; the clickable merged the node already.
  return probed.semantics(mergeDescendants = node.modifiers.clicks.isNotEmpty()) {
    rcComponentId = id
    rcComponentKind = kind
    rcComponentVisibility = visibility
    val inset = insetProbe?.inset ?: contentInset
    if (inset != Offset.Zero) rcContentInset = inset
    pressProbe?.bounds?.let { rcPressBounds = it }
  }
}

/**
 * Where a component's press handlers take presses, measured under inspection: the outermost
 * modifier's coordinates and those the handlers were applied at, each time either moves on screen
 * (an ancestor's scroll or transform included, hence `onGloballyPositioned`). See
 * [RcPressBoundsKey].
 */
internal class RcPressProbe(val modifiers: RcLayoutModifiers) {
  var outer: LayoutCoordinates? = null
    set(value) {
      field = value
      update()
    }

  var press: LayoutCoordinates? = null
    set(value) {
      field = value
      update()
    }

  /** Null until both ends are placed, or when the handlers cover the whole component. */
  var bounds: androidx.compose.ui.geometry.Rect? by mutableStateOf(null)
    private set

  private fun update() {
    val outer = outer ?: return
    val press = press ?: return
    if (!outer.isAttached || !press.isAttached) return
    val rect = outer.localBoundingBoxOf(press, clipBounds = false)
    val whole =
      androidx.compose.ui.geometry.Rect(
        0f,
        0f,
        outer.size.width.toFloat(),
        outer.size.height.toFloat(),
      )
    // Compared in the component's own space; published in the root's, mapped as Compose's own hit
    // test maps a press: through every transform between the handlers and the root, and cut by
    // every clipping layer on the way (an ancestor's clip or scroll viewport).
    bounds =
      if (rect == whole) null
      else press.findRootCoordinates().localBoundingBoxOf(press, clipBounds = true)
  }
}

internal val LocalRcPressProbe = compositionLocalOf<RcPressProbe?> { null }

/**
 * Where a component's content starts inside it, measured under inspection: the outermost and the
 * innermost modifier's coordinates, as each is placed. See `insetProbe` in
 * [RenderLayoutNodeContent].
 */
internal class RcContentInsetProbe(val modifiers: RcLayoutModifiers) {
  var outer: LayoutCoordinates? = null
    set(value) {
      field = value
      update()
    }

  var inner: LayoutCoordinates? = null
    set(value) {
      field = value
      update()
    }

  /** Null until both ends are placed, or when the chain never reached the innermost end. */
  var inset: Offset? by mutableStateOf(null)
    private set

  private fun update() {
    val outer = outer ?: return
    val inner = inner ?: return
    if (!outer.isAttached || !inner.isAttached) return
    inset = outer.localPositionOf(inner, Offset.Zero)
  }
}

/**
 * The viewport a scroll gives what it scrolls, for a measure version 5 `fillParentMaxWidth` /
 * `fillParentMaxHeight` (AndroidX `RemoteContext.mViewportWidth`): written as the component that
 * scrolls is measured, so before anything inside it is. -1 on an axis no scroll above bounds.
 */
internal class RcViewport(val modifiers: RcLayoutModifiers, val parent: RcViewport?) {
  // Snapshot state: a `fillParentMax*` below reads it in its measure, and its own constraints do
  // not change when the viewport does (the scrolled axis stays unbounded), so it has to be told.
  // One value per layout pass: under a layout animation the lookahead and the approach pass measure
  // at different sizes, and a value both wrote would invalidate the other pass's readers forever.
  private val approachWidth = mutableIntStateOf(-1)
  private val approachHeight = mutableIntStateOf(-1)
  private val lookaheadWidth = mutableIntStateOf(-1)
  private val lookaheadHeight = mutableIntStateOf(-1)

  fun width(scope: IntrinsicMeasureScope): Int =
    (if (scope.isLookingAhead) lookaheadWidth else approachWidth).intValue

  fun height(scope: IntrinsicMeasureScope): Int =
    (if (scope.isLookingAhead) lookaheadHeight else approachHeight).intValue

  fun set(scope: IntrinsicMeasureScope, width: Int, height: Int) {
    if (scope.isLookingAhead) {
      lookaheadWidth.intValue = width
      lookaheadHeight.intValue = height
    } else {
      approachWidth.intValue = width
      approachHeight.intValue = height
    }
  }
}

internal val LocalRcViewport = compositionLocalOf<RcViewport?> { null }

/**
 * An INTRINSIC_MIN / INTRINSIC_MAX dimension under measure version 5: the axis fixed at the rest of
 * the chain's intrinsic size, as `Modifier.width(IntrinsicSize.Min)` and its siblings fix it, and
 * clamped into the incoming constraints.
 *
 * Compose's own modifier throws when the content below it holds a `SubcomposeLayout` — a FitBox,
 * whose alternatives this player measures in one — because those cannot answer intrinsics. The
 * document would then crash where AndroidX lays it out, so a query that throws falls back to the
 * size the content measures at with the axis left free (wrap content).
 */
internal fun Modifier.rcIntrinsicSize(horizontal: Boolean, max: Boolean): Modifier =
  layout { measurable, constraints ->
    val intrinsic =
      try {
        when {
          horizontal && max -> measurable.maxIntrinsicWidth(constraints.maxHeight)
          horizontal -> measurable.minIntrinsicWidth(constraints.maxHeight)
          max -> measurable.maxIntrinsicHeight(constraints.maxWidth)
          else -> measurable.minIntrinsicHeight(constraints.maxWidth)
        }
      } catch (_: IllegalStateException) {
        null
      }
    val childConstraints =
      if (intrinsic != null) {
        if (horizontal) {
          val width = constraints.constrainWidth(intrinsic)
          constraints.copy(minWidth = width, maxWidth = width)
        } else {
          val height = constraints.constrainHeight(intrinsic)
          constraints.copy(minHeight = height, maxHeight = height)
        }
      } else if (horizontal) constraints.copy(minWidth = 0) else constraints.copy(minHeight = 0)
    val placeable = measurable.measure(childConstraints)
    layout(
      constraints.constrainWidth(placeable.width),
      constraints.constrainHeight(placeable.height),
    ) {
      placeable.place(0, 0)
    }
  }

/**
 * `fillParentMax*` under measure version 5: [fraction] of the [viewport] less the paddings applied
 * since it was set, or of the incoming maximum outside any scroll; nothing when neither bounds the
 * axis. Clamped into the incoming constraints, as every dimension is.
 */
private fun Modifier.rcFillParentMax(
  horizontal: Boolean,
  fraction: Float,
  viewport: RcViewport?,
  padding: Float,
): Modifier = layout { measurable, constraints ->
  val f = if (fraction < 1f) (if (fraction > 0f) fraction else 0f) else 1f
  val raw = viewport?.let { if (horizontal) it.width(this) else it.height(this) } ?: -1
  val maximum = if (horizontal) constraints.maxWidth else constraints.maxHeight
  val basis =
    when {
      raw >= 0 -> (raw - padding).coerceAtLeast(0f)
      maximum != Constraints.Infinity -> maximum.toFloat()
      else -> -1f
    }
  val fixed =
    if (basis < 0f) constraints
    else {
      val target = (basis * f).roundHalfUpToInt()
      if (horizontal) {
        val width = constraints.constrainWidth(target)
        constraints.copy(minWidth = width, maxWidth = width)
      } else {
        val height = constraints.constrainHeight(target)
        constraints.copy(minHeight = height, maxHeight = height)
      }
    }
  val placeable = measurable.measure(fixed)
  layout(placeable.width, placeable.height) { placeable.place(0, 0) }
}

/** The probe of the component whose modifiers are being applied; see [RcContentInsetProbe]. */
internal val LocalRcContentInsetProbe = compositionLocalOf<RcContentInsetProbe?> { null }

/**
 * The top-left inset this component's padding modifiers impose on its children, in pixels.
 *
 * Summed over every `RcPaddingModifier` in the chain, matching how `applyComponentModifiers`
 * applies them — AndroidX writes consecutive padding operations and the player accumulates rather
 * than replaces. Computed here, before the chain is built, because the component's semantics node
 * sits *outside* the padding: a value published from inside it would land on a different layout
 * node and never reach the same semantics configuration.
 */
@Composable
internal fun rcContentInsetPixels(
  modifiers: RcLayoutModifiers,
  state: RcPlayerState,
  density: Density,
): Offset {
  var left = 0f
  var top = 0f
  modifiers.ordered.forEach { operation ->
    if (operation is RcPaddingModifier) {
      left += state.dpTypedPixels(state.resolve(operation.left), density)
      top += state.dpTypedPixels(state.resolve(operation.top), density)
    }
  }
  return if (left == 0f && top == 0f) Offset.Zero else Offset(left, top)
}

/**
 * Publishes the document's non-visual state — slots, named variables, particles — onto the player's
 * outermost node.
 *
 * It rides the same semantics channel as the tree so a reader needs one traversal and no second
 * API, and it sits at the player's root rather than the *document's* root component because the two
 * are not the same thing: a canvas-only document has no layout components whatsoever.
 */
internal fun Modifier.inspectDocument(state: RcPlayerState, inspecting: Boolean): Modifier =
  if (!inspecting) this else semantics { rcDocumentState = state }

/**
 * This node's class in AndroidX's vocabulary, or null for a node AndroidX's tree does not name.
 *
 * The portable name rather than the Kotlin one, because the wire format is AndroidX's: a consumer
 * comparing two players should not have to know that this one spells its box `RcLayoutNode.Box`.
 * `Content` and `CanvasContent` return null — they are wrappers with no entry of their own.
 */
private fun RcLayoutNode.androidXComponentKind(): String? =
  when (this) {
    is RcLayoutNode.Root -> "RootLayoutComponent"
    is RcLayoutNode.Box -> "BoxLayout"
    is RcLayoutNode.Row -> "RowLayout"
    is RcLayoutNode.Column -> "ColumnLayout"
    is RcLayoutNode.Flow -> "FlowLayout"
    is RcLayoutNode.State -> "StateLayout"
    is RcLayoutNode.FitBox -> "FitBoxLayout"
    is RcLayoutNode.CollapsibleRow -> "CollapsibleRowLayout"
    is RcLayoutNode.CollapsibleColumn -> "CollapsibleColumnLayout"
    is RcLayoutNode.Image -> "ImageLayout"
    is RcLayoutNode.EmbeddedDoc -> "RcDocLayout"
    is RcLayoutNode.Canvas -> "CanvasLayout"
    is RcLayoutNode.CoreText -> "CoreText"
    is RcLayoutNode.Text -> "TextLayout"
    is RcLayoutNode.Custom -> "CustomLayout"
    is RcLayoutNode.Content,
    is RcLayoutNode.CanvasContent -> null
  }

private fun Modifier.applyAccessibilitySemantics(
  operation: RcAccessibilitySemantics,
  state: RcPlayerState,
  hasClickAction: Boolean,
): Modifier {
  val properties: SemanticsPropertyReceiver.() -> Unit = {
    operation.contentDescriptionId
      .takeUnless { it == 0 }
      ?.let { id -> state.text(id)?.let { contentDescription = it } }
    operation.textId
      .takeUnless { it == 0 }
      ?.let { id -> state.text(id)?.let { text = AnnotatedString(it) } }
    operation.stateDescriptionId
      .takeUnless { it == 0 }
      ?.let { id -> state.text(id)?.let { stateDescription = it } }
    androidXSemanticsRole(operation.role)?.let { role = it }
    if (!operation.enabled) disabled()
    if (operation.clickable && !hasClickAction) {
      onClick { false }
      rcAccessibilityOnlyClick = true
    }
  }
  return when (operation.mode) {
    RcAccessibilitySemantics.MODE_SET -> semantics(properties = properties)
    RcAccessibilitySemantics.MODE_CLEAR_AND_SET -> clearAndSetSemantics(properties)
    RcAccessibilitySemantics.MODE_MERGE ->
      semantics(mergeDescendants = true, properties = properties)
    else -> this
  }
}

internal fun androidXSemanticsRole(role: Int): Role? =
  when (role) {
    RcAccessibilitySemantics.ROLE_BUTTON -> Role.Button
    RcAccessibilitySemantics.ROLE_CHECKBOX -> Role.Checkbox
    RcAccessibilitySemantics.ROLE_SWITCH -> Role.Switch
    RcAccessibilitySemantics.ROLE_RADIO_BUTTON -> Role.RadioButton
    RcAccessibilitySemantics.ROLE_TAB -> Role.Tab
    RcAccessibilitySemantics.ROLE_IMAGE -> Role.Image
    RcAccessibilitySemantics.ROLE_DROPDOWN_LIST -> Role.DropdownList
    RcAccessibilitySemantics.ROLE_PICKER -> Role.ValuePicker
    RcAccessibilitySemantics.ROLE_CAROUSEL -> Role.Carousel
    else -> null
  }

/**
 * Indices into a layout compute's bounds list, as the native Swift player's
 * `NativeSwiftLayoutComputeBound` names them; the player reads the first four of the result.
 */
private object LayoutComputeBound {
  const val X = 0
  const val Y = 1
  const val WIDTH = 2
  const val HEIGHT = 3
  /** How many leading values of the result the player reads: x, y, width and height. */
  const val READ_COUNT = HEIGHT + 1
}

private fun Modifier.applyLayoutComputes(
  modifiers: RcLayoutModifiers,
  state: RcPlayerState,
): Modifier = layout { measurable, constraints ->
  val placeable = measurable.measure(constraints)
  val parentWidth = if (constraints.hasBoundedWidth) constraints.maxWidth else placeable.width
  val parentHeight = if (constraints.hasBoundedHeight) constraints.maxHeight else placeable.height
  var width = placeable.width
  var height = placeable.height
  var x = 0
  var y = 0
  modifiers.layoutComputes.forEach { block ->
    val values =
      state.evaluateLayoutCompute(
        block,
        floatArrayOf(
          x.toFloat(),
          y.toFloat(),
          width.toFloat(),
          height.toFloat(),
          parentWidth.toFloat(),
          parentHeight.toFloat(),
        ),
      )
    // A host's float array over the bounds list is what comes back, whatever its length. One that
    // cannot say where or how big the component is leaves it as measured, as the native Swift
    // player does (`NativeSwiftLayoutComputeSnapshot.evaluate` answers nil for it).
    if (
      values.size < LayoutComputeBound.READ_COUNT ||
        (0 until LayoutComputeBound.READ_COUNT).any { !values[it].isFinite() }
    ) {
      return@forEach
    }
    when (block.operation.type) {
      RcLayoutCompute.MEASURE -> {
        width =
          constraints.constrainWidth(
            values[LayoutComputeBound.WIDTH].roundHalfUpToInt().coerceAtLeast(0),
          )
        height =
          constraints.constrainHeight(
            values[LayoutComputeBound.HEIGHT].roundHalfUpToInt().coerceAtLeast(0),
          )
      }
      RcLayoutCompute.POSITION -> {
        x = values[LayoutComputeBound.X].roundHalfUpToInt()
        y = values[LayoutComputeBound.Y].roundHalfUpToInt()
      }
    }
  }
  layout(width, height) { placeable.placeRelative(x, y) }
}

/**
 * AndroidX wraps every graphics-layer float in an `AnimatableValue`, so a variable this modifier
 * reads eases to its new value instead of jumping there. Here each such float is a Compose
 * [Animatable] (see [rcLayerFloat]) — held per component, because two components can share one
 * identical modifier operation and still be mid-tween at different points.
 *
 * The targets are resolved in composition, which a host write or a document action already
 * recomposes; the eased values are read inside the [graphicsLayer] block, so a running tween only
 * updates the layer's properties each frame instead of recomposing the component or holding the
 * player's document frame loop open. Compose's own frame clock drives it, as it drives the player's
 * other layout transitions.
 */
@Composable
internal fun Modifier.applyGraphicsLayer(
  operation: RcGraphicsLayerModifier,
  state: RcPlayerState,
  modulateAlphaLayer: RcModulateAlphaLayer?,
): Modifier {
  val attributes = remember(operation) { operation.attributes.associateBy { it.index } }
  fun float(index: Int) = attributes[index]
  fun int(index: Int): Int? = (attributes[index] as? RcGraphicsLayerAttribute.IntValue)?.value

  val scaleX = rcLayerFloat(float(RcGraphicsLayerModifier.SCALE_X), 1f, state)
  val scaleY = rcLayerFloat(float(RcGraphicsLayerModifier.SCALE_Y), 1f, state)
  val rotationX = rcLayerFloat(float(RcGraphicsLayerModifier.ROTATION_X), 0f, state)
  val rotationY = rcLayerFloat(float(RcGraphicsLayerModifier.ROTATION_Y), 0f, state)
  val rotationZ = rcLayerFloat(float(RcGraphicsLayerModifier.ROTATION_Z), 0f, state)
  // `GraphicsLayerModifierOperation`'s own default, so an absent origin pivots at the top-left as
  // it does in AndroidX's embedded Compose player; the current writer writes a centre explicitly.
  val transformOriginX = rcLayerFloat(float(RcGraphicsLayerModifier.TRANSFORM_ORIGIN_X), 0f, state)
  val transformOriginY = rcLayerFloat(float(RcGraphicsLayerModifier.TRANSFORM_ORIGIN_Y), 0f, state)
  val translationX = rcLayerFloat(float(RcGraphicsLayerModifier.TRANSLATION_X), 0f, state)
  val translationY = rcLayerFloat(float(RcGraphicsLayerModifier.TRANSLATION_Y), 0f, state)
  val translationZ = rcLayerFloat(float(RcGraphicsLayerModifier.TRANSLATION_Z), 0f, state)
  val shadowElevation = rcLayerFloat(float(RcGraphicsLayerModifier.SHADOW_ELEVATION), 0f, state)
  val alpha = rcLayerFloat(float(RcGraphicsLayerModifier.ALPHA), 1f, state)
  val cameraDistance = rcLayerFloat(float(RcGraphicsLayerModifier.CAMERA_DISTANCE), 8f, state)
  val shapeRadius = rcLayerFloat(float(RcGraphicsLayerModifier.SHAPE_RADIUS), 0f, state)
  val blurX = rcLayerFloat(float(RcGraphicsLayerModifier.BLUR_RADIUS_X), 0f, state)
  val blurY = rcLayerFloat(float(RcGraphicsLayerModifier.BLUR_RADIUS_Y), 0f, state)
  // The layer's compositing strategy (see [compositingStrategy]): `ModulateAlpha` applies the
  // layer's alpha to each draw rather than to the composited layer, and `Offscreen` isolates the
  // layer at full alpha, which is what lets a `BlendMode.Clear` cut-out stop at the layer instead
  // of punching through what is behind it. The View player still ignores the attribute (a
  // RenderNode layer composites like `Auto`).
  val compositingStrategy = remember(operation) { operation.compositingStrategy() }
  // The offsets drawn into a `ModulateAlpha` layer decide from these same eased values whether
  // they can keep a layer of their own (see [RcModulateAlphaLayer]). Bound once the composition
  // applies, not during it: the readers are snapshot state, and a recomposition that changed none
  // of them hands over the same readers, which writes nothing.
  if (modulateAlphaLayer != null) SideEffect { modulateAlphaLayer.bind(alpha, blurX, blurY) }
  val shapeType = int(RcGraphicsLayerModifier.SHAPE)
  val blurTileMode =
    when (int(RcGraphicsLayerModifier.BLUR_TILE_MODE)) {
      RcGraphicsLayerModifier.TILE_MODE_REPEATED -> TileMode.Repeated
      RcGraphicsLayerModifier.TILE_MODE_MIRROR -> TileMode.Mirror
      RcGraphicsLayerModifier.TILE_MODE_DECAL -> TileMode.Decal
      else -> TileMode.Clamp
    }
  val ambientShadow = int(RcGraphicsLayerModifier.AMBIENT_SHADOW_COLOR)?.let(::Color)
  val spotShadow = int(RcGraphicsLayerModifier.SPOT_SHADOW_COLOR)?.let(::Color)
  return graphicsLayer {
    this.scaleX = scaleX()
    this.scaleY = scaleY()
    this.rotationX = rotationX()
    this.rotationY = rotationY()
    this.rotationZ = rotationZ()
    transformOrigin = TransformOrigin(transformOriginX(), transformOriginY())
    this.translationX = translationX()
    this.translationY = translationY()
    // A RenderNode's shadow sits at elevation + translationZ, which is what AndroidX's paint
    // context sets; Compose has no translationZ, so the sum goes into shadowElevation.
    this.shadowElevation = shadowElevation() + translationZ()
    this.alpha = alpha()
    this.compositingStrategy = compositingStrategy
    this.cameraDistance = cameraDistance()
    // The layer's outline. Compose uses it for the shadow; the layer is not clipped to it, since
    // the document has no clip attribute and neither AndroidX player clips there.
    shape =
      when (shapeType) {
        RcGraphicsLayerModifier.SHAPE_ROUND_RECT -> RoundedCornerShape(CornerSize(shapeRadius()))
        RcGraphicsLayerModifier.SHAPE_CIRCLE -> CircleShape
        else -> RectangleShape
      }
    ambientShadow?.let { ambientShadowColor = it }
    spotShadow?.let { spotShadowColor = it }
    val radiusX = blurX()
    val radiusY = blurY()
    renderEffect =
      if (rcLayerBlurs(radiusX, radiusY)) BlurEffect(radiusX, radiusY, blurTileMode) else null
  }
}

/**
 * One graphics-layer float, as a reader for the [graphicsLayer] block.
 *
 * A variable the document or a host moves eases to its new value over AndroidX `AnimatableValue`'s
 * 300ms standard curve — [DefaultRcAnimationSpec]'s motion, sampled through [rcMotionEasing] — and
 * a change mid-tween eases on from wherever the value is. Two rules come with it, and they matter
 * more than the curve does:
 * * **No animation on first appearance.** The [Animatable] starts at the first value the variable
 *   takes, the document's opening pose.
 * * **A source the document keeps moving is followed, not chased.** A literal cannot change, and a
 *   clock-driven or dragged value (see [RcPlayerState.isContinuouslyDriven]) moves every frame;
 *   easing towards each new target in turn would draw it a third of a second behind itself, so both
 *   are read straight through.
 */
@Composable
// Internal, not private, only so `RcLayerFloatTest` can check the readers stay the same object.
internal fun rcLayerFloat(
  attribute: RcGraphicsLayerAttribute?,
  default: Float,
  state: RcPlayerState,
): () -> Float {
  // Each reader is remembered for what it captures, so a recomposition that changed none of them
  // returns the same reader, and `RcModulateAlphaLayer.bind` sees no change (`RcLayerFloatTest`).
  // A float is keyed by its bits: compared as a number, `-0f` would keep the `0f` reader, and a
  // NaN target (the frame-less clock branch below can resolve one) would never match itself.
  val word =
    (attribute as? RcGraphicsLayerAttribute.FloatValue)?.value
      ?: return remember(default.toRawBits()) { { default } }
  val target = state.resolve(word)
  val referencedId = word.referencedId ?: return remember(target.toRawBits()) { { target } }
  if (state.isContinuouslyDriven(referencedId)) {
    // Resolved in the layer block, not captured here: a component whose parameters did not change
    // is skipped on recomposition, so a captured value left a clock-bound layer on its first frame
    // for good. Reading the frame time in the same block is what re-runs it each frame.
    val frame = LocalRcFrameTime.current
    return if (frame != null) {
      remember(frame, state, word) {
        {
          frame.floatValue
          state.resolve(word)
        }
      }
    } else {
      remember(target.toRawBits()) { { target } }
    }
  }
  val animatable = remember(state) { Animatable(target) }
  // A host change that eases a layer keeps the lookahead pass it switched on until the tween ends:
  // dropping the pass rebuilds the tree, which would land the value mid-way.
  RegisterLayoutAnimation(animatable) { animatable.isRunning }
  LaunchedEffect(animatable, target) {
    when {
      // A value with nothing to ease from lands, as the first one does.
      !target.isFinite() || !animatable.value.isFinite() -> animatable.snapTo(target)
      animatable.targetValue != target -> animatable.animateTo(target, RcLayerTween)
    }
  }
  return remember(animatable) { { animatable.value } }
}

/** AndroidX `AnimatableValue`'s tween: 300ms along `GeneralEasing.CUBIC_STANDARD`. */
private val RcLayerTween: FiniteAnimationSpec<Float> =
  tween(
    durationMillis = DefaultRcAnimationSpec.rcMotionDurationMillis(),
    easing = DefaultRcAnimationSpec.rcMotionEasing(),
  )

private fun Modifier.applyDimensionConstraint(
  operation: ee.schimke.composeai.rcplayer.protocol.RcOperation,
  state: RcPlayerState,
  density: Density,
): Modifier =
  when (operation) {
    is RcWidthInModifier ->
      applyWidthRange(
        state.dimensionConstraintDp(state.resolve(operation.minimum), density),
        state.dimensionConstraintDp(state.resolve(operation.maximum), density),
      )
    is RcHeightInModifier ->
      applyHeightRange(
        state.dimensionConstraintDp(state.resolve(operation.minimum), density),
        state.dimensionConstraintDp(state.resolve(operation.maximum), density),
      )
    is RcDimensionConstraintsModifier ->
      when (operation.type) {
        RcDimensionConstraintsModifier.HORIZONTAL ->
          applyWidthRange(
            state.dimensionConstraintDp(state.resolve(operation.minimum), density),
            state.dimensionConstraintDp(state.resolve(operation.maximum), density),
          )
        RcDimensionConstraintsModifier.VERTICAL ->
          applyHeightRange(
            state.dimensionConstraintDp(state.resolve(operation.minimum), density),
            state.dimensionConstraintDp(state.resolve(operation.maximum), density),
          )
        RcDimensionConstraintsModifier.REQUIRED_HORIZONTAL ->
          applyWidthRange(
            state.dimensionConstraintDp(state.resolve(operation.minimum), density),
            state.dimensionConstraintDp(state.resolve(operation.maximum), density),
            required = true,
          )
        RcDimensionConstraintsModifier.REQUIRED_VERTICAL ->
          applyHeightRange(
            state.dimensionConstraintDp(state.resolve(operation.minimum), density),
            state.dimensionConstraintDp(state.resolve(operation.maximum), density),
            required = true,
          )
        else -> this
      }
    else -> this
  }

private fun RcPlayerState.dimensionConstraintDp(value: Float, density: Density): Float =
  // lint-ok: R36 the cap's four call sites are the existing boundary between remote values and
  // Compose.
  if (value == -1f) value
  else
    rcDimensionConstraintDp(value, density.density, document.header.densityBehavior)
      .capForComposeConstraints(density)

private fun Modifier.applyWidthRange(
  minimum: Float,
  maximum: Float,
  required: Boolean = false,
): Modifier {
  val min = minimum.dp
  val max = maximum.dp
  return when {
    minimum == -1f && maximum == -1f -> this
    required && minimum == -1f -> requiredWidthIn(max = max)
    required && maximum == -1f -> requiredWidthIn(min = min)
    required -> requiredWidthIn(min = min, max = max)
    minimum == -1f -> widthIn(max = max)
    maximum == -1f -> widthIn(min = min)
    else -> widthIn(min = min, max = max)
  }
}

private fun Modifier.applyHeightRange(
  minimum: Float,
  maximum: Float,
  required: Boolean = false,
): Modifier {
  val min = minimum.dp
  val max = maximum.dp
  return when {
    minimum == -1f && maximum == -1f -> this
    required && minimum == -1f -> requiredHeightIn(max = max)
    required && maximum == -1f -> requiredHeightIn(min = min)
    required -> requiredHeightIn(min = min, max = max)
    minimum == -1f -> heightIn(max = max)
    maximum == -1f -> heightIn(min = min)
    else -> heightIn(min = min, max = max)
  }
}

@Composable
private fun Modifier.applyPaintDecorator(
  operation: ee.schimke.composeai.rcplayer.protocol.RcOperation,
  state: RcPlayerState,
): Modifier {
  val localDensity = androidx.compose.ui.platform.LocalDensity.current
  return when (operation) {
    is RcBackgroundModifier -> drawBehind { drawRcBackground(operation, state, size) }
    is RcBorderModifier -> drawBehind { drawRcBorder(operation, state, localDensity, size) }
    // Component clips are Compose's own layer clip — what `Modifier.clip` expands to — so the
    // content (and hit testing) is clipped by the layer rather than by a hand-rolled draw pass.
    // The lambda form of `graphicsLayer` keeps the radius reads in the layer phase: an animated
    // corner re-clips without recomposing.
    RcClipRectModifier -> clipToBounds()
    is RcRoundedClipRectModifier ->
      graphicsLayer {
        shape =
          RcCornerClipShape(
            topLeft = state.dpTypedPixels(state.resolve(operation.topStart), localDensity),
            topRight = state.dpTypedPixels(state.resolve(operation.topEnd), localDensity),
            bottomRight = state.dpTypedPixels(state.resolve(operation.bottomEnd), localDensity),
            bottomLeft = state.dpTypedPixels(state.resolve(operation.bottomStart), localDensity),
          )
        clip = true
      }
    else -> this
  }
}

/**
 * A rounded-rect clip in pixels. Not `RoundedCornerShape`: that one mirrors start/end under RTL,
 * while AndroidX's own `RemoteRoundedClipShape` always maps the wire's "start" corners to the left.
 * `Outline.Rounded` scales oversized radii the same way Skia's `addRoundRect` does.
 */
internal data class RcCornerClipShape(
  val topLeft: Float,
  val topRight: Float,
  val bottomRight: Float,
  val bottomLeft: Float,
) : Shape {
  override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density) =
    Outline.Rounded(
      RoundRect(
        left = 0f,
        top = 0f,
        right = size.width,
        bottom = size.height,
        topLeftCornerRadius = CornerRadius(topLeft.coerceAtLeast(0f)),
        topRightCornerRadius = CornerRadius(topRight.coerceAtLeast(0f)),
        bottomRightCornerRadius = CornerRadius(bottomRight.coerceAtLeast(0f)),
        bottomLeftCornerRadius = CornerRadius(bottomLeft.coerceAtLeast(0f)),
      ),
    )
}

internal fun RcPlayerState.borderWidthPixels(word: RcFloatWord, density: Density): Float {
  val version = document.header.version
  val atLeastV7 = version.major > 1 || (version.major == 1 && version.minor >= 1)
  return if (document.header.densityBehavior == RcHeader.DENSITY_BEHAVIOR_LEGACY && !atLeastV7) {
    resolve(word) * density.density
  } else {
    dpTypedPixels(resolve(word), density)
  }
}

/**
 * AndroidX's `RippleModifier`, as a Compose [Modifier.indication] at the modifier's wire position.
 *
 * The component's clickable (or multi-click recogniser) emits its presses into [interactions]; a
 * component that asks for a ripple but has no click action of its own gets a press observer in its
 * place, because AndroidX ripples on every touch down whether or not the component is clickable.
 */
private fun Modifier.applyAndroidXRipple(
  interactions: MutableInteractionSource,
  emitOwnPresses: Boolean,
): Modifier {
  val ripple = indication(interactions, RcRippleIndication)
  if (!emitOwnPresses) return ripple
  return ripple.pointerInput(interactions) {
    awaitEachGesture {
      val down = awaitFirstDown(requireUnconsumed = false)
      val press = PressInteraction.Press(down.position)
      interactions.tryEmit(press)
      val up = waitForUpOrCancellation()
      interactions.tryEmit(
        if (up != null) PressInteraction.Release(press) else PressInteraction.Cancel(press),
      )
    }
  }
}

/**
 * The Java player's clipped two-phase ripple, drawn as a Compose [IndicationNodeFactory] rather
 * than Material's ripple: the colour fades from `0xb4fafafa` to transparent over a second while the
 * radius grows to the component's larger side in half that, from the press position. Material's
 * `ripple()` is not in this module's dependency set, and its look is theme-derived rather than the
 * one the document's reference draws.
 */
private data object RcRippleIndication : IndicationNodeFactory {
  override fun create(interactionSource: InteractionSource): DelegatableNode =
    RcRippleNode(interactionSource)
}

private class RcRippleNode(private val interactionSource: InteractionSource) :
  Modifier.Node(), DrawModifierNode, CompositionLocalConsumerModifierNode {
  private val colorProgress = Animatable(1f)
  private val radiusProgress = Animatable(1f)
  private var origin = Offset.Zero

  override fun onAttach() {
    coroutineScope.launch {
      interactionSource.interactions.collect { interaction ->
        if (interaction is PressInteraction.Press) start(interaction.pressPosition)
      }
    }
  }

  private fun start(position: Offset) {
    origin = position
    currentValueOf(LocalHapticFeedback).performHapticFeedback(HapticFeedbackType.LongPress)
    val standard = CubicBezierEasing(.4f, 0f, .2f, 1f)
    coroutineScope.launch {
      colorProgress.snapTo(0f)
      colorProgress.animateTo(1f, tween(durationMillis = 1_000, easing = standard))
    }
    coroutineScope.launch {
      radiusProgress.snapTo(0f)
      radiusProgress.animateTo(1f, tween(durationMillis = 500, easing = standard))
    }
  }

  override fun ContentDrawScope.draw() {
    drawContent()
    if (colorProgress.value < 1f || radiusProgress.value < 1f) {
      val color = lerp(Color(0xb4fafafa.toInt()), Color(0x00c8c8c8), colorProgress.value)
      val radius = maxOf(size.width, size.height) * radiusProgress.value
      clipRect { drawCircle(color = color, radius = radius, center = origin) }
    }
  }
}

internal fun Modifier.applyWidth(
  width: RcWidthModifier,
  state: RcPlayerState,
  density: Density,
): Modifier =
  when (width.type) {
    // EXACT is a dp-typed field: pixels in LEGACY and PIXELS documents, dp in DP ones, as AndroidX
    // `DimensionModifierOperation.updateVariables` scales it — and as the embedded player reads it
    // since androidx/androidx@65a3bf206. Dividing it by the density regardless drew a DP document's
    // fixed-size components at 1/density.
    RcDimensionType.EXACT ->
      width(state.dpTypedDp(state.resolve(width.value), density).capForComposeConstraints(density))
    RcDimensionType.EXACT_DP ->
      width(state.resolve(width.value).dp.capForComposeConstraints(density))
    RcDimensionType.FILL,
    RcDimensionType.FILL_PARENT_MAX_WIDTH -> fillMaxWidth(state.fillFraction(width.value))
    // WRAP is the *absence* of a size modifier — Compose already sizes a component to its content,
    // which is how AndroidX's own embedded player implements it too. INTRINSIC_MIN/MAX fall here
    // as well, and those genuinely are unimplemented; `composeSupportReport` draws that line, so
    // the two cases stay distinguishable even though the modifier chain treats them alike.
    else -> this
  }

internal fun RowScope.rowWeightModifier(node: RcLayoutNode, state: RcPlayerState): Modifier =
  rcChildWeight(node.modifiers.width?.type, node.modifiers.width?.value, state)?.let {
    Modifier.weight(it)
  } ?: Modifier

/**
 * The weight a row or column gives a child whose main-axis dimension, of [type] and [value], is a
 * `WEIGHT`, or null when the child is not weighted.
 *
 * The weight may be a variable, and a variable can fail to resolve to a number: an id nothing has
 * written yet, or an expression that divides zero by zero. `Modifier.weight` throws on NaN, which
 * took the whole document down. Such a child is left unweighted and sized by its content, as
 * AndroidX's embedded player leaves it (androidx-main `300a543b2`). A zero or negative weight stays
 * a weighted child with no share of the space, which is what `remote-core`'s row and column give
 * it.
 */
internal fun rcChildWeight(type: Int?, value: RcFloatWord?, state: RcPlayerState): Float? {
  if (type != RcDimensionType.WEIGHT || value == null) return null
  val weight = state.resolve(value)
  return if (weight.isNaN()) null else weight.coerceAtLeast(Float.MIN_VALUE)
}

internal fun Float.finiteOr(default: Float): Float = if (isFinite()) this else default

/** A row child's `alignBy` anchor, as AndroidX's RowLayout resolves it. */
internal sealed interface RcRowAnchor {
  /** A text baseline, read from the measured child; a child with no text anchors at its top. */
  data class Baseline(val line: AlignmentLine) : RcRowAnchor

  /** A literal or state-resolved line, or 0 for a child without `alignBy`. */
  data class Fixed(val value: Float) : RcRowAnchor
}

/**
 * The children of a row that carries `alignBy`, and what their measure passes report.
 *
 * AndroidX's RowLayout places every child at `round(base + maxAnchor - anchor)`, where `maxAnchor`
 * spans the literal anchors and the measured baselines alike, and `base` offsets the group against
 * the tallest child. Compose's Row lines children up on integer alignment lines, so a fractional
 * anchor can only be snapped once the row's largest anchor is known — and that includes baselines,
 * which exist only after measure. Compose's Row asks for every child's `alignBy { }` value after it
 * has measured all of them, so each child records its height and baseline here while it is measured
 * and the `alignBy` blocks read the finished set.
 *
 * Kept across recompositions: a child that is not remeasured keeps its last, still current, entry.
 */
internal class RcAlignedRowMeasurements(size: Int) {
  val heights = IntArray(size)
  val baselines = IntArray(size)
}

internal class RcAlignedRow(
  val anchors: List<RcRowAnchor>,
  /** False for a GONE child: it is not laid out, so its recorded measurements are stale. */
  val laidOut: BooleanArray,
  val measurements: RcAlignedRowMeasurements,
) {
  private val fixedAnchors = anchors.filterIsInstance<RcRowAnchor.Fixed>().map { it.value }
  private val hasBaselines = fixedAnchors.size != anchors.size

  val tallestChild: Int
    get() = anchors.indices.maxOf { if (laidOut[it]) measurements.heights[it] else 0 }

  /**
   * The integer line for a fixed anchor: `reference - round(maxAnchor - anchor)`, so the Row's
   * `maxAnchor - anchor` is exactly the value AndroidX rounds. With baselines in the row the
   * reference is `round(maxAnchor)`, which a baseline (an integer no larger than `maxAnchor`) never
   * exceeds; without them it is the fixed anchors' rounded span, keeping every line non-negative
   * because Compose's Row never aligns to a line above 0.
   */
  fun fixedLine(anchor: Float): Int {
    val maximumFixed = fixedAnchors.max()
    val maximumBaseline =
      anchors.indices
        .filter { anchors[it] is RcRowAnchor.Baseline && laidOut[it] }
        .maxOfOrNull { measurements.baselines[it] }
    val maximum = maxOf(maximumFixed, maximumBaseline?.toFloat() ?: maximumFixed)
    val reference =
      if (hasBaselines) maximum.roundHalfUpToInt()
      else (maximum - fixedAnchors.min()).roundHalfUpToInt()
    return reference - (maximum - anchor).roundHalfUpToInt()
  }
}

/** The aligned-row layout state for [children], or null when none of them carries `alignBy`. */
@Composable
internal fun rememberRcAlignedRow(
  children: List<RcLayoutNode>,
  state: RcPlayerState,
): RcAlignedRow? {
  val measurements = remember(children.size) { RcAlignedRowMeasurements(children.size) }
  if (children.none { it.modifiers.alignBy != null }) return null
  val laidOut =
    BooleanArray(children.size) { index ->
      children[index].modifiers.visibility?.let {
        androidXVisibility(state.integer(it.visibilityId) ?: 0) != 0
      } != false
    }
  val anchors = children.mapIndexed { index, child ->
    val line = child.modifiers.alignBy?.line
    when (line?.referencedId) {
      // A GONE baseline child measures as nothing and so anchors at 0, as it does upstream.
      RcAlignByModifier.FIRST_BASELINE_ID ->
        if (laidOut[index]) RcRowAnchor.Baseline(FirstBaseline) else RcRowAnchor.Fixed(0f)
      RcAlignByModifier.LAST_BASELINE_ID ->
        if (laidOut[index]) RcRowAnchor.Baseline(LastBaseline) else RcRowAnchor.Fixed(0f)
      null -> RcRowAnchor.Fixed(line?.value ?: 0f)
      else -> RcRowAnchor.Fixed(state.resolve(line))
    }
  }
  return RcAlignedRow(anchors, laidOut, measurements)
}

/**
 * Records the child's height and baseline for [RcAlignedRow], and aligns it with Compose's
 * `RowScope.alignBy`, whose block the Row evaluates once every child has been measured.
 */
internal fun RowScope.rcRowAnchorModifier(row: RcAlignedRow, index: Int): Modifier {
  val anchor = row.anchors[index]
  return Modifier.alignBy { measured ->
      when (anchor) {
        is RcRowAnchor.Fixed -> row.fixedLine(anchor.value)
        // Read from the child rather than the record so the Row observes the baseline and is
        // remeasured when it moves; the record holds the same value for the fixed anchors.
        is RcRowAnchor.Baseline ->
          measured[anchor.line].takeUnless { it == AlignmentLine.Unspecified } ?: 0
      }
    }
    .layout { measurable, constraints ->
      val placeable = measurable.measure(constraints)
      row.measurements.heights[index] = placeable.height
      if (anchor is RcRowAnchor.Baseline) {
        row.measurements.baselines[index] =
          placeable[anchor.line].takeUnless { it == AlignmentLine.Unspecified } ?: 0
      }
      layout(placeable.width, placeable.height) { placeable.place(0, 0) }
    }
}

/**
 * Sizes and positions an aligned row the way AndroidX's RowLayout does: its height is the tallest
 * child's, not the aligned group's extent, and the group is offset by the row's vertical
 * positioning against that height. This runs as part of the Row's own measure, after its children
 * have recorded their heights.
 */
internal fun Modifier.rcAlignedRowPositioning(
  row: RcAlignedRow,
  alignment: Alignment.Vertical,
): Modifier = layout { measurable, constraints ->
  val placeable = measurable.measure(constraints.copy(minHeight = 0))
  val tallestChild = row.tallestChild
  val height = constraints.constrainHeight(tallestChild)
  layout(placeable.width, height) { placeable.place(0, alignment.align(tallestChild, height)) }
}

internal inline fun rcAlignByLine(
  alignBy: RcAlignByModifier,
  state: RcPlayerState,
  baseline: (AlignmentLine) -> Int,
): Float =
  when (alignBy.line.referencedId) {
    null -> alignBy.line.value.finiteOr(0f)
    RcAlignByModifier.FIRST_BASELINE_ID ->
      (baseline(FirstBaseline).takeUnless { it == AlignmentLine.Unspecified } ?: 0).toFloat()
    RcAlignByModifier.LAST_BASELINE_ID ->
      (baseline(LastBaseline).takeUnless { it == AlignmentLine.Unspecified } ?: 0).toFloat()
    else -> state.resolve(alignBy.line).finiteOr(0f)
  }

internal fun ColumnScope.columnWeightModifier(node: RcLayoutNode, state: RcPlayerState): Modifier =
  rcChildWeight(node.modifiers.height?.type, node.modifiers.height?.value, state)?.let {
    Modifier.weight(it)
  } ?: Modifier

private fun Modifier.applyHeight(
  height: RcHeightModifier,
  state: RcPlayerState,
  density: Density,
): Modifier =
  when (height.type) {
    // A dp-typed field, like EXACT width: see [applyWidth].
    RcDimensionType.EXACT ->
      height(
        state.dpTypedDp(state.resolve(height.value), density).capForComposeConstraints(density),
      )
    RcDimensionType.EXACT_DP ->
      height(state.resolve(height.value).dp.capForComposeConstraints(density))
    RcDimensionType.FILL,
    RcDimensionType.FILL_PARENT_MAX_HEIGHT -> fillMaxHeight(state.fillFraction(height.value))
    // See `applyWidth`: WRAP is Compose's default sizing, INTRINSIC_MIN/MAX are the unimplemented
    // pair the support report names.
    else -> this
  }

/**
 * The fraction a fill modifier fills, or all of it when the document gives none.
 *
 * "None" is a NaN that references nothing — which includes the plain quiet NaN `0x7fc00000`. Its
 * NaN payload is 0, and AndroidX's `Utils.isVariable` rejects id 0 as a reference, so it is not a
 * read of slot 0: resolving it that way read 0 and laid a `fillMaxSize()` box out at 0 x 0, which
 * left its click target untappable.
 */
internal fun RcPlayerState.fillFraction(value: RcFloatWord): Float =
  if (value.value.isNaN() && (value.referencedId ?: 0) == 0) 1f else resolve(value)
