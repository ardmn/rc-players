package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier

/** An operation with what the container it opens holds. */
private class BlockNode(
  val operation: RcOperation,
  val children: List<BlockNode>,
  val opens: Boolean,
)

/**
 * This document with what a component draws around its content (`drawWithContent`, and so a
 * background with a brush or a painter) drawn by a canvas instead: one behind the component for
 * what is drawn before the content, one in front for what is drawn after it, in a box around them.
 *
 * Android 16's player never tells such a component's drawing how large the component is, so a
 * background is not drawn, or an expression over its size fails and the widget shows an error sign,
 * and it can also draw the component inside itself until the stack is full.
 *
 * The box takes the component's place: its size where it has one, and otherwise the size of the
 * component in it. The canvases take no room, and draw over the box by its size. A component that
 * draws its content more than once, or only on a condition, or in a clip or a transform, is left as
 * it is.
 */
internal fun RcDocument.drawingInCanvases(): RcDocument {
  if (operations.none { it.opcode == RcOpcodes.CANVAS_OPERATIONS }) return this
  val nodes = tree(operations) ?: return this
  var next =
    (operations.mapNotNull(::componentId) +
        operations.filterIsInstance<RcComponentValue>().map { it.componentId })
      .minOrNull()
      .let { minOf(it ?: 0, -1) }
  fun fresh(): Int = --next
  // The box to read a component's size from, by the component's id and by its content's.
  val boxes = HashMap<Int, Int>()

  fun canvas(drawing: List<BlockNode>): BlockNode =
    container(
      RcCanvasLayout(fresh(), -1),
      listOf(container(RcLayoutContent(fresh()), drawing)),
    )

  fun rewrite(node: BlockNode): BlockNode {
    val id = componentId(node.operation)
    val children = node.children.map(::rewrite)
    val content = children.singleOrNull { it.operation is RcLayoutContent }
    val block =
      content?.children?.singleOrNull { it.operation.opcode == RcOpcodes.CANVAS_OPERATIONS }
    val at = block?.children?.indexOfFirst { it.operation.opcode == RcOpcodes.DRAW_CONTENT } ?: -1
    if (id == null || content == null || block == null || at < 0 || block.countDrawContent() != 1) {
      return BlockNode(node.operation, children, node.opens)
    }
    val behind = block.children.take(at)
    val after = block.children.drop(at + 1)
    if (!isSplit(behind, after)) return BlockNode(node.operation, children, node.opens)
    // What is drawn in front has the paint that was set behind.
    val paint = behind.filter { it.operation.opcode == RcOpcodes.PAINT_VALUES }
    val inFront = if (after.isEmpty()) after else paint + after
    val modifiers = children.filter {
      it !== content && it.operation.opcode != RcOpcodes.MODIFIER_DRAW_CONTENT
    }
    val widths = modifiers.filter { it.operation.opcode in WIDTHS }
    val heights = modifiers.filter { it.operation.opcode in HEIGHTS }
    val sizedWidth =
      widths.lastOrNull { it.operation is RcWidthModifier }.sizes { (it as RcWidthModifier).type }
    val sizedHeight =
      heights
        .lastOrNull { it.operation is RcHeightModifier }
        .sizes { (it as RcHeightModifier).type }
    val outside = modifiers.filter {
      it.operation.opcode in PLACING ||
        (sizedWidth && it in widths) ||
        (sizedHeight && it in heights)
    }
    val inside = buildList {
      // Android 16 lets a child fill more than a box with an exact size, so that size is repeated.
      if (sizedWidth) {
        if (widths.any { it.isExact() }) addAll(widths)
        else add(leaf(RcWidthModifier(RcDimensionType.FILL, ONE)))
      }
      if (sizedHeight) {
        if (heights.any { it.isExact() }) addAll(heights)
        else add(leaf(RcHeightModifier(RcDimensionType.FILL, ONE)))
      }
      addAll(modifiers - outside.toSet())
      add(container(content.operation, content.children - block))
    }
    val box = fresh()
    boxes[id] = box
    componentId(content.operation)?.let { boxes[it] = box }
    return container(
      RcBoxLayout(box, -1, START, TOP),
      outside +
        container(
          RcLayoutContent(fresh()),
          buildList {
            if (behind.isNotEmpty()) add(canvas(behind))
            add(BlockNode(node.operation, inside, true))
            if (inFront.isNotEmpty()) add(canvas(inFront))
          },
        ),
    )
  }

  val rewritten = nodes.map(::rewrite)
  if (boxes.isEmpty()) return this
  return copy(
    operations =
      buildList { rewritten.forEach { it.writeTo(this) } }
        .map { operation ->
          val box = (operation as? RcComponentValue)?.let { boxes[it.componentId] }
          if (box == null) operation else (operation as RcComponentValue).copy(componentId = box)
        },
  )
}

private fun leaf(operation: RcOperation) = BlockNode(operation, emptyList(), opens = false)

private fun container(operation: RcOperation, children: List<BlockNode>) =
  BlockNode(operation, children, opens = true)

/**
 * Whether what is drawn [before] a component's content and what is drawn [after] it can each have a
 * canvas: no clip or transform reaches from the one to the content or the other.
 */
private fun isSplit(before: List<BlockNode>, after: List<BlockNode>): Boolean {
  var saves = 0
  for (opcode in before.flatMap { it.opcodes() }) {
    when (opcode) {
      RcOpcodes.MATRIX_SAVE -> saves++
      RcOpcodes.MATRIX_RESTORE -> if (--saves < 0) return false
      in PLACING_DRAWING -> if (saves == 0) return false
    }
  }
  if (saves != 0) return false
  for (opcode in after.flatMap { it.opcodes() }) {
    if (opcode == RcOpcodes.MATRIX_SAVE) saves++
    if (opcode == RcOpcodes.MATRIX_RESTORE && --saves < 0) return false
  }
  // Paint set in a loop or on a condition would have to be set again in front.
  return after.isEmpty() || before.none { it.opens && RcOpcodes.PAINT_VALUES in it.opcodes() }
}

private fun BlockNode.opcodes(): List<Int> =
  listOf(operation.opcode) + children.flatMap { it.opcodes() }

private fun BlockNode.countDrawContent(): Int = children.sumOf {
  (if (it.operation.opcode == RcOpcodes.DRAW_CONTENT) 1 else 0) + it.countDrawContent()
}

private fun BlockNode.writeTo(operations: MutableList<RcOperation>) {
  operations += operation
  children.forEach { it.writeTo(operations) }
  if (opens) operations += RcNoArg(RcOpcodes.CONTAINER_END)
}

/** The operations as a tree, or null when their containers do not close. */
private fun tree(operations: List<RcOperation>): List<BlockNode>? {
  val open = ArrayDeque<Pair<RcOperation, MutableList<BlockNode>>>()
  var level = mutableListOf<BlockNode>()
  for (operation in operations) {
    when (operation.opcode) {
      in RcOpcodes.CONTAINER_STARTS -> {
        open.addLast(operation to level)
        level = mutableListOf()
      }
      RcOpcodes.CONTAINER_END -> {
        val (container, around) = open.removeLastOrNull() ?: return null
        around += container(container, level)
        level = around
      }
      else -> level += leaf(operation)
    }
  }
  return level.takeIf { open.isEmpty() }
}

/** Whether a width or height modifier gives a size that is not the content's. */
private fun BlockNode?.sizes(type: (RcOperation) -> Int): Boolean =
  this != null && type(operation) in SIZED

private const val START = 1

private const val TOP = 4

private fun BlockNode.isExact(): Boolean =
  when (val size = operation) {
    is RcWidthModifier ->
      size.type == RcDimensionType.EXACT || size.type == RcDimensionType.EXACT_DP
    is RcHeightModifier ->
      size.type == RcDimensionType.EXACT || size.type == RcDimensionType.EXACT_DP
    else -> false
  }

/** The sizes that do not follow the content. */
private val SIZED =
  setOf(
    RcDimensionType.EXACT,
    RcDimensionType.FILL,
    RcDimensionType.WEIGHT,
    RcDimensionType.EXACT_DP,
    RcDimensionType.FILL_PARENT_MAX_WIDTH,
    RcDimensionType.FILL_PARENT_MAX_HEIGHT,
  )

private val ONE = RcFloatWord.literal(1f)

private val WIDTHS = setOf(RcOpcodes.MODIFIER_WIDTH, RcOpcodes.MODIFIER_WIDTH_IN)

private val HEIGHTS = setOf(RcOpcodes.MODIFIER_HEIGHT, RcOpcodes.MODIFIER_HEIGHT_IN)

/** What changes where all that is drawn after it lands, until a restore. */
private val PLACING_DRAWING =
  setOf(
    RcOpcodes.CLIP_RECT,
    RcOpcodes.CLIP_PATH,
    RcOpcodes.MATRIX_SCALE,
    RcOpcodes.MATRIX_TRANSLATE,
    RcOpcodes.MATRIX_SKEW,
    RcOpcodes.MATRIX_ROTATE,
    RcOpcodes.MATRIX_FROM_PATH,
  )

/** What places or shows a component as a whole, its drawing included. */
private val PLACING =
  setOf(
    RcOpcodes.MODIFIER_OFFSET,
    RcOpcodes.MODIFIER_ZINDEX,
    RcOpcodes.MODIFIER_VISIBILITY,
    RcOpcodes.MODIFIER_GRAPHICS_LAYER,
    RcOpcodes.MODIFIER_COLLAPSIBLE_PRIORITY,
  )
