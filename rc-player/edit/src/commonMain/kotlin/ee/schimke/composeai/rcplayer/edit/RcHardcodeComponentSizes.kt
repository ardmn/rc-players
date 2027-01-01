package ee.schimke.composeai.rcplayer.edit

import ee.schimke.composeai.rcplayer.protocol.RcAccessibilitySemantics
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBorderModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasContent
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIdMap
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcMacroCall
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcMacroForEach
import ee.schimke.composeai.rcplayer.protocol.RcMultiClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcStateLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextAttribute
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextMeasure
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.protocol.RcZIndexModifier

/**
 * This document as it plays at one size, [widthPx] × [heightPx] for its root: every
 * `ComponentValue` that reads the width or height of a component whose size that root fixes becomes
 * a constant.
 *
 * A size breakpoint (`RcSizeBreakpoint`), a canvas drawn to its own size, a radius that is half a
 * height: each reads its component's measured size, which no other edit can know. A host that knows
 * the size it will play the document at — a watch's widget container, a launcher cell — calls this,
 * then [collapseConstantStateLayouts] and [optimize], and only the branch and values for that size
 * are left.
 *
 * **Conservative by construction**, like the state-layout collapse: a component's size is resolved
 * only when its layout leaves no doubt, from its parent's content size, and left as it is
 * otherwise.
 * - **Size modifiers:** an axis is known from a fill (`fillMaxWidth`, its fraction) of a known
 *   parent. An exact size, which the player clamps to its parent's constraints, wrap, weight,
 *   `widthIn` or any second size modifier for the axis leaves it unknown.
 * - **State layouts** are as big as their active branch, whatever their own size and padding
 *   modifiers say: one is known on an axis only when all its branches fill it. Only its selected
 *   branch is laid out (the others measure 0 × 0), so a branch is offered the space only once the
 *   index is constant; the edit runs in passes, so a breakpoint's index made constant by one pass
 *   resolves its branch in the next.
 * - **Visibility:** a component that is or may become GONE measures 0 × 0, so one with a visibility
 *   modifier is resolved only while that is a constant that keeps its size (visible or invisible);
 *   its children are left otherwise.
 * - **Wrapping:** an axis with no size modifier wraps its content, so it is known only for a box,
 *   state layout or canvas whose children all fill it entirely: it takes the space it is offered.
 * - **Padding** with constant values after the size modifier shrinks the content its children
 *   share. Padding before it (an outer margin), or on a wrapping axis, leaves that axis unknown.
 * - **Other modifiers** may only be ones that don't change a size: background, border, clip,
 *   offset, z-index, graphics layer, click, accessibility semantics, animation spec, draw content
 *   and plain values. Any other modifier leaves the whole component unknown.
 * - **Children:** a box's, state layout's and canvas's children each get its content size. A row's
 *   or column's children get the cross axis. The main axis goes to a single child, or to the only
 *   one without a weight when nothing is spaced: the weighted ones share what it leaves, so their
 *   own stays unknown. Any other layout leaves its children unknown.
 *
 * Right only at that size. A document using macros is returned unchanged, since an expanded macro
 * can write any id.
 */
public fun RcDocument.hardcodeComponentSizes(widthPx: Float, heightPx: Float): RcDocument =
  hardcodeSizes(widthPx, heightPx, keepDrawn = false)

/**
 * [hardcodeComponentSizes], but only for the sizes that decide the layout: one that nothing but
 * drawing reads stays a `ComponentValue`, which the player measures wherever it plays the document.
 *
 * For a host that may draw the document at a size other than the one it reports: Wear OS 7's widget
 * page draws a container over the size it reports and its padding again. A background or an outline
 * drawn to its canvas's own size still reaches the edges there, while the size breakpoint is
 * decided once, here: a player may draw a state layout, or a branch picked from a size that is zero
 * until it is measured, blank.
 *
 * Drawing is a canvas's draw, clip, transform and paint operations, and the float expressions and
 * paths made for them. A size read by anything else (a modifier, a state layout's index, a
 * visibility, a text, an integer or animated expression, a condition, a matrix, or the paint of a
 * document that measures text) is fixed as [hardcodeComponentSizes] fixes it.
 */
public fun RcDocument.hardcodeLayoutSizes(widthPx: Float, heightPx: Float): RcDocument =
  hardcodeSizes(widthPx, heightPx, keepDrawn = true)

private fun RcDocument.hardcodeSizes(
  widthPx: Float,
  heightPx: Float,
  keepDrawn: Boolean,
): RcDocument {
  if (operations.none { it is RcComponentValue }) return this
  if (operations.any { it is RcMacroDefine || it is RcMacroCall || it is RcMacroForEach }) {
    return this
  }
  // In passes: a size made constant can make a state layout's index constant (a breakpoint's
  // comparison), and only then is its selected branch's size known.
  val measured = if (keepDrawn) onlyDrawnSizes() else emptySet()
  var document = this
  repeat(MAX_PASSES) {
    document = document.componentSizesPass(widthPx, heightPx, measured) ?: return document
  }
  return document
}

/** Nested breakpoints resolve one level per pass; more than this many levels stay measured. */
private const val MAX_PASSES = 8

/**
 * One pass of [hardcodeSizes]: the document with the sizes it can now fix, or null. The values in
 * [measured] are left as they are.
 */
private fun RcDocument.componentSizesPass(
  widthPx: Float,
  heightPx: Float,
  measured: Set<Int>,
): RcDocument? {
  val tree = operationTree(operations) ?: return null
  val values = RcValueAnalysis(operations)
  val sizes = mutableMapOf<Int, Pair<Float?, Float?>>()

  fun constant(word: RcFloatWord, at: Int): Float? {
    val resolved = if (word.isNaNEncoded) values.float(word.referencedId!!, at) else word
    return resolved?.takeUnless { it.isNaNEncoded }?.value?.takeIf { it.isFinite() }
  }

  fun visit(node: RcOperationNode, availableWidth: Float?, availableHeight: Float?) {
    val layout = node.operation
    if (layout is RcRootLayout) {
      sizes[layout.componentId] = widthPx to heightPx
      layoutChildren(node).forEach { visit(it, widthPx, heightPx) }
      return
    }
    val id = layout.declaredComponentId() ?: return
    val children = layoutChildren(node)
    if (!contentKeepsItsSize(node, values)) {
      // Its content may be GONE (the player then lays every child out as gone, 0 × 0).
      children.forEach { visit(it, null, null) }
      return
    }
    if (!keepsItsSize(node, values)) {
      children.forEach { visit(it, null, null) }
      return
    }
    if (layout is RcStateLayout && !onlyDimensionsAside(node)) {
      // The player still applies its other modifiers (a `widthIn`, say): not modelled.
      children.forEach { visit(it, null, null) }
      return
    }
    if (layout is RcStateLayout) {
      // As big as its active branch, its own size and padding modifiers aside (as the player lays
      // it out): known on an axis its branches all fill. Only the selected branch is laid out; the
      // others publish 0 × 0, so a branch is offered the space only once the index is constant.
      fun all(width: Boolean) =
        children.isNotEmpty() && children.all { fills(it, width, ::constant) }
      sizes[id] = availableWidth?.takeIf { all(true) } to availableHeight?.takeIf { all(false) }
      val selected = values.integer(layout.indexId, node.start)
      children.forEachIndexed { index, branch ->
        if (index == selected) visit(branch, availableWidth, availableHeight)
        else visit(branch, null, null)
      }
      return
    }
    val stacks = layout is RcBoxLayout || layout is RcTextInputLayout || layout is RcCanvasLayout
    val measured =
      measure(
        node,
        availableWidth,
        availableHeight,
        // A wrapping box takes what it is offered on an axis every child fills.
        wrapsWidth =
          stacks && children.isNotEmpty() && children.all { fills(it, width = true, ::constant) },
        wrapsHeight =
          stacks && children.isNotEmpty() && children.all { fills(it, width = false, ::constant) },
        constant = ::constant,
      )
    if (measured == null) {
      children.forEach { visit(it, null, null) }
      return
    }
    sizes[id] = measured.width to measured.height
    when (layout) {
      is RcBoxLayout,
      is RcTextInputLayout,
      is RcCanvasLayout ->
        children.forEach { visit(it, measured.contentWidth, measured.contentHeight) }
      is RcColumnLayout -> {
        val whole = offeredWholeMainAxis(children, layout.spacedBy, width = false, ::constant)
        children.forEach {
          visit(it, measured.contentWidth, measured.contentHeight.takeIf { _ -> it === whole })
        }
      }
      is RcRowLayout -> {
        val whole = offeredWholeMainAxis(children, layout.spacedBy, width = true, ::constant)
        children.forEach {
          visit(it, measured.contentWidth.takeIf { _ -> it === whole }, measured.contentHeight)
        }
      }
      else -> children.forEach { visit(it, null, null) }
    }
  }
  tree.forEach { visit(it, null, null) }

  var changed = false
  val rewritten = operations.map { operation ->
    if (operation !is RcComponentValue || operation.valueId in measured) return@map operation
    val (width, height) = sizes[operation.componentId] ?: return@map operation
    val value =
      when (operation.type) {
        RcComponentValue.WIDTH -> width
        RcComponentValue.HEIGHT -> height
        else -> null
      } ?: return@map operation
    changed = true
    RcFloatConstant(operation.valueId, RcFloatWord.literal(value))
  }
  return if (changed) copy(operations = rewritten) else null
}

/** The ids of the component sizes that only drawing reads, itself or through what it computes. */
private fun RcDocument.onlyDrawnSizes(): Set<Int> {
  val readers = mutableMapOf<Int, MutableList<RcOperation>>()
  for (operation in operations) {
    // One that can't be encoded could read anything.
    val read = operation.readValues() ?: return emptySet()
    read.forEach { readers.getOrPut(it) { mutableListOf() } += operation }
  }
  // A text is measured in the paint in force, which no id says: its size may then lay out.
  val measuresText = operations.any { it is RcTextMeasure || it is RcTextAttribute }
  fun draws(reader: RcOperation) =
    reader.isDrawing() && !(measuresText && reader.opcode == RcOpcodes.PAINT_VALUES)
  fun onlyDrawn(size: Int): Boolean {
    if (size !in readers) return false // Nothing reads it: fixed, it can be dropped.
    val seen = mutableSetOf(size)
    val pending = ArrayDeque(seen)
    while (pending.isNotEmpty()) {
      for (reader in readers[pending.removeFirst()].orEmpty()) {
        if (!draws(reader)) return false
        reader.definedIds().orEmpty().forEach { if (seen.add(it)) pending += it }
      }
    }
    return true
  }
  return operations
    .filterIsInstance<RcComponentValue>()
    .map { it.valueId }
    .distinct()
    .filterTo(mutableSetOf(), ::onlyDrawn)
}

/**
 * The floats this operation reads, as far as a layout can depend on them. A float is read by a word
 * that names it, except by the operations here, which name theirs by the id alone. An integer
 * expression or lookup does so among other numbers, so all that it mentions counts.
 */
private fun RcOperation.readValues(): Set<Int>? =
  when (this) {
    is RcStateLayout -> setOf(indexId)
    is RcVisibilityModifier -> setOf(visibilityId)
    // What a lookup finds in one of these is the value itself.
    is RcIdMap -> entries.mapTo(mutableSetOf()) { it.id }
    is RcIdList -> ids.toSet()
    // The host reads these.
    is RcNamedVariable -> setOf(id)
    is RcHostNamedAction -> setOf(value.valueId)
    is RcValueFloatExpressionChangeAction -> setOf(expressionId)
    else ->
      if (opcode in READS_BY_ID_OPCODES) mentionedValues()?.minus(definedIds().orEmpty().toSet())
      else namedFloats()
  }

private val READS_BY_ID_OPCODES: Set<Int> =
  setOf(
    RcOpcodes.INTEGER_EXPRESSION,
    RcOpcodes.ID_LOOKUP,
    RcOpcodes.TEXT_LOOKUP,
    RcOpcodes.TEXT_LOOKUP_INT,
    RcOpcodes.DATA_MAP_LOOKUP,
    RcOpcodes.VALUE_INTEGER_EXPRESSION_CHANGE_ACTION,
  )

/** Whether this operation only draws, or only computes a value for what reads it. */
private fun RcOperation.isDrawing(): Boolean =
  if (this is RcFloatExpression) animation == null else opcode in DRAWING_OPCODES

// Not a matrix: matrix math reads one by its plain id, and what it computes may lay out.
private val DRAWING_OPCODES: Set<Int> =
  setOf(
    RcOpcodes.PAINT_VALUES,
    RcOpcodes.CLIP_PATH,
    RcOpcodes.CLIP_RECT,
    RcOpcodes.MATRIX_ROTATE,
    RcOpcodes.MATRIX_SCALE,
    RcOpcodes.MATRIX_SKEW,
    RcOpcodes.MATRIX_TRANSLATE,
    RcOpcodes.DRAW_ARC,
    RcOpcodes.DRAW_BITMAP,
    RcOpcodes.DRAW_BITMAP_FONT_TEXT_RUN,
    RcOpcodes.DRAW_BITMAP_FONT_TEXT_RUN_ON_PATH,
    RcOpcodes.DRAW_BITMAP_INT,
    RcOpcodes.DRAW_BITMAP_SCALED,
    RcOpcodes.DRAW_BITMAP_TEXT_ANCHORED,
    RcOpcodes.DRAW_CIRCLE,
    RcOpcodes.DRAW_LINE,
    RcOpcodes.DRAW_OVAL,
    RcOpcodes.DRAW_PATH,
    RcOpcodes.DRAW_RECT,
    RcOpcodes.DRAW_ROUND_RECT,
    RcOpcodes.DRAW_SECTOR,
    RcOpcodes.DRAW_TEXT_ANCHOR,
    RcOpcodes.DRAW_TEXT_ON_CIRCLE,
    RcOpcodes.DRAW_TEXT_ON_PATH,
    RcOpcodes.DRAW_TEXT_RUN,
    RcOpcodes.DRAW_TWEEN_PATH,
    RcOpcodes.DATA_FLOAT,
    RcOpcodes.DATA_PATH,
    RcOpcodes.PATH_CREATE,
    RcOpcodes.PATH_ADD,
    RcOpcodes.PATH_COMBINE,
  )

private class Measured(
  val width: Float?,
  val height: Float?,
  val contentWidth: Float?,
  val contentHeight: Float?,
)

/**
 * [node]'s size from its modifiers, given its parent's content size, and its own content size; null
 * when a modifier it doesn't know may change its size.
 */
private fun measure(
  node: RcOperationNode,
  availableWidth: Float?,
  availableHeight: Float?,
  wrapsWidth: Boolean,
  wrapsHeight: Boolean,
  constant: (RcFloatWord, Int) -> Float?,
): Measured? {
  var width: Float? = null
  var height: Float? = null
  var widthKnown = true
  var heightKnown = true
  var widthSized = false
  var heightSized = false
  var paddingWidth = 0f
  var paddingHeight = 0f
  for (child in node.children) {
    val operation = child.operation
    if (operation is RcLayoutContent || operation is RcCanvasContent) break
    when (operation) {
      is RcWidthModifier -> {
        if (widthSized) widthKnown = false
        widthSized = true
        width = dimension(operation.type, constant(operation.value, child.start), availableWidth)
      }
      is RcHeightModifier -> {
        if (heightSized) heightKnown = false
        heightSized = true
        height = dimension(operation.type, constant(operation.value, child.start), availableHeight)
      }
      is RcPaddingModifier -> {
        val left = constant(operation.left, child.start)
        val top = constant(operation.top, child.start)
        val right = constant(operation.right, child.start)
        val bottom = constant(operation.bottom, child.start)
        if (!widthSized || left == null || right == null) widthKnown = false
        else paddingWidth += left + right
        if (!heightSized || top == null || bottom == null) heightKnown = false
        else paddingHeight += top + bottom
      }
      // Read before measuring ([keepsItsSize]): only a size-keeping constant gets here.
      is RcVisibilityModifier -> Unit
      else -> if (!operation.keepsSize()) return null
    }
  }
  // A wrapping axis (no size modifier) is the space offered when its children all fill it, and
  // padding on it would make that the padding's sum instead: unknown then.
  if (!widthSized && wrapsWidth && paddingWidth == 0f && widthKnown) width = availableWidth
  if (!heightSized && wrapsHeight && paddingHeight == 0f && heightKnown) height = availableHeight
  val w = width?.takeIf { widthKnown }
  val h = height?.takeIf { heightKnown }
  return Measured(w, h, w?.minus(paddingWidth), h?.minus(paddingHeight))
}

/**
 * Whether [node] fills its parent's content on one axis entirely: its only size modifier for the
 * axis is a full fill, with no padding before it and no modifier that may change its size; or it
 * has none (it wraps), no padding, and is a box, state layout or canvas whose children all fill it.
 */
private fun fills(
  node: RcOperationNode,
  width: Boolean,
  constant: (RcFloatWord, Int) -> Float?,
): Boolean {
  if (node.operation is RcStateLayout) {
    // Its own size and padding modifiers aside: it is its active branch's size. One that may be
    // GONE measures 0 × 0, so it can't be counted on to fill.
    if (!onlyDimensionsAside(node)) return false
    if (node.modifiers().any { it is RcVisibilityModifier } || contentHasVisibility(node))
      return false
    val branches = layoutChildren(node)
    return branches.isNotEmpty() && branches.all { fills(it, width, constant) }
  }
  var sized = false
  var fill = false
  var padded = false
  for (child in node.children) {
    val operation = child.operation
    if (operation is RcLayoutContent || operation is RcCanvasContent) break
    when {
      width && operation is RcWidthModifier || !width && operation is RcHeightModifier -> {
        if (sized) return false
        sized = true
        val (type, value) =
          if (operation is RcWidthModifier) operation.type to operation.value
          else (operation as RcHeightModifier).type to operation.value
        fill = !padded && type == RcDimensionType.FILL && constant(value, child.start) == 1f
      }
      operation is RcPaddingModifier -> padded = true
      operation is RcWidthModifier || operation is RcHeightModifier -> Unit
      // A child that may be GONE measures 0 × 0, so it can't be counted on to fill.
      operation is RcVisibilityModifier -> return false
      !operation.keepsSize() -> return false
    }
  }
  if (sized) return fill
  val layout = node.operation
  if (
    padded ||
      !(layout is RcBoxLayout ||
        layout is RcTextInputLayout ||
        layout is RcStateLayout ||
        layout is RcCanvasLayout)
  )
    return false
  // Wrapping, it is its children's size: none if its content may be GONE.
  if (contentHasVisibility(node)) return false
  val children = layoutChildren(node)
  return children.isNotEmpty() && children.all { fills(it, width, constant) }
}

/**
 * The child of a row ([width]) or column that is offered all of its main axis: its only one, or the
 * only one without a weight, which the player measures before it shares out the rest. Null when
 * there is none, or when the spacing may take some of it.
 */
private fun offeredWholeMainAxis(
  children: List<RcOperationNode>,
  spacedBy: RcFloatWord,
  width: Boolean,
  constant: (RcFloatWord, Int) -> Float?,
): RcOperationNode? {
  children.singleOrNull()?.let {
    return it
  }
  val unweighted = children.singleOrNull { !it.isWeighted(width) } ?: return null
  return unweighted.takeIf { constant(spacedBy, it.start) == 0f }
}

/** Whether the size modifier of a row's child ([width]) or a column's is one weight. */
private fun RcOperationNode.isWeighted(width: Boolean): Boolean {
  val types =
    modifiers().mapNotNull {
      when {
        width && it is RcWidthModifier -> it.type
        !width && it is RcHeightModifier -> it.type
        else -> null
      }
    }
  return types.singleOrNull() == RcDimensionType.WEIGHT
}

/** A size from a size modifier of [type] with [value], in a parent offering [available]. */
private fun dimension(type: Int, value: Float?, available: Float?): Float? =
  when (type) {
    RcDimensionType.FILL -> if (value == null || available == null) null else available * value
    // An exact size is clamped to the parent's constraints, which this doesn't model: left
    // measured.
    else -> null
  }

/** [node]'s modifiers: its operations before its content. */
private fun RcOperationNode.modifiers(): List<RcOperation> =
  children.map { it.operation }.takeWhile { it !is RcLayoutContent && it !is RcCanvasContent }

/**
 * Whether a state layout's modifiers are, apart from the size and padding ones the player drops for
 * it, only ones that keep a size: it still applies any other (a `widthIn`, a constraint).
 */
private fun onlyDimensionsAside(node: RcOperationNode): Boolean {
  for (child in node.children) {
    val operation = child.operation
    if (operation is RcLayoutContent || operation is RcCanvasContent) break
    val allowed =
      operation is RcWidthModifier ||
        operation is RcHeightModifier ||
        operation is RcPaddingModifier ||
        operation is RcVisibilityModifier ||
        operation.keepsSize()
    if (!allowed) return false
  }
  return true
}

/**
 * Whether [node]'s visibility can't take its size away: it has no visibility modifier, or each one
 * reads a constant the player shows as visible or invisible, never GONE (which measures 0 × 0).
 */
private fun keepsItsSize(node: RcOperationNode, values: RcValueAnalysis): Boolean {
  for (child in node.children) {
    val operation = child.operation
    if (operation is RcLayoutContent || operation is RcCanvasContent) break
    if (operation is RcVisibilityModifier) {
      val value = values.integer(operation.visibilityId, child.start) ?: return false
      if (visibility(value) == GONE) return false
    }
  }
  return true
}

/**
 * Whether [node]'s content wrapper (its `LayoutComponentContent`) can't be GONE: a visibility
 * modifier on it, as the player reads it for a state layout, must be a constant that keeps a size.
 */
private fun contentKeepsItsSize(node: RcOperationNode, values: RcValueAnalysis): Boolean {
  val content =
    node.children.firstOrNull {
      it.isContainer && (it.operation is RcLayoutContent || it.operation is RcCanvasContent)
    } ?: return true
  return keepsItsSize(content, values)
}

/**
 * Whether [node]'s content wrapper declares any visibility (unknown to [fills], which can't read
 * values).
 */
private fun contentHasVisibility(node: RcOperationNode): Boolean {
  val content =
    node.children.firstOrNull {
      it.isContainer && (it.operation is RcLayoutContent || it.operation is RcCanvasContent)
    } ?: return false
  return content.children.any { it.operation is RcVisibilityModifier }
}

private const val GONE = 0

/**
 * AndroidX's visibility from its integer, as the player reads it: 1 visible, 2 invisible, 0 gone.
 */
private fun visibility(value: Int): Int =
  when {
    value and 32 == 32 -> 1
    value and 16 == 16 -> 0
    value and 64 == 64 -> 2
    value == 1 -> 1
    value == 2 -> 2
    else -> 0
  }

/** Whether this modifier (or value) leaves its component's size as the size modifiers make it. */
private fun RcOperation.keepsSize(): Boolean =
  this is RcBackgroundModifier ||
    this is RcBorderModifier ||
    this is RcRoundedClipRectModifier ||
    this === RcClipRectModifier ||
    this is RcOffsetModifier ||
    this is RcZIndexModifier ||
    this is RcGraphicsLayerModifier ||
    this === RcClickModifier ||
    this is RcMultiClickModifier ||
    this is RcAnimationSpec ||
    this is RcAccessibilitySemantics ||
    this is RcComponentValue ||
    opcode == RcOpcodes.MODIFIER_DRAW_CONTENT ||
    isPlainValue()

/**
 * A layout node's child components: those inside its `LayoutComponentContent` (or a canvas's
 * content), or directly inside it, as the player lays them out.
 */
private fun layoutChildren(node: RcOperationNode): List<RcOperationNode> {
  val content =
    node.children.firstOrNull {
      it.isContainer && (it.operation is RcLayoutContent || it.operation is RcCanvasContent)
    } ?: node
  return content.children.filter {
    it.isContainer &&
      it.operation.isLayoutComponent() &&
      it.operation !is RcLayoutContent &&
      it.operation !is RcCanvasContent
  }
}
