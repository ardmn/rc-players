package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.clickable
import androidx.compose.foundation.indication
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.center
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.addOutline
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.inset
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.Measurable
import androidx.compose.ui.layout.MeasureScope
import androidx.compose.ui.layout.Placeable
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.layoutId
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.text
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.Hyphens
import androidx.compose.ui.text.style.LineBreak
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.constrainHeight
import androidx.compose.ui.unit.constrainWidth
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.offset
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBorderModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RC_NORMAL_TEXT_WEIGHT
import ee.schimke.composeai.rcplayer.runtime.RcLayoutNode
import ee.schimke.composeai.rcplayer.runtime.RcLinkedNode
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.rcFontWeight
import ee.schimke.composeai.rcplayer.runtime.roundHalfUpToInt
import ee.schimke.composeai.rcplayer.trace.RcFrameStats
import ee.schimke.composeai.rcplayer.trace.RcTraceCategory
import ee.schimke.composeai.rcplayer.trace.rcTrace
import kotlin.math.ceil
import kotlin.math.min
import kotlin.math.sign

/**
 * The wire's text font style (`TextLayout.fontStyle`, `CoreText` style property 6) for italic.
 * AndroidX `remote-core` draws `CoreText` and `TextLayout` with `setTextStyle(type, weight,
 * fontStyle == 1)` and `RemoteFontStyle.Italic` writes 1, so the value is an enum rather than an
 * Android `Typeface` style mask: 1 is italic, any other value is upright, and the weight comes only
 * from the font weight.
 */
internal const val WIRE_FONT_STYLE_ITALIC: Int = 1

internal fun isWireItalic(fontStyle: Int): Boolean = fontStyle == WIRE_FONT_STYLE_ITALIC

/**
 * What [RcFlatContainer] lays out and draws for one plain `CoreText`: as the component styles it.
 */
internal class RcFlatTextSpec(
  val text: String,
  val style: TextStyle,
  val overflow: TextOverflow,
  val maxLines: Int,
)

/**
 * The text, style and line limits a `CoreText` component lays out with, built by the same code as
 * its composable (generated from it for the flat-layout prototype). Null for auto-sized text, which
 * the flat layout leaves to the component.
 */
internal fun rcFlatTextSpec(
  node: RcLayoutNode.CoreText,
  state: RcPlayerState,
  density: Density,
  fontFamilies: RcDocumentFonts,
  typefaces: RcTypefaceLoader,
): RcFlatTextSpec? {
  val properties = node.resolvedStyle
  val fontSize = state.textFontSizePixels(properties.floatProperty(5, 36f), density)
  // Letter spacing and line height may be variables — `RemoteText` writes them as a ratio to
  // the font size, a variable when the font size is — and a variable can fail to resolve to a
  // number. AndroidX's embedded player reads such a value as unset (androidx-main
  // `300a543b2`) rather than handing NaN to text layout, and so does this one.
  val letterSpacing = state.resolve(properties.floatProperty(12, 0f)).finiteOr(0f)
  val lineHeightAdd = state.resolve(properties.floatProperty(13, 0f)).finiteOr(0f)
  val lineHeightMultiplier = state.resolve(properties.floatProperty(14, 1f)).finiteOr(1f)
  val italic = isWireItalic(properties.intProperty(6, 0))
  val fontWeight =
    rcFontWeight(state.resolve(properties.floatProperty(7, RC_NORMAL_TEXT_WEIGHT.toFloat())))
  val colorId = properties.intProperty(4, -1)
  val autosize = properties.booleanProperty(22, false)
  val minFontSize = properties.floatProperty(25, -1f).let(state::resolve)
  val maxFontSize = properties.floatProperty(26, -1f).let(state::resolve)
  val resolvedMaxFontSize = if (maxFontSize > 0f) maxFontSize else 400f
  val resolvedMinFontSize = minOf(if (minFontSize > 0f) minFontSize else 4f, resolvedMaxFontSize)
  // Font-variation axes (properties 20/21) — a variable font's `wght` / `wdth` / … instance.
  // The tags arrive as text ids and the values may be document floats, so both are resolved
  // through the player state before they are paired up.
  //
  // The same list carries the style's OpenType *features*: Remote Compose's `RemoteTextStyle`
  // writes `fontFeatureSettings` into it beside the axes (`tnum` = 1 next to `wght` = 650).
  // Those are split back out and applied as the style's `fontFeatureSettings`; handed to the
  // font as variation axes they were silently ignored.
  val fontSettings =
    fontVariationSettings(
      axisTags = properties.intArrayProperty(CORE_TEXT_FONT_AXIS_TAGS).map { state.text(it) },
      axisValues =
        properties.floatArrayProperty(CORE_TEXT_FONT_AXIS_VALUES).map { state.resolve(it) },
    )
  val variations = fontSettings.withoutFeatures()
  val fontFeatures = fontFeatureSettings(fontSettings)
  if (autosize) return null
  val style =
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
      // and `0.02857.toSp()` at density 2 is 0.014 sp. Text then measured about 5% narrow,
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
          properties.booleanProperty(18, false) && properties.booleanProperty(19, false) ->
            TextDecoration.combine(
              listOf(TextDecoration.Underline, TextDecoration.LineThrough),
            )
          properties.booleanProperty(18, false) -> TextDecoration.Underline
          properties.booleanProperty(19, false) -> TextDecoration.LineThrough
          else -> TextDecoration.None
        },
    )
  return RcFlatTextSpec(
    text = state.text(node.operation.textId).orEmpty(),
    style = style,
    overflow = androidXTextOverflow(properties.intProperty(10, RcTextLayout.OVERFLOW_CLIP)),
    maxLines =
      androidXMaxLines(
        properties.intProperty(10, RcTextLayout.OVERFLOW_CLIP),
        properties.intProperty(11, Int.MAX_VALUE),
      ),
  )
}

// ---- Flat layout (prototype) ----------------------------------------------------------------

/** The prepared document's [RcPreparedDocument.plainComponents]. */
internal val LocalRcPlainComponents =
  androidx.compose.runtime.staticCompositionLocalOf<Set<Int>> { emptySet() }

/** A container's content as [RcFlatContainer] handles it. */
private sealed class RcFlat {
  abstract val node: RcLayoutNode

  /** A plain box, row or column: its own modifiers and arrangement are laid out here. */
  class Group(override val node: RcLayoutNode, val children: List<RcFlat>) : RcFlat()

  /** A plain core text: measured with [TextMeasurer] and drawn here. */
  class Text(override val node: RcLayoutNode.CoreText, val spec: RcFlatTextSpec) : RcFlat()

  /** Anything else: composed as its own component and placed here. */
  class Hole(override val node: RcLayoutNode) : RcFlat()
}

/**
 * A plain component's visibility as the per-component path reads it: 1 shown, 2 invisible (it keeps
 * its space and draws nothing), 0 gone.
 */
private fun RcLayoutNode.flatVisibility(state: RcPlayerState): Int =
  modifiers.visibility?.let { androidXVisibility(state.integer(it.visibilityId) ?: 0) } ?: 1

private fun rcFlatChildren(
  children: List<RcLayoutNode>,
  plain: Set<Int>,
  decided: RcFlatDecisions = RcFlatDecisions(),
  spec: (RcLayoutNode.CoreText) -> RcFlatTextSpec?,
): List<RcFlat> = children.flatMap { child ->
  if (child.componentId !in plain || !rcFlattens(child, plain, asGroup = true, decided)) {
    return@flatMap listOf(RcFlat.Hole(child))
  }
  when (child) {
    is RcLayoutNode.Content -> rcFlatChildren(child.children, plain, decided, spec)
    is RcLayoutNode.CoreText ->
      listOf(spec(child)?.let { RcFlat.Text(child, it) } ?: RcFlat.Hole(child))
    is RcLayoutNode.Row ->
      listOf(RcFlat.Group(child, rcFlatChildren(child.content.children, plain, decided, spec)))
    is RcLayoutNode.Column ->
      listOf(RcFlat.Group(child, rcFlatChildren(child.content.children, plain, decided, spec)))
    is RcLayoutNode.Box ->
      listOf(
        RcFlat.Group(
          child,
          child.content?.let { rcFlatChildren(listOf(it), plain, decided, spec) }.orEmpty(),
        ),
      )
    else -> listOf(RcFlat.Hole(child))
  }
}

/** The children of a box, row or column container, as its own composable renders them. */
internal fun RcLayoutNode.flatContainerChildren(): List<RcLayoutNode>? =
  when (this) {
    is RcLayoutNode.Row -> content.children
    is RcLayoutNode.Column -> content.children
    is RcLayoutNode.Box -> listOfNotNull(content)
    else -> null
  }

/** One measured piece: its size, and how to place it (draws and holes) at an offset. */
private class RcFlatMeasured(
  val width: Int,
  val height: Int,
  val place: (x: Int, y: Int, out: RcFlatOut) -> Unit,
)

private class RcFlatOut {
  val draws = ArrayList<androidx.compose.ui.graphics.drawscope.DrawScope.() -> Unit>()
  /** Each placed hole, by component id, in the order the flat layout placed them. */
  val holeAt = LinkedHashMap<Int, Triple<androidx.compose.ui.layout.Placeable, Int, Int>>()
  /** Where each plain clickable was placed, outermost first. */
  val targets = ArrayList<RcFlatTargetBounds>()
  /** The box of each click written inside a clickable's first one, in wire order. */
  val innerClicks = HashMap<Int, ArrayList<IntRect>>()
  /** Where each plain text was placed, by component id. */
  val texts = HashMap<Int, androidx.compose.ui.unit.IntRect>()
}

/**
 * A run of the container's own texts after a hole: its texts' nodes are placed after the hole's,
 * see [RcFlatContainer].
 */
private class RcFlatRun {
  val texts = ArrayList<RcFlat.Text>()
}

/**
 * A plain text's semantics node's layout id and composition key. Each text has a node of its own,
 * at its bounds, as its own composable would: Android gives an accessibility node one text, the
 * first of a node's texts, so texts sharing a node were lost to TalkBack and UI automation from the
 * second on.
 */
private data class RcFlatTextNode(val componentId: Int)

/**
 * Where each text a plain clickable holds sits in its tap target, by the text's component id: the
 * container's measure writes it, and the tap target places its texts' nodes by it.
 */
private class RcFlatTargetTexts {
  var rects by mutableStateOf(emptyMap<Int, androidx.compose.ui.unit.IntRect>())
}

/**
 * [text]'s semantics node: nothing to draw, only its text, at its bounds (see [RcFlatTextNode]).
 */
@Composable
private fun RcFlatTextSemantics(text: RcFlat.Text) {
  key(RcFlatTextNode(text.node.componentId)) {
    Box(
      Modifier.layoutId(RcFlatTextNode(text.node.componentId)).semantics {
        this[androidx.compose.ui.semantics.SemanticsProperties.Text] =
          listOf(androidx.compose.ui.text.AnnotatedString(text.spec.text))
      },
    )
  }
}

/** A plain clickable's tap target's layout id, with the [pressed] click it runs. */
private data class RcFlatTarget(val componentId: Int, val pressed: RcPressedClick? = null)

/** A plain clickable's bounds in the flat container, which its tap target covers. */
private class RcFlatTargetBounds(
  val componentId: Int,
  val x: Int,
  val y: Int,
  val width: Int,
  val height: Int,
) {
  /** How far each side of [box] is inside this target. */
  fun insetOf(box: IntRect) =
    IntRect(
      left = box.left - x,
      top = box.top - y,
      right = x + width - box.right,
      bottom = y + height - box.bottom,
    )
}

/**
 * Lays out [container]'s content (its own modifiers are already in [modifier]) as one layout node:
 * plain groups and texts are measured, placed and drawn here, and every other child is composed by
 * [hole] and placed where the container's arrangement puts it. Prototype: plain components use the
 * subset [rcPlainComponents] admits, and a rounded clip does not clip a hole inside it.
 */
@Composable
internal fun RcFlatContainer(
  container: RcLayoutNode,
  modifier: Modifier,
  state: RcPlayerState,
  plain: Set<Int>,
  textMeasurer: TextMeasurer,
  hole: @Composable (RcLayoutNode, Modifier) -> Unit,
) {
  val density = androidx.compose.ui.platform.LocalDensity.current
  val fontFamilies = LocalRcFonts.current
  val typefaces = LocalRcTypefaces.current
  val frameTime = LocalRcFrameTime.current
  val paintVersion = LocalRcPaintVersion.current
  val compositional = state.compositionalMeasure()
  val children = container.flatContainerChildren().orEmpty()
  val flat =
    rcFlatChildren(children, plain) { rcFlatTextSpec(it, state, density, fontFamilies, typefaces) }
  val holes = ArrayList<RcLayoutNode>()
  // The container's own texts, its holes and its tap targets, in the order the per-component path
  // has them: a run of texts after a hole is read after the hole's own, so it goes on a node placed
  // after it; and a tap target is placed where its component is, so a run that starts before it is
  // placed below it. Android reports a node's bounds to accessibility services less what the nodes
  // placed above it cover, and a run spanning a clickable text covered the target's touch bounds.
  val sequence = ArrayList<Any>()
  // The plain components with a click, each with the texts it holds: on the per-component path a
  // clickable merges the semantics below it, so its texts are its own rather than the container's.
  val clickables = ArrayList<Pair<RcLayoutNode, ArrayList<RcFlat.Text>>>()
  val ownedTexts = HashMap<Int, ArrayList<RcFlat.Text>>()
  fun collect(items: List<RcFlat>, owner: ArrayList<RcFlat.Text>?, declined: Boolean) {
    items.forEach {
      // A gone component has no node on the per-component path, so nothing to say or to tap; an
      // invisible one is drawn at alpha 0 there, and keeps its semantics, but takes no tap
      // ([LocalRcClicksDeclined]), nor does anything inside it.
      val visibility = if (it is RcFlat.Hole) 1 else it.node.flatVisibility(state)
      if (visibility == 0) return@forEach
      val hidden = declined || visibility == 2
      val own =
        if (it !is RcFlat.Hole && !hidden && it.node.modifiers.clicks.isNotEmpty()) {
          ArrayList<RcFlat.Text>().also { list ->
            clickables += it.node to ArrayList()
            ownedTexts[it.node.componentId] = list
            sequence += RcFlatTarget(it.node.componentId)
          }
        } else owner
      when (it) {
        is RcFlat.Hole -> {
          holes += it.node
          if (owner == null) sequence += it.node
        }
        is RcFlat.Text ->
          if (own != null) own += it
          else
            ((sequence.lastOrNull { entry -> entry !is RcFlatTarget } as? RcFlatRun)
                ?: RcFlatRun().also(sequence::add))
              .texts += it
        is RcFlat.Group -> collect(it.children, own, hidden)
      }
    }
  }
  collect(flat, null, LocalRcClicksDeclined.current)
  clickables.forEach { (node, texts) ->
    ownedTexts[node.componentId]?.let(texts::addAll)
  }
  // The texts before the first hole are the container's own, and every later run is placed after
  // the hole before it. A node says one text to accessibility services (see [RcFlatTextNode]): a
  // container or a clickable with a single text carries it itself, as a text component does, and
  // one with more has a node for each, inside it, so a clickable still merges them.
  val ownRun =
    sequence.takeWhile { it !is RcLayoutNode }.firstOrNull { it is RcFlatRun } as RcFlatRun?
  val ownTexts = ownRun?.texts.orEmpty()
  val texts = ownTexts.singleOrNull()?.let { listOf(it.spec.text) }.orEmpty()
  val laterRuns = sequence.filter { it !== ownRun }
  val targetTexts = remember { RcFlatTargetTexts() }
  val drawn = remember {
    mutableStateOf(emptyList<androidx.compose.ui.graphics.drawscope.DrawScope.() -> Unit>())
  }
  val clockGate = RcClockDrawGate(LocalRcGateClockDraws.current)
  androidx.compose.ui.layout.Layout(
    content = {
      // A tap target for each plain clickable, where the flat layout puts it: a node with nothing
      // to draw, carrying the component's click and the texts it holds, as its own composable
      // would. Placed in the container's order (see the layout below): below a clickable group's
      // composed children, which still take their own taps, or let them through to the group when
      // they have no pointer input of their own.
      clickables.forEach { (node, nodeTexts) ->
        androidx.compose.runtime.key(RcFlatTarget(node.componentId)) {
          val clicks = node.modifiers.clicks
          val pressed = remember { RcPressedClick() }
          val clickable =
            Modifier.layoutId(RcFlatTarget(node.componentId, pressed))
              .then(RcPressedClickElement(clicks.size, pressed))
              .clickable(interactionSource = null, indication = null) {
                pressed.takeClicksToRun(clicks).forEach(state::executeClick)
              }
              .then(RcReleaseElement(pressed))
          val target =
            (1 until clicks.size).fold(clickable) { chain, index ->
              chain.then(RcInnerClickElement(index, inset = null, pressed = pressed))
            }
          if (nodeTexts.size <= 1) {
            Box(
              target.semantics {
                nodeTexts.singleOrNull()?.let {
                  this[androidx.compose.ui.semantics.SemanticsProperties.Text] =
                    listOf(androidx.compose.ui.text.AnnotatedString(it.spec.text))
                }
              },
            )
          } else {
            // A node for each text, inside the tap target, where the text is drawn.
            androidx.compose.ui.layout.Layout(
              content = { nodeTexts.forEach { RcFlatTextSemantics(it) } },
              modifier = target,
            ) { measurables, constraints ->
              val rects = targetTexts.rects
              val placeables = measurables.map { measurable ->
                val rect = rects[(measurable.layoutId as RcFlatTextNode).componentId]
                rect to
                  measurable.measure(
                    Constraints.fixed(rect?.width ?: 0, rect?.height ?: 0),
                  )
              }
              layout(constraints.maxWidth, constraints.maxHeight) {
                placeables.forEach { (rect, placeable) ->
                  placeable.place(rect?.left ?: 0, rect?.top ?: 0)
                }
              }
            }
          }
        }
      }
      // The container's own texts, when it has more than one: below everything else, as the
      // container's own semantics are.
      if (texts.isEmpty()) ownTexts.forEach { RcFlatTextSemantics(it) }
      @Composable
      fun composeHole(node: RcLayoutNode) {
        androidx.compose.runtime.key(node.componentId) {
          if (node is RcLayoutNode.Content) {
            // Layout content lays its children out in its parent, without a node of its own to
            // carry the id: give it one.
            Box(Modifier.layoutId(node.componentId)) { hole(node, Modifier) }
          } else {
            hole(node, Modifier.layoutId(node.componentId))
          }
        }
      }
      // The container's holes and later runs of text in order, then the holes inside clickables.
      laterRuns.forEach { entry ->
        if (entry is RcFlatRun) entry.texts.forEach { RcFlatTextSemantics(it) }
        else if (entry is RcLayoutNode) composeHole(entry)
      }
      holes.forEach { node -> if (node !in laterRuns) composeHole(node) }
    },
    modifier =
      modifier
        .semantics {
          if (texts.isNotEmpty()) {
            this[androidx.compose.ui.semantics.SemanticsProperties.Text] = texts.map {
              androidx.compose.ui.text.AnnotatedString(it)
            }
          }
        }
        .drawBehind {
          // Redraw with repainted values, and with the clock while what it draws reads the clock:
          // a background colour can be a document variable over it.
          clockGate.follow(frameTime)
          paintVersion?.intValue
          clockGate.observe(state) {
            rcTrace(RcTraceCategory.FRAME, "rc:drawFlat") { drawn.value.forEach { it() } }
          }
        },
  ) { measurables, constraints ->
    val byId = HashMap<Int, androidx.compose.ui.layout.Measurable>()
    val targets = HashMap<Int, androidx.compose.ui.layout.Measurable>()
    val pressedClicks = HashMap<Int, RcPressedClick>()
    val textNodes = HashMap<Int, androidx.compose.ui.layout.Measurable>()
    measurables.forEach { measurable ->
      when (val id = measurable.layoutId) {
        is Int -> byId[id] = measurable
        is RcFlatTarget -> {
          targets[id.componentId] = measurable
          id.pressed?.let { pressedClicks[id.componentId] = it }
        }
        is RcFlatTextNode -> textNodes[id.componentId] = measurable
      }
    }
    val engine = RcFlatEngine(this, state, textMeasurer, byId, compositional)
    val measured = engine.arrange(container, flat, constraints)
    val out = RcFlatOut()
    measured.place(0, 0, out)
    drawn.value = out.draws
    // Where each text of a clickable with more than one sits in its tap target, before the targets
    // are measured: they place their texts' nodes by it.
    val inTargets = HashMap<Int, androidx.compose.ui.unit.IntRect>()
    out.targets.forEach { target ->
      pressedClicks[target.componentId]?.placeFlat(
        insets = out.innerClicks[target.componentId].orEmpty().map(target::insetOf),
      )
      ownedTexts[target.componentId]
        ?.takeIf { it.size > 1 }
        ?.forEach { text ->
          out.texts[text.node.componentId]?.let {
            inTargets[text.node.componentId] = it.translate(-target.x, -target.y)
          }
        }
    }
    if (inTargets != targetTexts.rects) targetTexts.rects = inTargets
    val tapTargets =
      out.targets.associate { target ->
        target.componentId to
          targets[target.componentId]?.let {
            Triple(it.measure(Constraints.fixed(target.width, target.height)), target.x, target.y)
          }
      }
    // A text's node covers its bounds, so it is read, and found, where the text is drawn.
    val placedTexts = textNodes.mapValues { (id, measurable) ->
      out.texts[id]?.let { rect ->
        Triple(measurable.measure(Constraints.fixed(rect.width, rect.height)), rect.left, rect.top)
      }
    }
    layout(measured.width, measured.height) {
      // The tap targets, holes and runs in the container's order, then the holes inside
      // clickables: a clickable group's composed child sits above its tap target, and takes its own
      // taps.
      val placed = HashSet<Int>()
      fun placeTexts(texts: List<RcFlat.Text>) = texts.forEach { text ->
        placedTexts[text.node.componentId]?.let { (placeable, x, y) -> placeable.place(x, y) }
      }
      if (texts.isEmpty()) placeTexts(ownTexts)
      laterRuns.forEach { entry ->
        if (entry is RcFlatRun) {
          placeTexts(entry.texts)
          return@forEach
        }
        val at =
          when (entry) {
            is RcFlatTarget -> tapTargets[entry.componentId]
            else ->
              (entry as RcLayoutNode).componentId.let { id ->
                placed += id
                out.holeAt[id]
              }
          }
        at?.let { (placeable, x, y) -> placeable.place(x, y) }
      }
      out.holeAt.forEach { (id, at) ->
        if (id !in placed) at.let { (placeable, x, y) -> placeable.place(x, y) }
      }
    }
  }
}

private class RcFlatEngine(
  private val scope: androidx.compose.ui.layout.MeasureScope,
  private val state: RcPlayerState,
  private val textMeasurer: TextMeasurer,
  private val holes: Map<Int, androidx.compose.ui.layout.Measurable>,
  /** Measure version 5: every dimension applies in order, and gaps are reserved before weights. */
  private val compositional: Boolean,
) {
  private fun px(value: Float): Float = state.dpTypedPixels(value, scope)

  /** A child, or null when it is gone. */
  fun measure(item: RcFlat, constraints: Constraints): RcFlatMeasured? {
    if (item is RcFlat.Hole) return measureShown(item, constraints)
    return when (item.node.flatVisibility(state)) {
      0 -> null
      // Invisible: its space and its tap targets, and nothing drawn. (A group with a visibility
      // holds no hole: see [rcFlattens].)
      2 ->
        measureShown(item, constraints)?.let { shown ->
          RcFlatMeasured(shown.width, shown.height) { x, y, out ->
            val hidden = RcFlatOut()
            shown.place(x, y, hidden)
            out.targets += hidden.targets
            out.texts += hidden.texts
          }
        }
      else -> measureShown(item, constraints)
    }
  }

  private fun measureShown(item: RcFlat, constraints: Constraints): RcFlatMeasured? =
    when (item) {
      is RcFlat.Hole -> {
        val measurable = holes[item.node.componentId]
        if (measurable == null) null
        else {
          val placeable = measurable.measure(constraints)
          RcFlatMeasured(placeable.width, placeable.height) { x, y, out ->
            out.holeAt[item.node.componentId] = Triple(placeable, x, y)
          }
        }
      }
      is RcFlat.Text ->
        chain(item.node, 0, constraints, widthSet = false, heightSet = false) {
            text(item.spec, it)
          }
          .let { measured ->
            RcFlatMeasured(measured.width, measured.height) { x, y, out ->
              out.texts[item.node.componentId] =
                androidx.compose.ui.unit.IntRect(x, y, x + measured.width, y + measured.height)
              measured.place(x, y, out)
            }
          }
      is RcFlat.Group ->
        chain(item.node, 0, constraints, widthSet = false, heightSet = false) {
          arrange(item.node, item.children, it)
        }
    }

  /**
   * [node]'s modifiers from [index] on, outermost first, around [inner]; with the component's tap
   * target at the box the chain has at its click's wire position, as the component's own clickable
   * is (see `applyComponentModifiers`): inside the padding written before the click, around the
   * padding written after it. The boxes of its inner clicks are told by the same rule.
   */
  private fun chain(
    node: RcLayoutNode,
    index: Int,
    constraints: Constraints,
    widthSet: Boolean,
    heightSet: Boolean,
    inner: (Constraints) -> RcFlatMeasured,
  ): RcFlatMeasured {
    val measured = chainFrom(node, index, constraints, widthSet, heightSet, inner)
    val modifiers = node.modifiers
    val handler = modifiers.pressHandlerPosition ?: return measured
    val isTarget = modifiers.clicks.isNotEmpty() && index == min(handler, modifiers.ordered.size)
    val innerClicks = node.innerClicksAt(index)
    if (!isTarget && innerClicks == 0) return measured
    return RcFlatMeasured(measured.width, measured.height) { x, y, out ->
      if (isTarget) {
        out.targets += RcFlatTargetBounds(node.componentId, x, y, measured.width, measured.height)
      }
      val box = IntRect(IntOffset(x, y), IntSize(measured.width, measured.height))
      repeat(innerClicks) { out.addInnerClick(node, box) }
      measured.place(x, y, out)
    }
  }

  /** How many inner clicks each component has at a position, counted once a measure. */
  private val innerClickCounts = HashMap<Int, Map<Int, Int>>()

  private fun RcLayoutNode.innerClicksAt(position: Int): Int {
    if (modifiers.clicks.size < 2) return 0
    val counts =
      innerClickCounts.getOrPut(componentId) {
        modifiers.nestedClicks().drop(1).groupingBy { it.position }.eachCount()
      }
    return counts[position] ?: 0
  }

  private fun RcFlatOut.addInnerClick(node: RcLayoutNode, box: IntRect) {
    innerClicks.getOrPut(node.componentId, ::ArrayList) += box
  }

  private fun chainFrom(
    node: RcLayoutNode,
    index: Int,
    constraints: Constraints,
    widthSet: Boolean,
    heightSet: Boolean,
    inner: (Constraints) -> RcFlatMeasured,
  ): RcFlatMeasured {
    val ordered = node.modifiers.ordered
    if (index >= ordered.size) return inner(constraints)
    return when (val operation = ordered[index]) {
      is RcWidthModifier ->
        if (widthSet && !compositional) chain(node, index + 1, constraints, true, heightSet, inner)
        else chain(node, index + 1, constraints.withWidth(operation), true, heightSet, inner)
      is RcHeightModifier ->
        if (heightSet && !compositional) chain(node, index + 1, constraints, widthSet, true, inner)
        else chain(node, index + 1, constraints.withHeight(operation), widthSet, true, inner)
      is RcPaddingModifier -> {
        var left = 0f
        var top = 0f
        var right = 0f
        var bottom = 0f
        var next = index
        val rtl = scope.layoutDirection == androidx.compose.ui.unit.LayoutDirection.Rtl
        val innerClickInsets = ArrayList<IntRect>()
        while (next < ordered.size) {
          if (next > index && node.modifiers.breaksPaddingRunAt(next)) break
          val padding = ordered[next] as? RcPaddingModifier ?: break
          if (next > index) {
            repeat(node.innerClicksAt(next)) {
              innerClickInsets += rcPaddingInset(left, top, right, bottom, rtl)
            }
          }
          left += px(state.resolve(padding.left))
          top += px(state.resolve(padding.top))
          right += px(state.resolve(padding.right))
          bottom += px(state.resolve(padding.bottom))
          next++
        }
        val inset = rcPaddingInset(left, top, right, bottom, rtl)
        val horizontal = rcCombinedPaddingPixels(left, right)
        val vertical = rcCombinedPaddingPixels(top, bottom)
        val content =
          chain(node, next, constraints.offset(-horizontal, -vertical), widthSet, heightSet, inner)
        val width = constraints.constrainWidth(content.width + horizontal)
        val height = constraints.constrainHeight(content.height + vertical)
        RcFlatMeasured(width, height) { x, y, out ->
          innerClickInsets.forEach {
            val box = IntRect(x + it.left, y + it.top, x + width - it.right, y + height - it.bottom)
            out.addInnerClick(node, box)
          }
          content.place(x + inset.left, y + inset.top, out)
        }
      }
      is RcBackgroundModifier,
      is RcBorderModifier -> {
        val content = chain(node, index + 1, constraints, widthSet, heightSet, inner)
        RcFlatMeasured(content.width, content.height) { x, y, out ->
          val size = Size(content.width.toFloat(), content.height.toFloat())
          out.draws += { decorate(operation, Offset(x.toFloat(), y.toFloat()), size) }
          content.place(x, y, out)
        }
      }
      is RcRoundedClipRectModifier -> {
        val content = chain(node, index + 1, constraints, widthSet, heightSet, inner)
        RcFlatMeasured(content.width, content.height) { x, y, out ->
          val size = Size(content.width.toFloat(), content.height.toFloat())
          val direction = scope.layoutDirection
          out.draws += {
            // The radii are read as it draws, as the component's layer clip reads them: a corner a
            // document variable moves re-clips without a new layout.
            val outline =
              RcCornerClipShape(
                  topLeft = px(state.resolve(operation.topStart)),
                  topRight = px(state.resolve(operation.topEnd)),
                  bottomRight = px(state.resolve(operation.bottomEnd)),
                  bottomLeft = px(state.resolve(operation.bottomStart)),
                )
                .createOutline(size, direction, this)
            val path =
              androidx.compose.ui.graphics.Path().apply {
                addOutline(outline)
                translate(Offset(x.toFloat(), y.toFloat()))
              }
            drawContext.canvas.save()
            drawContext.canvas.clipPath(path)
          }
          content.place(x, y, out)
          out.draws += { drawContext.canvas.restore() }
        }
      }
      else -> chain(node, index + 1, constraints, widthSet, heightSet, inner)
    }
  }

  private fun Constraints.withWidth(width: RcWidthModifier): Constraints =
    when (width.type) {
      RcDimensionType.EXACT ->
        fixWidth(
          px(state.resolve(width.value))
            .roundHalfUpToInt()
            .coerceAtMost(RC_COMPOSE_CONSTRAINT_PX.toInt()),
        )
      RcDimensionType.EXACT_DP ->
        fixWidth(
          (state.resolve(width.value) * scope.density)
            .roundHalfUpToInt()
            .coerceAtMost(RC_COMPOSE_CONSTRAINT_PX.toInt()),
        )
      RcDimensionType.FILL,
      RcDimensionType.FILL_PARENT_MAX_WIDTH ->
        if (hasBoundedWidth)
          fixWidth((maxWidth * state.fillFraction(width.value)).roundHalfUpToInt())
        else this
      else -> this
    }

  private fun Constraints.withHeight(height: RcHeightModifier): Constraints =
    when (height.type) {
      RcDimensionType.EXACT ->
        fixHeight(
          px(state.resolve(height.value))
            .roundHalfUpToInt()
            .coerceAtMost(RC_COMPOSE_CONSTRAINT_PX.toInt()),
        )
      RcDimensionType.EXACT_DP ->
        fixHeight(
          (state.resolve(height.value) * scope.density)
            .roundHalfUpToInt()
            .coerceAtMost(RC_COMPOSE_CONSTRAINT_PX.toInt()),
        )
      RcDimensionType.FILL,
      RcDimensionType.FILL_PARENT_MAX_HEIGHT ->
        if (hasBoundedHeight)
          fixHeight((maxHeight * state.fillFraction(height.value)).roundHalfUpToInt())
        else this
      else -> this
    }

  private fun Constraints.fixWidth(width: Int): Constraints {
    val w = constrainWidth(width.coerceAtLeast(0))
    return copy(minWidth = w, maxWidth = w)
  }

  private fun Constraints.fixHeight(height: Int): Constraints {
    val h = constrainHeight(height.coerceAtLeast(0))
    return copy(minHeight = h, maxHeight = h)
  }

  private fun androidx.compose.ui.graphics.drawscope.DrawScope.decorate(
    operation: ee.schimke.composeai.rcplayer.protocol.RcOperation,
    topLeft: Offset,
    size: Size,
  ) {
    // The components' own drawing, moved to where the flat layout placed the component.
    translate(topLeft.x, topLeft.y) {
      when (operation) {
        is RcBackgroundModifier -> drawRcBackground(operation, state, size)
        is RcBorderModifier -> drawRcBorder(operation, state, scope, size)
        else -> Unit
      }
    }
  }

  /** A plain text, sized to its lines as `fitToLines` sizes the component. */
  private fun text(spec: RcFlatTextSpec, constraints: Constraints): RcFlatMeasured {
    val result =
      textMeasurer
        .measure(
          spec.text,
          spec.style,
          spec.overflow,
          softWrap = true,
          maxLines = spec.maxLines,
          constraints =
            // The component's height limits too: a text clipped or ellipsised by a fixed height
            // is laid out within it, as `BasicText` lays it out.
            Constraints(
              minWidth = constraints.minWidth,
              maxWidth =
                if (constraints.hasBoundedWidth) constraints.maxWidth else Constraints.Infinity,
              minHeight = constraints.minHeight,
              maxHeight = constraints.maxHeight,
            ),
          layoutDirection = scope.layoutDirection,
          density = scope,
        )
        .counted()
    var width = constraints.constrainWidth(result.size.width)
    var shift = 0
    if (result.lineCount > 0 && !result.hasVisualOverflow) {
      var left = Float.MAX_VALUE
      var right = 0f
      for (line in 0 until result.lineCount) {
        left = minOf(left, result.getLineLeft(line))
        right = maxOf(right, result.getLineRight(line))
      }
      val span = ceil(right - left - LINE_EXTENT_EPSILON).toInt()
      val fitted = constraints.constrainWidth(span).coerceAtMost(result.size.width)
      if (fitted < result.size.width) shift = -left.roundHalfUpToInt()
      width = fitted
    }
    val height = constraints.constrainHeight(result.size.height)
    // `BasicText` clips a paragraph that overflows its box unless its overflow is visible.
    val clip = result.hasVisualOverflow && spec.overflow != TextOverflow.Visible
    return RcFlatMeasured(width, height) { x, y, out ->
      out.draws += {
        val origin = Offset(x.toFloat(), y.toFloat())
        if (clip) {
          clipRect(origin.x, origin.y, origin.x + width, origin.y + height) {
            drawText(result, topLeft = Offset((x + shift).toFloat(), y.toFloat()))
          }
        } else {
          drawText(result, topLeft = Offset((x + shift).toFloat(), y.toFloat()))
        }
      }
    }
  }

  /** [container]'s content, arranged as its row, column or box arranges it. */
  fun arrange(
    container: RcLayoutNode,
    items: List<RcFlat>,
    constraints: Constraints,
  ): RcFlatMeasured =
    when (container) {
      is RcLayoutNode.Row -> linear(container, items, constraints, horizontal = true)
      is RcLayoutNode.Column -> linear(container, items, constraints, horizontal = false)
      else -> box(container as RcLayoutNode.Box, items, constraints)
    }

  private fun box(
    node: RcLayoutNode.Box,
    items: List<RcFlat>,
    constraints: Constraints,
  ): RcFlatMeasured {
    val loose = constraints.copy(minWidth = 0, minHeight = 0)
    val children = items.mapNotNull { measure(it, loose) }
    val width = constraints.constrainWidth(children.maxOfOrNull { it.width } ?: 0)
    val height = constraints.constrainHeight(children.maxOfOrNull { it.height } ?: 0)
    val alignment =
      boxAlignment(node.operation.horizontalPositioning, node.operation.verticalPositioning)
    return RcFlatMeasured(width, height) { x, y, out ->
      children.forEach { child ->
        val offset =
          alignment.align(
            androidx.compose.ui.unit.IntSize(child.width, child.height),
            androidx.compose.ui.unit.IntSize(width, height),
            scope.layoutDirection,
          )
        child.place(x + offset.x, y + offset.y, out)
      }
    }
  }

  private fun linear(
    node: RcLayoutNode,
    allItems: List<RcFlat>,
    constraints: Constraints,
    horizontal: Boolean,
  ): RcFlatMeasured {
    // A gone child is not a child of the row at all: no weight, no gap (as on the per-component
    // path, where it emits no node).
    val items = allItems.filter {
      if (it is RcFlat.Hole) it.node.componentId in holes else it.node.flatVisibility(state) != 0
    }
    val (spacedBy, mainPositioning, crossPositioning) =
      if (node is RcLayoutNode.Row)
        Triple(
          node.operation.spacedBy,
          androidXRowMainPosition(node.operation.horizontalPositioning),
          node.operation.verticalPositioning,
        )
      else {
        node as RcLayoutNode.Column
        Triple(
          node.operation.spacedBy,
          androidXColumnMainPosition(node.operation.verticalPositioning),
          node.operation.horizontalPositioning,
        )
      }
    val spacing =
      with(scope) {
        val spacingDp = state.dpTypedDp(state.resolve(spacedBy), scope)
        (if (compositional) compositionalSpacing(mainPositioning, spacingDp) else spacingDp)
          .roundToPx()
      }
    fun weightOf(item: RcFlat): Float? {
      val node = item.node
      return if (horizontal)
        rcChildWeight(node.modifiers.width?.type, node.modifiers.width?.value, state)
      else rcChildWeight(node.modifiers.height?.type, node.modifiers.height?.value, state)
    }
    val maxMain = if (horizontal) constraints.maxWidth else constraints.maxHeight
    val maxCross = if (horizontal) constraints.maxHeight else constraints.maxWidth
    val bounded = maxMain != Constraints.Infinity
    val weights = items.map(::weightOf)
    val weighted = weights.any { it != null }
    // A weighted row measures its children without the gaps and adds them as it places them, as
    // `RcHorizontalArrangement` does; a column reserves them, as `RcVerticalArrangement` does.
    val gap = if (weighted && horizontal && !compositional) 0 else spacing
    val measured = arrayOfNulls<RcFlatMeasured>(items.size)
    var used = 0
    var count = 0
    items.forEachIndexed { index, item ->
      if (weights[index] != null) return@forEachIndexed
      // The gaps before this child are taken too, as the row's arrangement spacing is.
      val remaining =
        if (bounded) (maxMain - used - gap * count).coerceAtLeast(0) else Constraints.Infinity
      val child =
        measure(
          item,
          if (horizontal) Constraints(0, remaining, 0, maxCross)
          else Constraints(0, maxCross, 0, remaining),
        ) ?: return@forEachIndexed
      measured[index] = child
      used += if (horizontal) child.width else child.height
      count++
    }
    val weightedCount = weights.count { it != null }
    if (weighted) {
      val totalWeight = weights.sumOf { (it ?: 0f).toDouble() }.toFloat()
      // As Compose's rows and columns: weights share the maximum when it is bounded, and the
      // minimum (often nothing) when it is not; a weighted child is measured either way.
      val target =
        if (bounded) maxMain else if (horizontal) constraints.minWidth else constraints.minHeight
      val free =
        (target - used - gap * (count + weightedCount - 1).coerceAtLeast(0)).coerceAtLeast(0)
      // As Compose's rows and columns: each share rounded, and the remainder those roundings leave
      // handed out a pixel at a time, so the shares add up to exactly the free space.
      val unit = if (totalWeight > 0f) free / totalWeight else 0f
      var remainder =
        free - weights.sumOf { weight -> weight?.let { (unit * it).roundHalfUpToInt() } ?: 0 }
      items.forEachIndexed { index, item ->
        val weight = weights[index] ?: return@forEachIndexed
        val step = remainder.sign
        remainder -= step
        val share = ((unit * weight).roundHalfUpToInt() + step).coerceAtLeast(0)
        val child =
          measure(
            item,
            if (horizontal) Constraints(share, share, 0, maxCross)
            else Constraints(0, maxCross, share, share),
          ) ?: return@forEachIndexed
        measured[index] = child
        used += if (horizontal) child.width else child.height
        count++
      }
    }
    val children = measured.filterNotNull()
    val content = used + gap * (children.size - 1).coerceAtLeast(0)
    val minMain = if (horizontal) constraints.minWidth else constraints.minHeight
    val main =
      if (weighted && bounded && !compositional) maxMain
      else maxOf(content, minMain).coerceAtMost(maxMain)
    val cross =
      (children.maxOfOrNull { if (horizontal) it.height else it.width } ?: 0).let {
        if (horizontal) constraints.constrainHeight(it) else constraints.constrainWidth(it)
      }
    val sizes =
      IntArray(children.size) { if (horizontal) children[it].width else children[it].height }
    val positions = IntArray(children.size)
    // A row runs from the end in right-to-left layout, as `RcHorizontalArrangement` arranges it.
    val reverse =
      horizontal && scope.layoutDirection == androidx.compose.ui.unit.LayoutDirection.Rtl
    if (compositional) {
      arrangeCompositional(main, sizes, mainPositioning, spacing, reverse, positions)
    } else {
      arrangeLinear(main, sizes, mainPositioning, spacing, reverse, positions)
    }
    val width = if (horizontal) main else cross
    val height = if (horizontal) cross else main
    return RcFlatMeasured(width, height) { x, y, out ->
      children.forEachIndexed { index, child ->
        val crossOffset =
          if (horizontal) rowAlignment(crossPositioning).align(child.height, cross)
          else columnAlignment(crossPositioning).align(child.width, cross, scope.layoutDirection)
        if (horizontal) child.place(x + positions[index], y + crossOffset, out)
        else child.place(x + crossOffset, y + positions[index], out)
      }
    }
  }
}

internal fun RcLayoutNode.flatCanvasOperations(): List<RcLinkedNode>? =
  when (this) {
    is RcLayoutNode.Row -> canvasOperations
    is RcLayoutNode.Column -> canvasOperations
    is RcLayoutNode.Box -> canvasOperations
    else -> null
  }

/**
 * A component's `RcBackgroundModifier`, drawn over [size]: the component's and the flat layout's.
 */
internal fun androidx.compose.ui.graphics.drawscope.DrawScope.drawRcBackground(
  operation: RcBackgroundModifier,
  state: RcPlayerState,
  size: Size,
) {
  val color =
    if (operation.usesColorId) {
      Color(state.color(operation.colorId))
    } else {
      Color(
        red = state.resolve(operation.red),
        green = state.resolve(operation.green),
        blue = state.resolve(operation.blue),
        alpha = state.resolve(operation.alpha),
      )
    }
  when (operation.shapeType) {
    RcBackgroundModifier.SHAPE_RECTANGLE -> drawRect(color, size = size)
    RcBackgroundModifier.SHAPE_CIRCLE ->
      drawCircle(color, radius = minOf(size.width, size.height) / 2f, center = size.center)
  }
}

/** A component's `RcBorderModifier`, drawn over [size]: the component's and the flat layout's. */
internal fun androidx.compose.ui.graphics.drawscope.DrawScope.drawRcBorder(
  operation: RcBorderModifier,
  state: RcPlayerState,
  localDensity: Density,
  size: Size,
) {
  val color =
    if (operation.usesColorId) {
      Color(state.color(operation.colorId))
    } else {
      Color(
        red = state.resolve(operation.red),
        green = state.resolve(operation.green),
        blue = state.resolve(operation.blue),
        alpha = state.resolve(operation.alpha),
      )
    }
  val borderWidth = state.borderWidthPixels(operation.borderWidth, localDensity).coerceAtLeast(0f)
  val corner =
    state.dpTypedPixels(state.resolve(operation.roundedCorner), localDensity).coerceAtLeast(0f)
  val halfSize = minOf(size.width, size.height) / 2f
  if (operation.wireVersion != 0 && borderWidth >= halfSize) {
    when (operation.shapeType) {
      RcBackgroundModifier.SHAPE_RECTANGLE -> drawRect(color, size = size)
      RcBackgroundModifier.SHAPE_CIRCLE ->
        drawCircle(color, radius = halfSize, center = size.center)
      else -> drawRoundRect(color, size = size, cornerRadius = CornerRadius(corner))
    }
  } else {
    val inset = if (operation.wireVersion == 0) 0f else borderWidth / 2f
    val stroke = Stroke(width = borderWidth)
    when (operation.shapeType) {
      RcBackgroundModifier.SHAPE_RECTANGLE ->
        drawRect(
          color,
          topLeft = Offset(inset, inset),
          size = Size(size.width - inset * 2f, size.height - inset * 2f),
          style = stroke,
        )
      RcBackgroundModifier.SHAPE_CIRCLE ->
        drawCircle(
          color,
          radius = (halfSize - inset).coerceAtLeast(0f),
          center = size.center,
          style = stroke,
        )
      else ->
        drawRoundRect(
          color,
          topLeft = Offset(inset, inset),
          size = Size(size.width - inset * 2f, size.height - inset * 2f),
          cornerRadius = CornerRadius((corner - inset).coerceAtLeast(0f)),
          style = stroke,
        )
    }
  }
}

/**
 * Whether the flat layout can arrange [container]'s children as the container's own composable
 * does. Not a row whose children align by an anchor or baseline (`alignBy`), which the flat layout
 * does not implement; and not a box where a composed child comes before a plain one, since the flat
 * layout draws everything plain behind the composed children and a box's children overlap.
 */
internal fun rcFlattens(
  container: RcLayoutNode,
  plain: Set<Int>,
  asGroup: Boolean = false,
  decided: RcFlatDecisions = RcFlatDecisions(),
): Boolean {
  if (!asGroup) return rcFlattensDecided(container, plain, asGroup = false, decided)
  return decided.flattens.getOrPut(container.componentId) {
    rcFlattensDecided(container, plain, asGroup = true, decided)
  }
}

/**
 * What one walk over a tree has decided, by component id: whether each group flattens as a group,
 * and whether anything below it is composed. A group asks both about everything below it, and so
 * does each group below it: without these, nested groups repeated the walk at every level, doubling
 * the work per level.
 */
internal class RcFlatDecisions {
  val flattens = HashMap<Int, Boolean>()
  val composedBelow = HashMap<Int, Boolean>()
}

private fun rcFlattensDecided(
  container: RcLayoutNode,
  plain: Set<Int>,
  asGroup: Boolean,
  decided: RcFlatDecisions,
): Boolean {
  // A clickable's tap target is a rectangle at the box its click is written at, inside any clip
  // before that: a rounded clip there makes the component a real layer clip, which clips its taps,
  // so the clickable stays a component.
  if (asGroup && container.modifiers.clicks.isNotEmpty() && container.clipsBeforeClick()) {
    return false
  }
  val children = container.flatContainerChildren() ?: return true
  // A clickable merges the semantics of what it holds, and a composed child is no descendant of its
  // tap target: one holding a composed child stays a component, whose clickable merges its texts.
  //
  // Likewise a group with a rounded clip around a clickable: its clip would cut that tap target
  // too, and only a component's layer clip clips taps.
  if (
    asGroup &&
      ((container.modifiers.clicks.isNotEmpty() &&
        rcHasComposedDescendant(children, plain, decided)) ||
        (container.modifiers.ordered.any { it is RcRoundedClipRectModifier } &&
          rcHasClickableDescendant(children)))
  ) {
    return false
  }
  // A group's rounded clip is drawn by the flat layout, which clips what it draws but not a
  // composed
  // child placed inside it. Such a group stays a component, whose clip is a real layer clip. (The
  // flattened container's own clip is one already: its modifiers are applied as a component's.)
  //
  // Likewise a group with a visibility: the flat layout hides what it draws, not a composed child.
  if (
    asGroup &&
      (container.modifiers.visibility != null ||
        container.modifiers.ordered.any { it is RcRoundedClipRectModifier }) &&
      rcHasComposedDescendant(children, plain, decided)
  ) {
    return false
  }
  // The flat layout aligns no `alignBy` child: a measure version 5 column honours it too.
  if (
    (container is RcLayoutNode.Row || container is RcLayoutNode.Column) &&
      children.any { it.modifiers.alignBy != null }
  ) {
    return false
  }
  if (container is RcLayoutNode.Box) {
    fun inline(nodes: List<RcLayoutNode>): List<RcLayoutNode> = nodes.flatMap {
      if (it is RcLayoutNode.Content && it.componentId in plain) inline(it.children) else listOf(it)
    }
    var composedSeen = false
    for (child in inline(children)) {
      // A plain group the flat layout leaves a component (see above) is composed too.
      val composed =
        child.componentId !in plain || !rcFlattens(child, plain, asGroup = true, decided)
      if (composed) composedSeen = true else if (composedSeen) return false
    }
  }
  return true
}

/** Whether a rounded clip comes before this component's click. */
private fun RcLayoutNode.clipsBeforeClick(): Boolean {
  val handler = modifiers.pressHandlerPosition ?: return false
  return modifiers.ordered.take(handler).any { it is RcRoundedClipRectModifier }
}

/** Whether any of [children], or anything below them, has a click. */
private fun rcHasClickableDescendant(children: List<RcLayoutNode>): Boolean =
  children.any { child ->
    child.modifiers.clicks.isNotEmpty() ||
      rcHasClickableDescendant(
        (if (child is RcLayoutNode.Content) child.children else child.flatContainerChildren())
          .orEmpty(),
      )
  }

/**
 * Whether any of [children], or anything plain below them, is composed rather than flattened: not
 * plain, or a plain group the flat layout leaves a component ([rcFlattens], as [rcFlatChildren]
 * decides it), such as a clickable a rounded clip cuts.
 */
private fun rcHasComposedDescendant(
  children: List<RcLayoutNode>,
  plain: Set<Int>,
  decided: RcFlatDecisions,
): Boolean = children.any { child ->
  child.componentId !in plain ||
    !rcFlattens(child, plain, asGroup = true, decided) ||
    decided.composedBelow.getOrPut(child.componentId) {
      rcHasComposedDescendant(
        (if (child is RcLayoutNode.Content) child.children else child.flatContainerChildren())
          .orEmpty(),
        plain,
        decided,
      )
    }
}

/**
 * The key a child is composed under, by component id: [RcPreparedDocument.stableKey] of the
 * document being played, so a stream's edit that renumbers a component keeps its composition.
 */
internal val LocalRcStableKeys = staticCompositionLocalOf<(Int) -> Long> { { it.toLong() } }

@Composable
@ReadOnlyComposable
internal fun rcStableKey(componentId: Int): Long = LocalRcStableKeys.current(componentId)

/**
 * Counts this text layout into the frame's [RcFrameStats], when something listens. A cache hit in
 * `TextMeasurer` is a copy of the cached result around the same paragraph, so the paragraph is what
 * tells a hit from a fresh layout.
 */
internal fun TextLayoutResult.counted(): TextLayoutResult {
  val stats = RcFrameStats.current
  if (stats != null) stats.textMeasured(multiParagraph)
  return this
}

/** The operations [RcFrameStats.drawCommands] counts: each issues canvas drawing calls. */
internal val DRAW_COMMAND_OPCODES: Set<Int> =
  setOf(
    RcOpcodes.DRAW_RECT,
    RcOpcodes.DRAW_TEXT_RUN,
    RcOpcodes.DRAW_BITMAP,
    RcOpcodes.DRAW_BITMAP_FONT_TEXT_RUN,
    RcOpcodes.DRAW_BITMAP_FONT_TEXT_RUN_ON_PATH,
    RcOpcodes.DRAW_CIRCLE,
    RcOpcodes.DRAW_BITMAP_INT,
    RcOpcodes.DRAW_LINE,
    RcOpcodes.DRAW_ROUND_RECT,
    RcOpcodes.DRAW_SECTOR,
    RcOpcodes.DRAW_TEXT_ON_PATH,
    RcOpcodes.DRAW_OVAL,
    RcOpcodes.DRAW_TEXT_ON_CIRCLE,
    RcOpcodes.DRAW_MESH_2D,
    RcOpcodes.DRAW_PATH,
    RcOpcodes.DRAW_TWEEN_PATH,
    RcOpcodes.DRAW_TEXT_ANCHOR,
    RcOpcodes.DRAW_BITMAP_SCALED,
    RcOpcodes.DRAW_BITMAP_TEXT_ANCHORED,
    RcOpcodes.DRAW_ARC,
  )
