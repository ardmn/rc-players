package ee.schimke.composeai.rcplayer.edit

import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasContent
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcFontData
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightInModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcWidthInModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcFloatExpressionEvaluator

// What Android 16's platform player decodes but plays another way than the players after it,
// written so that it plays the same there. Read from its own code (`com.android.internal.widget
// .remotecompose`) and checked by playing documents in it; see docs/design/VERSION_QUIRKS.md.

/**
 * This document with each click that holds other clicks moved onto the parts of its component that
 * have none, so that a tap runs one click: the innermost under the finger, as nested Compose
 * `clickable`s and this project's player have it.
 *
 * Android 16's player runs **every** click under the finger, outermost first, so a card that opens
 * an app and holds a button both opens the app and presses the button. A click is moved down the
 * component tree: a child that is clickable itself is left alone, one that holds a clickable part
 * is entered, and any other child takes the whole click.
 *
 * A box's children lie over each other, so one of them under a clickable one takes no click: the
 * finger on the clickable one is on it as well. That is a child that fills the box, such as a
 * picture with controls over it, and one whose literal size and padding put it there, such as an
 * icon under a larger touch target. A child that is padded into its place gives the click to what
 * it lays out, since its padding is over the others too.
 *
 * **What it changes:** the space no child covers — the component's own padding, and the gaps
 * between its children — no longer answers the outer click, and neither does what lies under a
 * clickable part. Where parts of a box overlap that can't be placed from literals, both clicks
 * still run. A document that means both clicks to run loses the outer one inside the inner. Several
 * clicks on one component are left as they are, and so is a click with no component below it to
 * move to.
 */
public fun RcDocument.innermostClicks(): RcDocument {
  if (operations.count { it is RcClickModifier } < 2) return this
  val tree = operationTree(operations) ?: return this
  val removed = mutableSetOf<Int>()
  // The clicks to add to a component, by the index of the operation that opens it, innermost last.
  val added = mutableMapOf<Int, MutableList<List<RcOperation>>>()

  fun visit(node: RcOperationNode, inherited: List<List<RcOperation>>) {
    if (!node.operation.isLayoutComponent()) {
      node.children.forEach { visit(it, emptyList()) }
      return
    }
    val clicks = node.children.filter { it.operation is RcClickModifier }
    val parts = node.layoutChildren()
    // An outer click stops at a component with one of its own.
    var passed = if (clicks.isEmpty()) inherited else emptyList()
    if (passed.isNotEmpty() && parts.none { it.holdsClick() }) {
      added.getOrPut(node.start) { mutableListOf() } += passed
      passed = emptyList()
    }
    val click = clicks.singleOrNull()
    if (click != null && parts.any { it.holdsClick() }) {
      removed += click.start..click.end
      passed = listOf(operations.subList(click.start, click.end + 1))
    }
    // A box's children lie over each other, so one that fills it is under the finger wherever a
    // clickable one is.
    val stacked = node.operation is RcBoxLayout && parts.any { it.holdsClick() }
    val (clickable, others) = parts.partition { it.holdsClick() || !stacked }
    clickable.forEach { visit(it, passed) }
    if (others.isEmpty()) return
    val targets =
      clickable.flatMap { it.placed(node) }.filter { it.node.hasClick() }.mapNotNull { it.bounds }
    for ((part, bounds, fills) in others.flatMap { it.placed(node) }) {
      val under = fills || bounds != null && targets.any(bounds::isUnder)
      visit(part, if (under) emptyList() else passed)
    }
  }
  tree.forEach { visit(it, emptyList()) }
  if (removed.isEmpty()) return this
  return copy(
    operations =
      buildList {
        operations.forEachIndexed { index, operation ->
          if (index !in removed) add(operation)
          added[index]?.forEach(::addAll)
        }
      },
  )
}

/** The components laid out inside this one, whether or not a content operation wraps them. */
private fun RcOperationNode.layoutChildren(): List<RcOperationNode> = children.flatMap { child ->
  when {
    child.operation is RcLayoutContent -> child.layoutChildren()
    // A canvas's drawing is not a part of its own: it is what the canvas component shows.
    child.operation is RcCanvasContent -> emptyList()
    child.operation.isLayoutComponent() -> listOf(child)
    else -> emptyList()
  }
}

/** `BoxLayout.START` and `BoxLayout.TOP`. */
private const val BOX_START = 1
private const val BOX_TOP = 4

/** A part of a box, where it is in the box, if literals say, and whether it fills the box. */
private data class PlacedPart(
  val node: RcOperationNode,
  val bounds: PartBounds?,
  val fills: Boolean,
)

/** Where a part's corner is, and its far sides when it has a literal size. */
private data class PartBounds(
  val left: Float,
  val top: Float,
  val right: Float?,
  val bottom: Float?,
) {
  /**
   * Whether [other], of a known size, is over some of this one: over its corner when this one's
   * size isn't known.
   */
  fun isUnder(other: PartBounds): Boolean {
    if (other.right == null || other.bottom == null) return false
    return left < other.right &&
      top < other.bottom &&
      (right ?: (left + 1f)) > other.left &&
      (bottom ?: (top + 1f)) > other.top
  }
}

/**
 * This child of the box [parent], or what it lays out while it is padded and has no click: the
 * padding is often what places it in the box, and is over the other children there. [left] and
 * [top] are where [parent]'s content is, or null when that isn't known, and [parentFills] is
 * whether it is as big as the box.
 */
private fun RcOperationNode.placed(
  parent: RcOperationNode,
  left: Float? = 0f,
  top: Float? = 0f,
  parentFills: Boolean = true,
): List<PlacedPart> {
  val fills = parentFills && fillsItsParent()
  val box = parent.operation as? RcBoxLayout
  var x = left?.takeIf { box?.horizontalPositioning == BOX_START }
  var y = top?.takeIf { box?.verticalPositioning == BOX_TOP }
  val modifiers = children.map { it.operation }
  val padding = modifiers.filterIsInstance<RcPaddingModifier>()
  val parts = layoutChildren()
  if (padding.isNotEmpty() && parts.isNotEmpty() && !hasClick()) {
    x = padding.fold(x) { at, it -> at?.plusLiteral(it.left) }
    y = padding.fold(y) { at, it -> at?.plusLiteral(it.top) }
    return parts.flatMap { it.placed(this, x, y, fills) }
  }
  if (x == null || y == null || modifiers.any { it is RcOffsetModifier }) {
    return listOf(PlacedPart(this, null, fills))
  }
  val width = modifiers.filterIsInstance<RcWidthModifier>().singleOrNull()
  val height = modifiers.filterIsInstance<RcHeightModifier>().singleOrNull()
  val right = width?.takeIf { it.type == RcDimensionType.EXACT }?.let { x.plusLiteral(it.value) }
  val bottom = height?.takeIf { it.type == RcDimensionType.EXACT }?.let { y.plusLiteral(it.value) }
  return listOf(PlacedPart(this, PartBounds(x, y, right, bottom), fills))
}

/** This moved on by [word], or null when that is read from a value. */
private fun Float.plusLiteral(word: RcFloatWord): Float? =
  if (word.isNaNEncoded) null else this + word.value

private fun RcOperationNode.hasClick(): Boolean = children.any { it.operation is RcClickModifier }

/** Whether this component is as wide and as high as its parent's content. */
private fun RcOperationNode.fillsItsParent(): Boolean {
  val sizes = children.map { it.operation }
  val width = sizes.filterIsInstance<RcWidthModifier>().singleOrNull() ?: return false
  val height = sizes.filterIsInstance<RcHeightModifier>().singleOrNull() ?: return false
  return listOf(width.type to width.value, height.type to height.value).all { (type, value) ->
    type == RcDimensionType.FILL && value.value == 1f
  }
}

/** Whether this component, or one inside it, answers a click. */
private fun RcOperationNode.holdsClick(): Boolean =
  hasClick() || layoutChildren().any { it.holdsClick() }

/**
 * This document with each clip rounded by half its component's shorter side (a circle, a pill)
 * given a radius larger than any component, for a player that never updates a clip's radius with
 * the component's size: Android 16's reads it before the component is measured, as zero, and clips
 * to a rectangle.
 *
 * It draws the same: a rounded rectangle whose radii don't fit is drawn with all four scaled down
 * until they do, which is half the shorter side when the four are equal. That is also why only a
 * clip with one radius for all four corners is rewritten. A radius computed from the size in any
 * other way, or from another component's size, is left as it is.
 */
internal fun RcDocument.pillClipsAsLiterals(): RcDocument {
  if (operations.none { it is RcRoundedClipRectModifier && it.topStart.isNaNEncoded }) return this
  val sizes = operations.filterIsInstance<RcComponentValue>().associateBy { it.valueId }
  val expressions = operations.filterIsInstance<RcFloatExpression>().groupBy { it.id }
  fun isHalfOfShorterSide(radius: RcFloatWord, component: Int?): Boolean {
    val expression =
      expressions[radius.referencedId]?.singleOrNull()?.takeIf { it.animation == null }?.expression
        ?: return false
    if (expression.size != 5) return false
    val (first, second, min, half, operator) = expression
    val sides = listOf(first, second).map { sizes[it.referencedId] ?: return false }
    return sides.all { it.componentId == component } &&
      sides.map { it.type }.toSet() == setOf(RcComponentValue.WIDTH, RcComponentValue.HEIGHT) &&
      min.operatorId == MIN &&
      ((half.value == 2f && operator.operatorId == DIV) ||
        (half.value == 0.5f && operator.operatorId == MUL))
  }
  var changed = false
  var component: Int? = null
  val rewritten = operations.map { operation ->
    if (operation.isLayoutComponent()) component = operation.declaredComponentId()
    if (operation !is RcRoundedClipRectModifier) return@map operation
    val corners = with(operation) { listOf(topStart, topEnd, bottomStart, bottomEnd) }
    if (corners.distinct().size != 1 || !isHalfOfShorterSide(operation.topStart, component)) {
      return@map operation
    }
    changed = true
    RcRoundedClipRectModifier(PILL_RADIUS, PILL_RADIUS, PILL_RADIUS, PILL_RADIUS)
  }
  return if (changed) copy(operations = rewritten) else this
}

/**
 * This document with each literal offset read from a constant instead, for a player that takes an
 * offset's two fields as ids whatever they hold: Android 16's looks a literal up as the id in its
 * low bits, so the component stays where it is, or moves by a value that isn't its own.
 */
internal fun RcDocument.offsetsAsConstants(): RcDocument {
  if (operations.none { it is RcOffsetModifier }) return this
  val ids by lazy {
    RcFreshIds(
      operations.flatMapTo(mutableSetOf()) { it.mentionedValues() ?: emptySet() },
      componentIds(operations),
    )
  }
  val constants = linkedMapOf<Int, RcFloatConstant>()
  fun RcFloatWord.asReference(): RcFloatWord =
    if (isNaNEncoded) this
    else {
      val constant = constants.getOrPut(bits) { RcFloatConstant(ids.next(), this) }
      RcFloatWord(NAN or constant.id)
    }
  val rewritten = operations.map { operation ->
    if (operation !is RcOffsetModifier) operation
    else operation.copy(x = operation.x.asReference(), y = operation.y.asReference())
  }
  return if (constants.isEmpty()) this else copy(operations = constants.values + rewritten)
}

/**
 * This document with each weighted size bounded at zero, for a player that shares out the space its
 * parent has left even when that is less than none. Android 16's gives the spacers around content
 * too tall for its cell a negative height, which moves the content's top out of sight; at zero it
 * starts at the top and what doesn't fit is cut at the end.
 */
internal fun RcDocument.weightsFromZero(): RcDocument {
  val none = RcFloatWord.literal(0f)
  // Not -1, which is how a document says "no maximum": this player reads it as one while measuring.
  val unbounded = RcFloatWord.literal(LARGE)
  var changed = false
  val rewritten = mutableListOf<RcOperation>()
  operations.forEachIndexed { index, operation ->
    rewritten += operation
    val bound =
      when {
        operation is RcWidthModifier && operation.type == RcDimensionType.WEIGHT ->
          RcWidthInModifier(none, unbounded)
        operation is RcHeightModifier && operation.type == RcDimensionType.WEIGHT ->
          RcHeightInModifier(none, unbounded)
        else -> return@forEachIndexed
      }
    if (operations.modifiersAround(index).any { it::class == bound::class }) return@forEachIndexed
    changed = true
    rewritten += bound
  }
  return if (changed) copy(operations = rewritten) else this
}

/** The operations between a component's start and its content, given the [index] of one. */
private fun List<RcOperation>.modifiersAround(index: Int): List<RcOperation> {
  val start = (index downTo 0).first { it == 0 || this[it].isLayoutComponent() }
  return subList(start + 1, size).takeWhile { it !is RcLayoutContent && !it.isLayoutComponent() }
}

/** Measures one line of text, as the player the document is for would draw it. */
public fun interface RcTextWidth {
  /**
   * The width in pixels of [text] in [style]'s size, weight and style, in the family [fontFamily]
   * names, or the default one when it is null.
   */
  public fun measure(text: String, style: RcTextLayout, fontFamily: String?): Float
}

/**
 * This document with each one-line text that ends in an ellipsis where it doesn't fit written with
 * its ellipsis: `Living room temperature` as `Living roo…`.
 *
 * The platform's widget players apply a `TextLayout`'s ellipsis only from two lines up, and cut a
 * single line off mid-letter at its component's edge. [widths] is the width in pixels of each
 * text's component, padding included, by component id, from playing the document at the size it is
 * for; [textWidth] measures as that player draws. [density] is that of the display it is for: a
 * document written in dp ([RcHeader.DENSITY_BEHAVIOR_DP]) has its padding scaled by it.
 *
 * **What it changes:** the text is shortened for that size, so a document played wider keeps the
 * short text. Only a constant text is rewritten; one that changes while playing, in a font the
 * document embeds, or whose width isn't in [widths] is left as it is. So is a padded one in a
 * document written in dp when [density] is null.
 */
public fun RcDocument.withEllipsesWritten(
  widths: Map<Int, Float>,
  textWidth: RcTextWidth,
  density: Float? = null,
): RcDocument {
  if (operations.none { it is RcTextLayout && it.isOneEllipsizedLine }) return this
  val values = RcValueAnalysis(operations)
  val fonts = operations.filterIsInstance<RcFontData>().mapTo(mutableSetOf()) { it.fontId }
  val ids by lazy {
    RcFreshIds(
      operations.flatMapTo(mutableSetOf()) { it.mentionedValues() ?: emptySet() },
      componentIds(operations),
    )
  }
  val pixelsPerUnit = if (header.densityBehavior == RcHeader.DENSITY_BEHAVIOR_DP) density else 1f
  val shortened = mutableMapOf<String, Int>()
  val rewritten = mutableListOf<RcOperation>()
  operations.forEachIndexed { index, operation ->
    rewritten += operation
    if (operation !is RcTextLayout || !operation.isOneEllipsizedLine) return@forEachIndexed
    val outer = widths[operation.componentId]?.takeIf { it > 0f } ?: return@forEachIndexed
    val sides =
      operations.modifiersAround(index).filterIsInstance<RcPaddingModifier>().flatMap {
        listOf(it.left, it.right)
      }
    if (sides.any { it.isNaNEncoded }) return@forEachIndexed
    val padding = sides.fold(0f) { total, side -> total + side.value }
    val width =
      if (padding == 0f) outer else outer - padding * (pixelsPerUnit ?: return@forEachIndexed)
    val text = values.text(operation.textId, at = index) ?: return@forEachIndexed
    val family =
      if (operation.fontFamilyId == -1) null
      else if (operation.fontFamilyId in fonts) return@forEachIndexed
      else values.text(operation.fontFamilyId, at = index) ?: return@forEachIndexed
    fun fits(candidate: String) =
      textWidth.measure(candidate, operation, family) <= width + WIDTH_TOLERANCE
    if (fits(text)) return@forEachIndexed
    val short = operation.ellipsized(text, ::fits)
    rewritten.removeAt(rewritten.lastIndex)
    val id = shortened.getOrPut(short) { ids.next().also { rewritten += RcTextData(it, short) } }
    rewritten += operation.copy(textId = id)
  }
  return if (shortened.isEmpty()) this else copy(operations = rewritten)
}

private val RcTextLayout.isOneEllipsizedLine: Boolean
  get() =
    maxLines == 1 &&
      overflow in RcTextLayout.OVERFLOW_ELLIPSIS..RcTextLayout.OVERFLOW_MIDDLE_ELLIPSIS

/** The longest [text] with an ellipsis at the end this overflow puts it that [fits]. */
private fun RcTextLayout.ellipsized(text: String, fits: (String) -> Boolean): String {
  fun keeping(count: Int): String =
    when (overflow) {
      RcTextLayout.OVERFLOW_START_ELLIPSIS ->
        ELLIPSIS + text.substring(text.wholeCharacters(text.length - count)).trimStart()
      RcTextLayout.OVERFLOW_MIDDLE_ELLIPSIS -> {
        val end = text.wholeCharacters((count + 1) / 2)
        text.substring(0, end).trimEnd() +
          ELLIPSIS +
          text.substring(text.wholeCharacters(text.length - count / 2)).trimStart()
      }
      else -> text.substring(0, text.wholeCharacters(count)).trimEnd() + ELLIPSIS
    }
  // Widths grow with the text, near enough for a search: the last step only ever goes shorter.
  var low = 0
  var high = text.length
  while (low < high) {
    val middle = (low + high + 1) / 2
    if (fits(keeping(middle))) low = middle else high = middle - 1
  }
  return keeping(low)
}

/** [index], or the one before it where it would part a surrogate pair. */
private fun String.wholeCharacters(index: Int): Int =
  if (index in 1 until length && this[index].isLowSurrogate() && this[index - 1].isHighSurrogate())
    index - 1
  else index

private const val ELLIPSIS = "…"

/** Half a pixel: a text laid out in exactly its own width, rounded, still fits it. */
private const val WIDTH_TOLERANCE = 0.5f

/** Larger than any component, in dp. */
private const val LARGE = 16384f

/** Larger than half of any component, and small enough to scale down exactly in a float. */
private val PILL_RADIUS = RcFloatWord.literal(16384f)

/** Which operator a word of an expression names, whatever its sign bit. */
private val RcFloatWord.operatorId: Int
  get() = bits and 0x7fffff

/** A float word naming an id is this, with the id in its low bits. */
private const val NAN = 0x7fc00000

private const val MUL = RcFloatExpressionEvaluator.OFFSET + 3
private const val DIV = RcFloatExpressionEvaluator.OFFSET + 4
private const val MIN = RcFloatExpressionEvaluator.OFFSET + 6
