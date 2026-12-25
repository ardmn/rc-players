package ee.schimke.composeai.rcplayer.aot

import ee.schimke.composeai.rcplayer.edit.optimize
import ee.schimke.composeai.rcplayer.protocol.RcAccessibilitySemantics
import ee.schimke.composeai.rcplayer.protocol.RcClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcColorAttribute
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcColorExpression
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcCustomProperty
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDraw3
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcDraw6
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatList
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcFontData
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightInModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIdOperation
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcPathData
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextLookupInt
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcTransform2
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcWidthInModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcClickActionBlock
import ee.schimke.composeai.rcplayer.runtime.RcClickActionType
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcLayoutNode
import ee.schimke.composeai.rcplayer.runtime.RcLayoutTree
import ee.schimke.composeai.rcplayer.runtime.RcLinkedNode

/**
 * The second proof of concept: a `.rc` document compiled straight to Compose UI, with no player
 * library at runtime.
 *
 * Where [RcAotCompiler] hands the document to `RcComposePlayer`, this writes the composables the
 * player would have made: a `Box`, `Row` or `Column` per layout, a `BasicText` per text, a
 * `drawWithCache` per drawing, its expressions as Kotlin arithmetic, its integer state as
 * `mutableIntStateOf` and its named values as typed parameters. Nothing is interpreted at runtime
 * and nothing is decoded.
 *
 * It covers a subset of the format, the one the measured documents use, and refuses everything else
 * with [RcAotUnsupportedValue] naming what stopped it: animations, touch and scroll, images,
 * graphics layers, most system variables, and expressions over a component's size outside its own
 * drawing. A document it refuses is compiled with [RcAotCompiler] instead.
 */
public object RcAotDirectCompiler {
  public fun compile(name: String, bytes: ByteArray, packageName: String): RcAotOutput {
    val document = RcDocumentCodec.decode(bytes).optimize()
    val linked = RcDocumentLinker.link(document)
    val root =
      RcLayoutTree.build(linked)
        ?: throw RcAotUnsupportedValue("no layout root (a canvas-only document)")
    val base = rcAotIdentifier(name)
    // Two passes: the first finds the components whose size is read outside their own drawing, so
    // the second can measure them (`onSizeChanged`) wherever they come in the tree.
    val probe = Context(document, measured = emptySet())
    probe.emitNode(root, Scope(null, emptyMap()), "modifier", parentKind = ParentKind.BOX)
    val context = Context(document, measured = probe.sizeReads)
    val body = Scope(null, emptyMap())
    context.emitNode(root, body, "modifier", parentKind = ParentKind.BOX)
    // A named integer an action writes starts from its parameter, and restarts when the host
    // changes it, as `RcPlayerState.setNamedValue` overrides it.
    val intStateInitials = context.intStates.keys.associateWith { context.intStateInitial(it) }

    val source = buildString {
      appendLine("// Generated by :rc-player-aot (direct Compose) from `$name`. Do not edit.")
      appendLine(
        "@file:Suppress(\"RedundantVisibilityModifier\", \"unused\", \"ktlint\", \"MagicNumber\", \"UNUSED_VARIABLE\", \"NAME_SHADOWING\")",
      )
      appendLine()
      appendLine("package $packageName")
      appendLine()
      IMPORTS.forEach { appendLine("import $it") }
      appendLine()
      appendLine("/** Plays `$name`: compiled to Compose ahead of time, no player at runtime. */")
      appendLine("@Composable")
      appendLine("public fun $base(")
      appendLine("  modifier: Modifier = Modifier,")
      for (parameter in context.parameters.values) appendLine("  ${parameter.declaration},")
      for (parameter in context.customs.values) appendLine("  ${parameter.declaration},")
      appendLine(") {")
      appendLine("  val density = LocalDensity.current.density")
      if (context.readsAnimationTime) appendLine("  val rcTime = rcAnimationTime()")
      for ((id, initial) in context.intStates.toSortedMap()) {
        val start = intStateInitials.getValue(id)
        if (start == "$initial") appendLine("  val i$id = remember { mutableIntStateOf($initial) }")
        else appendLine("  val i$id = remember($start) { mutableIntStateOf($start) }")
      }
      for (id in context.sizeReads.sorted()) {
        // A size read before layout is 0 until the component is measured, as a document that reads
        // a size it has not measured yet sees it on its first frame.
        appendLine("  val ${sizeState(id)} = remember { mutableStateOf(IntSize.Zero) }")
      }
      body.lines.forEach { appendLine("  $it") }
      appendLine("}")
      for ((_, declaration) in context.arrays.values) {
        appendLine()
        appendLine(declaration)
      }
    }
    return RcAotOutput(
      fileName = "${base}Direct.kt",
      source = source,
      objectName = base,
      functionName = base,
      operations = document.operations.size,
      width = document.header.width,
      height = document.header.height,
    )
  }

  /**
   * `RcAotDirectSupport.kt`: the few helpers the generated code shares, written once per package.
   */
  public fun support(packageName: String): String =
    """
    |// Generated by :rc-player-aot (direct Compose). Do not edit.
    |@file:Suppress("MagicNumber")
    |
    |package $packageName
    |
    |import androidx.compose.animation.core.withInfiniteAnimationFrameNanos
    |import androidx.compose.runtime.Composable
    |import androidx.compose.runtime.LaunchedEffect
    |import androidx.compose.runtime.ProvidableCompositionLocal
    |import androidx.compose.runtime.State
    |import androidx.compose.runtime.key
    |import androidx.compose.runtime.mutableFloatStateOf
    |import androidx.compose.runtime.remember
    |import androidx.compose.runtime.staticCompositionLocalOf
    |import androidx.compose.ui.Modifier
    |import androidx.compose.ui.graphics.Color
    |import androidx.compose.ui.graphics.Path
    |import androidx.compose.ui.layout.layout
    |import androidx.compose.ui.text.TextLayoutResult
    |import androidx.compose.foundation.layout.Arrangement
    |import androidx.compose.foundation.layout.padding
    |import androidx.compose.ui.unit.Density
    |import androidx.compose.ui.unit.LayoutDirection
    |import androidx.compose.ui.unit.constrainWidth
    |import androidx.compose.ui.unit.dp
    |import kotlin.math.ceil
    |import kotlin.math.floor
    |import kotlin.math.pow
    |
    |/**
    | * A custom component as a host renderer sees it: the compiled form of the player's
    | * `RcCustomComponent`, with the same reads, so a renderer written against them serves either
    | * mode through a thin adapter. Properties are resolved where the component is composed; each
    | * remote child is Compose content the host places with [Child] or [Children].
    | */
    |public class RcAotCustomComponent(
    |  public val config: String,
    |  public val componentId: Int,
    |  private val types: Set<Int>,
    |  private val floats: Map<Int, Float>,
    |  private val ints: Map<Int, Int>,
    |  private val colors: Map<Int, Int>,
    |  private val texts: Map<Int, String>,
    |  private val children: List<@Composable (Modifier) -> Unit>,
    |  private val customChildren: List<RcAotCustomComponent?>,
    |) {
    |  /** Number of remote children, in wire order. The host chooses their layout. */
    |  public val childCount: Int
    |    get() = children.size
    |
    |  /** Renders one remote child. */
    |  @Composable
    |  public fun Child(index: Int, modifier: Modifier = Modifier) {
    |    require(index in children.indices) { "Custom child index ${'$'}index outside 0 until ${'$'}childCount" }
    |    key(componentId, index) { children[index](modifier) }
    |  }
    |
    |  /** Renders all children in wire order inside the host's current layout. */
    |  @Composable
    |  public fun Children() {
    |    children.indices.forEach { Child(it) }
    |  }
    |
    |  /** A custom child's config and properties, without rendering it. */
    |  public fun customChild(index: Int): RcAotCustomComponent? = customChildren.getOrNull(index)
    |
    |  public fun hasProperty(type: Int): Boolean = type in types
    |
    |  /** A float property, literal or resolved from the document. */
    |  public fun float(type: Int, default: Float = 0f): Float = floats[type] ?: default
    |
    |  /** An integer property, literal or resolved from the document. */
    |  public fun integer(type: Int, default: Int = 0): Int = ints[type] ?: default
    |
    |  /** A colour property as packed ARGB, literal or resolved from the document. */
    |  public fun color(type: Int, default: Int = 0): Int = colors[type] ?: default
    |
    |  /** A string property, resolved through the document's texts. */
    |  public fun text(type: Int, default: String = ""): String = texts[type] ?: default
    |}
    |
    |/**
    | * The animation time the documents in this package read, in seconds, when a host wants to set
    | * it — a preview or a screenshot at a fixed time — as the player's `LocalRcAnimationClock`.
    | * Null, the default, counts it from the document's first frame.
    | */
    |public val LocalRcAotAnimationClock: ProvidableCompositionLocal<(() -> Float)?> =
    |  staticCompositionLocalOf { null }
    |
    |/**
    | * A document's `ANIMATION_TIME`: seconds since its first frame, or [LocalRcAotAnimationClock]'s.
    | * Asks for a frame every frame, as an infinite animation, for as long as the document is shown.
    | */
    |@Composable
    |internal fun rcAnimationTime(): State<Float> {
    |  val clock = LocalRcAotAnimationClock.current
    |  val time = remember(clock) { mutableFloatStateOf(clock?.invoke() ?: 0f) }
    |  LaunchedEffect(clock) {
    |    var origin = Long.MIN_VALUE
    |    while (true) {
    |      withInfiniteAnimationFrameNanos { nanos ->
    |        if (origin == Long.MIN_VALUE) origin = nanos
    |        time.floatValue = clock?.invoke() ?: ((nanos - origin) / 1_000_000_000f)
    |      }
    |    }
    |  }
    |  return time
    |}
    |
    |/**
    | * `A_DEREF`: an element of a float list. Past either end it is 0, where the player's evaluator
    | * gives the whole expression 0.
    | */
    |internal fun rcDeref(values: FloatArray, index: Float): Float = values.getOrElse(index.toInt()) { 0f }
    |
    |internal fun rcArrayMax(values: FloatArray): Float = values.maxOrNull() ?: 0f
    |
    |internal fun rcArrayMin(values: FloatArray): Float = values.minOrNull() ?: 0f
    |
    |internal fun rcArrayAverage(values: FloatArray): Float =
    |  if (values.isEmpty()) 0f else values.sum() / values.size
    |
    |/** As the player's `rcFontWeight`: NaN is the normal 400, the rest clamped to 1..1000. */
    |internal fun rcFontWeight(resolved: Float): Int =
    |  if (resolved.isNaN()) 400 else resolved.toInt().coerceIn(1, 1000)
    |
    |/** `SpaceBetween`, a single child centred, as the player's `arrangeLinear` places it. */
    |internal val RcSpaceBetween: Arrangement.HorizontalOrVertical =
    |  object : Arrangement.HorizontalOrVertical {
    |    override fun Density.arrange(
    |      totalSize: Int,
    |      sizes: IntArray,
    |      layoutDirection: LayoutDirection,
    |      outPositions: IntArray,
    |    ) {
    |      val delegate = if (sizes.size == 1) Arrangement.Center else Arrangement.SpaceBetween
    |      with(delegate) { arrange(totalSize, sizes, layoutDirection, outPositions) }
    |    }
    |
    |    override fun Density.arrange(totalSize: Int, sizes: IntArray, outPositions: IntArray) {
    |      val delegate = if (sizes.size == 1) Arrangement.Center else Arrangement.SpaceBetween
    |      with(delegate) { arrange(totalSize, sizes, outPositions) }
    |    }
    |  }
    |
    |internal fun rcFiniteOr(value: Float, default: Float): Float = if (value.isFinite()) value else default
    |
    |/** A text size `Paint` ignores (negative or not finite) is its 12 px default. */
    |internal fun rcTextSize(pixels: Float): Float = if (pixels >= 0f && pixels.isFinite()) pixels else 12f
    |
    |private fun rcPaddingEdge(pixels: Float): Float = if (pixels > 0f) pixels else 0f
    |
    |private fun rcRound(value: Float): Int = floor(value.toDouble() + 0.5).toInt()
    |
    |/** The leading edge of a padding run in whole pixels, rounded on its own. */
    |internal fun rcPaddingStart(first: Float): Int = rcRound(rcPaddingEdge(first))
    |
    |/** The trailing edge: what the rounded combined inset leaves after the leading edge. */
    |internal fun rcPaddingEnd(first: Float, second: Float): Int =
    |  rcRound(rcPaddingEdge(first) + rcPaddingEdge(second)) - rcPaddingStart(first)
    |
    |/** A padding run in pixels, as the player's `rcPaddingPixels` lays it out. */
    |internal fun Modifier.rcPadding(left: Float, top: Float, right: Float, bottom: Float, density: Float): Modifier =
    |  padding(
    |    (rcPaddingStart(left) / density).dp,
    |    (rcPaddingStart(top) / density).dp,
    |    (rcPaddingEnd(left, right) / density).dp,
    |    (rcPaddingEnd(top, bottom) / density).dp,
    |  )
    |
    |/** AndroidX's gamma-space colour interpolation. */
    |internal fun rcLerpColor(first: Color, second: Color, tween: Float): Color {
    |  if (tween.isNaN() || tween == 0f) return first
    |  if (tween == 1f) return second
    |  fun g(c: Float) = c.toDouble().pow(2.2).toFloat()
    |  fun e(c: Float) = (c.toDouble().pow(1.0 / 2.2).toFloat() * 255f).toInt().coerceIn(0, 255)
    |  val a = ((first.alpha + tween * (second.alpha - first.alpha)) * 255f).toInt().coerceIn(0, 255)
    |  val r = e(g(first.red) + tween * (g(second.red) - g(first.red)))
    |  val gr = e(g(first.green) + tween * (g(second.green) - g(first.green)))
    |  val b = e(g(first.blue) + tween * (g(second.blue) - g(first.blue)))
    |  return Color((a shl 24) or (r shl 16) or (gr shl 8) or b)
    |}
    |
    |internal fun rcArgb(alpha: Float, red: Float, green: Float, blue: Float): Color =
    |  Color(
    |    (((alpha * 255f + .5f).toInt()) shl 24) or (((red * 255f + .5f).toInt()) shl 16) or
    |      (((green * 255f + .5f).toInt()) shl 8) or ((blue * 255f + .5f).toInt())
    |  )
    |
    |/** A channel as AndroidX reads it: the 8-bit value over 255. */
    |internal fun rcChannel(color: Color, shift: Int): Float =
    |  ((color.toArgbInt() shr shift) and 0xff) / 255f
    |
    |internal fun Color.toArgbInt(): Int =
    |  ((alpha * 255f + .5f).toInt() shl 24) or ((red * 255f + .5f).toInt() shl 16) or
    |    ((green * 255f + .5f).toInt() shl 8) or (blue * 255f + .5f).toInt()
    |
    |internal fun rcRoundHalfUp(value: Float): Float = kotlin.math.floor(value + 0.5f)
    |
    |/**
    | * `RcTextFormatter.format` for the modern flags (no legacy or full-format bit), copied from
    | * rc-player-runtime so the direct player keeps the formatting a counter is drawn with.
    | */
    |internal fun rcFormat(input: Float, before: Int, after: Int, flags: Int): String {
    |  val post =
    |    when (flags and 3) {
    |      1 -> null
    |      3 -> '0'
    |      else -> ' '
    |    }
    |  val pre =
    |    when (flags and (3 shl 2)) {
    |      4 -> null
    |      12 -> '0'
    |      else -> ' '
    |    }
    |  return rcModernFormat(
    |    input,
    |    before,
    |    after,
    |    pre,
    |    post,
    |    separator = (flags ushr 6) and 3,
    |    grouping = (flags ushr 4) and 3,
    |    options = (flags ushr 8) and 3,
    |  )
    |}
    |
    |internal fun rcModernFormat(
    |  input: Float,
    |  before: Int,
    |  requestedAfter: Int,
    |  pre: Char?,
    |  post: Char?,
    |  separator: Int,
    |  grouping: Int,
    |  options: Int,
    |): String {
    |  val (groupSeparator, decimalSeparator) =
    |    when (separator) {
    |      1 -> '.' to ','
    |      2 -> ' ' to ','
    |      3 -> '_' to '.'
    |      else -> ',' to '.'
    |    }
    |  var value = input
    |  val negative = value < 0
    |  if (negative) value = -value
    |  val rounded = options and 2 != 0
    |  val raw = rcToChars(value, before, requestedAfter, rounded)
    |  var integer = raw.substringBefore('.')
    |  integer = rcGroup(integer, grouping, groupSeparator)
    |  val integerLength = integer.length
    |  integer =
    |    when {
    |      integerLength < before && pre != null ->
    |        pre.toString().repeat(before - integerLength) + integer
    |      integerLength > before -> integer.takeLast(before)
    |      else -> integer
    |    }
    |  val trimAfter =
    |    if (integerLength + requestedAfter > 9) maxOf(1, 9 - integerLength) else requestedAfter
    |  val after = if (post == null) trimAfter else requestedAfter
    |  val parentheses = options and 1 != 0
    |  if (after == 0) return rcSign(integer, negative, parentheses)
    |  var fraction = value % 1f
    |  repeat(trimAfter) { fraction *= 10f }
    |  fraction = fraction.let { kotlin.math.floor(it.toDouble() + 0.5).toInt() }.toFloat()
    |  repeat(trimAfter) { fraction *= .1f }
    |  var text = fraction.toString()
    |  text = text.substring(2, kotlin.math.min(text.length, after + 2))
    |  while (text.length > 1 && text.last() == '0') text = text.dropLast(1)
    |  if (post != null && text.length < after) text += post.toString().repeat(after - text.length)
    |  return rcSign(integer + decimalSeparator + text, negative, parentheses)
    |}
    |
    |internal fun rcGroup(value: String, grouping: Int, separator: Char): String {
    |  if (grouping == 0) return value
    |  var result = value
    |  val step = if (grouping == 2) 4 else if (grouping == 3) 2 else 3
    |  var index = value.length - if (grouping == 2) 4 else 3
    |  while (index > 0) {
    |    result = result.substring(0, index) + separator + result.substring(index)
    |    index -= step
    |  }
    |  return result
    |}
    |
    |internal fun rcSign(value: String, negative: Boolean, parentheses: Boolean): String =
    |  when {
    |    !negative -> value
    |    parentheses -> "(${'$'}value)"
    |    else -> "-${'$'}value"
    |  }
    |
    |internal fun rcToChars(value: Float, before: Int, after: Int, rounding: Boolean): String {
    |  var adjusted = value
    |  var power = 1L
    |  repeat(after) { power *= 10 }
    |  if (rounding) {
    |    var factor = .5f
    |    repeat(after) { factor /= 10f }
    |    adjusted += factor
    |  }
    |  val integer = adjusted.toLong()
    |  val integerText = integer.toString().takeLast(kotlin.math.min(before, integer.toString().length))
    |  var fractional = ((adjusted - integer) * power).toLong()
    |  var fractionLength = 0
    |  if (after > 0) {
    |    if (fractional == 0L) fractionLength = 1
    |    else {
    |      var trimmed = fractional
    |      while (trimmed > 0 && trimmed % 10L == 0L) trimmed /= 10L
    |      while (trimmed > 0) {
    |        trimmed /= 10L
    |        fractionLength++
    |      }
    |    }
    |  }
    |  val actualAfter = kotlin.math.min(after, fractionLength)
    |  val chars = CharArray(actualAfter)
    |  for (index in actualAfter - 1 downTo 0) {
    |    chars[index] = ('0'.code + (fractional % 10L).toInt()).toChar()
    |    fractional /= 10L
    |  }
    |  return integerText + "." + chars.concatToString()
    |}
    |
    |/** The last layout of a text, which [rcFitToLines] reads. */
    |internal class RcTextLines {
    |  var result: TextLayoutResult? = null
    |}
    |
    |/**
    | * A wrapped text as wide as its widest line, as AndroidX measures one: Compose's own text takes
    | * the whole width it was offered once it wraps.
    | */
    |internal fun Modifier.rcFitToLines(lines: RcTextLines): Modifier = layout { measurable, constraints ->
    |  val placeable = measurable.measure(constraints)
    |  val result = lines.result
    |  if (result == null || result.lineCount == 0 || result.hasVisualOverflow) {
    |    return@layout layout(placeable.width, placeable.height) { placeable.place(0, 0) }
    |  }
    |  var left = Float.MAX_VALUE
    |  var right = 0f
    |  for (line in 0 until result.lineCount) {
    |    left = minOf(left, result.getLineLeft(line))
    |    right = maxOf(right, result.getLineRight(line))
    |  }
    |  val width = constraints.constrainWidth(ceil(right - left - 0.01f).toInt()).coerceAtMost(placeable.width)
    |  val shift = if (width < placeable.width) -kotlin.math.floor(left + 0.5f).toInt() else 0
    |  layout(width, placeable.height) { placeable.place(shift, 0) }
    |}
    |
    |/**
    | * A conic as the cubic that shares its end points and tangents: exact for a quarter circle to
    | * well under a pixel, which is the weight these documents write.
    | */
    |internal fun Path.rcConicTo(x0: Float, y0: Float, x1: Float, y1: Float, x2: Float, y2: Float, weight: Float) {
    |  val k = 4f * weight / (3f * (1f + weight))
    |  cubicTo(x0 + (x1 - x0) * k, y0 + (y1 - y0) * k, x2 + (x1 - x2) * k, y2 + (y1 - y2) * k, x2, y2)
    |}
    |"""
      .trimMargin()

  private val IMPORTS =
    listOf(
      "androidx.compose.foundation.clickable",
      "androidx.compose.ui.semantics.Role",
      "androidx.compose.ui.semantics.clearAndSetSemantics",
      "androidx.compose.ui.semantics.contentDescription",
      "androidx.compose.ui.semantics.disabled",
      "androidx.compose.ui.semantics.onClick",
      "androidx.compose.ui.semantics.role",
      "androidx.compose.ui.semantics.semantics",
      "androidx.compose.ui.semantics.stateDescription",
      "androidx.compose.ui.semantics.text",
      "androidx.compose.ui.text.AnnotatedString",
      "androidx.compose.foundation.interaction.MutableInteractionSource",
      "androidx.compose.foundation.layout.Arrangement",
      "androidx.compose.foundation.layout.Box",
      "androidx.compose.foundation.layout.Column",
      "androidx.compose.foundation.layout.Row",
      "androidx.compose.foundation.layout.fillMaxHeight",
      "androidx.compose.foundation.layout.fillMaxSize",
      "androidx.compose.foundation.layout.fillMaxWidth",
      "androidx.compose.foundation.layout.height",
      "androidx.compose.foundation.layout.heightIn",
      "androidx.compose.foundation.layout.padding",
      "androidx.compose.foundation.layout.width",
      "androidx.compose.foundation.layout.widthIn",
      "androidx.compose.foundation.shape.RoundedCornerShape",
      "androidx.compose.foundation.text.BasicText",
      "androidx.compose.runtime.Composable",
      "androidx.compose.runtime.mutableIntStateOf",
      "androidx.compose.runtime.mutableStateOf",
      "androidx.compose.runtime.remember",
      "androidx.compose.ui.Alignment",
      "androidx.compose.ui.Modifier",
      "androidx.compose.ui.draw.clip",
      "androidx.compose.ui.draw.clipToBounds",
      "androidx.compose.ui.draw.drawWithCache",
      "androidx.compose.foundation.layout.Spacer",
      "androidx.compose.ui.geometry.CornerRadius",
      "androidx.compose.ui.geometry.Offset",
      "androidx.compose.ui.geometry.Size",
      "androidx.compose.ui.graphics.BlendMode",
      "androidx.compose.ui.graphics.Color",
      "androidx.compose.ui.graphics.ColorFilter",
      "androidx.compose.ui.graphics.Path",
      "androidx.compose.ui.graphics.StrokeCap",
      "androidx.compose.ui.graphics.StrokeJoin",
      "androidx.compose.ui.graphics.drawscope.DrawScope",
      "androidx.compose.ui.graphics.drawscope.Fill",
      "androidx.compose.ui.graphics.drawscope.Stroke",
      "androidx.compose.ui.graphics.drawscope.translate",
      "androidx.compose.ui.platform.LocalDensity",
      "androidx.compose.ui.text.TextStyle",
      "androidx.compose.ui.text.font.FontFamily",
      "androidx.compose.ui.text.font.FontStyle",
      "androidx.compose.ui.text.font.FontWeight",
      "androidx.compose.ui.text.style.LineHeightStyle",
      "androidx.compose.ui.text.style.TextAlign",
      "androidx.compose.ui.text.style.TextOverflow",
      "androidx.compose.ui.layout.onSizeChanged",
      "androidx.compose.ui.unit.Dp",
      "androidx.compose.ui.unit.IntSize",
      "androidx.compose.ui.unit.LayoutDirection",
      "androidx.compose.ui.unit.dp",
      "androidx.compose.ui.unit.em",
      "androidx.compose.ui.unit.sp",
      "kotlin.math.abs",
      "kotlin.math.ceil",
      "kotlin.math.floor",
      "kotlin.math.max",
      "kotlin.math.min",
      "kotlin.math.sqrt",
      "kotlin.math.atan",
      "kotlin.math.acos",
      "kotlin.math.asin",
      "kotlin.math.tan",
      "kotlin.math.exp",
      "kotlin.math.sign",
      "kotlin.math.atan2",
      "kotlin.math.cos",
      "kotlin.math.sin",
      "kotlin.math.pow",
    )

  private enum class ParentKind {
    BOX,
    ROW,
    COLUMN,
  }

  private class Parameter(val name: String, val declaration: String)

  /** Lines of generated code at one nesting level, and the locals they have declared. */
  private class Scope(val parent: Scope?, val sizes: Map<Int, String>) {
    val lines = mutableListOf<String>()
    /**
     * In a drawing, the draw calls, kept apart from [lines]: the locals and paths go in
     * `drawWithCache`'s block, built again only when the size or a state they read changes, and the
     * calls in `onDraw`, run every frame.
     */
    val draws = mutableListOf<String>()
    val locals = HashMap<String, String>()

    fun lookup(key: String): String? = locals[key] ?: parent?.lookup(key)

    /** The size expression of [componentId] when this scope draws it (`size`). */
    fun sizeOf(componentId: Int): String? = sizes[componentId] ?: parent?.sizeOf(componentId)

    fun child(sizes: Map<Int, String> = emptyMap()) = Scope(this, sizes)

    /** A local holding [expression], declared once per scope chain under [key]. */
    fun local(key: String, type: String, expression: () -> String): String {
      lookup(key)?.let {
        return it
      }
      val value = expression()
      if (value.isSimple()) return value
      val name = key.replace(Regex("[^A-Za-z0-9]"), "_")
      lines += "val $name: $type = $value"
      locals[key] = name
      return name
    }

    private fun String.isSimple(): Boolean =
      matches(Regex("-?[0-9.]+f|[A-Za-z_][A-Za-z0-9_.]*|Color\\(0x[0-9A-Fa-f]+\\.toInt\\(\\)\\)"))
  }

  private fun sizeState(componentId: Int): String =
    "size${if (componentId < 0) "M${-componentId}" else "$componentId"}"

  private class Context(val document: RcDocument, private val measured: Set<Int>) {
    /** Components whose size an expression reads outside their own drawing. */
    val sizeReads = HashSet<Int>()
    private val header: RcHeader = document.header
    private val definitions = HashMap<Int, RcOperation>()
    private val named = HashMap<Int, RcNamedVariable>()
    private val idLists = HashMap<Int, RcIdList>()
    val parameters = LinkedHashMap<Int, Parameter>()
    /**
     * Custom components by config name: each is a `@Composable (RcAotCustomComponent, Modifier)`
     * parameter, the host's renderer, which draws nothing unless the host passes one — as the
     * player draws nothing for a config its registry does not name.
     */
    val customs = LinkedHashMap<String, Parameter>()
    /**
     * The local each nested custom component was built into, so its content lambda and its
     * `customChild` share one construction rather than generating the subtree twice per level.
     */
    private val builtCustoms = java.util.IdentityHashMap<RcLayoutNode.Custom, String>()
    private var builtCustomCount = 0
    /**
     * Integer ids an action writes, with their initial values: each becomes `mutableIntStateOf`.
     */
    val intStates = HashMap<Int, Int>()

    /** Whether the document reads `ANIMATION_TIME`: the function then keeps an `rcTime` clock. */
    var readsAnimationTime = false

    /** Float lists the document declares, by their array id. */
    private val floatLists = HashMap<Int, RcFloatList>()

    /**
     * The float lists an expression read, by array id: each a private `FloatArray` in the generated
     * file, as `name to declaration`.
     */
    val arrays = LinkedHashMap<Int, Pair<String, String>>()

    private fun array(id: Int): String {
      arrays.getOrPut(id) {
        val list = floatLists[id] ?: unsupported("float array $id that is not a declared list")
        val values =
          list.values.joinToString(", ") {
            if (it.isNaNEncoded) unsupported("float array $id holding a reference")
            floatLiteral(it.value)
          }
        val name = "rcArray${id and 0xfffff}"
        name to "private val $name: FloatArray = floatArrayOf($values)"
      }
      return arrays.getValue(id).first
    }

    init {
      for (operation in document.operations) {
        when (operation) {
          is RcFloatConstant -> definitions[operation.id] = operation
          is RcFloatExpression -> definitions[operation.id] = operation
          is RcIntegerConstant -> definitions[operation.id] = operation
          is RcIntegerExpression -> definitions[operation.outId] = operation
          is RcColorConstant -> definitions[operation.id] = operation
          is RcColorExpression -> definitions[operation.outId] = operation
          is RcColorAttribute -> definitions[operation.outId] = operation
          is RcTextData -> definitions[operation.id] = operation
          is RcTextMerge -> definitions[operation.outId] = operation
          is RcTextFromFloat -> definitions[operation.outId] = operation
          is RcTextLookupInt -> definitions[operation.outId] = operation
          is RcComponentValue -> definitions[operation.valueId] = operation
          is RcIdList -> idLists[operation.id] = operation
          is RcFloatList -> floatLists[operation.id] = operation
          is RcNamedVariable -> named[operation.id] = operation
          else -> Unit
        }
      }
      collectActions(document.operations)
    }

    private fun collectActions(operations: List<RcOperation>) {
      for (operation in operations) {
        if (operation is RcValueIntegerExpressionChangeAction) {
          val target = operation.targetValueId.toInt()
          val initial =
            definitions[target] as? RcIntegerConstant
              ?: unsupported("action target $target is not an integer constant")
          intStates[target] = initial.value
        }
      }
    }

    // --- values ------------------------------------------------------------------------------

    /** A float word as Kotlin: a literal, or the value it names. */
    fun float(word: RcFloatWord, scope: Scope): String {
      val id = word.referencedId ?: return floatLiteral(word.value)
      // A NaN with no id is the plain NaN: AndroidX's "not given".
      if (id == 0) return "Float.NaN"
      return floatId(id, scope)
    }

    fun floatId(id: Int, scope: Scope): String {
      named[id]?.let { variable ->
        if (variable.type == RcNamedVariable.FLOAT_TYPE) {
          // A parameter's default is a constant: a value the document computes is refused rather
          // than replaced by zero.
          val definition = definitions[id]
          if (definition != null && definition !is RcFloatConstant)
            unsupported("named float $id with a computed value")
          return parameter(
            id,
            variable,
            "Float",
            floatLiteral((definitions[id] as? RcFloatConstant)?.value?.value ?: 0f),
          )
        }
      }
      return when (val definition = definitions[id]) {
        is RcFloatConstant -> floatLiteral(definition.value.value)
        is RcFloatExpression -> {
          if (definition.animation != null) unsupported("animated float $id")
          scope.local("f$id", "Float") { compileFloat(definition.expression, scope) }
        }
        is RcIntegerConstant,
        is RcIntegerExpression -> "(${int(id, scope)}).toFloat()"
        is RcComponentValue -> {
          val size =
            scope.sizeOf(definition.componentId)
              ?: run {
                sizeReads += definition.componentId
                "${sizeState(definition.componentId)}.value"
              }
          when (definition.type) {
            0 -> if (size == "size") "size.width" else "$size.width.toFloat()"
            1 -> if (size == "size") "size.height" else "$size.height.toFloat()"
            else -> unsupported("component value type ${definition.type}")
          }
        }
        is RcColorAttribute -> {
          val color = color(definition.colorId, scope)
          when (definition.type) {
            RcColorAttribute.COLOR_RED -> "rcChannel($color, 16)"
            RcColorAttribute.COLOR_GREEN -> "rcChannel($color, 8)"
            RcColorAttribute.COLOR_BLUE -> "rcChannel($color, 0)"
            RcColorAttribute.COLOR_ALPHA -> "rcChannel($color, 24)"
            else -> unsupported("colour attribute ${definition.type}")
          }
        }
        null ->
          when (id) {
            RcSystemVariables.DENSITY -> "density"
            RcSystemVariables.ANIMATION_TIME -> {
              readsAnimationTime = true
              "rcTime.value"
            }
            else -> unsupported("float id $id (a system variable or undefined)")
          }
        else -> unsupported("float id $id is a ${definition::class.simpleName}")
      }
    }

    /** AndroidX's reverse-Polish float expression as one Kotlin expression. */
    private fun compileFloat(expression: List<RcFloatWord>, scope: Scope): String {
      val stack = ArrayDeque<String>()
      fun pop() =
        (stack.removeLastOrNull() ?: unsupported("float expression underflow")).also {
          if (it.startsWith(ARRAY_MARKER)) unsupported("float array used as a number")
        }
      // An array operand: the marker a float list's word pushed, as the generated array's name.
      fun popArray(): String {
        val top = stack.removeLastOrNull() ?: unsupported("float expression underflow")
        if (!top.startsWith(ARRAY_MARKER)) unsupported("float array operator on a number")
        return array(top.removePrefix(ARRAY_MARKER).toInt())
      }
      for (word in expression) {
        val payload = word.bits and 0x7fffff
        if (!word.isNaNEncoded) {
          stack.addLast(floatLiteral(word.value))
          continue
        }
        if (payload in (FLOAT_OP_OFFSET + 1)..(FLOAT_OP_OFFSET + 79)) {
          val op = payload - FLOAT_OP_OFFSET
          when (op) {
            1,
            2,
            3,
            4,
            5 -> {
              val b = pop()
              val a = pop()
              stack.addLast("($a ${"+-*/%"[op - 1]} $b)")
            }
            6 -> {
              val b = pop()
              val a = pop()
              stack.addLast("min($a, $b)")
            }
            7 -> {
              val b = pop()
              val a = pop()
              stack.addLast("max($a, $b)")
            }
            9 -> stack.addLast("sqrt(${pop()})")
            10 -> stack.addLast("abs(${pop()})")
            14 -> stack.addLast("floor(${pop()})")
            17 -> stack.addLast("rcRoundHalfUp(${pop()})")
            25 -> {
              val c = pop()
              val b = pop()
              val a = pop()
              stack.addLast("($c + $b * $a)")
            }
            26 -> {
              val c = pop()
              val b = pop()
              val a = pop()
              stack.addLast("(if ($c > 0f) $b else $a)")
            }
            27 -> {
              val c = pop()
              val b = pop()
              val a = pop()
              stack.addLast("min(max($a, $c), $b)")
            }
            31 -> stack.addLast("ceil(${pop()})")
            45 -> pop().let { stack.addLast("($it * $it)") }
            8 -> {
              val b = pop()
              val a = pop()
              stack.addLast("($a).pow($b)")
            }
            11 -> stack.addLast("sign(${pop()})")
            13 -> stack.addLast("exp(${pop()})")
            20 -> stack.addLast("tan(${pop()})")
            21 -> stack.addLast("asin(${pop()})")
            22 -> stack.addLast("acos(${pop()})")
            23 -> stack.addLast("atan(${pop()})")
            18 -> stack.addLast("sin(${pop()})")
            19 -> stack.addLast("cos(${pop()})")
            24 -> {
              val b = pop()
              val a = pop()
              stack.addLast("atan2($a, $b)")
            }
            29 -> stack.addLast("(${pop()} * 57.29578f)")
            30 -> stack.addLast("(${pop()} * 0.017453292f)")
            46 -> stack.addLast(stack.lastOrNull() ?: unsupported("dup underflow"))
            48 -> {
              val b = pop()
              val a = pop()
              stack.addLast(b)
              stack.addLast(a)
            }
            49 -> {
              val t = pop()
              val b = pop()
              val a = pop()
              stack.addLast("($a + ($b - $a) * $t)")
            }
            // A_DEREF, A_MAX, A_MIN, A_SUM, A_AVG, A_LEN.
            32 -> {
              val index = pop()
              stack.addLast("rcDeref(${popArray()}, $index)")
            }
            33 -> stack.addLast("rcArrayMax(${popArray()})")
            34 -> stack.addLast("rcArrayMin(${popArray()})")
            35 -> stack.addLast("${popArray()}.sum()")
            36 -> stack.addLast("rcArrayAverage(${popArray()})")
            37 -> stack.addLast("${popArray()}.size.toFloat()")
            else -> unsupported("float operator $op")
          }
          continue
        }
        if (payload and 0x700000 == 0x200000) {
          stack.addLast("$ARRAY_MARKER$payload")
          continue
        }
        stack.addLast(float(word, scope))
      }
      if (stack.size != 1) unsupported("float expression leaves ${stack.size} values")
      return pop()
    }

    /** A named integer's parameter, or null when [id] is not one. */
    private fun namedInt(id: Int): String? {
      val variable = named[id]?.takeIf { it.type == RcNamedVariable.INT_TYPE } ?: return null
      val initial = intStates[id] ?: (definitions[id] as? RcIntegerConstant)?.value ?: 0
      return parameter(id, variable, "Int", "$initial")
    }

    /** What the integer state [id] starts from: its named parameter, or its recorded value. */
    fun intStateInitial(id: Int): String = namedInt(id) ?: "${intStates.getValue(id)}"

    fun int(id: Int, scope: Scope): String {
      if (id in intStates) return "i$id.intValue"
      namedInt(id)?.let {
        return it
      }
      return when (val definition = definitions[id]) {
        is RcIntegerConstant -> "${definition.value}"
        is RcIntegerExpression -> scope.local("n$id", "Int") { compileInt(definition, scope) }
        // An integer read of a float, as AndroidX's `getInteger` falls back to the float's value.
        is RcFloatConstant,
        is RcFloatExpression -> "(${floatId(id, scope)}).toInt()"
        is RcColorConstant,
        is RcColorExpression -> "${color(id, scope)}.toArgbInt()"
        else -> unsupported("integer id $id is ${definition?.let { it::class.simpleName }}")
      }
    }

    fun compileInt(expression: RcIntegerExpression, scope: Scope): String {
      val stack = ArrayDeque<String>()
      fun pop() = stack.removeLastOrNull() ?: unsupported("integer expression underflow")
      expression.values.forEachIndexed { index, token ->
        if (!expression.isMarked(index) || token < RcIntegerExpression.OFFSET) {
          stack.addLast(if (expression.isMarked(index)) int(token, scope) else "$token")
          return@forEachIndexed
        }
        when (token) {
          RcIntegerExpression.ADD -> {
            val b = pop()
            val a = pop()
            stack.addLast("($a + $b)")
          }
          RcIntegerExpression.SUB -> {
            val b = pop()
            val a = pop()
            stack.addLast("($a - $b)")
          }
          RcIntegerExpression.MUL -> {
            val b = pop()
            val a = pop()
            stack.addLast("($a * $b)")
          }
          RcIntegerExpression.MOD -> {
            val b = pop()
            val a = pop()
            stack.addLast("(if ($b == 0) 0 else $a % $b)")
          }
          RcIntegerExpression.AND -> {
            val b = pop()
            val a = pop()
            stack.addLast("($a and $b)")
          }
          RcIntegerExpression.OR -> {
            val b = pop()
            val a = pop()
            stack.addLast("($a or $b)")
          }
          RcIntegerExpression.XOR -> {
            val b = pop()
            val a = pop()
            stack.addLast("($a xor $b)")
          }
          RcIntegerExpression.SHL -> {
            val b = pop()
            val a = pop()
            stack.addLast("($a shl $b)")
          }
          RcIntegerExpression.SHR -> {
            val b = pop()
            val a = pop()
            stack.addLast("($a shr $b)")
          }
          RcIntegerExpression.USHR -> {
            val b = pop()
            val a = pop()
            stack.addLast("($a ushr $b)")
          }
          RcIntegerExpression.MIN -> {
            val b = pop()
            val a = pop()
            stack.addLast("min($a, $b)")
          }
          RcIntegerExpression.MAX -> {
            val b = pop()
            val a = pop()
            stack.addLast("max($a, $b)")
          }
          RcIntegerExpression.IFELSE -> {
            val c = pop()
            val b = pop()
            val a = pop()
            stack.addLast("(if ($c > 0) $b else $a)")
          }
          RcIntegerExpression.INCR -> stack.addLast("(${pop()} + 1)")
          RcIntegerExpression.DECR -> stack.addLast("(${pop()} - 1)")
          else -> unsupported("integer operator ${token - RcIntegerExpression.OFFSET}")
        }
      }
      if (stack.size != 1) unsupported("integer expression leaves ${stack.size} values")
      return stack.single()
    }

    fun color(id: Int, scope: Scope): String {
      named[id]?.let { variable ->
        if (variable.type == RcNamedVariable.COLOR_TYPE) {
          val initial =
            (definitions[id] as? RcColorConstant)?.argb
              ?: unsupported("named colour $id has no default")
          return parameter(id, variable, "Color", colorLiteral(initial))
        }
      }
      return when (val definition = definitions[id]) {
        is RcColorConstant -> colorLiteral(definition.argb)
        is RcColorExpression ->
          scope.local("c$id", "Color") {
            when (definition.mode) {
              in RcColorExpression.COLOR_COLOR_INTERPOLATE..RcColorExpression.ID_ID_INTERPOLATE -> {
                val first =
                  if (definition.mode and 1 != 0) color(definition.first, scope)
                  else colorLiteral(definition.first)
                val second =
                  if (definition.mode and 2 != 0) color(definition.second, scope)
                  else colorLiteral(definition.second)
                "rcLerpColor($first, $second, ${float(RcFloatWord(definition.third), scope)})"
              }
              RcColorExpression.ARGB_MODE ->
                "rcArgb(${floatLiteral((definition.modeAndAlpha shr 16) / 1024f)}, " +
                  "${float(RcFloatWord(definition.first), scope)}, ${float(RcFloatWord(definition.second), scope)}, " +
                  "${float(RcFloatWord(definition.third), scope)})"
              RcColorExpression.IDARGB_MODE ->
                "rcArgb(${float(RcFloatWord(0x7fc00000 or (definition.modeAndAlpha ushr 16)), scope)}, " +
                  "${float(RcFloatWord(definition.first), scope)}, ${float(RcFloatWord(definition.second), scope)}, " +
                  "${float(RcFloatWord(definition.third), scope)})"
              else -> unsupported("colour expression mode ${definition.mode}")
            }
          }
        else -> unsupported("colour id $id is ${definition?.let { it::class.simpleName }}")
      }
    }

    /** The player's `applyAccessibilitySemantics`, as a modifier call. */
    private fun semantics(
      operation: RcAccessibilitySemantics,
      scope: Scope,
      hasClick: Boolean,
    ): String {
      val properties = buildList {
        if (operation.contentDescriptionId != 0)
          add("contentDescription = ${text(operation.contentDescriptionId, scope)}")
        if (operation.textId != 0) add("text = AnnotatedString(${text(operation.textId, scope)})")
        if (operation.stateDescriptionId != 0)
          add("stateDescription = ${text(operation.stateDescriptionId, scope)}")
        ROLES[operation.role]?.let { add("role = Role.$it") }
        if (!operation.enabled) add("disabled()")
        if (operation.clickable && !hasClick) add("onClick { false }")
      }
      val body = properties.joinToString("; ")
      return when (operation.mode) {
        RcAccessibilitySemantics.MODE_SET -> ".semantics { $body }"
        RcAccessibilitySemantics.MODE_CLEAR_AND_SET -> ".clearAndSetSemantics { $body }"
        RcAccessibilitySemantics.MODE_MERGE -> ".semantics(mergeDescendants = true) { $body }"
        else -> ""
      }
    }

    fun text(id: Int, scope: Scope): String {
      named[id]?.let { variable ->
        if (variable.type == RcNamedVariable.STRING_TYPE) {
          val initial = (definitions[id] as? RcTextData)?.text ?: ""
          return parameter(id, variable, "String", RcAotLiteralEmitter.stringLiteral(initial))
        }
      }
      return when (val definition = definitions[id]) {
        is RcTextData -> RcAotLiteralEmitter.stringLiteral(definition.text)
        is RcTextMerge ->
          scope.local("t$id", "String") {
            "${text(definition.leftId, scope)} + ${text(definition.rightId, scope)}"
          }
        is RcTextFromFloat -> {
          // `rcFormat` is the player's `RcTextFormatter` modern format, copied into the support
          // file; the legacy and full-format modes are refused.
          if (definition.flags and ((1 shl 10) or (1 shl 12)) != 0)
            unsupported("text format flags ${definition.flags}")
          scope.local("t$id", "String") {
            "rcFormat(${float(definition.value, scope)}, ${definition.digitsBefore}, " +
              "${definition.digitsAfter}, ${definition.flags})"
          }
        }
        is RcTextLookupInt -> {
          val list = idLists[definition.listId] ?: unsupported("text list ${definition.listId}")
          scope.local("t$id", "String") {
            val index = int(definition.indexId, scope)
            buildString {
              append("when ($index) { ")
              list.ids.forEachIndexed { i, textId -> append("$i -> ${text(textId, scope)}; ") }
              append("else -> \"\" }")
            }
          }
        }
        else -> unsupported("text id $id is ${definition?.let { it::class.simpleName }}")
      }
    }

    /** A custom component's config: a text the document declares, which names its renderer. */
    private fun configName(id: Int): String =
      (definitions[id] as? RcTextData)?.takeIf { named[id] == null }?.text
        ?: unsupported("custom component config $id that is not a declared text")

    /**
     * The names generated code declares, which a parameter must never take: it would shadow them or
     * be shadowed by them.
     * - `rc` then a capital or a digit: `rcTime`, the `rcChild0` lambda argument, the `rcCustom0`
     *   locals, the padding locals and the support helpers.
     * - a short prefix and an id: the expression locals `f`/`n`/`c`/`t`, the integer states `i`,
     *   the paths `p`, the font sizes `fs`, the text lines and the size states (`M` for a negative
     *   id).
     * - the fixed locals and receivers: `modifier`, `density`, `size`, `layoutDirection`.
     *
     * A clashing name steps around with a trailing `_`, which none of these patterns match.
     */
    private val generatedName =
      Regex(
        "rc[A-Z0-9][A-Za-z0-9]*|(f|n|c|t|i|p|fs|lines|size)M?[0-9]+|" +
          "modifier|density|size|layoutDirection",
      )

    /**
     * Whether [name] is a parameter already, of either kind (named value or custom renderer), or a
     * name the function body declares. Both allocators check it, whichever comes first.
     */
    private fun parameterNameTaken(name: String): Boolean =
      parameters.values.any { it.name == name } ||
        customs.values.any { it.name == name } ||
        generatedName.matches(name)

    /** The renderer parameter for [config], declared on first use. */
    private fun custom(config: String): String {
      customs.getOrPut(config) {
        var name = rcAotParameterName(config)
        while (parameterNameTaken(name)) name += "_"
        Parameter(
          name,
          "$name: @Composable (RcAotCustomComponent, Modifier) -> Unit = { _, _ -> }",
        )
      }
      return customs.getValue(config).name
    }

    /**
     * `RcAotCustomComponent(…)` for [node]: its properties read as the player's `RcCustomComponent`
     * reads them — the first property of each type decides, and a reference resolves against the
     * document — and each remote child as Compose content the host places.
     *
     * Return channels are refused: they write document state from the host, which only the player
     * keeps.
     */
    private fun customComponent(node: RcLayoutNode.Custom, scope: Scope, depth: Int): String {
      val floats = ArrayList<String>()
      val ints = ArrayList<String>()
      val colors = ArrayList<String>()
      val texts = ArrayList<String>()
      val properties = node.operation.properties.distinctBy { it.type }
      for (property in properties) {
        val type = property.type
        when (property.dataType) {
          RcCustomProperty.FLOAT_PROP -> floats += "$type to ${float(property.floatValue, scope)}"
          RcCustomProperty.INT_PROP -> {
            ints += "$type to ${property.intValue}"
            colors += "$type to ${property.intValue}"
          }
          RcCustomProperty.INT_ID_PROP -> ints += "$type to ${int(property.intValue, scope)}"
          RcCustomProperty.COLOR_PROP -> colors += "$type to ${property.intValue}"
          RcCustomProperty.COLOR_ID_PROP ->
            colors += "$type to ${color(property.intValue, scope)}.toArgbInt()"
          RcCustomProperty.STRING_PROP -> texts += "$type to ${text(property.intValue, scope)}"
          else -> unsupported("custom component property data type ${property.dataType}")
        }
      }
      // Each custom child first, into a local both its content lambda and its customChild read.
      val customChildren =
        node.children.map { child ->
          if (child is RcLayoutNode.Custom) {
            val built = customComponent(child, scope, depth + 1)
            val name = "rcCustom${builtCustomCount++}"
            scope.lines += "val $name: RcAotCustomComponent = $built"
            builtCustoms[child] = name
            name
          } else "null"
        }
      val content = "rcChild$depth"
      val children =
        node.children.map { child ->
          val inner = scope.child()
          emitNode(child, inner, content, ParentKind.BOX)
          buildString {
            append("{ $content: Modifier ->\n")
            inner.lines.forEach { append("  $it\n") }
            append("}")
          }
        }
      fun map(entries: List<String>) =
        if (entries.isEmpty()) "emptyMap()" else entries.joinToString(", ", "mapOf(", ")")
      fun list(type: String, entries: List<String>) =
        if (entries.isEmpty()) "emptyList()"
        else entries.joinToString(",\n", "listOf<$type>(\n", ",\n)")
      return buildString {
        append("RcAotCustomComponent(")
        append(RcAotLiteralEmitter.stringLiteral(configName(node.operation.configId)))
        append(", ${node.componentId}, ")
        append("setOf(${properties.joinToString(", ") { "${it.type}" }}), ")
        append("${map(floats)}, ${map(ints)}, ${map(colors)}, ${map(texts)}, ")
        append("${list("@Composable (Modifier) -> Unit", children)}, ")
        append("${list("RcAotCustomComponent?", customChildren)})")
      }
    }

    private fun parameter(
      id: Int,
      variable: RcNamedVariable,
      type: String,
      default: String,
    ): String {
      parameters.getOrPut(id) {
        var name = rcAotParameterName(variable.name)
        while (parameterNameTaken(name)) name += "_"
        Parameter(name, "$name: $type = $default")
      }
      return parameters.getValue(id).name
    }

    // --- dimensions ----------------------------------------------------------------------------

    /** A dp-typed field: pixels in a legacy or pixel document, dp in a dp one, as a `Dp`. */
    fun dpTyped(word: RcFloatWord, scope: Scope): String {
      val value = float(word, scope)
      return if (header.densityBehavior == RcHeader.DENSITY_BEHAVIOR_DP) "($value).dp"
      else "($value / density).dp"
    }

    /** A dp-typed field in pixels: scaled by the density in a dp document only. */
    fun pixelsTyped(word: RcFloatWord, scope: Scope): String {
      val value = float(word, scope)
      return if (header.densityBehavior == RcHeader.DENSITY_BEHAVIOR_DP) "($value * density)"
      else value
    }

    /** `widthIn` / `heightIn`: dp in legacy and dp documents, pixels in pixel ones. */
    fun constraintDp(word: RcFloatWord, scope: Scope): String {
      if (!word.isNaNEncoded && word.value >= Float.MAX_VALUE) return "Dp.Unspecified"
      // -1 leaves the bound unset, as the player's `applyWidthRange` / `applyHeightRange` read it.
      if (!word.isNaNEncoded && word.value == -1f) return "Dp.Unspecified"
      val value = float(word, scope)
      fun dp(of: String) =
        if (header.densityBehavior == RcHeader.DENSITY_BEHAVIOR_PIXELS) "($of / density).dp"
        else "($of).dp"
      if (!word.isNaNEncoded) return dp(value)
      return "($value).let { v -> if (v == -1f) Dp.Unspecified else ${dp("v")} }"
    }

    // --- layout --------------------------------------------------------------------------------

    fun emitNode(node: RcLayoutNode, scope: Scope, incoming: String, parentKind: ParentKind) {
      val weight = weightModifier(node, parentKind, scope)
      when (node) {
        is RcLayoutNode.Root -> {
          if (node.canvasOperations != null) unsupported("root canvas operations")
          // The player's root wraps its content within the host's constraints and fills only what
          // the host pins (min == max), which a Box does by itself; filling here would take every
          // pixel a Column, a Row or a list offers.
          scope.lines += "Box(${modifiers(node, scope, incoming, fillsByDefault = false)}) {"
          val inner = scope.child()
          node.children.forEach { emitNode(it, inner, "Modifier", ParentKind.BOX) }
          scope.lines += inner.lines.map { "  $it" }
          scope.lines += "}"
        }
        is RcLayoutNode.Box -> {
          val modifier = modifiers(node, scope, "$incoming$weight", fillsByDefault = false)
          val alignment =
            boxAlignment(node.operation.horizontalPositioning, node.operation.verticalPositioning)
          container(
            scope,
            "Box($modifier, contentAlignment = $alignment)",
            node.content?.children.orEmpty(),
            ParentKind.BOX,
          )
        }
        is RcLayoutNode.Row -> {
          val modifier = modifiers(node, scope, "$incoming$weight", fillsByDefault = false)
          // The player's legacy row measures weighted children with no spacing and adds it when it
          // places them, which `spacedBy` does not: refuse rather than size the children apart.
          val spacing = node.operation.spacedBy
          if (
            !header.compositionalMeasure &&
              !(!spacing.isNaNEncoded && spacing.value == 0f) &&
              node.content.children.any { it.modifiers.width?.type == RcDimensionType.WEIGHT }
          )
            unsupported("weighted row with spacing")
          val arrangement =
            arrangement(
              node.operation.horizontalPositioning,
              node.operation.spacedBy,
              scope,
              horizontal = true,
            )
          val alignment =
            when (node.operation.verticalPositioning) {
              2 -> "Alignment.CenterVertically"
              5 -> "Alignment.Bottom"
              else -> "Alignment.Top"
            }
          container(
            scope,
            "Row($modifier, horizontalArrangement = $arrangement, verticalAlignment = $alignment)",
            node.content.children,
            ParentKind.ROW,
          )
        }
        is RcLayoutNode.Column -> {
          val modifier = modifiers(node, scope, "$incoming$weight", fillsByDefault = false)
          val arrangement =
            arrangement(
              node.operation.verticalPositioning,
              node.operation.spacedBy,
              scope,
              horizontal = false,
            )
          val alignment =
            when (node.operation.horizontalPositioning) {
              2 -> "Alignment.CenterHorizontally"
              3 -> "Alignment.End"
              else -> "Alignment.Start"
            }
          container(
            scope,
            "Column($modifier, verticalArrangement = $arrangement, horizontalAlignment = $alignment)",
            node.content.children,
            ParentKind.COLUMN,
          )
        }
        is RcLayoutNode.Canvas -> {
          val modifier = modifiers(node, scope, "$incoming$weight", fillsByDefault = true)
          val content = node.content ?: unsupported("canvas without content")
          if (content.children.isNotEmpty()) unsupported("canvas with component children")
          val ids = listOf(node.componentId, content.componentId).associateWith { "size" }
          val draw = scope.child(ids)
          emitDrawing(content.operations, draw, drawContent = false)
          scope.lines += "Spacer($modifier.drawWithCache {"
          scope.lines += draw.lines.map { "  $it" }
          scope.lines += "  onDrawBehind {"
          scope.lines += draw.draws.map { "    $it" }
          scope.lines += "  }"
          scope.lines += "})"
        }
        is RcLayoutNode.CoreText -> emitText(node, scope, "$incoming$weight")
        is RcLayoutNode.Custom -> {
          // As the player: a Box with the component's modifiers, and the host's renderer inside it
          // at the Box's full size.
          val modifier = modifiers(node, scope, "$incoming$weight", fillsByDefault = false)
          val renderer = custom(configName(node.operation.configId))
          scope.lines += "Box($modifier) {"
          val inner = scope.child()
          val component = builtCustoms[node] ?: customComponent(node, inner, depth = 0)
          inner.lines += "$renderer($component, Modifier.fillMaxSize())"
          scope.lines += inner.lines.map { "  $it" }
          scope.lines += "}"
        }
        else -> unsupported("layout ${node::class.simpleName}")
      }
    }

    private fun container(
      scope: Scope,
      call: String,
      children: List<RcLayoutNode>,
      kind: ParentKind,
    ) {
      val inner = scope.child()
      children.forEach { emitNode(it, inner, "Modifier", kind) }
      if (inner.lines.isEmpty()) {
        scope.lines += "$call {}"
      } else {
        scope.lines += "$call {"
        scope.lines += inner.lines.map { "  $it" }
        scope.lines += "}"
      }
    }

    private fun weightModifier(node: RcLayoutNode, parentKind: ParentKind, scope: Scope): String {
      val dimension =
        when (parentKind) {
          ParentKind.ROW -> node.modifiers.width
          ParentKind.COLUMN -> node.modifiers.height
          ParentKind.BOX -> return ""
        }
      if (
        dimension?.let { (it as? RcWidthModifier)?.type ?: (it as RcHeightModifier).type } !=
          RcDimensionType.WEIGHT
      )
        return ""
      val value =
        when (dimension) {
          is RcWidthModifier -> dimension.value
          is RcHeightModifier -> dimension.value
          else -> return ""
        }
      // The compositional layout (`linearChild`) weighs only a finite, positive weight; anything
      // else measures the child unweighted.
      if (header.compositionalMeasure) {
        if (!value.isNaNEncoded)
          return if (value.value.isFinite() && value.value > 0f) ".weight(${float(value, scope)})"
          else ""
        val weight = float(value, scope)
        return ".then(($weight).let { w -> if (w.isFinite() && w > 0f) Modifier.weight(w) else Modifier })"
      }
      // The player's legacy `rcChildWeight`: NaN leaves the child unweighted, and Compose throws on
      // a weight that is not positive, so it becomes the smallest positive one.
      if (!value.isNaNEncoded)
        return when {
          value.value.isNaN() -> ""
          value.value <= 0f -> ".weight(Float.MIN_VALUE)"
          else -> ".weight(${float(value, scope)})"
        }
      val weight = float(value, scope)
      return ".then(($weight).let { w -> if (w.isNaN()) Modifier else Modifier.weight(w.coerceAtLeast(Float.MIN_VALUE)) })"
    }

    private fun boxAlignment(horizontal: Int, vertical: Int): String {
      val h = if (horizontal in 1..3) horizontal else 1
      val v = if (vertical == 2 || vertical == 4 || vertical == 5) vertical else 4
      val row =
        when (v) {
          4 -> "Top"
          2 -> "Center"
          else -> "Bottom"
        }
      val column =
        when (h) {
          1 -> "Start"
          2 -> if (row == "Center") "" else "Center"
          else -> "End"
        }
      return "Alignment.$row$column"
    }

    private fun arrangement(
      positioning: Int,
      spacing: RcFloatWord,
      scope: Scope,
      horizontal: Boolean,
    ): String {
      // The main-axis values each layout handles, as the player's `androidXRowMainPosition` and
      // `androidXColumnMainPosition` normalise them: a row has no BOTTOM (5) and a column no END
      // (3), and anything a layout does not handle is its origin.
      val positioning =
        if (horizontal) positioning.takeIf { it in 1..3 || it in 6..8 } ?: 1
        else positioning.takeIf { it == 2 || it in 4..8 } ?: 4
      val gap =
        when {
          !spacing.isNaNEncoded && spacing.value == 0f -> null
          // The compositional layout measures with no gap for a spacing that is negative or not
          // finite (`effectiveSpacing`).
          header.compositionalMeasure && !spacing.isNaNEncoded && !(spacing.value > 0f) -> null
          header.compositionalMeasure ->
            "(${dpTyped(spacing, scope)}).let { if (it.value > 0f && it.value.isFinite()) it else 0.dp }"
          else -> dpTyped(spacing, scope)
        }
      val start = if (horizontal) "Start" else "Top"
      val end = if (horizontal) "End" else "Bottom"
      val base =
        when (positioning) {
          2 -> "Arrangement.Center"
          3,
          5 -> "Arrangement.$end"
          // The player adds spacedBy on top of the distributed gap (`arrangeLinear`), which no
          // stock Arrangement does: refuse the combination rather than place children elsewhere.
          // A single child is centred by the player's legacy `arrangeLinear` and starts in its
          // compositional layout, as the stock arrangement places it.
          6 ->
            if (gap == null)
              return if (header.compositionalMeasure) "Arrangement.SpaceBetween"
              else "RcSpaceBetween"
            else unsupported("spacing with SPACE_BETWEEN")
          7 ->
            if (gap == null) return "Arrangement.SpaceEvenly"
            else unsupported("spacing with SPACE_EVENLY")
          8 ->
            if (gap == null) return "Arrangement.SpaceAround"
            else unsupported("spacing with SPACE_AROUND")
          else -> "Arrangement.$start"
        }
      if (gap == null) return base
      val alignment =
        when (positioning) {
          2 -> if (horizontal) "Alignment.CenterHorizontally" else "Alignment.CenterVertically"
          3,
          5 -> if (horizontal) "Alignment.End" else "Alignment.Bottom"
          else -> if (horizontal) "Alignment.Start" else "Alignment.Top"
        }
      return "Arrangement.spacedBy($gap, $alignment)"
    }

    /**
     * The modifier chain, in the document's order. A layout with no width (or height) is
     * wrap-content in Compose already; a canvas ([fillsByDefault]) fills each missing dimension
     * first, as the player's `fillMissingDimensions` does.
     */
    private fun modifiers(
      node: RcLayoutNode,
      scope: Scope,
      incoming: String,
      fillsByDefault: Boolean,
    ): String {
      val chain = StringBuilder(incoming)
      val canvas =
        when (node) {
          is RcLayoutNode.Box -> node.canvasOperations
          is RcLayoutNode.Row -> node.canvasOperations
          is RcLayoutNode.Column -> node.canvasOperations
          is RcLayoutNode.Canvas -> node.canvasOperations
          else -> null
        }
      val contentId =
        when (node) {
          is RcLayoutNode.Box -> node.content?.componentId
          is RcLayoutNode.Row -> node.content.componentId
          is RcLayoutNode.Column -> node.content.componentId
          is RcLayoutNode.Canvas -> node.content?.componentId
          else -> null
        }
      val modifiers = node.modifiers
      if (modifiers.scrolls.isNotEmpty()) unsupported("scroll modifier")
      if (modifiers.touchActions.isNotEmpty()) unsupported("touch actions")
      if (modifiers.layoutComputes.isNotEmpty()) unsupported("layout compute")
      if (fillsByDefault && modifiers.width == null) chain.append(".fillMaxWidth()")
      if (fillsByDefault && modifiers.height == null) chain.append(".fillMaxHeight()")
      if (node.componentId in measured)
        chain.append(".onSizeChanged { ${sizeState(node.componentId)}.value = it }")
      // Consecutive paddings are one run, its edges summed in pixels and rounded together, as the
      // player's padding run is; a press handler written between them ends the run.
      val paddingRuns = LinkedHashMap<Int, List<String>>()
      run {
        var index = 0
        while (index < modifiers.ordered.size) {
          if (modifiers.ordered[index] !is RcPaddingModifier) {
            index++
            continue
          }
          val start = index
          val edges = MutableList(4) { mutableListOf<String>() }
          while (index < modifiers.ordered.size) {
            if (index > start && modifiers.pressHandlerPosition == index) break
            val padding = modifiers.ordered[index] as? RcPaddingModifier ?: break
            listOf(padding.left, padding.top, padding.right, padding.bottom).forEachIndexed {
              side,
              word ->
              edges[side] += pixelsTyped(word, scope)
            }
            index++
          }
          paddingRuns[start] = edges.map { it.joinToString(" + ") }
        }
      }
      /**
       * The canvas stream, last in the chain. Like the player's `applyCanvasOperations` it undoes
       * the paddings before it, each rounded to whole pixels as `padding` lays it out: the stream
       * draws at the component's full bounds, and the content it draws goes back inside them.
       */
      fun drawCanvas(operations: List<RcLinkedNode>) {
        val paddings = paddingRuns.values
        fun inset(edge: (List<String>) -> String) = paddings.joinToString(" + ") { edge(it) }
        val size = if (paddings.isEmpty()) "size" else "rcFull"
        val sizes = listOfNotNull(node.componentId, contentId).associateWith { size }
        val draw = scope.child(sizes)
        emitDrawing(operations, draw, drawContent = true)
        chain.append(".drawWithCache {\n")
        if (paddings.isNotEmpty()) {
          // The run's first horizontal edge is the start: the physical right in a right-to-left
          // layout, as `padding(start, ...)` places it and the player's `applyCanvasOperations`
          // swaps it.
          chain.append("  val rcStart = (${inset { "rcPaddingStart(${it[0]})" }}).toFloat()\n")
          chain.append(
            "  val rcEnd = (${inset { "rcPaddingEnd(${it[0]}, ${it[2]})" }}).toFloat()\n",
          )
          chain.append("  val rcRtl = layoutDirection == LayoutDirection.Rtl\n")
          chain.append("  val rcLeft = if (rcRtl) rcEnd else rcStart\n")
          chain.append("  val rcRight = if (rcRtl) rcStart else rcEnd\n")
          chain.append("  val rcTop = (${inset { "rcPaddingStart(${it[1]})" }}).toFloat()\n")
          chain.append(
            "  val rcBottom = (${inset { "rcPaddingEnd(${it[1]}, ${it[3]})" }}).toFloat()\n",
          )
          chain.append(
            "  val rcFull = Size(size.width + rcLeft + rcRight, size.height + rcTop + rcBottom)\n",
          )
        }
        draw.lines.forEach { chain.append("  ").append(it).append('\n') }
        chain.append("  onDrawWithContent {\n")
        if (paddings.isEmpty()) {
          draw.draws.forEach { chain.append("    ").append(it).append('\n') }
        } else {
          chain.append("    translate(-rcLeft, -rcTop) {\n")
          draw.draws.forEach {
            val line =
              it.replace(
                "drawContent()",
                "translate(rcLeft, rcTop) { this@onDrawWithContent.drawContent() }",
              )
            chain.append("      ").append(line).append('\n')
          }
          chain.append("    }\n")
        }
        chain.append("  }\n}")
      }
      // The click blocks are containers beside `ordered`, applied together at
      // `pressHandlerPosition`. Unlike the player, a tap here runs every one, not just the
      // innermost.
      fun clicks() {
        if (modifiers.clicks.isEmpty()) return
        // Long presses and double taps go through the player's multi-click dispatch; a single tap
        // is a click once there is no double tap to tell it from.
        modifiers.clicks
          .firstOrNull { it.type == RcClickActionType.LONG || it.type == RcClickActionType.DOUBLE }
          ?.let { unsupported("click type ${it.type}") }
        val body = modifiers.clicks.joinToString("; ") { actions(it) }
        chain.append(".clickable(interactionSource = null, indication = null) { $body }")
      }
      // The canvas stream paints after every modifier, inside the clips, at the component's full
      // bounds, wherever its marker is (`applyCanvasOperations`). Without a CANVAS_OPERATIONS block
      // the runtime hands over every direct operation of the component, the modifiers included,
      // and a closing DRAW_CONTENT: those are applied as modifiers, not drawn.
      val applied = (modifiers.ordered + modifiers.accessibility).toSet()
      val drawing =
        canvas
          ?.filterNot { it is RcLinkedNode.Operation && it.operation in applied }
          ?.takeIf { operations ->
            operations.any {
              !(it is RcLinkedNode.Operation && it.operation.opcode == RcOpcodes.DRAW_CONTENT)
            }
          }
      modifiers.ordered.forEachIndexed { index, operation ->
        if (modifiers.pressHandlerPosition == index) clicks()
        when (operation) {
          is RcWidthModifier ->
            when (operation.type) {
              RcDimensionType.EXACT -> chain.append(".width(${dpTyped(operation.value, scope)})")
              RcDimensionType.EXACT_DP ->
                chain.append(".width((${float(operation.value, scope)}).dp)")
              RcDimensionType.FILL,
              RcDimensionType.FILL_PARENT_MAX_WIDTH ->
                chain.append(".fillMaxWidth(${fraction(operation.value, scope)})")
              RcDimensionType.WRAP,
              RcDimensionType.WEIGHT -> Unit
              else -> unsupported("width type ${operation.type}")
            }
          is RcHeightModifier ->
            when (operation.type) {
              RcDimensionType.EXACT -> chain.append(".height(${dpTyped(operation.value, scope)})")
              RcDimensionType.EXACT_DP ->
                chain.append(".height((${float(operation.value, scope)}).dp)")
              RcDimensionType.FILL,
              RcDimensionType.FILL_PARENT_MAX_HEIGHT ->
                chain.append(".fillMaxHeight(${fraction(operation.value, scope)})")
              RcDimensionType.WRAP,
              RcDimensionType.WEIGHT -> Unit
              else -> unsupported("height type ${operation.type}")
            }
          is RcWidthInModifier ->
            chain.append(
              ".widthIn(${constraintDp(operation.minimum, scope)}, ${constraintDp(operation.maximum, scope)})",
            )
          is RcHeightInModifier ->
            chain.append(
              ".heightIn(${constraintDp(operation.minimum, scope)}, ${constraintDp(operation.maximum, scope)})",
            )
          is RcPaddingModifier ->
            paddingRuns[index]?.let { (left, top, right, bottom) ->
              chain.append(".rcPadding($left, $top, $right, $bottom, density)")
            }
          is RcRoundedClipRectModifier ->
            chain.append(
              ".clip(RoundedCornerShape(${dpTyped(operation.topStart, scope)}, ${dpTyped(operation.topEnd, scope)}, " +
                "${dpTyped(operation.bottomEnd, scope)}, ${dpTyped(operation.bottomStart, scope)}))",
            )
          RcClipRectModifier -> chain.append(".clipToBounds()")
          is RcAccessibilitySemantics ->
            chain.append(semantics(operation, scope, hasClick = node.modifiers.clicks.isNotEmpty()))
          is RcNoArg ->
            when (operation.opcode) {
              // Drawn after every modifier below, not at its marker.
              RcOpcodes.MODIFIER_DRAW_CONTENT -> Unit
              else -> unsupported("modifier opcode ${operation.opcode}")
            }
          else -> unsupported("modifier ${operation::class.simpleName}")
        }
      }
      if (drawing != null) drawCanvas(drawing)
      if (
        modifiers.pressHandlerPosition == null ||
          modifiers.pressHandlerPosition == modifiers.ordered.size
      )
        clicks()
      if (contentId != null && contentId in measured)
        chain.append(".onSizeChanged { ${sizeState(contentId)}.value = it }")
      return chain.toString()
    }

    private fun fraction(value: RcFloatWord, scope: Scope): String {
      // The plain NaN means "not given": a full fill, as the player's `fillFraction` reads it.
      if (value.bits == Float.NaN.toRawBits()) return ""
      if (!value.isNaNEncoded && value.value == 1f) return ""
      return float(value, scope)
    }

    private fun actions(block: RcClickActionBlock): String =
      block.children.joinToString("; ") { child ->
        val operation =
          (child as? RcLinkedNode.Operation)?.operation ?: unsupported("nested click action")
        when (operation) {
          is RcValueIntegerExpressionChangeAction -> {
            val expression =
              definitions[operation.expressionId.toInt()] as? RcIntegerExpression
                ?: return@joinToString ""
            // An action evaluates against the state at the click, so its expression is inlined
            // here rather than read from a local captured at composition.
            val scope = Scope(null, emptyMap())
            val value = compileInt(expression, scope)
            (scope.lines + "i${operation.targetValueId.toInt()}.intValue = $value").joinToString(
              "; ",
            )
          }
          is RcTextData -> ""
          else -> unsupported("click action ${operation::class.simpleName}")
        }
      }

    // --- text --------------------------------------------------------------------------------

    private fun emitText(node: RcLayoutNode.CoreText, scope: Scope, incoming: String) {
      val modifier = modifiers(node, scope, incoming, fillsByDefault = false)
      val properties = node.resolvedStyle
      // Only the properties this emitter implements: any other one the player reads (font family,
      // autosize, ...) would be dropped silently, so the document falls back to the player instead.
      // A boolean left false is its default and changes nothing.
      properties
        .firstOrNull {
          it.id !in TEXT_PROPERTIES && !(it is RcTextStyleProperty.BooleanValue && !it.value)
        }
        ?.let { unsupported("text property ${it.id}") }
      val text = text(node.operation.textId, scope)
      val fontSize = floatProperty(properties, 5) ?: RcFloatWord.literal(36f)
      val fontPx =
        "rcTextSize(" +
          (if (fontSize.isNaNEncoded || header.densityBehavior != RcHeader.DENSITY_BEHAVIOR_DP)
            float(fontSize, scope)
          else "${float(fontSize, scope)} * density") +
          ")"
      val colorId = intProperty(properties, 4)
      val color =
        if (colorId == null || colorId == -1)
          colorLiteral(intProperty(properties, 3) ?: 0xff000000.toInt())
        else color(colorId, scope)
      val weight = floatProperty(properties, 7)?.let { float(it, scope) } ?: "400f"
      // A spacing or line height that does not resolve to a finite value is unset, as the player's
      // `finiteOr` reads it.
      fun finite(id: Int, default: String) =
        floatProperty(properties, id)?.let { "rcFiniteOr(${float(it, scope)}, $default)" }
          ?: default
      val letterSpacing = finite(12, "0f")
      val lineMultiplier = finite(14, "1f")
      val lineAdd = finite(13, "0f")
      val overflow = intProperty(properties, 10) ?: RcTextLayout.OVERFLOW_CLIP
      val maxLines = intProperty(properties, 11) ?: Int.MAX_VALUE
      val overflowCode =
        when (overflow) {
          RcTextLayout.OVERFLOW_VISIBLE -> "TextOverflow.Visible"
          RcTextLayout.OVERFLOW_ELLIPSIS -> "TextOverflow.Ellipsis"
          RcTextLayout.OVERFLOW_START_ELLIPSIS -> "TextOverflow.StartEllipsis"
          RcTextLayout.OVERFLOW_MIDDLE_ELLIPSIS -> "TextOverflow.MiddleEllipsis"
          else -> "TextOverflow.Clip"
        }
      // A multi-line clip keeps every line, as AndroidX's CoreText does (`androidXMaxLines`).
      val effectiveMaxLines =
        if (
          maxLines > 1 &&
            (overflow == RcTextLayout.OVERFLOW_CLIP || overflow == RcTextLayout.OVERFLOW_VISIBLE)
        )
          Int.MAX_VALUE
        else maxLines
      val align =
        if (intProperty(properties, 17) == 1) "TextAlign.Justify"
        else
          when (RcTextLayout.alignmentOf(intProperty(properties, 9) ?: RcTextLayout.ALIGN_LEFT)) {
            RcTextLayout.ALIGN_LEFT -> "TextAlign.Left"
            RcTextLayout.ALIGN_RIGHT -> "TextAlign.Right"
            RcTextLayout.ALIGN_CENTER -> "TextAlign.Center"
            RcTextLayout.ALIGN_END -> "TextAlign.End"
            else -> "TextAlign.Start"
          }
      val fontSp = scope.local("fs${node.componentId}", "Float") { fontPx }
      val features = fontFeatures(properties, scope)
      val lines =
        "lines${if (node.componentId < 0) "M${-node.componentId}" else "${node.componentId}"}"
      scope.lines += "val $lines = remember { RcTextLines() }"
      scope.lines += "BasicText("
      scope.lines += "  text = $text,"
      scope.lines += "  modifier = $modifier.rcFitToLines($lines),"
      scope.lines += "  onTextLayout = { $lines.result = it },"
      scope.lines += "  style = TextStyle("
      scope.lines += "    color = $color,"
      scope.lines += "    fontSize = with(LocalDensity.current) { ($fontSp).toSp() },"
      scope.lines += "    fontWeight = FontWeight(rcFontWeight($weight)),"
      fontFamily(intProperty(properties, 8))?.let { scope.lines += "    fontFamily = $it," }
      if (intProperty(properties, 6) == 1) scope.lines += "    fontStyle = FontStyle.Italic,"
      scope.lines += "    letterSpacing = ($letterSpacing).em,"
      if (lineMultiplier != "1f" || lineAdd != "0f") {
        scope.lines +=
          "    lineHeight = with(LocalDensity.current) { ($fontSp * $lineMultiplier + $lineAdd).toSp() },"
      }
      scope.lines += "    textAlign = $align,"
      if (features != null)
        scope.lines += "    fontFeatureSettings = ${RcAotLiteralEmitter.stringLiteral(features)},"
      scope.lines +=
        "    lineHeightStyle = LineHeightStyle(LineHeightStyle.Alignment.Center, LineHeightStyle.Trim.Both),"
      scope.lines += "  ),"
      scope.lines += "  overflow = $overflowCode,"
      if (effectiveMaxLines != Int.MAX_VALUE && effectiveMaxLines > 0)
        scope.lines += "  maxLines = $effectiveMaxLines,"
      scope.lines += ")"
    }

    /**
     * The OpenType features in CoreText's axis list (properties 20 and 21), as
     * `fontFeatureSettings`. A variation axis other than the weight, which is applied as the
     * weight, is refused: the default font family has no variable instance to apply it to.
     */
    /**
     * Property 8 as `rcResolveTypeface` draws it when no host typeface loader knows the name: the
     * generic families map to Compose's, and any other name (`google:…`, a host font) to the
     * default family. A font the document embeds is refused, since only the player loads it.
     */
    private fun fontFamily(id: Int?): String? {
      if (id == null || id == -1) return null
      val name =
        (definitions[id] as? RcTextData)?.text?.lowercase() ?: unsupported("font family id $id")
      return when (name) {
        "default" -> null
        "sans-serif" -> "FontFamily.SansSerif"
        "serif" -> "FontFamily.Serif"
        "monospace" -> "FontFamily.Monospace"
        else ->
          if (document.operations.any { it is RcFontData && it.fontId == id })
            unsupported("embedded font $name")
          else null
      }
    }

    private fun fontFeatures(properties: List<RcTextStyleProperty>, scope: Scope): String? {
      val tags =
        properties.firstNotNullOfOrNull {
          (it as? RcTextStyleProperty.IntArrayValue)?.takeIf { p -> p.id == 20 }?.values
        } ?: return null
      val values =
        properties
          .firstNotNullOfOrNull {
            (it as? RcTextStyleProperty.FloatArrayValue)?.takeIf { p -> p.id == 21 }?.values
          }
          .orEmpty()
      val features = mutableListOf<String>()
      tags.forEachIndexed { index, tagId ->
        val tag = (definitions[tagId] as? RcTextData)?.text ?: unsupported("font axis tag $tagId")
        val value =
          values.getOrNull(index)?.takeIf { !it.isNaNEncoded }?.value
            ?: unsupported("font axis value for $tag")
        when {
          tag == "wght" -> Unit
          tag.length == 4 && tag !in REGISTERED_AXES && tag[0] in 'a'..'z' ->
            features += if (value == 1f) tag else "$tag ${value.toInt()}"
          else -> unsupported("font variation axis $tag")
        }
      }
      return features.joinToString(", ").ifEmpty { null }
    }

    private fun floatProperty(properties: List<RcTextStyleProperty>, id: Int): RcFloatWord? =
      properties.firstNotNullOfOrNull {
        (it as? RcTextStyleProperty.FloatValue)?.takeIf { p -> p.id == id }?.value
      }

    private fun intProperty(properties: List<RcTextStyleProperty>, id: Int): Int? =
      properties.firstNotNullOfOrNull {
        (it as? RcTextStyleProperty.IntValue)?.takeIf { p -> p.id == id }?.value
      }

    // --- drawing -----------------------------------------------------------------------------

    private class Paint(
      var color: String = "Color.Black",
      var stroke: Boolean = false,
      // `RcPaintState`'s width: one unit, which a transform scales, not a hairline.
      var strokeWidth: String = "1f",
      var cap: String = "StrokeCap.Butt",
      var join: String = "StrokeJoin.Miter",
      var miter: String = "4f",
      var colorFilter: String = "null",
      var blendMode: String = "BlendMode.SrcOver",
    )

    /** AndroidX's blend-mode numbering. */
    private fun blendMode(value: Int): String =
      "BlendMode." + (BLEND_MODES.getOrNull(value) ?: "SrcOver")

    private fun emitDrawing(operations: List<RcLinkedNode>, scope: Scope, drawContent: Boolean) {
      val paint = Paint()
      var drewContent = false
      for (node in operations) {
        val operation =
          (node as? RcLinkedNode.Operation)?.operation
            ?: unsupported("nested drawing ${node::class.simpleName}")
        when (operation) {
          is RcComponentValue,
          is RcFloatConstant,
          is RcFloatExpression,
          is RcColorConstant,
          is RcColorExpression,
          is RcColorAttribute,
          is RcNamedVariable,
          is RcIntegerConstant,
          is RcIntegerExpression,
          is RcTextData -> Unit
          is RcPaintData -> applyPaint(operation, paint, scope)
          is RcPathData -> Unit
          is RcIdOperation ->
            when (operation.opcode) {
              RcOpcodes.DRAW_PATH -> {
                val path =
                  operations.firstNotNullOfOrNull {
                    ((it as? RcLinkedNode.Operation)?.operation as? RcPathData)?.takeIf { p ->
                      p.id == operation.id
                    }
                  }
                    ?: (document.operations.firstOrNull {
                      it is RcPathData && it.id == operation.id
                    } as? RcPathData)
                    ?: unsupported("path ${operation.id}")
                val name = path(path, scope)
                scope.draws +=
                  "drawPath($name, ${paint.color}, style = ${style(paint)}, colorFilter = ${paint.colorFilter}, blendMode = ${paint.blendMode})"
              }
              else -> unsupported("draw opcode ${operation.opcode}")
            }
          is RcNoArg ->
            when (operation.opcode) {
              RcOpcodes.MATRIX_SAVE -> scope.draws += "drawContext.canvas.save()"
              RcOpcodes.MATRIX_RESTORE -> scope.draws += "drawContext.canvas.restore()"
              RcOpcodes.DRAW_CONTENT -> {
                if (!drawContent) unsupported("DRAW_CONTENT in a canvas")
                scope.draws += "drawContent()"
                drewContent = true
              }
              else -> unsupported("drawing opcode ${operation.opcode}")
            }
          is RcDraw4 -> {
            val a = float(operation.first, scope)
            val b = float(operation.second, scope)
            val c = float(operation.third, scope)
            val d = float(operation.fourth, scope)
            when (operation.opcode) {
              RcOpcodes.DRAW_RECT ->
                scope.draws +=
                  "drawRect(${paint.color}, Offset($a, $b), Size($c - $a, $d - $b), style = ${style(paint)}, colorFilter = ${paint.colorFilter}, blendMode = ${paint.blendMode})"
              RcOpcodes.MATRIX_SCALE ->
                scope.draws +=
                  "drawContext.transform.scale($a, $b, ${pivot(operation.third, c, d)})"
              RcOpcodes.DRAW_LINE ->
                scope.draws +=
                  "drawLine(${paint.color}, Offset($a, $b), Offset($c, $d), ${paint.strokeWidth}, ${paint.cap}, colorFilter = ${paint.colorFilter}, blendMode = ${paint.blendMode})"
              else -> unsupported("draw4 opcode ${operation.opcode}")
            }
          }
          is RcTransform2 -> {
            if (operation.opcode != RcOpcodes.MATRIX_TRANSLATE)
              unsupported("transform opcode ${operation.opcode}")
            scope.draws +=
              "drawContext.transform.translate(${float(operation.first, scope)}, ${float(operation.second, scope)})"
          }
          is RcDraw3 -> {
            if (operation.opcode == RcOpcodes.MATRIX_ROTATE) {
              val b = float(operation.second, scope)
              val c = float(operation.third, scope)
              scope.draws +=
                "drawContext.transform.rotate(${float(operation.first, scope)}, ${pivot(operation.second, b, c)})"
              continue
            }
            if (operation.opcode != RcOpcodes.DRAW_CIRCLE)
              unsupported("draw3 opcode ${operation.opcode}")
            scope.draws +=
              "drawCircle(${paint.color}, ${float(operation.third, scope)}, Offset(${float(operation.first, scope)}, ${float(operation.second, scope)}), style = ${style(paint)}, colorFilter = ${paint.colorFilter}, blendMode = ${paint.blendMode})"
          }
          is RcDraw6 -> {
            val a = float(operation.first, scope)
            val b = float(operation.second, scope)
            val c = float(operation.third, scope)
            val d = float(operation.fourth, scope)
            if (operation.opcode == RcOpcodes.DRAW_ARC) {
              scope.draws +=
                "drawArc(${paint.color}, ${float(operation.fifth, scope)}, ${float(operation.sixth, scope)}, false, Offset($a, $b), Size($c - $a, $d - $b), style = ${style(paint)}, colorFilter = ${paint.colorFilter}, blendMode = ${paint.blendMode})"
              continue
            }
            if (operation.opcode != RcOpcodes.DRAW_ROUND_RECT)
              unsupported("draw6 opcode ${operation.opcode}")
            scope.draws +=
              "drawRoundRect(${paint.color}, Offset($a, $b), Size($c - $a, $d - $b), CornerRadius(${float(operation.fifth, scope)}, ${float(operation.sixth, scope)}), style = ${style(paint)}, colorFilter = ${paint.colorFilter}, blendMode = ${paint.blendMode})"
          }
          // Declared up front (see `arrays`); drawing it does nothing.
          is RcFloatList -> Unit
          else -> unsupported("drawing ${operation::class.simpleName}")
        }
      }
      if (drawContent && !drewContent) scope.draws += "drawContent()"
    }

    /** AndroidX encodes an omitted pivot as NaN in its first coordinate. */
    private fun pivot(first: RcFloatWord, x: String, y: String): String =
      if (x == "Float.NaN") "Offset.Zero"
      else if (first.referencedId == null) "Offset($x, $y)"
      else "(if (($x).isNaN()) Offset.Zero else Offset($x, $y))"

    private fun style(paint: Paint): String =
      if (paint.stroke)
        "Stroke(${paint.strokeWidth}, miter = ${paint.miter}, cap = ${paint.cap}, join = ${paint.join})"
      else "Fill"

    private fun applyPaint(operation: RcPaintData, paint: Paint, scope: Scope) {
      var index = 0
      val words = operation.words
      while (index < words.size) {
        val command = words[index++]
        when (command and 0xffff) {
          4 -> paint.color = colorLiteral(words[index++])
          19 -> paint.color = color(words[index++], scope)
          5 -> paint.strokeWidth = float(RcFloatWord(words[index++]), scope)
          6 -> paint.miter = float(RcFloatWord(words[index++]), scope)
          7 ->
            paint.cap =
              when (command ushr 16) {
                1 -> "StrokeCap.Round"
                2 -> "StrokeCap.Square"
                else -> "StrokeCap.Butt"
              }
          8 -> paint.stroke = command ushr 16 == 1
          15 ->
            paint.join =
              when (command ushr 16) {
                1 -> "StrokeJoin.Round"
                2 -> "StrokeJoin.Bevel"
                else -> "StrokeJoin.Miter"
              }
          1 -> index++ // text size: no canvas text in this subset
          16 -> index++ // typeface: no canvas text in this subset
          23 -> if (command ushr 16 != 0) unsupported("font axes on a paint")
          9 -> if (words[index++] != 0) unsupported("shader")
          10,
          14,
          17 -> Unit // sampling and anti-alias hints
          18 -> paint.blendMode = blendMode(command ushr 16)
          21 -> paint.colorFilter = "null"
          13 ->
            paint.colorFilter =
              "ColorFilter.tint(${colorLiteral(words[index++])}, ${blendMode(command ushr 16)})"
          20 ->
            paint.colorFilter =
              "ColorFilter.tint(${color(words[index++], scope)}, ${blendMode(command ushr 16)})"
          12 -> unsupported("paint alpha")
          else -> unsupported("paint command ${command and 0xffff}")
        }
      }
    }

    /** A path as a local `Path` built from its (possibly size-dependent) coordinates. */
    private fun path(data: RcPathData, scope: Scope): String {
      val key = "p${data.id}"
      scope.lookup(key)?.let {
        return it
      }
      val words = data.words
      var index = 0
      val calls = mutableListOf<String>()
      fun arg() = float(words[index++], scope)
      // The current point, which a conic needs and a common `Path` cannot report.
      var lastX = "0f"
      var lastY = "0f"
      var contourX = "0f"
      var contourY = "0f"
      while (index < words.size) {
        val command = words[index++].bits and 0x3fffff
        when (command) {
          10 -> {
            lastX = arg()
            lastY = arg()
            contourX = lastX
            contourY = lastY
            calls += "moveTo($lastX, $lastY)"
          }
          11 -> {
            index += 2
            lastX = arg()
            lastY = arg()
            calls += "lineTo($lastX, $lastY)"
          }
          12 -> {
            index += 2
            val c = "${arg()}, ${arg()}"
            lastX = arg()
            lastY = arg()
            calls += "quadraticTo($c, $lastX, $lastY)"
          }
          13 -> {
            index += 2
            val cx = arg()
            val cy = arg()
            val x = arg()
            val y = arg()
            calls += "rcConicTo($lastX, $lastY, $cx, $cy, $x, $y, ${arg()})"
            lastX = x
            lastY = y
          }
          14 -> {
            index += 2
            val c = "${arg()}, ${arg()}, ${arg()}, ${arg()}"
            lastX = arg()
            lastY = arg()
            calls += "cubicTo($c, $lastX, $lastY)"
          }
          15 -> {
            calls += "close()"
            lastX = contourX
            lastY = contourY
          }
          16 -> break
          else -> unsupported("path command $command")
        }
      }
      val name = key
      scope.lines += "val $name = Path().apply {"
      calls.forEach { scope.lines += "  $it" }
      scope.lines += "}"
      scope.locals[key] = name
      return name
    }
  }

  private const val FLOAT_OP_OFFSET = 0x310000

  /** What a float list's word pushes while an expression compiles, before its array id. */
  private const val ARRAY_MARKER = "\u0000array:"

  private val REGISTERED_AXES = setOf("wght", "wdth", "ital", "slnt", "opsz")

  /** `androidXSemanticsRole`: the protocol's role codes as Compose `Role` names. */
  private val ROLES =
    mapOf(
      RcAccessibilitySemantics.ROLE_BUTTON to "Button",
      RcAccessibilitySemantics.ROLE_CHECKBOX to "Checkbox",
      RcAccessibilitySemantics.ROLE_SWITCH to "Switch",
      RcAccessibilitySemantics.ROLE_RADIO_BUTTON to "RadioButton",
      RcAccessibilitySemantics.ROLE_TAB to "Tab",
      RcAccessibilitySemantics.ROLE_IMAGE to "Image",
      RcAccessibilitySemantics.ROLE_DROPDOWN_LIST to "DropdownList",
      RcAccessibilitySemantics.ROLE_PICKER to "ValuePicker",
      RcAccessibilitySemantics.ROLE_CAROUSEL to "Carousel",
    )

  /**
   * CoreText style properties [emitText] implements: 1 style id, 3/4 colour, 5 size, 6 style, 7
   * weight, 8 generic family, 9 alignment, 10 overflow, 11 max lines, 12 letter spacing, 13/14 line
   * height, 17 justify, 20/21 font axes, 24 parent style.
   */
  private val TEXT_PROPERTIES = setOf(1, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 17, 20, 21, 24)

  private val BLEND_MODES =
    listOf(
      "Clear",
      "Src",
      "Dst",
      "SrcOver",
      "DstOver",
      "SrcIn",
      "DstIn",
      "SrcOut",
      "DstOut",
      "SrcAtop",
      "DstAtop",
      "Xor",
      "Plus",
      "Modulate",
      "Screen",
      "Overlay",
      "Darken",
      "Lighten",
      "ColorDodge",
      "ColorBurn",
      "Hardlight",
      "Softlight",
      "Difference",
      "Exclusion",
      "Multiply",
      "Hue",
      "Saturation",
      "Color",
      "Luminosity",
    )

  private fun unsupported(reason: String): Nothing = throw RcAotUnsupportedValue(reason)

  private fun floatLiteral(value: Float): String =
    when {
      value.isNaN() -> "Float.NaN"
      value == Float.POSITIVE_INFINITY -> "Float.POSITIVE_INFINITY"
      value == Float.NEGATIVE_INFINITY -> "Float.NEGATIVE_INFINITY"
      else -> RcAotLiteralEmitter.floatLiteral(value)
    }

  private fun colorLiteral(argb: Int): String =
    "Color(0x${argb.toUInt().toString(16).padStart(8, '0').uppercase()}.toInt())"
}

/** `USER:WearM3.onPrimary` → `onPrimary`. */
internal fun rcAotParameterName(name: String): String {
  val last = name.substringAfterLast(':').substringAfterLast('.')
  val words = last.split(Regex("[^A-Za-z0-9]+")).filter { it.isNotEmpty() }
  if (words.isEmpty()) return "value"
  val joined =
    words.first().replaceFirstChar { it.lowercaseChar() } +
      words.drop(1).joinToString("") { it.replaceFirstChar { c -> c.uppercaseChar() } }
  return if (joined.first().isDigit()) "v$joined" else joined
}
