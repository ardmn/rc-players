package ee.schimke.composeai.rcplayer.edit

import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDrawToBitmap
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcMacroCall
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcMacroForEach
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPropertyBundleLookup
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier

/**
 * This document with every box that only passes its place on to its one child replaced by that
 * child, so that it nests less deeply.
 *
 * Small players limit how deep a document may nest, because each level takes stack while they lay
 * it out and draw it. Documents put together from parts (cards in a stack, a design placed in a
 * card, an icon in its own box) spend much of that depth on boxes that add nothing: two levels
 * each, the box and its content.
 *
 * A box is replaced when its child, in the box's place, has the same size and position:
 * - it is a child of a box, row or column, and holds one box, row, column, canvas, text or image;
 * - it has no modifiers but its width and height, and no animation;
 * - on each axis the box and its child agree: both fill, or the box has no size of its own and its
 *   child does not fill, or the box has a constant weight in its row or column and its child fills
 *   it, in which case the child takes the weight.
 *
 * Plain values written in the box stay where they were. A `ComponentValue` of the box's width or
 * height measures the child instead. A box is left alone when its child has a modifier that could
 * mean something else in the box's place, when a position in it is read, or when anything else in
 * the box could have an effect. A document that uses macros, or draws components into bitmaps by
 * their ids, is returned as it is.
 */
public fun RcDocument.unwrapSingleChildBoxes(): RcDocument {
  if (operations.any { it.canNameAnyComponent() }) return this
  var document = this
  // Each pass takes out at least one box, and boxes directly inside one another take one each.
  while (true) document = document.unwrapOnce() ?: return document
}

/** Whether what this does to a component can't be told from the document as it is. */
private fun RcOperation.canNameAnyComponent(): Boolean =
  when (this) {
    is RcMacroDefine,
    is RcMacroCall,
    is RcMacroForEach -> true
    is RcDrawToBitmap -> mode and RcDrawToBitmap.MODE_COMPONENT_ID != 0
    is RcBitmapData -> encoding == RcBitmapData.ENCODING_COMPONENT_OFFSCREEN_BUFFER
    else -> false
  }

/** One pass: no box is unwrapped together with its own child. Null when there is none to unwrap. */
private fun RcDocument.unwrapOnce(): RcDocument? {
  val tree = operationTree(operations) ?: return null
  val pinned = mutableSetOf<Int>()
  operations.forEach {
    when (it) {
      is RcComponentValue -> if (it.type !in SIZES) pinned += it.componentId
      is RcPropertyBundleLookup -> pinned += it.componentId
      else -> Unit
    }
  }
  val removed = BooleanArray(operations.size)
  val replaced = mutableMapOf<Int, RcOperation>()
  val measuredAs = mutableMapOf<Int, Int>()

  fun visit(node: RcOperationNode, parent: RcOperation?, keep: Boolean) {
    val unwrapping = if (keep) null else unwrapping(node, parent, pinned)
    if (unwrapping != null) {
      unwrapping.removed.forEach { removed[it] = true }
      replaced += unwrapping.replaced
      unwrapping.removedComponents.forEach { measuredAs[it] = unwrapping.childId }
    }
    // A content is looked through: its children are its component's.
    val inside = if (node.operation is RcLayoutContent) parent else node.operation
    val keepInside = unwrapping != null || (keep && node.operation is RcLayoutContent)
    node.children.forEach { visit(it, inside, keepInside) }
  }
  tree.forEach { visit(it, parent = null, keep = false) }
  if (removed.none { it }) return null

  return copy(
    operations =
      operations.mapIndexedNotNull { index, operation ->
        when {
          removed[index] -> null
          operation is RcComponentValue && operation.componentId in measuredAs ->
            operation.copy(componentId = measuredAs.getValue(operation.componentId))
          else -> replaced[index] ?: operation
        }
      },
  )
}

/** What taking out one box changes, by position in the document. */
private class Unwrapping(
  val removed: List<Int>,
  val replaced: Map<Int, RcOperation>,
  val removedComponents: List<Int>,
  val childId: Int,
)

private fun unwrapping(
  node: RcOperationNode,
  parent: RcOperation?,
  pinned: Set<Int>,
): Unwrapping? {
  val box = node.operation as? RcBoxLayout ?: return null
  if (box.animationId != -1) return null
  if (parent !is RcBoxLayout && parent !is RcRowLayout && parent !is RcColumnLayout) return null

  val content = node.children.singleOrNull { it.operation is RcLayoutContent } ?: return null
  val sizes =
    node.children.filter { it.operation is RcWidthModifier || it.operation is RcHeightModifier }
  if (!node.children.all { it === content || it in sizes || it.isValue() }) return null

  val child = content.children.singleOrNull { it.isContainer } ?: return null
  if (!child.operation.canTakeThePlaceOfItsBox()) return null
  if (!content.children.all { it === child || it.isValue() }) return null
  if (!child.children.all { it.isValue() || it.operation.opcode in LEAVES_THE_PLACE }) return null

  val childId = child.operation.declaredComponentId()?.takeIf { it != NO_ID } ?: return null
  val removedComponents =
    listOfNotNull(box.componentId, content.operation.declaredComponentId()).filter { it != NO_ID }
  if (childId in pinned || removedComponents.any { it in pinned }) return null

  val replaced = mutableMapOf<Int, RcOperation>()
  for (axis in Axis.entries) {
    val own = node.children.filter { axis.size(it.operation) != null }
    val inner = child.children.filter { axis.size(it.operation) != null }
    if (own.size > 1 || inner.size > 1) return null
    val ownSize = own.singleOrNull()?.let { axis.size(it.operation) }
    val innerSize = inner.singleOrNull()?.let { axis.size(it.operation) }
    when {
      ownSize == null -> if (innerSize != null && innerSize.type !in OWN_SIZES) return null
      innerSize?.fillsAll() != true -> return null
      ownSize.fillsAll() -> Unit
      ownSize.sharesTheRoom() && axis.isMainOf(parent) ->
        replaced[inner.single().start] = own.single().operation
      else -> return null
    }
  }
  return Unwrapping(
    removed = listOf(node.start, node.end, content.start, content.end) + sizes.map { it.start },
    replaced = replaced,
    removedComponents = removedComponents,
    childId = childId,
  )
}

private class AxisSize(val type: Int, val value: RcFloatWord) {
  /** A weight that is never zero. Without one, what fills its box would wrap its own content. */
  fun sharesTheRoom(): Boolean =
    type == RcDimensionType.WEIGHT && value.value.isFinite() && value.value > 0f

  fun fillsAll(): Boolean = type == RcDimensionType.FILL && value == RcFloatWord.literal(1f)
}

private enum class Axis {
  HORIZONTAL,
  VERTICAL;

  /** The size [operation] gives its component on this axis, when it is the modifier that does. */
  fun size(operation: RcOperation): AxisSize? =
    when (this) {
      HORIZONTAL -> (operation as? RcWidthModifier)?.let { AxisSize(it.type, it.value) }
      VERTICAL -> (operation as? RcHeightModifier)?.let { AxisSize(it.type, it.value) }
    }

  fun isMainOf(parent: RcOperation): Boolean =
    when (this) {
      HORIZONTAL -> parent is RcRowLayout
      VERTICAL -> parent is RcColumnLayout
    }
}

private fun RcOperationNode.isValue(): Boolean = !isContainer && operation.isPlainValue()

/**
 * The components that are laid out the same wherever the same space is given. A state layout or a
 * fit box is not: it can be gone, and sizes itself by what it shows.
 */
private fun RcOperation.canTakeThePlaceOfItsBox(): Boolean =
  this is RcBoxLayout ||
    this is RcRowLayout ||
    this is RcColumnLayout ||
    this is RcCanvasLayout ||
    this is RcTextLayout ||
    this is RcCoreText ||
    this is RcImageLayout

/** What a component without an id says: nothing measures it by that. */
private const val NO_ID = -1

/** The sizes a component has whatever its parent gives it, up to the space there is. */
private val OWN_SIZES = setOf(RcDimensionType.EXACT, RcDimensionType.EXACT_DP, RcDimensionType.WRAP)

private val SIZES = setOf(RcComponentValue.WIDTH, RcComponentValue.HEIGHT)

/**
 * What a child may have and still be laid out in its box's place as it was in the box. Deliberately
 * absent: what a parent reads from its own children (an alignment line, a priority, a visibility, a
 * z-index), since another parent would read it; what can leave the child smaller than a box it
 * fills (a limit to its size, a scroll); and anything this does not know.
 */
private val LEAVES_THE_PLACE =
  setOf(
    RcOpcodes.LAYOUT_CONTENT,
    RcOpcodes.LAYOUT_CANVAS_CONTENT,
    RcOpcodes.CANVAS_OPERATIONS,
    RcOpcodes.ACCESSIBILITY_SEMANTICS,
    RcOpcodes.ANIMATION_SPEC,
    RcOpcodes.MODIFIER_BACKGROUND,
    RcOpcodes.MODIFIER_BORDER,
    RcOpcodes.MODIFIER_CLICK,
    RcOpcodes.MODIFIER_CLIP_RECT,
    RcOpcodes.MODIFIER_DRAW_CONTENT,
    RcOpcodes.MODIFIER_GRAPHICS_LAYER,
    RcOpcodes.MODIFIER_HEIGHT,
    RcOpcodes.MODIFIER_MULTI_CLICK,
    RcOpcodes.MODIFIER_PADDING,
    RcOpcodes.MODIFIER_RIPPLE,
    RcOpcodes.MODIFIER_ROUNDED_CLIP_RECT,
    RcOpcodes.MODIFIER_TOUCH_CANCEL,
    RcOpcodes.MODIFIER_TOUCH_DOWN,
    RcOpcodes.MODIFIER_TOUCH_UP,
    RcOpcodes.MODIFIER_WIDTH,
  )
