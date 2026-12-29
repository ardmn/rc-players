package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.FloatState
import androidx.compose.runtime.IntState
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.referentialEqualityPolicy
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.paint
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.painter.BitmapPainter
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.LookaheadScope
import androidx.compose.ui.layout.SubcomposeLayout
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.text
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.Hyphens
import androidx.compose.ui.text.style.LineBreak
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.constrainHeight
import androidx.compose.ui.unit.constrainWidth
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.offset
import androidx.compose.ui.zIndex
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.protocol.RcClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerAttribute
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutAnimation
import ee.schimke.composeai.rcplayer.protocol.RcLayoutCompute
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcZIndexModifier
import ee.schimke.composeai.rcplayer.runtime.RC_NORMAL_TEXT_WEIGHT
import ee.schimke.composeai.rcplayer.runtime.RcComponentGeometry
import ee.schimke.composeai.rcplayer.runtime.RcLayoutNode
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.rcFontWeight
import ee.schimke.composeai.rcplayer.runtime.roundHalfUpToInt
import ee.schimke.composeai.rcplayer.trace.RcTraceCategory
import ee.schimke.composeai.rcplayer.trace.rcTrace

/**
 * [RenderLayoutNodeContent], with [LocalRcModulateAlphaLayer] set to what the node's children are
 * drawn into: the node's own [RcModulateAlphaLayer] when its graphics layer is `ModulateAlpha` on a
 * platform whose child layers miss that alpha (see [rcChildLayersMissModulatedAlpha]), none when it
 * has a graphics layer of another strategy or clips its children (`RcClipRectModifier` /
 * `RcRoundedClipRectModifier`), and the enclosing layer otherwise.
 *
 * A layer the player inserts around the whole node (a component offscreen capture, a `MEASURE`
 * layout-compute clip, or a visibility transition that places in a graphics layer) starts the node
 * with no enclosing `ModulateAlpha` layer.
 */
@Composable
internal fun RenderLayoutNode(
  node: RcLayoutNode,
  modifier: Modifier = Modifier,
  forceGone: Boolean = false,
  ignoreOwnVisibility: Boolean = false,
  state: RcPlayerState,
  textMeasurer: TextMeasurer,
  images: MutableMap<Int, ImageBitmap>,
  theme: Int,
) {
  val layer = node.modifiers.graphicsLayer
  val captures = LocalRcComponentCaptures.current
  val lookaheadScope = LocalRcLookaheadScope.current
  val visibilityFixed =
    forceGone || ignoreOwnVisibility || node.modifiers.visibility == null || lookaheadScope == null
  val wrappedInChildLayer =
    captures?.records(node.componentId) == true ||
      node.modifiers.layoutComputes.any { it.operation.type == RcLayoutCompute.MEASURE } ||
      (node !is RcLayoutNode.Content && !visibilityFixed)
  val enclosing = if (wrappedInChildLayer) null else LocalRcModulateAlphaLayer.current
  val nodeDrawnInto =
    when {
      layer == null || !rcChildLayersMissModulatedAlpha -> enclosing
      layer.compositingStrategy() == CompositingStrategy.ModulateAlpha ->
        remember(layer, enclosing) { RcModulateAlphaLayer(layer, enclosing) }
      else -> null
    }
  val hasChildLayerModifier =
    node.modifiers.scrolls.isNotEmpty() ||
      node.modifiers.ordered.any { it is RcClipRectModifier || it is RcRoundedClipRectModifier }
  val childDrawnInto = if (hasChildLayerModifier) null else nodeDrawnInto
  val content: @Composable () -> Unit = {
    RenderLayoutNodeContent(
      node,
      modifier,
      forceGone,
      ignoreOwnVisibility,
      state,
      textMeasurer,
      images,
      theme,
      nodeModulateAlphaLayer = nodeDrawnInto,
    )
  }
  // One call site for `content`: composing it from different branches would put it in different
  // groups, so a document swap that changes this node's layer strategy, clip or capture, or gives
  // it an enclosing ModulateAlpha layer, would dispose the subtree and drop its remembered state.
  CompositionLocalProvider(LocalRcModulateAlphaLayer provides childDrawnInto, content)
}

/**
 * The `ModulateAlpha` graphics layer what is being composed is drawn into, on a platform whose
 * child layers miss that alpha; null outside one, and inside any child graphics layer the player
 * inserts (an embedded document's `clipToBounds`, a component clip, a component capture, or a
 * layered visibility transition). See [RcModulateAlphaLayer].
 */
internal val LocalRcModulateAlphaLayer = staticCompositionLocalOf<RcModulateAlphaLayer?> { null }

/**
 * A component's `ModulateAlpha` graphics layer [operation], as the offsets drawn into it see it, on
 * a platform where a child layer misses that alpha ([rcChildLayersMissModulatedAlpha]).
 *
 * Skiko fades such a layer in two ways (`SkiaGraphicsLayer`): `record` multiplies the alpha into
 * each of the layer's own draw calls, and a layer that needs a paint of its own (`requiresLayer`:
 * here, a blur) composites the whole recording through a paint that carries the alpha as well. A
 * child layer is drawn into the recording unmultiplied, so it misses the alpha when there is no
 * paint, and gets it once when there is; a child's draw calls placed without a layer get it once
 * without the paint and twice with it. So an offset is placed without a layer only while
 * [childLayersMissAlpha] holds.
 *
 * The layer's alpha and blur ease and can follow a clock, so this reads the same eased values the
 * layer block does ([bind], from `applyGraphicsLayer`), and is read where an offset is placed: a
 * change re-places the offset without recomposing anything. Until it is bound it fades nothing.
 */
internal class RcModulateAlphaLayer(
  val operation: RcGraphicsLayerModifier,
  /** The `ModulateAlpha` layer this one is drawn into, if any. */
  val enclosing: RcModulateAlphaLayer?,
) {
  // Snapshot state, so that an offset placed with the readers a component bound before is placed
  // again when it binds new ones, even if the offset's own component skipped recomposition.
  private var alpha by mutableStateOf<() -> Float>({ 1f }, referentialEqualityPolicy())
  private var blurX by mutableStateOf<() -> Float>({ 0f }, referentialEqualityPolicy())
  private var blurY by mutableStateOf<() -> Float>({ 0f }, referentialEqualityPolicy())

  fun bind(alpha: () -> Float, blurX: () -> Float, blurY: () -> Float) {
    this.alpha = alpha
    this.blurX = blurX
    this.blurY = blurY
  }

  // Derived, so that an alpha or blur that moves each frame (a clock, a tween) re-places the
  // offsets only when the answer flips, not on every frame.
  private val missAlpha = derivedStateOf { alpha() < 1f && !rcLayerBlurs(blurX(), blurY()) }

  /** Whether a child layer drawn into this layer now misses its alpha. Reads snapshot state. */
  val childLayersMissAlpha: Boolean
    get() = missAlpha.value
}

/**
 * The component's own `ModulateAlpha` layer when [this], the provided [LocalRcModulateAlphaLayer],
 * is the one `RenderLayoutNode` made for the component whose graphics layer is [layer]; null
 * otherwise.
 */
internal fun RcModulateAlphaLayer?.ownedBy(layer: RcGraphicsLayerModifier?): RcModulateAlphaLayer? =
  // `==`, as `RenderLayoutNode`'s `remember` compares: a new document with an equal layer keeps the
  // holder made for the last one. Every chain is its own node's (`node.modifiers`), so an equal
  // layer here is that node's.
  this?.takeIf { it.operation == layer }

/**
 * The `ModulateAlpha` layer an offset is drawn into, given [this], the provided
 * [LocalRcModulateAlphaLayer], and the component's graphics [layer]: before that layer
 * ([afterLayer] false) the enclosing one, after it the component's own, or none when it has another
 * strategy.
 */
internal fun RcModulateAlphaLayer?.drawnIntoOffset(
  layer: RcGraphicsLayerModifier?,
  afterLayer: Boolean,
): RcModulateAlphaLayer? {
  val own = ownedBy(layer)
  return when {
    afterLayer -> own
    own != null -> own.enclosing
    else -> this
  }
}

/**
 * The compositing strategy [this] asks for, mapped onto Compose's as AndroidX's embedded player
 * maps it (androidx-main `28fb38004`). When the attribute is written twice the last one wins, as it
 * does in `applyGraphicsLayer`'s attribute map; an absent or unknown value is `Auto`.
 */
internal fun RcGraphicsLayerModifier.compositingStrategy(): CompositingStrategy =
  when (
    (attributes.lastOrNull { it.index == RcGraphicsLayerModifier.COMPOSITING_STRATEGY }
        as? RcGraphicsLayerAttribute.IntValue)
      ?.value
  ) {
    RcGraphicsLayerModifier.COMPOSITING_STRATEGY_OFFSCREEN -> CompositingStrategy.Offscreen
    RcGraphicsLayerModifier.COMPOSITING_STRATEGY_MODULATE_ALPHA -> CompositingStrategy.ModulateAlpha
    else -> CompositingStrategy.Auto
  }

/** Whether a graphics layer with these blur radii has a blur render effect. */
internal fun rcLayerBlurs(radiusX: Float, radiusY: Float): Boolean = radiusX > 0f || radiusY > 0f

@Composable
internal fun RenderLayoutNodeContent(
  node: RcLayoutNode,
  modifier: Modifier = Modifier,
  forceGone: Boolean = false,
  /**
   * Ignore the node's own visibility modifier, for the branch of a layout that owns its children's
   * visibility — a `StateLayout`, or a measure version 4 `FitBox`.
   *
   * AndroidX does the same: its inspector resolves a `StateLayout` child's visibility from the
   * component itself rather than from the modifier, because the layout is what marks a branch GONE
   * when it declines to show it. Honouring the modifier there instead made
   * `state_layout_child_visibility` report a `visibility: "visible"` child as gone — the modifier's
   * id names a *text* slot, which resolves to no integer, and the fallback for an unresolvable id
   * is GONE. A measure version 5 `FitBox` is the exception: remote-core's
   * `measureInnerCompositional` keeps its alternatives' own visibility, so that same child is GONE
   * there, and so is the FitBox with nothing else to show (`fitbox_child_visibility`).
   */
  ignoreOwnVisibility: Boolean = false,
  state: RcPlayerState,
  textMeasurer: TextMeasurer,
  images: MutableMap<Int, ImageBitmap>,
  theme: Int,
  nodeModulateAlphaLayer: RcModulateAlphaLayer?,
) {
  val layoutVersion = LocalRcLayoutVersion.current
  val frameTime = LocalRcFrameTime.current
  val paintVersion = LocalRcPaintVersion.current
  val lookaheadScope = LocalRcLookaheadScope.current
  val geometryProbe = LocalRcGeometryProbe.current
  val publishSizeOnMeasure = LocalRcPublishSizeOnMeasure.current
  val playerRoot = LocalRcPlayerRoot.current
  val fontFamilies = LocalRcFonts.current
  val typefaces = LocalRcTypefaces.current
  val drawObserver = LocalRcDrawObserver.current
  val extensionSessions = LocalRcExtensionSessions.current
  val customComponents = LocalRcCustomComponents.current
  val invalidate = LocalRcInvalidate.current
  val offscreenTargets = LocalRcOffscreenTargets.current
  val captures = LocalRcComponentCaptures.current
  val density = androidx.compose.ui.platform.LocalDensity.current
  // Measure version 5 or later: declared by the document, or the host's default when it is not.
  val compositionalMeasure = state.compositionalMeasure()
  val visibility =
    if (forceGone) {
      0
    } else if (layoutVersion == Int.MIN_VALUE) {
      error("unreachable layout invalidation version")
    } else if (ignoreOwnVisibility) {
      1
    } else {
      node.modifiers.visibility?.let { androidXVisibility(state.integer(it.visibilityId) ?: 0) }
        ?: 1
    }
  // Inside a `StateLayout` switcher a component that carries an animation id is a shared element:
  // its bounds are interpolated between the outgoing and incoming branch by the shared transition,
  // so it must not also drive `animateRcBounds` — two approach-layout animations chasing the same
  // node fight each other. Outside a switcher this is null and nothing changes.
  val layoutAnimations = LocalRcLayoutAnimations.current
  val switcherShared =
    if (node is RcLayoutNode.Content) null
    else
      rcSharedElementModifier(
        node.componentId,
        node.sharedAnimationId,
        node.modifiers.animationSpec,
        node.sharedResizeMode(),
      )
  // Outside a switcher, a live document's version transition shares the component instead (see
  // [RcVersionTransition]); the same rule holds while one runs: it then drives the node's bounds.
  // Settled, its modifier measures as if absent and the node's own bounds animation is back.
  val versionShared =
    if (node is RcLayoutNode.Content || switcherShared != null) null
    else rcVersionSharedModifier(node.componentId, node.sharedResizeMode())
  val versionSettled = versionShared != null && !rcVersionTransitionRunning()
  val sharedElementModifier = switcherShared ?: versionShared
  val branchEnterExit =
    if (node is RcLayoutNode.Content) null
    else
      rcBranchEnterExitModifier(
        node.modifiers.animationSpec,
        sharedElementModifier != null,
        node.componentId,
      )
  val outerModifier = if (branchEnterExit != null) modifier.then(branchEnterExit) else modifier
  val boundsModifier =
    if (sharedElementModifier != null && !versionSettled) {
      outerModifier.then(sharedElementModifier)
    } else {
      // A settled version keeps its shared modifier attached, so that it already has bounds on the
      // frame a transition away from it starts.
      val kept = if (versionSettled) outerModifier.then(versionShared!!) else outerModifier
      if (node is RcLayoutNode.Content || lookaheadScope == null) {
        kept
      } else {
        // AndroidX animates every component but layout content to its new measure, over the
        // component's spec or the 300 ms default (`Component.layout`). A resize lands at once only
        // because the host turns animation off for it, which is what `LocalRcLayoutAnimations` is.
        val spec = node.modifiers.animationSpec ?: DefaultRcAnimationSpec
        if (layoutAnimations) kept.animateRcBounds(lookaheadScope, spec) else kept
      }
    }
  val geometryIds = node.geometryComponentIds()
  val inspecting = LocalRcInspection.current
  // Under inspection, whether an enclosing component is INVISIBLE: see [LocalRcInvisibleAncestor].
  val invisibleAncestor = inspecting && LocalRcInvisibleAncestor.current
  val clicksDeclinedAbove = LocalRcClicksDeclined.current
  // The values the enclosing component provides, which this one's body replaces only where it
  // differs from them (see `body`).
  val invisibleAncestorAbove = LocalRcInvisibleAncestor.current
  val insetProbeAbove = LocalRcContentInsetProbe.current
  val pressProbeAbove = LocalRcPressProbe.current
  val componentCoordinates = LocalRcComponentCoordinates.current
  // The modifiers a `StateLayout` actually applies — it drops its own fill and padding, see its
  // branch below. Derived here rather than in the branch so the reported content inset describes
  // the chain that was built: an inset left over from dropped padding subtracts 20 from every
  // child's position, which is what `state_layout_padding_container` was reporting as `x: -20`.
  val layoutModifiers =
    if (node is RcLayoutNode.State) node.modifiers.withoutDimensions().withoutPadding()
    else node.modifiers
  val contentInset =
    if (inspecting) rcContentInsetPixels(layoutModifiers, state, density) else Offset.Zero
  // Measure version 5 moves a component's content by more than its padding: a `required*`
  // constraint or a content larger than its constraints is centred (Compose's placeable
  // coercion), and the reference reports children against that moved origin. Measured rather than
  // summed: where the innermost modifier was placed, against the outermost. A scrolled container
  // keeps the padding sum, its translation being reported apart (see `rcScrollOffset`).
  val parentViewport = LocalRcViewport.current
  val ownViewport =
    if (compositionalMeasure && node.modifiers.scrolls.isNotEmpty())
      remember(node.modifiers, parentViewport) { RcViewport(node.modifiers, parentViewport) }
    else null
  val insetProbe =
    if (inspecting && compositionalMeasure && layoutModifiers.scrolls.isEmpty())
      remember(layoutModifiers) { RcContentInsetProbe(layoutModifiers) }
    else null
  val pressProbe =
    if (
      inspecting &&
        (layoutModifiers.clicks.isNotEmpty() || layoutModifiers.touchActions.isNotEmpty())
    )
      remember(layoutModifiers) { RcPressProbe(layoutModifiers) }
    else null
  val goneReport: @Composable () -> Unit = {
    if (inspecting) {
      // A gone component still reports, at zero size, and so does every component inside it
      // ([RcGoneDescendantsReport]). Dropping it would make "laid out at nothing" and "not in the
      // tree" the same observation, and they are not: the corpus asserts `isGone` on nodes it still
      // expects to find. The node is a child of its parent like any other, so
      // under inspection a spaced `Column` or `Row` counts it; production does not report this way.
      Layout(
        modifier =
          Modifier.trackComponentGeometry(
              geometryIds,
              state,
              geometryProbe,
              playerRoot,
              publishSizeOnMeasure,
            )
            .inspectComponent(node, visibility, inspecting, contentInset, insetProbe, pressProbe),
        content = { RcGoneDescendantsReport(node) },
      ) { measurables, _ ->
        val placeables = measurables.map { it.measure(Constraints.fixed(0, 0)) }
        layout(0, 0) { placeables.forEach { it.place(0, 0) } }
      }
    } else if (geometryIds.any(state::hasComponentValues)) {
      // What the document reads of a gone component (a `ComponentValue` its own clip, size or
      // text asks of it) is zero, as it is in AndroidX, where a GONE component measures nothing.
      // It is published, not laid out: a zero-size child of the parent is still a child, and a
      // parent that spaces its children (`spacedBy`) would leave a gap for it. AndroidX's layouts
      // skip a GONE child altogether. A document gets a `ComponentValue` in every component that
      // has a rounded clip, so this is not rare.
      SideEffect {
        geometryIds.distinct().filter(state::hasComponentValues).forEach {
          state.publishComponentGeometry(it, RcComponentGeometry(0f, 0f, 0f, 0f, 0f, 0f))
        }
      }
    }
  }
  val bodyContent: @Composable (Modifier, Int) -> Unit = { visibleModifier, shownVisibility ->
    // A collapsible layout that keeps none of its children is GONE itself (AndroidX
    // `computeVisibleChildren`), and so is a `FitBox` none of whose alternatives fits (remote-core
    // `FitBoxLayout`): only their measure pass can know.
    val collapse =
      if (
        node is RcLayoutNode.CollapsibleRow ||
          node is RcLayoutNode.CollapsibleColumn ||
          node is RcLayoutNode.FitBox
      ) {
        remember(node) { RcCollapse() }
      } else null
    val effectiveModifier =
      (collapse?.let { Modifier.goneWhenCollapsed(it).then(visibleModifier) } ?: visibleModifier)
        // Inside the visibility animation, outside everything the component draws itself: what a
        // component offscreen buffer captures of it by id.
        .rcComponentCapture(node.componentId, captures)
        .rcTouchExpressions(
          LocalRcTouchExpressions.current[node.componentId].orEmpty(),
          state,
          invalidate,
          owner = node.componentId,
        )
        .trackComponentGeometry(
          geometryIds,
          state,
          geometryProbe,
          playerRoot,
          publishSizeOnMeasure,
          invalidate,
        )
        .inspectComponent(
          node,
          when {
            collapse?.collapsed == true -> 0
            invisibleAncestor && shownVisibility == 1 -> 2
            else -> shownVisibility
          },
          inspecting,
          contentInset,
          insetProbe,
          pressProbe,
        )
        .reportComponentCoordinates(node.componentId, componentCoordinates)
        .then(reportClickAction(node, state, componentCoordinates, collapse))
        .then(
          if (extensionSessions == null || geometryProbe != null) Modifier
          else reportExtensionPlacement(node, extensionSessions, collapse, shownVisibility),
        )
    val flatChildren = node.flatContainerChildren()
    val plainComponents = LocalRcPlainComponents.current
    val flatten =
      flatChildren != null &&
        LocalRcFlattenLayout.current &&
        lookaheadScope == null &&
        !inspecting &&
        geometryProbe == null &&
        componentCoordinates == null &&
        !LocalRcAhemTextMetrics.current &&
        !node.drawsCanvasOperations(node.flatCanvasOperations()) &&
        rcFlattens(node, plainComponents) &&
        flatChildren.any { it.componentId in plainComponents }
    if (flatten) {
      RcFlatContainer(
        node,
        effectiveModifier.applyComponentModifiers(
          node.modifiers,
          state,
          geometryIds,
          fillMissingDimensions = false,
          null,
          textMeasurer,
          images,
          theme,
          nodeModulateAlphaLayer,
        ),
        state,
        plainComponents,
        textMeasurer,
      ) { child, childModifier ->
        RenderLayoutNode(
          child,
          modifier = childModifier,
          state = state,
          textMeasurer = textMeasurer,
          images = images,
          theme = theme,
        )
      }
    } else
      when (node) {
        is RcLayoutNode.Root ->
          Box(
            effectiveModifier
              // AndroidX's root is the size of its view: a root that sizes neither axis itself
              // fills a host that pins it, whatever its content measures — a pass-through
              // `StateLayout`'s active state, or a collapsible layout that kept nothing.
              .fillRcHostMinimum(
                LocalRcHostMinimum.current,
                fillWidth = node.modifiers.width == null,
                fillHeight = node.modifiers.height == null,
              )
              .applyComponentModifiers(
                node.modifiers,
                state,
                geometryIds,
                // A root with no size of its own wraps its content within the host's constraints,
                // as
                // the View player does under `wrap_content`; a host that pins a dimension (`min ==
                // max`, e.g. `fillMaxSize()`) still gets it filled, through `fillRcHostMinimum`
                // above. Filling here made a player in a `Column`, a `Row` or a lazy list item take
                // every pixel it was offered, so wrapping needed the host to measure it with
                // unbounded constraints.
                fillMissingDimensions = false,
                node.canvasOperations,
                textMeasurer,
                images,
                theme,
                nodeModulateAlphaLayer,
              ),
          ) {
            node.children.forEach {
              key(rcStableKey(it.componentId)) {
                RenderLayoutNode(
                  it,
                  state = state,
                  textMeasurer = textMeasurer,
                  images = images,
                  theme = theme,
                )
              }
            }
          }
        is RcLayoutNode.Content -> {
          val content: @Composable () -> Unit = {
            node.children.forEach {
              key(rcStableKey(it.componentId)) {
                RenderLayoutNode(
                  it,
                  state = state,
                  textMeasurer = textMeasurer,
                  images = images,
                  theme = theme,
                )
              }
            }
          }
          if (shownVisibility == 2) Box(effectiveModifier) { content() } else content()
        }
        is RcLayoutNode.Canvas ->
          Box(
            effectiveModifier.applyComponentModifiers(
              node.modifiers,
              state,
              geometryIds,
              fillMissingDimensions = true,
              node.canvasOperations,
              textMeasurer,
              images,
              theme,
              nodeModulateAlphaLayer,
            ),
          ) {
            val documentFunctions = LocalRcVisibilityFunctions.current?.definitions.orEmpty()
            node.content
              ?.operations
              ?.takeIf { it.isNotEmpty() }
              ?.let { operations ->
                val clockGate = RcClockDrawGate(LocalRcGateClockDraws.current)
                Canvas(Modifier.fillMaxSize()) {
                  clockGate.follow(frameTime) // Redraw with the clock; see [RcClockDrawGate].
                  paintVersion?.intValue // And with repainted geometry; see [LocalRcPaintVersion].
                  clockGate.observe(state) {
                    rcTrace(RcTraceCategory.FRAME, "rc:drawCanvas") {
                      drawOperations(
                        operations,
                        state,
                        RcPaintState(typefaces, drawObserver, fontFamilies, extensionSessions),
                        mutableMapOf(),
                        textMeasurer,
                        images,
                        RcFloatFunctionRuntime(documentFunctions),
                        theme,
                        filterTheme = true,
                        offscreenTargets = offscreenTargets,
                        // Core paints a canvas's operations as its content component.
                        active =
                          RcActiveComponent(
                            node.content?.componentId?.takeIf { it > 0 } ?: node.componentId,
                            size,
                            drawSelf = null,
                          ),
                        captures = captures,
                      )
                    }
                  }
                }
              }
            node.content?.let {
              RenderLayoutNode(
                it,
                state = state,
                textMeasurer = textMeasurer,
                images = images,
                theme = theme,
              )
            }
          }
        is RcLayoutNode.CanvasContent -> {
          val canvasDocumentFunctions = LocalRcVisibilityFunctions.current?.definitions.orEmpty()
          // `effectiveModifier` carries [trackComponentGeometry]: a document that binds a
          // `ComponentValue` to the canvas content's own id (the AndroidX `RemoteCanvas` writer
          // does) reads its width and height back, and drawing with `Modifier.fillMaxSize()` alone
          // never published them, so every coordinate derived from them collapsed to the origin.
          val clockGate = RcClockDrawGate(LocalRcGateClockDraws.current)
          Canvas(effectiveModifier.fillMaxSize()) {
            clockGate.follow(frameTime) // Redraw with the clock; see [RcClockDrawGate].
            paintVersion?.intValue // And with repainted geometry; see [LocalRcPaintVersion].
            clockGate.observe(state) {
              rcTrace(RcTraceCategory.FRAME, "rc:drawCanvas") {
                drawOperations(
                  node.operations,
                  state,
                  RcPaintState(typefaces, drawObserver, fontFamilies, extensionSessions),
                  mutableMapOf(),
                  textMeasurer,
                  images,
                  RcFloatFunctionRuntime(canvasDocumentFunctions),
                  theme,
                  filterTheme = true,
                  offscreenTargets = offscreenTargets,
                  active = RcActiveComponent(node.componentId, size, drawSelf = null),
                  captures = captures,
                )
              }
            }
          }
        }
        is RcLayoutNode.Custom -> {
          val customModifier =
            effectiveModifier.applyComponentModifiers(
              node.modifiers,
              state,
              geometryIds,
              fillMissingDimensions = false,
              canvasOperations = null,
              textMeasurer,
              images,
              theme,
              nodeModulateAlphaLayer,
            )
          Box(customModifier) {
            val config = state.text(node.operation.configId).orEmpty()
            fun component(child: RcLayoutNode.Custom): RcCustomComponent =
              RcCustomComponent(
                state.text(child.operation.configId).orEmpty(),
                child.componentId,
                child.operation.properties,
                state,
                invalidate,
                child.children.map { (it as? RcLayoutNode.Custom)?.let(::component) },
              ) { index, childModifier ->
                RenderLayoutNode(
                  child.children[index],
                  state = state,
                  textMeasurer = textMeasurer,
                  images = images,
                  theme = theme,
                  modifier = childModifier,
                )
              }
            customComponents
              .content(config)
              ?.invoke(
                component(node),
                Modifier.fillMaxSize(),
              )
          }
        }
        is RcLayoutNode.Box -> {
          val textInput =
            rcTextInputScope(
              node.componentId,
              node.modifiers.accessibility,
              declined = LocalRcClicksDeclined.current,
            )
          val boxModifier =
            if (textInput == null) effectiveModifier
            else effectiveModifier.rcTextInputTarget(textInput)
          Box(
            boxModifier.applyComponentModifiers(
              node.modifiers,
              state,
              geometryIds,
              fillMissingDimensions = false,
              node.canvasOperations,
              textMeasurer,
              images,
              theme,
              nodeModulateAlphaLayer,
              appliesSemantics = textInput == null,
            ),
            contentAlignment =
              boxAlignment(
                node.operation.horizontalPositioning,
                node.operation.verticalPositioning,
              ),
          ) {
            @Composable
            fun BoxContent() {
              node.content?.let { content ->
                RenderLayoutNode(
                  content,
                  state = state,
                  textMeasurer = textMeasurer,
                  images = images,
                  theme = theme,
                )
              }
            }
            if (textInput == null) BoxContent()
            else CompositionLocalProvider(LocalRcTextInputScope provides textInput) { BoxContent() }
          }
        }
        is RcLayoutNode.Row ->
          if (compositionalMeasure) {
            RcCompositionalLinearLayout(
              node.content.children,
              horizontal = true,
              mainPositioning = androidXRowMainPosition(node.operation.horizontalPositioning),
              crossPositioning = androidXVerticalPosition(node.operation.verticalPositioning),
              spacedBy = node.operation.spacedBy,
              modifier =
                effectiveModifier.applyComponentModifiers(
                  node.modifiers,
                  state,
                  geometryIds,
                  fillMissingDimensions = false,
                  node.canvasOperations,
                  textMeasurer,
                  images,
                  theme,
                  nodeModulateAlphaLayer,
                ),
              state = state,
              textMeasurer = textMeasurer,
              images = images,
              theme = theme,
            )
          } else {
            val density = androidx.compose.ui.platform.LocalDensity.current
            val spacingDp = state.dpTypedDp(state.resolve(node.operation.spacedBy), density)
            val rowModifier =
              effectiveModifier.applyComponentModifiers(
                node.modifiers,
                state,
                geometryIds,
                fillMissingDimensions = false,
                node.canvasOperations,
                textMeasurer,
                images,
                theme,
                nodeModulateAlphaLayer,
              )
            val alignedRow = rememberRcAlignedRow(node.content.children, state)
            val hasWeightedChildren =
              node.content.children.any { child ->
                rcChildWeight(child.modifiers.width?.type, child.modifiers.width?.value, state) !=
                  null &&
                  child.modifiers.visibility?.let {
                    androidXVisibility(state.integer(it.visibilityId) ?: 0) != 0
                  } != false
              }
            Row(
              // Compose's Row places an alignment-line-aligned group at the top of the row and
              // ignores
              // `verticalAlignment` for it; AndroidX offsets the group by the row's vertical
              // positioning against the tallest child. See [rcAlignedRowPositioning].
              if (alignedRow != null) {
                rowModifier.rcAlignedRowPositioning(
                  alignedRow,
                  rowAlignment(node.operation.verticalPositioning),
                )
              } else {
                rowModifier
              },
              horizontalArrangement =
                RcHorizontalArrangement(
                  androidXRowMainPosition(node.operation.horizontalPositioning),
                  visualSpacing = spacingDp,
                  // AndroidX measures weighted children from all remaining row space, then adds the
                  // configured gaps while positioning. Compose normally reserves those gaps before
                  // distributing weight, which makes every weighted child too narrow.
                  spacing = if (hasWeightedChildren) 0.dp else spacingDp,
                ),
              verticalAlignment = rowAlignment(node.operation.verticalPositioning),
            ) {
              node.content.children.forEachIndexed { index, child ->
                key(rcStableKey(child.componentId)) {
                  RenderLayoutNode(
                    child,
                    modifier =
                      rowWeightModifier(child, state).let { weight ->
                        alignedRow?.let { weight.then(rcRowAnchorModifier(it, index)) } ?: weight
                      },
                    state = state,
                    textMeasurer = textMeasurer,
                    images = images,
                    theme = theme,
                  )
                }
              }
            }
          }
        is RcLayoutNode.Column ->
          if (compositionalMeasure) {
            RcCompositionalLinearLayout(
              node.content.children,
              horizontal = false,
              mainPositioning = androidXColumnMainPosition(node.operation.verticalPositioning),
              crossPositioning = androidXHorizontalPosition(node.operation.horizontalPositioning),
              spacedBy = node.operation.spacedBy,
              modifier =
                effectiveModifier.applyComponentModifiers(
                  node.modifiers,
                  state,
                  geometryIds,
                  fillMissingDimensions = false,
                  node.canvasOperations,
                  textMeasurer,
                  images,
                  theme,
                  nodeModulateAlphaLayer,
                ),
              state = state,
              textMeasurer = textMeasurer,
              images = images,
              theme = theme,
            )
          } else {
            val density = androidx.compose.ui.platform.LocalDensity.current
            val spacing = state.dpTypedDp(state.resolve(node.operation.spacedBy), density)
            Column(
              effectiveModifier.applyComponentModifiers(
                node.modifiers,
                state,
                geometryIds,
                fillMissingDimensions = false,
                node.canvasOperations,
                textMeasurer,
                images,
                theme,
                nodeModulateAlphaLayer,
              ),
              verticalArrangement =
                RcVerticalArrangement(
                  androidXColumnMainPosition(node.operation.verticalPositioning),
                  spacing,
                ),
              horizontalAlignment = columnAlignment(node.operation.horizontalPositioning),
            ) {
              node.content.children.forEach { child ->
                key(rcStableKey(child.componentId)) {
                  RenderLayoutNode(
                    child,
                    modifier = columnWeightModifier(child, state),
                    state = state,
                    textMeasurer = textMeasurer,
                    images = images,
                    theme = theme,
                  )
                }
              }
            }
          }
        is RcLayoutNode.Flow ->
          if (compositionalMeasure) {
            RcCompositionalFlowLayout(
              node,
              modifier =
                effectiveModifier.applyComponentModifiers(
                  node.modifiers,
                  state,
                  geometryIds,
                  fillMissingDimensions = false,
                  node.canvasOperations,
                  textMeasurer,
                  images,
                  theme,
                  nodeModulateAlphaLayer,
                ),
              state = state,
              textMeasurer = textMeasurer,
              images = images,
              theme = theme,
            )
          } else {
            val density = androidx.compose.ui.platform.LocalDensity.current
            val spacing = state.dpTypedDp(state.resolve(node.operation.spacedBy), density)
            @OptIn(ExperimentalLayoutApi::class)
            FlowRow(
              effectiveModifier.applyComponentModifiers(
                node.modifiers,
                state,
                geometryIds,
                fillMissingDimensions = false,
                node.canvasOperations,
                textMeasurer,
                images,
                theme,
                nodeModulateAlphaLayer,
              ),
              horizontalArrangement =
                RcHorizontalArrangement(
                  androidXRowMainPosition(node.operation.horizontalPositioning),
                  spacing,
                ),
              verticalArrangement =
                RcVerticalArrangement(
                  androidXVerticalPosition(node.operation.verticalPositioning),
                  0.dp,
                ),
              itemVerticalAlignment = rowAlignment(node.operation.verticalPositioning),
              maxItemsInEachRow = node.operation.maxItemsInEachRow,
              maxLines = node.operation.maxLines,
            ) {
              RenderLayoutNode(
                node.content,
                state = state,
                textMeasurer = textMeasurer,
                images = images,
                theme = theme,
              )
            }
          }
        is RcLayoutNode.State -> {
          val indexId = node.operation.indexId
          // An index the document computes from the clock — refract's baked switch,
          // `min(floor(animTime * 6), 1)` — is evaluated again each frame by the top level, but
          // holds its value for many frames at a time, so nothing recomposed this node to read
          // it: the clock read went unnoted, the player idled after a few frames, and the index
          // never reached its next value. AndroidX evaluates every expression each frame and
          // mirrors the float into the integer the layout reads (`updateFloat`). Following the
          // frame time here, as a clock-bound graphics layer does, re-reads the index on every
          // frame while the layout is shown.
          if (state.isContinuouslyDriven(indexId)) frameTime?.floatValue
          val selected = state.integer(indexId) ?: 0
          // AndroidX sizes a state container to whichever branch is showing and ignores fill
          // modifiers
          // on it — `state_layout_basic` declares `fillMaxSize` and the reference still reports the
          // container at its active child's 120x80. Honouring the fill, as Compose naturally does,
          // stretches the container to the viewport and paints its background across everything the
          // reference leaves clear: 50,400 differing pixels on a 300x200 canvas.
          // The padding goes the same way as the fill: `state_layout_padding_container` declares
          // `fillMaxSize` + `padding: 20` around an 80x80 child, and the reference reports the
          // container at the child's own 80x80 with the child at (0, 0) — neither the container's
          // padding nor the fill reaches its geometry.
          val stateModifiers = layoutModifiers
          val contentVisibility =
            node.content.modifiers.visibility?.let {
              androidXVisibility(state.integer(it.visibilityId) ?: 0)
            } ?: 1
          Box(
            effectiveModifier.applyComponentModifiers(
              stateModifiers,
              state,
              geometryIds,
              fillMissingDimensions = false,
              canvasOperations = null,
              textMeasurer,
              images,
              theme,
              nodeModulateAlphaLayer,
            ),
          ) {
            val children = node.content.children
            val target = selected.coerceIn(0, (children.size - 1).coerceAtLeast(0))
            // The branches the switcher is composing right now: the target, and while a switch
            // runs, the outgoing branch as it fades out. Each registers itself for as long as it is
            // composed there.
            val switcherBranches = remember { mutableStateMapOf<Int, Int>() }
            val renderChildren: @Composable () -> Unit = {
              // Every branch the switch is not showing still publishes its (zero) geometry: a
              // component-value expression reads those ids whether or not its branch is on screen,
              // and that was true before the switch animated too.
              //
              // A branch the switcher is still drawing gets no placeholder. At the instant of a
              // switch the outgoing branch is on screen at full opacity, laid out where it was, as
              // AndroidX's outgoing pane stays VISIBLE at its box. A second, gone copy of the same
              // components published zeros under the same ids, so a reader of either the tree or a
              // component value saw the branch vanish on the frame it was still drawn.
              children.forEachIndexed { index, child ->
                key(rcStableKey(child.componentId)) {
                  val drawnBySwitcher = contentVisibility != 0 && index in switcherBranches
                  if ((index != target || contentVisibility == 0) && !drawnBySwitcher) {
                    RenderLayoutNode(
                      child,
                      forceGone = true,
                      state = state,
                      textMeasurer = textMeasurer,
                      images = images,
                      theme = theme,
                    )
                  }
                }
              }
              if (contentVisibility != 0 && children.isNotEmpty()) {
                // Alignment stays TopStart, which is where this player has always placed a state
                // branch — upstream centres it, and matching that is a layout change rather than
                // the
                // transition this ports.
                RcAnimatedAlternatives(
                  target = target,
                  spec = node.modifiers.animationSpec ?: DefaultRcAnimationSpec,
                  alignment = Alignment.TopStart,
                  label = "RcStateLayout",
                  sharedElements = { index -> children[index].sharedElementComponents() },
                  sharesElements =
                    remember(children) {
                      children.any { it.sharedElementComponents().isNotEmpty() }
                    },
                ) { index ->
                  DisposableEffect(index) {
                    switcherBranches[index] = (switcherBranches[index] ?: 0) + 1
                    onDispose {
                      val remaining = (switcherBranches[index] ?: 1) - 1
                      if (remaining <= 0) switcherBranches.remove(index)
                      else switcherBranches[index] = remaining
                    }
                  }
                  val child = children[index]
                  key(rcStableKey(child.componentId)) {
                    RenderLayoutNode(
                      child,
                      ignoreOwnVisibility = true,
                      state = state,
                      textMeasurer = textMeasurer,
                      images = images,
                      theme = theme,
                    )
                  }
                }
              }
            }
            if (contentVisibility == 0) {
              Layout(
                Modifier.trackComponentGeometry(
                  listOf(node.content.componentId),
                  state,
                  geometryProbe,
                  playerRoot,
                  publishSizeOnMeasure,
                  invalidate,
                ),
              ) { _, _ ->
                layout(0, 0) {}
              }
              renderChildren()
            } else {
              Box(
                Modifier.trackComponentGeometry(
                  listOf(node.content.componentId),
                  state,
                  geometryProbe,
                  playerRoot,
                  publishSizeOnMeasure,
                  invalidate,
                ),
              ) {
                renderChildren()
              }
            }
          }
        }
        is RcLayoutNode.CollapsibleRow -> {
          RcCollapsibleLayout(
            children = node.content.children,
            orientation = RcCollapseOrientation.Horizontal,
            collapse = requireNotNull(collapse),
            mainPositioning = androidXRowMainPosition(node.operation.horizontalPositioning),
            crossPositioning = androidXVerticalPosition(node.operation.verticalPositioning),
            spacing =
              state
                .dpTypedPixels(state.resolve(node.operation.spacedBy), density)
                .roundHalfUpToInt(),
            modifier =
              effectiveModifier.applyComponentModifiers(
                node.modifiers,
                state,
                geometryIds,
                fillMissingDimensions = false,
                node.canvasOperations,
                textMeasurer,
                images,
                theme,
                nodeModulateAlphaLayer,
              ),
            state = state,
            textMeasurer = textMeasurer,
            images = images,
            theme = theme,
          )
        }
        is RcLayoutNode.CollapsibleColumn -> {
          RcCollapsibleLayout(
            children = node.content.children,
            orientation = RcCollapseOrientation.Vertical,
            collapse = requireNotNull(collapse),
            mainPositioning = androidXColumnMainPosition(node.operation.verticalPositioning),
            crossPositioning = androidXHorizontalPosition(node.operation.horizontalPositioning),
            spacing =
              state
                .dpTypedPixels(state.resolve(node.operation.spacedBy), density)
                .roundHalfUpToInt(),
            modifier =
              effectiveModifier.applyComponentModifiers(
                node.modifiers,
                state,
                geometryIds,
                fillMissingDimensions = false,
                node.canvasOperations,
                textMeasurer,
                images,
                theme,
                nodeModulateAlphaLayer,
              ),
            state = state,
            textMeasurer = textMeasurer,
            images = images,
            theme = theme,
          )
        }
        is RcLayoutNode.Image -> {
          val image = images[node.operation.bitmapId]
          val density = androidx.compose.ui.platform.LocalDensity.current
          var imageModifier =
            effectiveModifier.applyComponentModifiers(
              node.modifiers,
              state,
              geometryIds,
              fillMissingDimensions = false,
              canvasOperations = null,
              textMeasurer,
              images,
              theme,
              nodeModulateAlphaLayer,
            )
          // A wrap-content image sizes to its bitmap's intrinsic dimensions. `applyWidth` treats
          // WRAP
          // as the absence of a size modifier — Compose would size the Canvas to its (empty)
          // content,
          // which is 0×0 — so the intrinsic size has to be applied here, as it is when no dimension
          // is
          // declared at all. `image_layout_sizing_options` asserts exactly that: its wrap-content
          // ImageLayout is 60×40, the bitmap's own size.
          val wrapsWidth = node.modifiers.width?.type == RcDimensionType.WRAP
          val wrapsHeight = node.modifiers.height?.type == RcDimensionType.WRAP
          if (image != null && (node.modifiers.width == null || wrapsWidth)) {
            imageModifier = imageModifier.width(with(density) { image.width.toDp() })
          }
          if (image != null && (node.modifiers.height == null || wrapsHeight)) {
            imageModifier = imageModifier.height(with(density) { image.height.toDp() })
          }
          // Drawn through Compose's painter pipeline (`Modifier.paint` + `ContentScale`, the
          // mapping
          // AndroidX's embedded player uses) rather than a hand-computed scaled rect.
          // `sizeToIntrinsics = false` keeps the sizing above authoritative — a `Spacer` measures
          // to its modifiers exactly as a `Canvas` does — and the clip matches `Image`'s.
          val painter = remember(image) { image?.let(::BitmapPainter) }
          var drawModifier = imageModifier
          if (painter != null) {
            drawModifier =
              drawModifier
                .clipToBounds()
                .paint(
                  painter,
                  sizeToIntrinsics = false,
                  alignment = Alignment.Center,
                  contentScale = imageLayoutContentScale(node.operation.scaleType),
                  alpha = state.resolve(node.operation.alpha),
                )
          }
          Spacer(drawModifier)
        }
        is RcLayoutNode.EmbeddedDoc -> {
          val docModifier =
            effectiveModifier.applyComponentModifiers(
              node.modifiers,
              state,
              geometryIds,
              fillMissingDimensions = false,
              canvasOperations = null,
              textMeasurer,
              images,
              theme,
              nodeModulateAlphaLayer,
            )
          RenderEmbeddedDoc(
            node = node,
            docModifier = docModifier,
            state = state,
            theme = theme,
            typefaces = typefaces,
            customComponents = customComponents,
            invalidate = invalidate,
          )
        }
        is RcLayoutNode.Text -> {
          val density = androidx.compose.ui.platform.LocalDensity.current
          val operation = node.operation
          val fontWeight = rcFontWeight(state.resolve(operation.fontWeight))
          val italic = isWireItalic(operation.fontStyle)
          val textInput = rcTextInputOf(operation.textId)
          // A field lays its text out by itself: the lines of the text it took over from are over.
          val lines = remember(textInput == null) { RcTextLines() }
          RcTextOrInput(
            textInput,
            text = state.text(operation.textId).orEmpty(),
            modifier =
              effectiveModifier
                .applyComponentModifiers(
                  node.modifiers,
                  state,
                  geometryIds,
                  fillMissingDimensions = false,
                  canvasOperations = null,
                  textMeasurer,
                  images,
                  theme,
                  nodeModulateAlphaLayer,
                )
                .reportTextLayout(node.componentId, componentCoordinates, lines),
            onTextLayout = { lines.result = it },
            style =
              TextStyle(
                color =
                  Color(
                    if (operation.flags and RcTextLayout.FLAG_DYNAMIC_COLOR != 0)
                      state.color(operation.color)
                    else operation.color,
                  ),
                // `toSp()`, not `/ density.density`: Compose rasterizes `x.sp` at
                // `x * density * fontScale`, so returning the wire's pixels needs BOTH divided out.
                // Dividing by density alone left the host's font scale applied a second time, which
                // was
                // invisible at `fontScale = 1` and doubled this operation's text at 2.0 while
                // `CoreText` below held still. Worse than a doubling on a `RemoteDensity.Host`
                // document, whose sizes already carry Android's damped sp curve: a 44sp headline is
                // 50.4px at fontScale 2.0, and scaling that again gives 100.8.
                fontSize =
                  with(density) { state.textFontSizePixels(operation.fontSize, density).toSp() },
                fontWeight = FontWeight(fontWeight),
                fontStyle = if (italic) FontStyle.Italic else FontStyle.Normal,
                fontFamily =
                  resolveFontFamily(
                    operation.fontFamilyId,
                    state,
                    fontFamilies,
                    typefaces,
                    weight = fontWeight,
                    italic = italic,
                  ),
                textAlign = operation.composeTextAlign(),
              ),
            overflow = operation.composeTextOverflow(),
            maxLines = androidXMaxLines(operation.overflow, operation.maxLines),
          )
        }
        is RcLayoutNode.CoreText -> {
          val density = androidx.compose.ui.platform.LocalDensity.current
          val properties = node.resolvedStyle
          val fontSize = state.textFontSizePixels(properties.floatProperty(5, 36f), density)
          // Letter spacing and line height may be variables — `RemoteText` writes them as a ratio
          // to
          // the font size, a variable when the font size is — and a variable can fail to resolve to
          // a
          // number. AndroidX's embedded player reads such a value as unset (androidx-main
          // `300a543b2`) rather than handing NaN to text layout, and so does this one.
          val letterSpacing = state.resolve(properties.floatProperty(12, 0f)).finiteOr(0f)
          val lineHeightAdd = state.resolve(properties.floatProperty(13, 0f)).finiteOr(0f)
          val lineHeightMultiplier = state.resolve(properties.floatProperty(14, 1f)).finiteOr(1f)
          val italic = isWireItalic(properties.intProperty(6, 0))
          val fontWeight =
            rcFontWeight(
              state.resolve(properties.floatProperty(7, RC_NORMAL_TEXT_WEIGHT.toFloat())),
            )
          val colorId = properties.intProperty(4, -1)
          val autosize = properties.booleanProperty(22, false)
          val minFontSize = properties.floatProperty(25, -1f).let(state::resolve)
          val maxFontSize = properties.floatProperty(26, -1f).let(state::resolve)
          val resolvedMaxFontSize = if (maxFontSize > 0f) maxFontSize else 400f
          val resolvedMinFontSize =
            minOf(if (minFontSize > 0f) minFontSize else 4f, resolvedMaxFontSize)
          // Font-variation axes (properties 20/21) — a variable font's `wght` / `wdth` / …
          // instance.
          // The tags arrive as text ids and the values may be document floats, so both are resolved
          // through the player state before they are paired up.
          //
          // The same list carries the style's OpenType *features*: Remote Compose's
          // `RemoteTextStyle`
          // writes `fontFeatureSettings` into it beside the axes (`tnum` = 1 next to `wght` = 650).
          // Those are split back out and applied as the style's `fontFeatureSettings`; handed to
          // the
          // font as variation axes they were silently ignored.
          val fontSettings =
            fontVariationSettings(
              axisTags =
                properties.intArrayProperty(CORE_TEXT_FONT_AXIS_TAGS).map { state.text(it) },
              axisValues =
                properties.floatArrayProperty(CORE_TEXT_FONT_AXIS_VALUES).map { state.resolve(it) },
            )
          val variations = fontSettings.withoutFeatures()
          val fontFeatures = fontFeatureSettings(fontSettings)
          val textInput = rcTextInputOf(node.operation.textId)
          val lines = remember(textInput == null) { RcTextLines() }
          val text = state.text(node.operation.textId).orEmpty()
          val overflow = properties.intProperty(10, RcTextLayout.OVERFLOW_CLIP)
          val maxLines = androidXMaxLines(overflow, properties.intProperty(11, Int.MAX_VALUE))
          // Under the closed-form Ahem model a truncated run is sized as the model sizes it (§2.3):
          // its kept lines, the last one ellipsized. Without the model it keeps the full width.
          // The model keeps `maxLines` lines whatever the overflow, one font size each.
          val truncatedBlock: ((Float, Float) -> Size)? =
            if (
              LocalRcAhemTextMetrics.current && lineHeightAdd == 0f && lineHeightMultiplier == 1f
            ) {
              { maxWidth, laidOutFontSize ->
                rcAhemTruncatedBlock(
                  text,
                  maxWidth,
                  laidOutFontSize,
                  properties.intProperty(11, Int.MAX_VALUE),
                  ellipsis = overflow == RcTextLayout.OVERFLOW_ELLIPSIS,
                )
              }
            } else null
          RcTextOrInput(
            textInput,
            text = text,
            modifier =
              effectiveModifier
                .applyComponentModifiers(
                  node.modifiers,
                  state,
                  geometryIds,
                  fillMissingDimensions = false,
                  canvasOperations = null,
                  textMeasurer,
                  images,
                  theme,
                  nodeModulateAlphaLayer,
                )
                .fitToLines(lines, truncatedBlock)
                .reportTextLayout(node.componentId, componentCoordinates, lines),
            onTextLayout = { lines.result = it },
            style =
              TextStyle(
                color =
                  Color(
                    if (colorId == -1) properties.intProperty(3, 0xff000000.toInt())
                    else state.color(colorId),
                  ),
                fontSize = with(density) { fontSize.toSp() },
                // **Ems, not pixels.** Property 12 carries what
                // `android.graphics.Paint.setLetterSpacing`
                // takes, which is a multiple of the font size — the vendored AndroidX player spells
                // the
                // same value `data.letterSpacing.em`. Converting it as a pixel length made every
                // document's spacing effectively zero: the `remote-m3` body style asks for 0.02857
                // em,
                // and `0.02857.toSp()` at density 2 is 0.014 sp. Text then measured about 5%
                // narrow,
                // which is invisible on one line and re-breaks every paragraph that wraps.
                letterSpacing = letterSpacing.em,
                lineHeight =
                  if (lineHeightAdd == 0f && lineHeightMultiplier == 1f) TextUnit.Unspecified
                  else if (autosize)
                    (lineHeightMultiplier + lineHeightAdd / fontSize.coerceAtLeast(0.0001f)).em
                  else with(density) { (fontSize * lineHeightMultiplier + lineHeightAdd).toSp() },
                // Half-leading above and below each line, trimmed at the paragraph's first and last
                // line. The default style left the first baseline about 2px lower than the AndroidX
                // frames for a 1.125 multiplier at 32px, in every remote-m3 card. Measured over the
                // 703-document catalog against the baked frames: card 2.47% -> 1.72% mismatch,
                // appcard 2.33% -> 1.76%, titlecard 2.45% -> 2.10%, with nothing else moving.
                lineHeightStyle =
                  LineHeightStyle(LineHeightStyle.Alignment.Center, LineHeightStyle.Trim.Both),
                fontWeight = FontWeight(fontWeight),
                fontStyle = if (italic) FontStyle.Italic else FontStyle.Normal,
                fontFeatureSettings = fontFeatures,
                fontFamily =
                  resolveFontFamily(
                    properties.intProperty(8, -1),
                    state,
                    fontFamilies,
                    typefaces,
                    withWeightAxis(withItalicAxis(variations, italic), fontWeight),
                    fontWeight,
                    italic,
                  ),
                textAlign =
                  if (properties.intProperty(17, 0) == 1) TextAlign.Justify
                  else androidXTextAlign(properties.intProperty(9, RcTextLayout.ALIGN_LEFT)),
                lineBreak =
                  when (properties.intProperty(15, 0)) {
                    1 -> LineBreak.Paragraph
                    2 -> LineBreak.Heading
                    else -> LineBreak.Simple
                  },
                hyphens = if (properties.intProperty(16, 0) > 0) Hyphens.Auto else Hyphens.None,
                textDecoration =
                  when {
                    properties.booleanProperty(18, false) &&
                      properties.booleanProperty(19, false) ->
                      TextDecoration.combine(
                        listOf(TextDecoration.Underline, TextDecoration.LineThrough),
                      )
                    properties.booleanProperty(18, false) -> TextDecoration.Underline
                    properties.booleanProperty(19, false) -> TextDecoration.LineThrough
                    else -> TextDecoration.None
                  },
              ),
            overflow = androidXTextOverflow(properties.intProperty(10, RcTextLayout.OVERFLOW_CLIP)),
            maxLines =
              androidXMaxLines(
                properties.intProperty(10, RcTextLayout.OVERFLOW_CLIP),
                properties.intProperty(11, Int.MAX_VALUE),
              ),
            autoSize =
              if (autosize && LocalRcAhemTextMetrics.current)
                RcAhemAutoSize(
                  minPx = resolvedMinFontSize,
                  maxPx = resolvedMaxFontSize,
                  // The declared cap, whatever the overflow: the model keeps `maxLines` lines.
                  maxLines = properties.intProperty(11, Int.MAX_VALUE),
                )
              else if (autosize)
                TextAutoSize.StepBased(
                  minFontSize = with(density) { resolvedMinFontSize.toSp() },
                  maxFontSize = with(density) { resolvedMaxFontSize.toSp() },
                  stepSize = with(density) { 0.5f.toSp() },
                )
              else null,
          )
        }
        is RcLayoutNode.FitBox -> {
          // Two phases, ported from AndroidX's embedded player ("Add FitBox shared element
          // transitions
          // using Compose Intrinsics", androidx-main `6fb763d3fe4`). The probe pass asks each
          // alternative for its intrinsic size — no placeables, and nothing is placed, so none of
          // the
          // probe subtree's `onGloballyPositioned` geometry ever reaches the document's component
          // values. The content pass then composes the winner alone, inside the same switcher a
          // `StateLayout` uses, so an alternative that gives way to another as the box resizes
          // cross-fades into it and the components the two share morph between their two sizes
          // rather
          // than jumping.
          val alignment =
            boxAlignment(node.operation.horizontalPositioning, node.operation.verticalPositioning)
          val children = node.content.children
          val contentVisibility =
            node.content.modifiers.visibility?.let {
              androidXVisibility(state.integer(it.visibilityId) ?: 0)
            } ?: 1
          // Measure version 5 leaves an alternative its own visibility: one its modifier makes GONE
          // is no candidate, and an INVISIBLE one keeps its space but draws nothing
          // (remote-core's `FitBoxLayout.measureInnerCompositional`). Measure version 4 overrides
          // it:
          // the alternative chosen is VISIBLE, the rest GONE (`computeSizePriorityFix`).
          val ownVisibility = compositionalMeasure
          val candidates = children.map { child ->
            !ownVisibility ||
              child.modifiers.visibility?.let {
                androidXVisibility(state.integer(it.visibilityId) ?: 0) != 0
              } ?: true
          }
          // The switcher, hoisted out of the measure pass so it reads as ordinary composition: it
          // is
          // called from `subcompose` with the alternative the probe chose.
          val alternatives: @Composable (Int) -> Unit = { chosenIndex ->
            RcAnimatedAlternatives(
              target = chosenIndex,
              spec = node.modifiers.animationSpec ?: DefaultRcAnimationSpec,
              alignment = alignment,
              label = "RcFitBox",
              sharedElements = { index -> children[index].sharedElementComponents() },
              sharesElements =
                remember(children) { children.any { it.sharedElementComponents().isNotEmpty() } },
              alternativeSpec = { index -> children[index].modifiers.animationSpec },
            ) { index ->
              val child = children[index]
              key(rcStableKey(child.componentId)) {
                RenderLayoutNode(
                  child,
                  ignoreOwnVisibility = !ownVisibility,
                  state = state,
                  textMeasurer = textMeasurer,
                  images = images,
                  theme = theme,
                )
              }
            }
          }
          SubcomposeLayout(
            modifier =
              effectiveModifier.applyComponentModifiers(
                node.modifiers,
                state,
                geometryIds,
                fillMissingDimensions = false,
                node.canvasOperations,
                textMeasurer,
                images,
                theme,
                nodeModulateAlphaLayer,
              ),
          ) { constraints ->
            val maxWidth = if (constraints.hasBoundedWidth) constraints.maxWidth else Int.MAX_VALUE
            val maxHeight =
              if (constraints.hasBoundedHeight) constraints.maxHeight else Int.MAX_VALUE
            val probes =
              subcompose(RcFitBoxSlot.Probe) {
                children.forEach { child ->
                  Box(Modifier.clearAndSetSemantics {}) {
                    RenderLayoutNode(
                      child,
                      // The same override the content pass applies, or the two disagree about what
                      // an
                      // alternative measures: a visibility-decorated child would probe as 0x0,
                      // always
                      // "fit", and be selected — then be rendered visible at its real size,
                      // displacing
                      // a later alternative that actually fits.
                      ignoreOwnVisibility = true,
                      state = state,
                      textMeasurer = textMeasurer,
                      images = images,
                      theme = theme,
                    )
                  }
                }
              }
            val fits =
              probes.indices.firstOrNull { index ->
                candidates[index] &&
                  probes[index].maxIntrinsicWidth(maxHeight) <= maxWidth &&
                  probes[index].maxIntrinsicHeight(maxWidth) <= maxHeight
              }
            // Nothing fits: the box is GONE, and so is every alternative, as remote-core's
            // `FitBoxLayout` and the `fitbox_fit` gold have it. (AndroidX's embedded Compose player
            // shows the smallest alternative clipped instead; this player no longer follows it
            // there.) The verdict is the measure pass's, so it goes through the same [RcCollapse]
            // a collapsible that kept nothing uses: [goneWhenCollapsed], outside the whole
            // modifier chain, then declines to place the box, so neither its background nor any
            // alternative is drawn, and the tree reports it and its children GONE.
            requireNotNull(collapse).collapse(this, fits == null)
            val chosen = fits
            // Loose, and the FitBox places the result itself: the switcher wraps the winner, and
            // the
            // box aligns that against its own size the way it always has. Letting the switcher fill
            // and
            // align internally would work too, but only for a FitBox that has a size of its own — a
            // wrap-content one has to keep measuring at the winner's size.
            val loose = constraints.copy(minWidth = 0, minHeight = 0)
            val placeables =
              if (chosen == null || contentVisibility == 0) emptyList()
              else
                subcompose(RcFitBoxSlot.Content) {
                    if (contentVisibility == 2) {
                      Box(Modifier.alpha(0f)) { alternatives(chosen) }
                    } else {
                      alternatives(chosen)
                    }
                  }
                  .map { it.measure(loose) }
            val width = constraints.constrainWidth(placeables.maxOfOrNull { it.width } ?: 0)
            val height = constraints.constrainHeight(placeables.maxOfOrNull { it.height } ?: 0)
            layout(width, height) {
              placeables.forEach { placeable ->
                val offset =
                  alignment.align(
                    IntSize(placeable.width, placeable.height),
                    IntSize(width, height),
                    layoutDirection,
                  )
                placeable.place(offset.x, offset.y)
              }
            }
          }
        }
      }
  }
  // `shownVisibility` is what the component is shown as, which an exit animation holds at VISIBLE
  // until it has played (see [RcVisibilityTransition]); `visibility` is where it is going.
  //
  // The body provides only the locals whose value differs from the one it would replace: providing
  // an equal value changes nothing a reader sees, but each provided value costs every component a
  // composition-local map of its own. Outside inspection, and for a component that is shown and has
  // no scroll of its own, that is none of them. The provider itself stays, so the content's group
  // does not move when a value starts or stops differing: a component turning INVISIBLE keeps its
  // subtree's state, as it did when all five were provided.
  val body: @Composable (Modifier, Int) -> Unit = { visibleModifier, shownVisibility ->
    CompositionLocalProvider(
      values =
        rcChangedLocals(
          insetProbe = insetProbe,
          insetProbeAbove = insetProbeAbove,
          pressProbe = pressProbe,
          pressProbeAbove = pressProbeAbove,
          viewport = ownViewport,
          viewportAbove = parentViewport,
          invisibleAncestor = inspecting && (invisibleAncestor || shownVisibility == 2),
          invisibleAncestorAbove = invisibleAncestorAbove,
          clicksDeclined = clicksDeclinedAbove || shownVisibility == 2,
          clicksDeclinedAbove = clicksDeclinedAbove,
        ),
    ) {
      bodyContent(visibleModifier, shownVisibility)
    }
  }
  // A component's visibility can only change when it carries a visibility modifier, which reads a
  // document variable. Without one (or at a call site that fixes it) the component is shown, or
  // gone, for good: an `AnimatedVisibility` around it would never animate, but its transition still
  // updates its state on every recomposition, for every component of every document on screen.
  //
  // The same holds for every component while its document has deferred the lookahead pass
  // ([LocalRcDeferLayoutAnimations]): only a document that cannot change on its own defers it, and
  // a
  // host value reaches it only after the pass has switched on, which rebuilds this tree with the
  // wrappers. A wrapper starts at the visibility it is composed with, so nothing is drawn
  // differently: the tree is just one `AnimatedVisibility` per conditional component lighter.
  val visibilityFixed =
    forceGone || ignoreOwnVisibility || node.modifiers.visibility == null || lookaheadScope == null
  if (node is RcLayoutNode.Content) {
    if (visibility == 0) goneReport()
    else body(if (visibility == 2) modifier.alpha(0f) else modifier, visibility)
  } else {
    if (visibilityFixed) {
      // No wrapper: the component itself is the child its parent orders, and it already carries
      // its own `zIndex` from its modifier chain. Adding it here as well would sum the two.
      if (visibility == 0) goneReport()
      else body(if (visibility == 2) boundsModifier.alpha(0f) else boundsModifier, visibility)
    } else {
      RcVisibilityTransition(
        visibility = visibility,
        spec = node.modifiers.animationSpec,
        componentId = node.componentId,
        enabled = layoutAnimations,
        // The parent orders its children by `zIndex`, and the child it orders is the visibility
        // wrapper, so that is where the component's own `zIndex` has to be.
        modifier =
          (node.modifiers.ordered.lastOrNull { it is RcZIndexModifier } as RcZIndexModifier?)?.let {
            boundsModifier.zIndex(state.resolve(it.value))
          } ?: boundsModifier,
        gone = goneReport,
        content = body,
      )
    }
  }
}

/** The two subcompositions [RcLayoutNode.FitBox] measures in: intrinsics probe, then the winner. */
private enum class RcFitBoxSlot {
  Probe,
  Content,
}

internal val LocalRcLookaheadScope = compositionLocalOf<LookaheadScope?> { null }

/**
 * Frames a deferring player waits after a host change before it looks for its animations to end:
 * the change lands, and its bounds and visibility animations start, over the first of them.
 */
internal const val LOOKAHEAD_SETTLE_MIN_FRAMES = 3

/**
 * Frames in a row with nothing moving before a deferring player drops the pass again: one animation
 * can end on the frame another, held back by it, starts.
 */
internal const val LOOKAHEAD_SETTLE_QUIET_FRAMES = 2

/**
 * Host changes after which a deferring player keeps the lookahead pass for good: a document changed
 * once (a card that arrived with stale data) defers again, one changed twice is updated on a
 * schedule.
 */
internal const val LOOKAHEAD_LIVE_HOST_CHANGES = 2

/** Whether components publish their size from the measure pass; see `trackComponentGeometry`. */
// A value fixed for a document (its state's callbacks, its offscreen pool, its fonts, this one)
// is provided through a static local: it changes only when the player shows another document, and
// then everything under it composes anyway. A dynamic local holds each in a state, and a lazy list
// that reuses a card's slot for another card writes those states during the very composition that
// reads them, which invalidates every reader again: the whole card composed a second time, in the
// recomposer's next frame (`RcSlotReuseTest`). The layout version and the lookahead scope change
// while a document plays, so they stay dynamic and recompose only their readers.
internal val LocalRcPublishSizeOnMeasure = staticCompositionLocalOf { false }
internal val LocalRcLayoutVersion = compositionLocalOf { 0 }

/**
 * The frame time the layout branch last handed to `RcPlayerState.beginFrame`, published as state
 * for readers that follow the document's clock without recomposing. Layout components are skipped
 * when their parameters do not change, so a canvas drawing `ANIMATION_TIME` or a graphics layer
 * bound to it reads this in its own draw or layer block, and that one block re-runs each frame. It
 * is written after `beginFrame`, so the block runs once the state holds the frame's values rather
 * than the previous frame's. A document that never reads the clock never moves it.
 */
// Internal, not private, only so `RcLayerFloatTest` can provide a frame clock.
internal val LocalRcFrameTime = staticCompositionLocalOf<FloatState?> { null }

/**
 * Whether draws below may stop following [LocalRcFrameTime] while they read no clock (see
 * [RcClockDrawGate]): true for a document that cannot change on its own, whose only way to move
 * with time is a read of the clock. A document that animates a value, runs particles or impulses,
 * or takes touch moves without one, and its draws follow the clock as before.
 */
internal val LocalRcGateClockDraws = staticCompositionLocalOf { false }

/**
 * Lets a draw block follow the clock only while it reads it. A draw that reads [LocalRcFrameTime]
 * runs again on every frame the document's clock moves, so in a card whose "live" badge pulses,
 * every container and canvas in the card was drawn again each frame, however little of it moved.
 * This one records whether its last run read the clock ([RcPlayerState.clockReadCount]), and
 * follows the frame time on its next run only if so. Anything else that changes what it draws (a
 * host value, a recomposition, repainted geometry) runs it again, and that run looks afresh. Made
 * per composition, so every recomposition starts by following the clock.
 */
internal class RcClockDrawGate(private val enabled: Boolean) {
  private var readClock = true

  /** Subscribes the running draw to [frameTime] unless its last run read no clock. */
  fun follow(frameTime: FloatState?) {
    if (!enabled || readClock) frameTime?.floatValue
  }

  /** Runs [draw], noting whether it read the clock. */
  inline fun observe(state: RcPlayerState, draw: () -> Unit) {
    val before = state.clockReadCount
    draw()
    noteRead(state.clockReadCount != before)
  }

  fun noteRead(read: Boolean) {
    readClock = read
  }
}

/**
 * Bumped when published geometry changed values only drawing reads (`RcPlayerState.onRepaint`):
 * every canvas draw block reads it, so those blocks draw again with the new values while nothing
 * recomposes. A component animating its bounds publishes geometry every frame, as AndroidX does.
 */
internal val LocalRcPaintVersion = staticCompositionLocalOf<IntState?> { null }
internal val LocalRcGeometryProbe = staticCompositionLocalOf<RcGeometryProbe?> { null }

/**
 * Where the player's own root is laid out, so a component's `ROOT_X` / `ROOT_Y` are measured from
 * the document's root, as AndroidX does, rather than from the host window's.
 */
internal class RcPlayerRoot {
  /** Written when the root is placed; not state, since only placement callbacks read it. */
  var coordinates: LayoutCoordinates? = null
}

internal val LocalRcPlayerRoot = staticCompositionLocalOf<RcPlayerRoot?> { null }
internal val LocalRcFonts = staticCompositionLocalOf { RcDocumentFonts.Empty }
internal val LocalRcTypefaces =
  staticCompositionLocalOf<RcTypefaceLoader> { RcTypefaceLoader.Empty }
internal val LocalRcCustomComponents = staticCompositionLocalOf { RcCustomComponentRegistry.Empty }
internal val LocalRcInvalidate = staticCompositionLocalOf<() -> Unit> { {} }

/**
 * Scroll variables the document reads, at least one per read scroll
 * ([RcPreparedDocument.readScrollVariables]). Null, outside a prepared player, counts all as read.
 */
internal val LocalRcReadScrollVariables = staticCompositionLocalOf<Set<Int>?> { null }
internal val LocalRcOffscreenTargets =
  staticCompositionLocalOf<RcOffscreenTargetPool> {
    error("No document-scoped offscreen target pool")
  }

internal val DefaultRcAnimationSpec =
  RcAnimationSpec(
    animationId = -1,
    motionDurationMillis = RcFloatWord.literal(300f),
    motionEasingType = 1,
    visibilityDurationMillis = RcFloatWord.literal(300f),
    visibilityEasingType = 1,
    enterAnimation = RcLayoutAnimation.FadeIn,
    exitAnimation = RcLayoutAnimation.FadeOut,
  )
