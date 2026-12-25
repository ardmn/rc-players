package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcAccessibilitySemantics
import ee.schimke.composeai.rcplayer.protocol.RcAlignByModifier
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBorderModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasContent
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcCollapsibleColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcCollapsiblePriorityModifier
import ee.schimke.composeai.rcplayer.protocol.RcCollapsibleRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcCustomLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionConstraintsModifier
import ee.schimke.composeai.rcplayer.protocol.RcDocLayout
import ee.schimke.composeai.rcplayer.protocol.RcFitBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcFlowLayout
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeightInModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcLayoutCompute
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcMarqueeModifier
import ee.schimke.composeai.rcplayer.protocol.RcMultiClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcMultiClickType
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRippleModifier
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcStateLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextStyle
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcTouchCancelModifier
import ee.schimke.composeai.rcplayer.protocol.RcTouchDownModifier
import ee.schimke.composeai.rcplayer.protocol.RcTouchUpModifier
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthInModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.protocol.RcZIndexModifier
import ee.schimke.composeai.rcplayer.trace.RcTraceCategory
import ee.schimke.composeai.rcplayer.trace.rcTrace

/**
 * A component's modifiers, as the player reads them.
 *
 * Shaped as a data class (equality, `copy`, `componentN`), but written out by hand: the deprecated
 * [scroll] and [scrollPosition] arguments are folded into [scrolls] and [scrollPositions], which a
 * generated `copy` cannot do. A caller that still passes only `scroll` gets the same component as
 * before; one that passes the lists gets every scroll, and `scroll` then names the last of them.
 */
public class RcLayoutModifiers(
  /** Direct component operations in wire order. AndroidX modifier semantics are order-sensitive. */
  public val ordered: List<RcOperation> = emptyList(),
  /** Last AndroidX animation policy attached to this component. */
  public val animationSpec: RcAnimationSpec? = null,
  public val width: RcWidthModifier? = null,
  public val height: RcHeightModifier? = null,
  /** AndroidX applies padding modifiers cumulatively, in wire order. */
  public val padding: List<RcPaddingModifier> = emptyList(),
  /** Paint decorators retain wire order because nesting changes their result. */
  public val paintDecorators: List<RcOperation> = emptyList(),
  /** Placement and stacking modifiers retain wire order and compose cumulatively. */
  public val placementModifiers: List<RcOperation> = emptyList(),
  /** Extra size constraints are evaluated before the component's requested dimensions. */
  public val dimensionConstraints: List<RcOperation> = emptyList(),
  public val collapsiblePriority: RcCollapsiblePriorityModifier? = null,
  public val alignBy: RcAlignByModifier? = null,
  public val layoutComputes: List<RcLayoutComputeBlock> = emptyList(),
  public val accessibility: List<RcAccessibilitySemantics> = emptyList(),
  public val clicks: List<RcClickActionBlock> = emptyList(),
  public val touchActions: List<RcTouchActionBlock> = emptyList(),
  scroll: RcScrollBlock? = null,
  scrollPosition: Int? = null,
  public val marquee: RcMarqueeModifier? = null,
  public val visibility: RcVisibilityModifier? = null,
  public val graphicsLayer: RcGraphicsLayerModifier? = null,
  /**
   * Number of direct operation modifiers preceding the first of [clicks] and [touchActions] in wire
   * order, or null when the component has neither. An offset written before the handler moves where
   * it is pressed; one written after it does not.
   */
  public val pressHandlerPosition: Int? = null,
  scrolls: List<RcScrollBlock> = emptyList(),
  scrollPositions: List<Int> = emptyList(),
) {
  /**
   * Every scroll modifier on the component, in wire order. AndroidX's compositional measure applies
   * each at its place in the chain (`CompositionalMeasurePolicy`), so `verticalScroll ->
   * horizontalScroll` scrolls both axes, as the same chain does in Compose. Given only the
   * deprecated `scroll`, it is that one.
   */
  public val scrolls: List<RcScrollBlock> =
    if (scrolls.isEmpty() && scroll != null) listOf(scroll) else scrolls

  /**
   * For each of [scrolls], the number of direct operation modifiers preceding it in wire order: its
   * index into [ordered]. Non-decreasing; two scrolls with no operation between them share one.
   * Given only the deprecated `scroll`, its `scrollPosition`, or the end of [ordered] without one,
   * where the player has always applied a scroll with no position.
   */
  public val scrollPositions: List<Int> =
    if (scrolls.isEmpty() && scroll != null) listOf(scrollPosition ?: ordered.size)
    else scrollPositions

  /** The last of [scrolls], kept for source compatibility. */
  @Deprecated(
    "A component can carry several scroll modifiers; read scrolls.",
    ReplaceWith("scrolls.lastOrNull()"),
  )
  public val scroll: RcScrollBlock?
    get() = scrolls.lastOrNull()

  /** Number of direct operation modifiers preceding [scroll] in wire order. */
  @Deprecated(
    "A component can carry several scroll modifiers; read scrollPositions.",
    ReplaceWith("scrollPositions.lastOrNull()"),
  )
  public val scrollPosition: Int?
    get() = scrollPositions.lastOrNull()

  /**
   * A copy with the given values. The lists given (or kept) are authoritative, an empty one
   * included. Passing a different deprecated `scroll` or `scrollPosition`, and no lists, replaces
   * every scroll with that one, as it did before the lists existed.
   */
  @Suppress("DEPRECATION")
  public fun copy(
    ordered: List<RcOperation> = this.ordered,
    animationSpec: RcAnimationSpec? = this.animationSpec,
    width: RcWidthModifier? = this.width,
    height: RcHeightModifier? = this.height,
    padding: List<RcPaddingModifier> = this.padding,
    paintDecorators: List<RcOperation> = this.paintDecorators,
    placementModifiers: List<RcOperation> = this.placementModifiers,
    dimensionConstraints: List<RcOperation> = this.dimensionConstraints,
    collapsiblePriority: RcCollapsiblePriorityModifier? = this.collapsiblePriority,
    alignBy: RcAlignByModifier? = this.alignBy,
    layoutComputes: List<RcLayoutComputeBlock> = this.layoutComputes,
    accessibility: List<RcAccessibilitySemantics> = this.accessibility,
    clicks: List<RcClickActionBlock> = this.clicks,
    touchActions: List<RcTouchActionBlock> = this.touchActions,
    scroll: RcScrollBlock? = this.scroll,
    scrollPosition: Int? = this.scrollPosition,
    marquee: RcMarqueeModifier? = this.marquee,
    visibility: RcVisibilityModifier? = this.visibility,
    graphicsLayer: RcGraphicsLayerModifier? = this.graphicsLayer,
    pressHandlerPosition: Int? = this.pressHandlerPosition,
    scrolls: List<RcScrollBlock> =
      if (scroll == this.scroll && scrollPosition == this.scrollPosition) this.scrolls
      else emptyList(),
    scrollPositions: List<Int> =
      if (scroll == this.scroll && scrollPosition == this.scrollPosition) this.scrollPositions
      else emptyList(),
  ): RcLayoutModifiers {
    // The deprecated arguments count only when they change: forwarding the defaults would make an
    // explicitly empty `scrolls` read as legacy input and put the last scroll back.
    val legacy = scroll != this.scroll || scrollPosition != this.scrollPosition
    return RcLayoutModifiers(
      ordered = ordered,
      animationSpec = animationSpec,
      width = width,
      height = height,
      padding = padding,
      paintDecorators = paintDecorators,
      placementModifiers = placementModifiers,
      dimensionConstraints = dimensionConstraints,
      collapsiblePriority = collapsiblePriority,
      alignBy = alignBy,
      layoutComputes = layoutComputes,
      accessibility = accessibility,
      clicks = clicks,
      touchActions = touchActions,
      scroll = scroll.takeIf { legacy },
      scrollPosition = scrollPosition.takeIf { legacy },
      marquee = marquee,
      visibility = visibility,
      graphicsLayer = graphicsLayer,
      pressHandlerPosition = pressHandlerPosition,
      scrolls = scrolls,
      scrollPositions = scrollPositions,
    )
  }

  /**
   * The constructor before [scrolls] and [scrollPositions], kept so code compiled against it links.
   */
  @Deprecated("Kept for binary compatibility.", level = DeprecationLevel.HIDDEN)
  public constructor(
    ordered: List<RcOperation> = emptyList(),
    animationSpec: RcAnimationSpec? = null,
    width: RcWidthModifier? = null,
    height: RcHeightModifier? = null,
    padding: List<RcPaddingModifier> = emptyList(),
    paintDecorators: List<RcOperation> = emptyList(),
    placementModifiers: List<RcOperation> = emptyList(),
    dimensionConstraints: List<RcOperation> = emptyList(),
    collapsiblePriority: RcCollapsiblePriorityModifier? = null,
    alignBy: RcAlignByModifier? = null,
    layoutComputes: List<RcLayoutComputeBlock> = emptyList(),
    accessibility: List<RcAccessibilitySemantics> = emptyList(),
    clicks: List<RcClickActionBlock> = emptyList(),
    touchActions: List<RcTouchActionBlock> = emptyList(),
    scroll: RcScrollBlock? = null,
    scrollPosition: Int? = null,
    marquee: RcMarqueeModifier? = null,
    visibility: RcVisibilityModifier? = null,
    graphicsLayer: RcGraphicsLayerModifier? = null,
    pressHandlerPosition: Int? = null,
  ) : this(
    ordered = ordered,
    animationSpec = animationSpec,
    width = width,
    height = height,
    padding = padding,
    paintDecorators = paintDecorators,
    placementModifiers = placementModifiers,
    dimensionConstraints = dimensionConstraints,
    collapsiblePriority = collapsiblePriority,
    alignBy = alignBy,
    layoutComputes = layoutComputes,
    accessibility = accessibility,
    clicks = clicks,
    touchActions = touchActions,
    scroll = scroll,
    scrollPosition = scrollPosition,
    marquee = marquee,
    visibility = visibility,
    graphicsLayer = graphicsLayer,
    pressHandlerPosition = pressHandlerPosition,
  )

  /** The `copy` before [scrolls] and [scrollPositions], kept so code compiled against it links. */
  @Suppress("DEPRECATION")
  @Deprecated("Kept for binary compatibility.", level = DeprecationLevel.HIDDEN)
  public fun copy(
    ordered: List<RcOperation> = this.ordered,
    animationSpec: RcAnimationSpec? = this.animationSpec,
    width: RcWidthModifier? = this.width,
    height: RcHeightModifier? = this.height,
    padding: List<RcPaddingModifier> = this.padding,
    paintDecorators: List<RcOperation> = this.paintDecorators,
    placementModifiers: List<RcOperation> = this.placementModifiers,
    dimensionConstraints: List<RcOperation> = this.dimensionConstraints,
    collapsiblePriority: RcCollapsiblePriorityModifier? = this.collapsiblePriority,
    alignBy: RcAlignByModifier? = this.alignBy,
    layoutComputes: List<RcLayoutComputeBlock> = this.layoutComputes,
    accessibility: List<RcAccessibilitySemantics> = this.accessibility,
    clicks: List<RcClickActionBlock> = this.clicks,
    touchActions: List<RcTouchActionBlock> = this.touchActions,
    scroll: RcScrollBlock? = this.scroll,
    scrollPosition: Int? = this.scrollPosition,
    marquee: RcMarqueeModifier? = this.marquee,
    visibility: RcVisibilityModifier? = this.visibility,
    graphicsLayer: RcGraphicsLayerModifier? = this.graphicsLayer,
    pressHandlerPosition: Int? = this.pressHandlerPosition,
  ): RcLayoutModifiers =
    copy(
      ordered = ordered,
      animationSpec = animationSpec,
      width = width,
      height = height,
      padding = padding,
      paintDecorators = paintDecorators,
      placementModifiers = placementModifiers,
      dimensionConstraints = dimensionConstraints,
      collapsiblePriority = collapsiblePriority,
      alignBy = alignBy,
      layoutComputes = layoutComputes,
      accessibility = accessibility,
      clicks = clicks,
      touchActions = touchActions,
      scroll = scroll,
      scrollPosition = scrollPosition,
      marquee = marquee,
      visibility = visibility,
      graphicsLayer = graphicsLayer,
      pressHandlerPosition = pressHandlerPosition,
      scrolls =
        if (scroll == this.scroll && scrollPosition == this.scrollPosition) this.scrolls
        else emptyList(),
      scrollPositions =
        if (scroll == this.scroll && scrollPosition == this.scrollPosition) this.scrollPositions
        else emptyList(),
    )

  @Suppress("DEPRECATION") public operator fun component1(): List<RcOperation> = ordered

  @Suppress("DEPRECATION") public operator fun component2(): RcAnimationSpec? = animationSpec

  @Suppress("DEPRECATION") public operator fun component3(): RcWidthModifier? = width

  @Suppress("DEPRECATION") public operator fun component4(): RcHeightModifier? = height

  @Suppress("DEPRECATION") public operator fun component5(): List<RcPaddingModifier> = padding

  @Suppress("DEPRECATION") public operator fun component6(): List<RcOperation> = paintDecorators

  @Suppress("DEPRECATION") public operator fun component7(): List<RcOperation> = placementModifiers

  @Suppress("DEPRECATION")
  public operator fun component8(): List<RcOperation> = dimensionConstraints

  @Suppress("DEPRECATION")
  public operator fun component9(): RcCollapsiblePriorityModifier? = collapsiblePriority

  @Suppress("DEPRECATION") public operator fun component10(): RcAlignByModifier? = alignBy

  @Suppress("DEPRECATION")
  public operator fun component11(): List<RcLayoutComputeBlock> = layoutComputes

  @Suppress("DEPRECATION")
  public operator fun component12(): List<RcAccessibilitySemantics> = accessibility

  @Suppress("DEPRECATION") public operator fun component13(): List<RcClickActionBlock> = clicks

  @Suppress("DEPRECATION")
  public operator fun component14(): List<RcTouchActionBlock> = touchActions

  @Suppress("DEPRECATION") public operator fun component15(): RcScrollBlock? = scroll

  @Suppress("DEPRECATION") public operator fun component16(): Int? = scrollPosition

  @Suppress("DEPRECATION") public operator fun component17(): RcMarqueeModifier? = marquee

  @Suppress("DEPRECATION") public operator fun component18(): RcVisibilityModifier? = visibility

  @Suppress("DEPRECATION")
  public operator fun component19(): RcGraphicsLayerModifier? = graphicsLayer

  @Suppress("DEPRECATION") public operator fun component20(): Int? = pressHandlerPosition

  @Suppress("DEPRECATION") public operator fun component21(): List<RcScrollBlock> = scrolls

  @Suppress("DEPRECATION") public operator fun component22(): List<Int> = scrollPositions

  override fun equals(other: Any?): Boolean =
    this === other ||
      other is RcLayoutModifiers &&
        ordered == other.ordered &&
        animationSpec == other.animationSpec &&
        width == other.width &&
        height == other.height &&
        padding == other.padding &&
        paintDecorators == other.paintDecorators &&
        placementModifiers == other.placementModifiers &&
        dimensionConstraints == other.dimensionConstraints &&
        collapsiblePriority == other.collapsiblePriority &&
        alignBy == other.alignBy &&
        layoutComputes == other.layoutComputes &&
        accessibility == other.accessibility &&
        clicks == other.clicks &&
        touchActions == other.touchActions &&
        marquee == other.marquee &&
        visibility == other.visibility &&
        graphicsLayer == other.graphicsLayer &&
        pressHandlerPosition == other.pressHandlerPosition &&
        scrolls == other.scrolls &&
        scrollPositions == other.scrollPositions

  override fun hashCode(): Int {
    var result = ordered.hashCode()
    result = 31 * result + animationSpec.hashCode()
    result = 31 * result + width.hashCode()
    result = 31 * result + height.hashCode()
    result = 31 * result + padding.hashCode()
    result = 31 * result + paintDecorators.hashCode()
    result = 31 * result + placementModifiers.hashCode()
    result = 31 * result + dimensionConstraints.hashCode()
    result = 31 * result + collapsiblePriority.hashCode()
    result = 31 * result + alignBy.hashCode()
    result = 31 * result + layoutComputes.hashCode()
    result = 31 * result + accessibility.hashCode()
    result = 31 * result + clicks.hashCode()
    result = 31 * result + touchActions.hashCode()
    result = 31 * result + marquee.hashCode()
    result = 31 * result + visibility.hashCode()
    result = 31 * result + graphicsLayer.hashCode()
    result = 31 * result + pressHandlerPosition.hashCode()
    result = 31 * result + scrolls.hashCode()
    result = 31 * result + scrollPositions.hashCode()
    return result
  }

  override fun toString(): String =
    "RcLayoutModifiers(" +
      "ordered=$ordered" +
      ", animationSpec=$animationSpec" +
      ", width=$width" +
      ", height=$height" +
      ", padding=$padding" +
      ", paintDecorators=$paintDecorators" +
      ", placementModifiers=$placementModifiers" +
      ", dimensionConstraints=$dimensionConstraints" +
      ", collapsiblePriority=$collapsiblePriority" +
      ", alignBy=$alignBy" +
      ", layoutComputes=$layoutComputes" +
      ", accessibility=$accessibility" +
      ", clicks=$clicks" +
      ", touchActions=$touchActions" +
      ", marquee=$marquee" +
      ", visibility=$visibility" +
      ", graphicsLayer=$graphicsLayer" +
      ", pressHandlerPosition=$pressHandlerPosition" +
      ", scrolls=$scrolls" +
      ", scrollPositions=$scrollPositions" +
      ")"
}

public data class RcLayoutComputeBlock(
  val operation: RcLayoutCompute,
  val children: List<RcLinkedNode>,
)

/**
 * The actions of one click modifier. A data class written out by hand, so that adding [position]
 * keeps the binary signatures of its constructor and `copy`.
 */
public class RcClickActionBlock(
  public val children: List<RcLinkedNode>,
  public val type: RcClickActionType,
  /** Number of direct operation modifiers preceding this click in wire order. */
  public val position: Int,
  /**
   * Number of scroll modifiers preceding this click: a scroll has no place among the operations.
   */
  public val scrollsBefore: Int,
) {
  public constructor(
    children: List<RcLinkedNode>,
    type: RcClickActionType = RcClickActionType.CLICK,
  ) : this(children, type, position = 0, scrollsBefore = 0)

  public operator fun component1(): List<RcLinkedNode> = children

  public operator fun component2(): RcClickActionType = type

  public fun copy(
    children: List<RcLinkedNode> = this.children,
    type: RcClickActionType = this.type,
  ): RcClickActionBlock = RcClickActionBlock(children, type, position, scrollsBefore)

  override fun equals(other: Any?): Boolean =
    other is RcClickActionBlock &&
      children == other.children &&
      type == other.type &&
      position == other.position &&
      scrollsBefore == other.scrollsBefore

  override fun hashCode(): Int =
    31 * (31 * (31 * children.hashCode() + type.hashCode()) + position) + scrollsBefore

  override fun toString(): String =
    "RcClickActionBlock(children=$children, type=$type, position=$position, " +
      "scrollsBefore=$scrollsBefore)"
}

public enum class RcClickActionType {
  CLICK,
  SINGLE,
  LONG,
  DOUBLE,
}

public enum class RcTouchActionType {
  DOWN,
  UP,
  CANCEL,
}

public data class RcTouchActionBlock(val type: RcTouchActionType, val children: List<RcLinkedNode>)

public data class RcScrollBlock(val operation: RcScrollModifier, val children: List<RcLinkedNode>)

public sealed interface RcLayoutNode {
  public val componentId: Int
  public val animationId: Int?
  public val modifiers: RcLayoutModifiers

  public data class Root(
    override val componentId: Int,
    override val modifiers: RcLayoutModifiers,
    val children: List<RcLayoutNode>,
    val canvasOperations: List<RcLinkedNode>?,
  ) : RcLayoutNode {
    override val animationId: Int? = null
  }

  public data class Content(
    override val componentId: Int,
    override val modifiers: RcLayoutModifiers,
    val children: List<RcLayoutNode>,
    /** Non-component data/paint operations retained for CanvasLayout's legacy direct content. */
    val operations: List<RcLinkedNode>,
  ) : RcLayoutNode {
    override val animationId: Int? = null
  }

  public data class Canvas(
    override val componentId: Int,
    override val animationId: Int,
    override val modifiers: RcLayoutModifiers,
    val canvasOperations: List<RcLinkedNode>?,
    val content: Content?,
  ) : RcLayoutNode

  public data class CanvasContent(
    override val componentId: Int,
    val operations: List<RcLinkedNode>,
  ) : RcLayoutNode {
    override val animationId: Int? = null
    override val modifiers: RcLayoutModifiers = RcLayoutModifiers()
  }

  public class Custom(
    public val operation: RcCustomLayout,
    public override val modifiers: RcLayoutModifiers,
    public val children: List<RcLayoutNode>,
  ) : RcLayoutNode {
    public constructor(
      operation: RcCustomLayout,
      modifiers: RcLayoutModifiers,
    ) : this(operation, modifiers, emptyList())

    override val componentId: Int = operation.componentId
    override val animationId: Int = operation.animationId

    // Keep the original constructor, destructuring and copy ABI when adding remote children.
    public operator fun component1(): RcCustomLayout = operation

    public operator fun component2(): RcLayoutModifiers = modifiers

    public fun copy(
      operation: RcCustomLayout = this.operation,
      modifiers: RcLayoutModifiers = this.modifiers,
    ): Custom = Custom(operation, modifiers, children)

    override fun equals(other: Any?): Boolean =
      other is Custom &&
        operation == other.operation &&
        modifiers == other.modifiers &&
        children == other.children

    override fun hashCode(): Int =
      31 * (31 * operation.hashCode() + modifiers.hashCode()) + children.hashCode()

    override fun toString(): String =
      "Custom(operation=$operation, modifiers=$modifiers, children=$children)"
  }

  public data class Box(
    val operation: RcBoxLayout,
    override val modifiers: RcLayoutModifiers,
    val content: Content?,
    val canvasOperations: List<RcLinkedNode>?,
  ) : RcLayoutNode {
    override val componentId: Int = operation.componentId
    override val animationId: Int = operation.animationId
  }

  public data class Row(
    val operation: RcRowLayout,
    override val modifiers: RcLayoutModifiers,
    val content: Content,
    val canvasOperations: List<RcLinkedNode>?,
  ) : RcLayoutNode {
    override val componentId: Int = operation.componentId
    override val animationId: Int = operation.animationId
  }

  public data class Column(
    val operation: RcColumnLayout,
    override val modifiers: RcLayoutModifiers,
    val content: Content,
    val canvasOperations: List<RcLinkedNode>?,
  ) : RcLayoutNode {
    override val componentId: Int = operation.componentId
    override val animationId: Int = operation.animationId
  }

  public data class Flow(
    val operation: RcFlowLayout,
    override val modifiers: RcLayoutModifiers,
    val content: Content,
    val canvasOperations: List<RcLinkedNode>?,
  ) : RcLayoutNode {
    override val componentId: Int = operation.componentId
    override val animationId: Int = operation.animationId
  }

  public data class State(
    val operation: RcStateLayout,
    override val modifiers: RcLayoutModifiers,
    val content: Content,
  ) : RcLayoutNode {
    override val componentId: Int = operation.componentId
    override val animationId: Int = operation.animationId
  }

  public data class CollapsibleRow(
    val operation: RcCollapsibleRowLayout,
    override val modifiers: RcLayoutModifiers,
    val content: Content,
    val canvasOperations: List<RcLinkedNode>?,
  ) : RcLayoutNode {
    override val componentId: Int = operation.componentId
    override val animationId: Int = operation.animationId
  }

  public data class CollapsibleColumn(
    val operation: RcCollapsibleColumnLayout,
    override val modifiers: RcLayoutModifiers,
    val content: Content,
    val canvasOperations: List<RcLinkedNode>?,
  ) : RcLayoutNode {
    override val componentId: Int = operation.componentId
    override val animationId: Int = operation.animationId
  }

  public data class FitBox(
    val operation: RcFitBoxLayout,
    override val modifiers: RcLayoutModifiers,
    val content: Content,
    val canvasOperations: List<RcLinkedNode>?,
  ) : RcLayoutNode {
    override val componentId: Int = operation.componentId
    override val animationId: Int = operation.animationId
  }

  public data class Image(
    val operation: RcImageLayout,
    override val modifiers: RcLayoutModifiers,
    val contentComponentId: Int?,
  ) : RcLayoutNode {
    override val componentId: Int = operation.componentId
    override val animationId: Int = operation.animationId
  }

  public data class EmbeddedDoc(
    val operation: RcDocLayout,
    override val modifiers: RcLayoutModifiers,
    val contentComponentId: Int?,
  ) : RcLayoutNode {
    override val componentId: Int = operation.componentId
    override val animationId: Int = operation.animationId
  }

  public data class Text(
    val operation: RcTextLayout,
    override val modifiers: RcLayoutModifiers,
    val contentComponentId: Int?,
  ) : RcLayoutNode {
    override val componentId: Int = operation.componentId
    override val animationId: Int = operation.animationId
  }

  public data class CoreText(
    val operation: RcCoreText,
    override val modifiers: RcLayoutModifiers,
    val resolvedStyle: List<RcTextStyleProperty>,
    val contentComponentId: Int?,
  ) : RcLayoutNode {
    override val componentId: Int = operation.componentId
    override val animationId: Int = operation.animationId
  }
}

public class RcLayoutException(message: String) : IllegalArgumentException(message)

/**
 * Extracts the immutable component tree from linked wire containers. Unlike AndroidX `inflate()`,
 * this never moves operations between mutable lists or installs parent pointers.
 */
public object RcLayoutTree {
  public fun build(document: RcLinkedDocument): RcLayoutNode.Root? =
    rcTrace(RcTraceCategory.DOCUMENT, "rc:layoutTree") { buildUnchecked(document) }

  private fun buildUnchecked(document: RcLinkedDocument): RcLayoutNode.Root? {
    val roots =
      document.operations.filterIsInstance<RcLinkedNode.Container>().filter {
        it.operation is RcRootLayout
      }
    // AndroidX measures and lays out only a `RootLayoutComponent` (`CoreDocument.paint` runs its
    // layout pass through `mRootLayoutComponent`, and touch reaches components only through it).
    // A layout component with no root around it is never measured, laid out or hit-tested: it
    // stays in the operation list at zero size, so the document still plays — its values, its
    // canvas operations — with no layout tree.
    if (roots.isEmpty()) return null
    if (roots.size != 1) throw RcLayoutException("Document has ${roots.size} layout roots")
    val styles =
      document.source.operations.filterIsInstance<RcTextStyle>().mapNotNull { style ->
        style.styleId?.let { it to style }
      }
    if (styles.map { it.first }.distinct().size != styles.size) {
      throw RcLayoutException("Duplicate TextStyle id")
    }
    val stylesById = styles.toMap()
    val seenIds = mutableSetOf<Int>()
    val root = parse(roots.single(), seenIds, stylesById) as RcLayoutNode.Root
    validateComponentValues(
      document.source.operations.filterIsInstance<RcComponentValue>(),
      seenIds,
    )
    return root
  }

  private fun validateComponentValues(values: List<RcComponentValue>, componentIds: Set<Int>) {
    values.forEach { value ->
      if (value.type !in RcComponentValue.VALID_TYPES) {
        throw RcLayoutException("ComponentValue ${value.valueId} has unknown type ${value.type}")
      }
    }
    // A value naming no component is skipped, as AndroidX's `CoreDocument.registerVariables` skips
    // it ("Component not found"): its output is simply never published. Remote Material 3 writes
    // these — `RemoteSlider`'s `drawWithContent` records the component size before any component
    // has started, so the writer stamps it with component 0.
    values
      .filter { it.componentId in componentIds }
      .groupBy { it.valueId }
      .forEach { (valueId, bindings) ->
        val targets = bindings.map { it.componentId to it.type }.distinct()
        if (targets.size > 1) {
          throw RcLayoutException(
            "ComponentValue output $valueId has conflicting bindings $targets",
          )
        }
      }
  }

  private fun parse(
    container: RcLinkedNode.Container,
    seenIds: MutableSet<Int>,
    styles: Map<Int, RcTextStyle>,
  ): RcLayoutNode {
    val modifiers = modifiers(container)
    val node =
      when (val operation = container.operation) {
        is RcRootLayout ->
          RcLayoutNode.Root(
            operation.componentId,
            modifiers,
            childComponents(container, seenIds, styles),
            canvasOperations(container),
          )
        is RcLayoutContent ->
          RcLayoutNode.Content(
            operation.componentId,
            modifiers,
            childComponents(container, seenIds, styles),
            container.children.filterNot { child ->
              child is RcLinkedNode.Container && child.operation.isLayoutComponent()
            },
          )
        is RcCanvasLayout -> {
          RcLayoutNode.Canvas(
            operation.componentId,
            operation.animationId,
            modifiers,
            canvasOperations(container),
            optionalContent(container, seenIds, styles),
          )
        }
        is RcCanvasContent -> RcLayoutNode.CanvasContent(operation.componentId, container.children)
        is RcCustomLayout ->
          RcLayoutNode.Custom(
            operation,
            modifiers,
            optionalContent(container, seenIds, styles)?.children
              ?: childComponents(container, seenIds, styles),
          )
        is RcBoxLayout ->
          RcLayoutNode.Box(
            operation,
            modifiers,
            boxContent(container, seenIds, styles),
            canvasOperations(container),
          )
        // AndroidX's TextInputLayout is a BoxLayout (start/top) that, without text input support,
        // "behaves like a box": its content (the bound text) is laid out and drawn as usual.
        is RcTextInputLayout ->
          RcLayoutNode.Box(
            RcBoxLayout(
              operation.componentId,
              operation.animationId,
              RcTextInputLayout.HORIZONTAL_POSITIONING,
              RcTextInputLayout.VERTICAL_POSITIONING,
            ),
            modifiers,
            boxContent(container, seenIds, styles),
            canvasOperations(container),
          )
        is RcRowLayout ->
          RcLayoutNode.Row(
            operation,
            modifiers,
            requiredContent(container, seenIds, styles),
            canvasOperations(container),
          )
        is RcColumnLayout ->
          RcLayoutNode.Column(
            operation,
            modifiers,
            requiredContent(container, seenIds, styles),
            canvasOperations(container),
          )
        is RcFlowLayout ->
          RcLayoutNode.Flow(
            operation,
            modifiers,
            requiredContent(container, seenIds, styles),
            canvasOperations(container),
          )
        is RcStateLayout ->
          RcLayoutNode.State(operation, modifiers, requiredContent(container, seenIds, styles))
        is RcCollapsibleRowLayout ->
          RcLayoutNode.CollapsibleRow(
            operation,
            modifiers,
            requiredContent(container, seenIds, styles),
            canvasOperations(container),
          )
        is RcCollapsibleColumnLayout ->
          RcLayoutNode.CollapsibleColumn(
            operation,
            modifiers,
            requiredContent(container, seenIds, styles),
            canvasOperations(container),
          )
        is RcFitBoxLayout ->
          RcLayoutNode.FitBox(
            operation,
            modifiers,
            requiredContent(container, seenIds, styles),
            canvasOperations(container),
          )
        is RcImageLayout ->
          RcLayoutNode.Image(operation, modifiers, leafContentComponentId(container, seenIds))
        is RcDocLayout ->
          RcLayoutNode.EmbeddedDoc(operation, modifiers, leafContentComponentId(container, seenIds))
        is RcTextLayout ->
          RcLayoutNode.Text(operation, modifiers, leafContentComponentId(container, seenIds))
        is RcCoreText ->
          RcLayoutNode.CoreText(
            operation,
            modifiers,
            resolveTextStyle(operation, styles),
            leafContentComponentId(container, seenIds),
          )
        else -> throw RcLayoutException("Opcode ${operation.opcode} is not a layout component")
      }
    if (!registerId(node, seenIds)) {
      throw RcLayoutException("Duplicate layout component id ${node.componentId}")
    }
    return node
  }

  /**
   * AndroidX's writer stamps every `LayoutComponentContent` with -1, its "no id" (the same value
   * `Component` uses for an unset animation id), and never looks a component up by it; nor does
   * AndroidX check ids for uniqueness. So any number of content wrappers may share -1, while every
   * id a document can name stays unique, which keeps the id-keyed state behind ComponentValue
   * outputs unambiguous.
   */
  private fun registerId(node: RcLayoutNode, seenIds: MutableSet<Int>): Boolean =
    (node is RcLayoutNode.Content && node.componentId == UNSET_COMPONENT_ID) ||
      seenIds.add(node.componentId)

  private const val UNSET_COMPONENT_ID = -1

  private fun childComponents(
    container: RcLinkedNode.Container,
    seenIds: MutableSet<Int>,
    styles: Map<Int, RcTextStyle>,
  ): List<RcLayoutNode> =
    container.children
      .filterIsInstance<RcLinkedNode.Container>()
      .filter { it.operation.isLayoutComponent() }
      .map { parse(it, seenIds, styles) }

  private fun optionalContent(
    container: RcLinkedNode.Container,
    seenIds: MutableSet<Int>,
    styles: Map<Int, RcTextStyle>,
  ): RcLayoutNode.Content? {
    val contents =
      container.children.filterIsInstance<RcLinkedNode.Container>().filter {
        it.operation is RcLayoutContent
      }
    if (contents.size > 1) {
      throw RcLayoutException("Component has ${contents.size} LayoutComponentContent children")
    }
    return contents.singleOrNull()?.let { parse(it, seenIds, styles) as RcLayoutNode.Content }
  }

  /** AndroidX writer.box emits a leaf with modifiers but no LayoutComponentContent. */
  private fun boxContent(
    container: RcLinkedNode.Container,
    seenIds: MutableSet<Int>,
    styles: Map<Int, RcTextStyle>,
  ): RcLayoutNode.Content? {
    val content = optionalContent(container, seenIds, styles)
    if (
      content == null &&
        container.children.any { it is RcLinkedNode.Container && it.operation.isLayoutComponent() }
    ) {
      throw RcLayoutException("RcBoxLayout has child layouts without LayoutComponentContent")
    }
    return content
  }

  /**
   * A container's content wrapper is optional on the wire. `image_layout_sizing_options` is a
   * column whose children are `ImageLayout` components directly, and AndroidX lays them out as the
   * column's content — the gold's tree has the images at the column's child depth, with no
   * `LayoutComponentContent` between them.
   *
   * The synthetic wrapper carries the container's own component id and publishes no component of
   * its own: `RcLayoutNode.Content` maps to no AndroidX kind, so `inspectComponent` skips it and
   * the reported tree is unchanged.
   */
  private fun requiredContent(
    container: RcLinkedNode.Container,
    seenIds: MutableSet<Int>,
    styles: Map<Int, RcTextStyle>,
  ): RcLayoutNode.Content =
    optionalContent(container, seenIds, styles)
      ?: directContent(container, seenIds, styles)
      ?: throw RcLayoutException(
        "${container.operation::class.simpleName} requires LayoutComponentContent",
      )

  private fun directContent(
    container: RcLinkedNode.Container,
    seenIds: MutableSet<Int>,
    styles: Map<Int, RcTextStyle>,
  ): RcLayoutNode.Content? {
    val componentId =
      when (val operation = container.operation) {
        is RcRowLayout -> operation.componentId
        is RcColumnLayout -> operation.componentId
        is RcFlowLayout -> operation.componentId
        is RcStateLayout -> operation.componentId
        is RcCollapsibleRowLayout -> operation.componentId
        is RcCollapsibleColumnLayout -> operation.componentId
        is RcFitBoxLayout -> operation.componentId
        else -> return null
      }
    val children = childComponents(container, seenIds, styles)
    if (children.isEmpty()) return null
    return RcLayoutNode.Content(
      componentId = componentId,
      modifiers = RcLayoutModifiers(),
      children = children,
      operations = emptyList(),
    )
  }

  /** Leaf components own an optional LayoutContent child whose bounds equal the leaf bounds. */
  private fun leafContentComponentId(
    container: RcLinkedNode.Container,
    seenIds: MutableSet<Int>,
  ): Int? {
    val contents =
      container.children.filterIsInstance<RcLinkedNode.Container>().filter {
        it.operation is RcLayoutContent
      }
    if (contents.size > 1) {
      throw RcLayoutException("Leaf component has ${contents.size} LayoutComponentContent children")
    }
    return contents.singleOrNull()?.let { content ->
      val id = (content.operation as RcLayoutContent).componentId
      if (id != UNSET_COMPONENT_ID && !seenIds.add(id)) {
        throw RcLayoutException("Duplicate layout component id $id")
      }
      id
    }
  }

  private fun resolveTextStyle(
    operation: RcCoreText,
    styles: Map<Int, RcTextStyle>,
  ): List<RcTextStyleProperty> {
    val merged = linkedMapOf<Int, RcTextStyleProperty>()
    operation.textStyleId?.let { styleId ->
      resolveTextStyle(styleId, styles, linkedSetOf()).forEach { merged[it.id] = it }
    }
    operation.properties
      .filterNot { it.id == 1 || it.id == 2 || it.id == 24 }
      .forEach { merged[it.id] = it }
    return merged.values.toList()
  }

  private fun resolveTextStyle(
    styleId: Int,
    styles: Map<Int, RcTextStyle>,
    visiting: MutableSet<Int>,
  ): List<RcTextStyleProperty> {
    if (!visiting.add(styleId)) throw RcLayoutException("Cyclic TextStyle parent at id $styleId")
    val style = styles[styleId] ?: throw RcLayoutException("Missing TextStyle id $styleId")
    val merged = linkedMapOf<Int, RcTextStyleProperty>()
    style.parentStyleId
      ?.takeUnless { it == -1 }
      ?.let { parentId ->
        resolveTextStyle(parentId, styles, visiting).forEach { merged[it.id] = it }
      }
    style.properties
      .filterNot { it.id == 1 || it.id == 2 || it.id == 23 || it.id == 24 }
      .forEach { merged[it.id] = it }
    visiting.remove(styleId)
    return merged.values.toList()
  }

  private fun modifiers(container: RcLinkedNode.Container): RcLayoutModifiers {
    val operations =
      container.children.filterIsInstance<RcLinkedNode.Operation>().map { it.operation }
    val scrollContainers =
      container.children.filterIsInstance<RcLinkedNode.Container>().filter {
        it.operation is RcScrollModifier
      }
    // AndroidX's compositional measure applies every scroll modifier at its place in the chain,
    // each one unbounding its own axis.
    val scrolls = scrollContainers.map {
      RcScrollBlock(it.operation as RcScrollModifier, it.children)
    }
    val scrollPositions = scrollContainers.map { target ->
      container.children.takeWhile { it !== target }.count { it is RcLinkedNode.Operation }
    }
    val pressHandlerPosition =
      container.children
        .indexOfFirst {
          it is RcLinkedNode.Container &&
            (it.operation == RcClickModifier ||
              it.operation is RcMultiClickModifier ||
              it.operation == RcTouchDownModifier ||
              it.operation == RcTouchUpModifier ||
              it.operation == RcTouchCancelModifier)
        }
        .takeIf { it >= 0 }
        ?.let { handler -> container.children.take(handler).count { it is RcLinkedNode.Operation } }
    return RcLayoutModifiers(
      ordered = operations,
      animationSpec = operations.singleModifier<RcAnimationSpec>(container.operation),
      // AndroidX applies dimension modifiers in wire order. Once the first required dimension
      // fixes the constraints, later width/height modifiers cannot expand past it.
      width = operations.filterIsInstance<RcWidthModifier>().firstOrNull(),
      height = operations.filterIsInstance<RcHeightModifier>().firstOrNull(),
      padding = operations.filterIsInstance<RcPaddingModifier>(),
      paintDecorators =
        operations.filter {
          it is RcBackgroundModifier ||
            it is RcBorderModifier ||
            it is RcClipRectModifier ||
            it is RcRoundedClipRectModifier ||
            it is RcRippleModifier
        },
      placementModifiers = operations.filter { it is RcOffsetModifier || it is RcZIndexModifier },
      dimensionConstraints =
        operations.filter {
          it is RcWidthInModifier ||
            it is RcHeightInModifier ||
            it is RcDimensionConstraintsModifier
        },
      visibility = operations.singleModifier<RcVisibilityModifier>(container.operation),
      graphicsLayer = operations.singleModifier<RcGraphicsLayerModifier>(container.operation),
      collapsiblePriority =
        operations.singleModifier<RcCollapsiblePriorityModifier>(container.operation),
      alignBy = operations.singleModifier<RcAlignByModifier>(container.operation),
      layoutComputes =
        container.children.filterIsInstance<RcLinkedNode.Container>().mapNotNull { child ->
          (child.operation as? RcLayoutCompute)?.let { RcLayoutComputeBlock(it, child.children) }
        },
      accessibility = operations.filterIsInstance<RcAccessibilitySemantics>(),
      clicks =
        buildList {
          var position = 0
          var scrollsBefore = 0
          for (child in container.children) {
            if (child is RcLinkedNode.Operation) position++
            if (child !is RcLinkedNode.Container) continue
            if (child.operation is RcScrollModifier) scrollsBefore++
            val type =
              when (val operation = child.operation) {
                RcClickModifier -> RcClickActionType.CLICK
                is RcMultiClickModifier ->
                  when (operation.type) {
                    RcMultiClickType.SINGLE -> RcClickActionType.SINGLE
                    RcMultiClickType.LONG -> RcClickActionType.LONG
                    RcMultiClickType.DOUBLE -> RcClickActionType.DOUBLE
                  }
                else -> null
              }
            type?.let {
              add(
                RcClickActionBlock(
                  children = child.children,
                  type = it,
                  position = position,
                  scrollsBefore = scrollsBefore,
                ),
              )
            }
          }
        },
      touchActions =
        container.children.filterIsInstance<RcLinkedNode.Container>().mapNotNull { child ->
          val type =
            when (child.operation) {
              RcTouchDownModifier -> RcTouchActionType.DOWN
              RcTouchUpModifier -> RcTouchActionType.UP
              RcTouchCancelModifier -> RcTouchActionType.CANCEL
              else -> null
            }
          type?.let { RcTouchActionBlock(it, child.children) }
        },
      scroll = scrolls.lastOrNull(),
      scrollPosition = scrollPositions.lastOrNull(),
      marquee = operations.singleModifier<RcMarqueeModifier>(container.operation),
      pressHandlerPosition = pressHandlerPosition,
      scrolls = scrolls,
      scrollPositions = scrollPositions,
    )
  }

  /**
   * CoreDocument assigns the last CanvasOperations container to its enclosing component.
   *
   * A macro call expands to its body's operations directly under the calling component, with no
   * CanvasOperations wrapper — the wire form AndroidX's own player paints from the component's own
   * list. When no wrapper is present those direct operations are the component's canvas content.
   * Containers stay out of the fallback: the draw pass routes only the wrapper kinds it knows and
   * errors on any other, and a layout container is not canvas content.
   */
  private fun canvasOperations(container: RcLinkedNode.Container): List<RcLinkedNode>? {
    val canvas =
      (container.children.filterIsInstance<RcLinkedNode.Container>() +
          container.children
            .filterIsInstance<RcLinkedNode.Container>()
            .filter { it.operation is RcLayoutContent }
            .flatMap { it.children.filterIsInstance<RcLinkedNode.Container>() })
        .lastOrNull { it.operation.opcode == RcOpcodes.CANVAS_OPERATIONS }
    if (canvas != null) return canvas.children
    val direct = container.children.filterIsInstance<RcLinkedNode.Operation>()
    if (direct.isEmpty()) return null
    // AndroidX paints a component's own operations and then its content. The stream has no
    // `DRAW_CONTENT` marker to say where the content goes — that marker is what the wrapper the
    // player builds around `canvasOperations` looks for — so the fallback supplies one at the end.
    return direct + RcLinkedNode.Operation(RcNoArg(RcOpcodes.DRAW_CONTENT))
  }

  private inline fun <reified T : RcOperation> List<RcOperation>.singleModifier(
    component: RcOperation,
  ): T? {
    val matches = filterIsInstance<T>()
    if (matches.size > 1) {
      throw RcLayoutException(
        "${component::class.simpleName} has ${matches.size} ${T::class.simpleName} operations",
      )
    }
    return matches.singleOrNull()
  }

  private fun RcOperation.isLayoutComponent(): Boolean =
    this is RcRootLayout ||
      this is RcLayoutContent ||
      this is RcCanvasLayout ||
      this is RcCanvasContent ||
      this is RcCustomLayout ||
      this is RcBoxLayout ||
      this is RcTextInputLayout ||
      this is RcRowLayout ||
      this is RcColumnLayout ||
      this is RcFlowLayout ||
      this is RcStateLayout ||
      this is RcCollapsibleRowLayout ||
      this is RcCollapsibleColumnLayout ||
      this is RcFitBoxLayout ||
      this is RcImageLayout ||
      this is RcDocLayout ||
      this is RcTextLayout ||
      this is RcCoreText
}
