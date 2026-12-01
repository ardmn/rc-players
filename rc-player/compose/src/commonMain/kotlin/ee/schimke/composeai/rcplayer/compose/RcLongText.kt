package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.AlignmentLine
import androidx.compose.ui.layout.FirstBaseline
import androidx.compose.ui.layout.IntrinsicMeasurable
import androidx.compose.ui.layout.IntrinsicMeasureScope
import androidx.compose.ui.layout.LastBaseline
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.Measurable
import androidx.compose.ui.layout.MeasurePolicy
import androidx.compose.ui.layout.MeasureResult
import androidx.compose.ui.layout.MeasureScope
import androidx.compose.ui.layout.SubcomposeLayout
import androidx.compose.ui.layout.layout
import androidx.compose.ui.node.LayoutModifierNode
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.semantics.SemanticsPropertyReceiver
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.clearTextSubstitution
import androidx.compose.ui.semantics.getTextLayoutResult
import androidx.compose.ui.semantics.isShowingTextSubstitution
import androidx.compose.ui.semantics.setTextSubstitution
import androidx.compose.ui.semantics.showTextSubstitution
import androidx.compose.ui.semantics.text
import androidx.compose.ui.semantics.textSubstitution
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.MultiParagraphIntrinsics
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.constrainHeight
import androidx.compose.ui.unit.isSpecified
import kotlin.math.ceil
import kotlin.math.roundToInt

// Our own code: AndroidX lays the whole text out and hangs on a 1 MB word. Skia breaks a long word
// in quadratic time (fixed in Skia f49060a27f, not yet in skiko: CMP-11202).

/**
 * A layout of a text, of which the lines in [shownLines] are on screen, drawn [layoutTop] px below
 * the whole text's top.
 */
internal class RcShownTextLayout(
  val layout: TextLayoutResult,
  val shownLines: IntRange,
  val layoutTop: Float = 0f,
)

/**
 * [BasicText] that lays out only what can be seen of a text longer than [longTextLength]: a prefix
 * when a box or a line limit ends it, or the whole text in runs of whole lines when every line
 * shows. Size, overflow and semantics stay the whole text's.
 *
 * @param onTextLayout the layouts drawn, in text order, each with the lines it shows.
 * @param cuttable false where the whole text must be laid out (the Ahem metrics model).
 * @param autoSizeMinFontSize the smallest size [autoSize] may choose; the prefix is measured at it.
 * @param chunkLength the chars each run of lines is laid out from when every line shows.
 */
@Composable
internal fun RcBasicText(
  text: String,
  modifier: Modifier,
  onTextLayout: (List<RcShownTextLayout>) -> Unit,
  style: TextStyle,
  overflow: TextOverflow,
  maxLines: Int,
  textMeasurer: TextMeasurer,
  autoSize: TextAutoSize? = null,
  autoSizeMinFontSize: TextUnit = TextUnit.Unspecified,
  cuttable: Boolean = true,
  longTextLength: Int = RC_LONG_TEXT_LENGTH,
  chunkLength: Int = RC_TEXT_CHUNK_LENGTH,
) {
  val semantics = remember(text) { RcTextSemantics(text) }
  val shownText = semantics.displayedText
  val mayCut =
    rcTextBreaksLinesGreedily &&
      cuttable &&
      shownText.length > longTextLength &&
      (autoSize == null || autoSizeMinFontSize.isSpecified)
  val onShownLayouts: (List<RcShownTextLayout>) -> Unit =
    remember(onTextLayout, semantics) {
      { shown ->
        semantics.shownLayouts = shown
        onTextLayout(shown)
      }
    }
  val onWholeTextLayout: (TextLayoutResult) -> Unit =
    remember(onShownLayouts) {
      { layout ->
        onShownLayouts(
          listOf(RcShownTextLayout(layout = layout, shownLines = 0 until layout.lineCount)),
        )
      }
    }
  // One node holds the modifier and the text's semantics on both sides of the long-text length,
  // so its marquee, focus and press state survive, and a screen reader stops on it once.
  Layout(
    content = {
      if (mayCut) {
        RcCutText(
          text = shownText,
          onTextLayout = onShownLayouts,
          onWholeTextLayout = onWholeTextLayout,
          style = style,
          overflow = overflow,
          maxLines = maxLines,
          textMeasurer = textMeasurer,
          autoSize = autoSize,
          autoSizeMinFontSize = autoSizeMinFontSize,
          chunkLength = chunkLength,
        )
      } else {
        BasicText(
          text = shownText,
          modifier = Modifier.clearAndSetSemantics {},
          style = style,
          onTextLayout = onWholeTextLayout,
          overflow = overflow,
          maxLines = maxLines,
          autoSize = autoSize,
        )
      }
    },
    modifier = modifier.clearAndSetSemantics { with(semantics) { describe() } },
    measurePolicy = RcTextHostMeasurePolicy,
  )
}

/** Measures and places the text a [RcBasicText] shows as its own size and baselines. */
private val RcTextHostMeasurePolicy = MeasurePolicy { measurables, constraints ->
  val placeable = measurables.single().measure(constraints)
  layout(
    width = placeable.width,
    height = placeable.height,
    alignmentLines =
      mapOf(FirstBaseline to placeable[FirstBaseline], LastBaseline to placeable[LastBaseline]),
  ) {
    placeable.place(x = 0, y = 0)
  }
}

/** [RcBasicText]'s text past its long-text length: a prefix, or runs of every line. */
@Composable
private fun RcCutText(
  text: String,
  onTextLayout: (List<RcShownTextLayout>) -> Unit,
  onWholeTextLayout: (TextLayoutResult) -> Unit,
  style: TextStyle,
  overflow: TextOverflow,
  maxLines: Int,
  textMeasurer: TextMeasurer,
  autoSize: TextAutoSize?,
  autoSizeMinFontSize: TextUnit,
  chunkLength: Int,
) {
  val measureStyle = if (autoSize != null) style.copy(fontSize = autoSizeMinFontSize) else style
  val prefixes =
    remember(text, measureStyle, maxLines, overflow, textMeasurer) {
      RcVisibleTextPrefixes(
        text = text,
        style = measureStyle,
        maxLines = maxLines,
        clipsAtHeight = overflow != TextOverflow.Visible,
        textMeasurer = textMeasurer,
      )
    }
  val chunks =
    remember(text, style, textMeasurer, chunkLength) {
      RcTextChunks(
        text = text,
        style = style,
        textMeasurer = textMeasurer,
        chunkLength = chunkLength,
      )
    }
  val shownContent =
    remember(text, style, onWholeTextLayout, overflow, maxLines, autoSize) {
      RcShownTextContent { shown ->
        BasicText(
          text = shown,
          modifier = Modifier.clearAndSetSemantics {},
          style = style,
          onTextLayout = onWholeTextLayout,
          overflow = overflow,
          maxLines = maxLines,
          autoSize = autoSize,
        )
      }
    }
  val chunkedContent: @Composable () -> Unit =
    remember(text, chunks) {
      {
        Spacer(
          Modifier.layout { measurable, constraints ->
              val placeable = measurable.measure(constraints)
              layout(placeable.width, chunks.height, chunks.baselines()) { placeable.place(0, 0) }
            }
            // Its own layer: a sibling's redraw replays the runs instead of drawing each again.
            .graphicsLayer()
            .drawBehind { chunks.draw(this) },
        )
      }
    }
  SubcomposeLayout(
    RcWholeTextIntrinsicsElement(
      text = text,
      style = style,
      overflow = overflow,
      maxLines = maxLines,
      textMeasurer = textMeasurer,
    ),
  ) { constraints ->
    val showsEveryLine =
      autoSize == null &&
        maxLines == Int.MAX_VALUE &&
        constraints.hasBoundedWidth &&
        (overflow == TextOverflow.Visible || !constraints.hasBoundedHeight)
    val runs = if (showsEveryLine) chunks.at(constraints) else null
    if (runs != null) {
      onTextLayout(runs.map { it.shown })
      chunks.height = constraints.constrainHeight(ceil(runs.last().bottom).toInt())
      // Not `Constraints.fixed`: a megabyte's lines are taller than a `Constraints` can hold.
      val placeable =
        subcompose(slotId = RcTextSlot.CHUNKS, content = chunkedContent)
          .single()
          .measure(Constraints.fixedWidth(constraints.maxWidth))
      layout(
        placeable.width,
        placeable.height,
        mapOf(FirstBaseline to placeable[FirstBaseline], LastBaseline to placeable[LastBaseline]),
      ) {
        placeable.place(0, 0)
      }
    } else {
      val shown = prefixes.at(constraints)
      val placeable =
        subcompose(slotId = RcTextSlot.PREFIX, content = shownContent.showing(shown))
          .single()
          .measure(constraints)
      layout(
        placeable.width,
        placeable.height,
        mapOf(FirstBaseline to placeable[FirstBaseline], LastBaseline to placeable[LastBaseline]),
      ) {
        placeable.place(0, 0)
      }
    }
  }
}

/**
 * The semantics [BasicText] gives a text, for the node that holds [RcBasicText]'s modifier: the
 * whole text, its layout, and a translation shown in its place.
 */
private class RcTextSemantics(private val text: String) {
  /** A translation set by the platform, null for none. */
  private var substitution by mutableStateOf<String?>(null)
  private var showsSubstitution by mutableStateOf(false)

  /** The layouts last drawn, each with the lines it shows. */
  var shownLayouts: List<RcShownTextLayout> = emptyList()

  /** The text drawn: [substitution] while it shows, else [text]. */
  val displayedText: String
    get() = substitution?.takeIf { showsSubstitution } ?: text

  fun SemanticsPropertyReceiver.describe() {
    this.text = AnnotatedString(this@RcTextSemantics.text)
    substitution?.let {
      textSubstitution = AnnotatedString(it)
      isShowingTextSubstitution = showsSubstitution
    }
    setTextSubstitution { translated ->
      substitution = translated.text
      true
    }
    showTextSubstitution { shows ->
      val canShow = substitution != null
      if (canShow) showsSubstitution = shows
      canShow
    }
    clearTextSubstitution {
      substitution = null
      showsSubstitution = false
      true
    }
    // A cut text, or one drawn in several runs, has no layout of all its chars to give.
    getTextLayoutResult { layouts ->
      val whole =
        shownLayouts.singleOrNull()?.layout?.takeIf { it.layoutInput.text.text == displayedText }
      whole?.let(layouts::add)
      whole != null
    }
  }
}

/** What [RcBasicText] composes: one text of a prefix, or the runs of lines of the whole text. */
private enum class RcTextSlot {
  PREFIX,
  CHUNKS,
}

/**
 * The text's content for each prefix shown, kept while the prefix stands: `subcompose` composes
 * again for a new lambda, so one per measure would recompose the text on every measure.
 */
private class RcShownTextContent(private val content: @Composable (shown: String) -> Unit) {
  private var lastShown: String? = null
  private var lastContent: (@Composable () -> Unit)? = null

  fun showing(shown: String): @Composable () -> Unit {
    val kept = lastContent
    return if (kept != null && shown == lastShown) {
      kept
    } else {
      val content: @Composable () -> Unit = { content(shown) }
      lastShown = shown
      lastContent = content
      content
    }
  }
}

/**
 * [rcVisibleTextPrefix] for one text, style and line limit: the text's scan runs once, and the
 * prefix is searched again only when the constraints change.
 */
private class RcVisibleTextPrefixes(
  private val text: String,
  private val style: TextStyle,
  private val maxLines: Int,
  private val clipsAtHeight: Boolean,
  private val textMeasurer: TextMeasurer,
) {
  private val firstLetter = text.indexOfFirst { it.isLetter() }
  private var lastConstraints: Constraints? = null
  private var lastPrefix = RcTextPrefix(shown = text, fonts = null)

  fun at(constraints: Constraints): String {
    // A font that loads later lays the text out again, as `TextMeasurer`'s own cache does.
    val fontsChanged = lastPrefix.fonts?.hasStaleResolvedFonts == true
    if (constraints != lastConstraints || fontsChanged) {
      lastConstraints = constraints
      lastPrefix =
        rcVisibleTextPrefix(
          text = text,
          firstLetter = firstLetter,
          constraints = constraints,
          style = style,
          maxLines = maxLines,
          clipsAtHeight = clipsAtHeight,
          textMeasurer = textMeasurer,
        )
    }
    return lastPrefix.shown
  }
}

/** A prefix to show, and the fonts of the last layout that chose it (null for none). */
private class RcTextPrefix(val shown: String, val fonts: MultiParagraphIntrinsics?)

/**
 * The first prefix of [text], each try [RC_TEXT_PREFIX_GROWTH] times longer, that shows all of
 * [text] visible in [constraints] within [maxLines]; [text] itself when none does. [firstLetter] is
 * the index of its first letter, -1 for none. The box's height ends the text only when it
 * [clipsAtHeight].
 */
private fun rcVisibleTextPrefix(
  text: String,
  firstLetter: Int,
  constraints: Constraints,
  style: TextStyle,
  maxLines: Int,
  clipsAtHeight: Boolean,
  textMeasurer: TextMeasurer,
): RcTextPrefix {
  val heightEndsText = clipsAtHeight && constraints.hasBoundedHeight
  if (!constraints.hasBoundedWidth || (!heightEndsText && maxLines == Int.MAX_VALUE)) {
    return RcTextPrefix(shown = text, fonts = null)
  }
  var fonts: MultiParagraphIntrinsics? = null
  var length = RC_FIRST_TEXT_PREFIX_LENGTH
  while (length < text.length) {
    val cut = surrogateSafeEnd(text = text, end = length)
    if (cut >= text.length) break
    if (cut > firstLetter) {
      val laidOut =
        textMeasurer.measure(
          text = text.substring(0, cut),
          style = style,
          overflow = TextOverflow.Clip,
          maxLines = Int.MAX_VALUE,
          constraints =
            Constraints(minWidth = constraints.minWidth, maxWidth = constraints.maxWidth),
        )
      fonts = laidOut.multiParagraph.intrinsics
      val settled = laidOut.lineCount - RC_UNSETTLED_PREFIX_LINES
      val pastTheBox =
        heightEndsText && settled > 0 && laidOut.getLineBottom(settled - 1) > constraints.maxHeight
      if (
        settled > 0 &&
          laidOut.multiParagraph.intrinsics.maxIntrinsicWidth >= constraints.maxWidth &&
          (settled > maxLines || pastTheBox)
      ) {
        return RcTextPrefix(shown = text.substring(0, cut), fonts = fonts)
      }
    }
    length *= RC_TEXT_PREFIX_GROWTH
  }
  return RcTextPrefix(shown = text, fonts = fonts)
}

/** [end], or one past it when it would fall between the halves of a surrogate pair. */
private fun surrogateSafeEnd(text: String, end: Int): Int =
  if (end in 1 until text.length && text[end - 1].isHighSurrogate()) end + 1 else end

/**
 * A run of the whole text's lines: [shown]'s layout starts up to a few lines earlier, for the
 * shaping context, and its shown lines are drawn from [top] to [bottom] of the whole text.
 */
private class RcTextChunk(
  val shown: RcShownTextLayout,
  val top: Float,
  private val isFirst: Boolean,
  private val isLast: Boolean,
) {
  private val layout = shown.layout

  /**
   * Where the next run's first line stands; for the last run, its last line's bottom. Lines overlap
   * by their leading, so a line's bottom is below the next line's top.
   */
  val bottom: Float =
    shown.layoutTop +
      if (isLast) layout.getLineBottom(shown.shownLines.last)
      else layout.getLineTop(shown.shownLines.last + 1)

  /** Where [line] of this run's layout has its baseline in the whole text, px. */
  fun baseline(line: Int): Float = shown.layoutTop + layout.getLineBaseline(line)

  /**
   * Draws the shown lines; ink past the text's first or last line is drawn as the whole draws it.
   */
  fun draw(scope: DrawScope) =
    with(scope) {
      val clipTop = if (isFirst) top - size.height else top
      val clipBottom = if (isLast) bottom + size.height else bottom
      clipRect(left = -size.width, top = clipTop, right = 2 * size.width, bottom = clipBottom) {
        translate(top = shown.layoutTop) { drawText(layout) }
      }
    }
}

/**
 * The whole text cut into [RcTextChunk]s at one width, kept until the width or the fonts change;
 * null for a text that never wraps, which Skia lays out whole in linear time.
 */
private class RcTextChunks(
  private val text: String,
  private val style: TextStyle,
  private val textMeasurer: TextMeasurer,
  private val chunkLength: Int,
) {
  private var lastWidth: IntRange? = null
  private var lastChunks: RcChunkedText? = null
  private var shownChunks by mutableStateOf<List<RcTextChunk>>(emptyList())

  /** The height the shown chunks take within their constraints, px. */
  var height by mutableIntStateOf(0)

  fun at(constraints: Constraints): List<RcTextChunk>? {
    val width = constraints.minWidth..constraints.maxWidth
    val fontsChanged =
      lastChunks?.runs?.first()?.shown?.layout?.multiParagraph?.intrinsics?.hasStaleResolvedFonts ==
        true
    if (width != lastWidth || fontsChanged) {
      lastWidth = width
      lastChunks =
        rcTextChunks(
          text = text,
          style = style,
          width = width,
          textMeasurer = textMeasurer,
          chunkLength = chunkLength,
        )
    }
    return lastChunks?.takeIf { it.wraps }?.runs?.also { shownChunks = it }
  }

  /** The first run's first baseline and the last run's last, px from the first run's top. */
  fun baselines(): Map<AlignmentLine, Int> {
    val first = shownChunks.firstOrNull() ?: return emptyMap()
    val last = shownChunks.last()
    return mapOf(
      FirstBaseline to first.baseline(first.shown.shownLines.first).roundToInt(),
      LastBaseline to last.baseline(last.shown.shownLines.last).roundToInt(),
    )
  }

  fun draw(scope: DrawScope) = shownChunks.forEach { it.draw(scope) }
}

/**
 * [text] at [width] in runs of whole lines, each from [chunkLength] chars after [RC_CONTEXT_LINES]
 * lines of context, less its [RC_UNSETTLED_PREFIX_LINES] unsettled last lines: O(N x chunk / line).
 */
private fun rcTextChunks(
  text: String,
  style: TextStyle,
  width: IntRange,
  textMeasurer: TextMeasurer,
  chunkLength: Int,
): RcChunkedText {
  val chunks = mutableListOf<RcTextChunk>()
  var wraps = false
  var lineStarts = listOf(0)
  // The first line keeps its own top, which a negative ascent can put above 0.
  var top: Float? = null
  // Runs stand on baselines: Skia rounds each line's top and bottom, so stacking tops drifts.
  var nextRunBaseline = 0f
  var length = chunkLength
  while (true) {
    val shownStart = lineStarts.last()
    val end = surrogateSafeEnd(text = text, end = minOf(text.length, shownStart + length))
    val isLast = end == text.length
    val laidOut =
      rcLaidOutAfterContext(
        text = text,
        lineStarts = lineStarts,
        end = end,
        style = style,
        width = width,
        textMeasurer = textMeasurer,
      )
    val layout = laidOut.layout
    val firstShown = laidOut.firstShownLine
    val endShown = if (isLast) layout.lineCount else layout.lineCount - RC_UNSETTLED_PREFIX_LINES
    if (endShown <= firstShown) {
      length *= RC_TEXT_PREFIX_GROWTH
      continue
    }
    wraps =
      wraps ||
        (firstShown until endShown).any { line -> !endsAtLineBreak(layout = layout, line = line) }
    val layoutTop = if (top == null) 0f else nextRunBaseline - layout.getLineBaseline(firstShown)
    val chunk =
      RcTextChunk(
        shown =
          RcShownTextLayout(
            layout = layout,
            shownLines = firstShown until endShown,
            layoutTop = layoutTop,
          ),
        top = top ?: layout.getLineTop(firstShown),
        isFirst = top == null,
        isLast = isLast,
      )
    chunks += chunk
    if (isLast) break
    top = chunk.bottom
    nextRunBaseline = chunk.baseline(endShown)
    lineStarts = (firstShown..endShown).map { laidOut.start + layout.getLineStart(it) }
    length = chunkLength
  }
  return RcChunkedText(runs = chunks, wraps = wraps)
}

/** A text's runs of lines, and whether any line wraps: a text that never wraps is shown whole. */
private class RcChunkedText(val runs: List<RcTextChunk>, val wraps: Boolean)

/** A run's layout, from [start] in the whole text, whose line [firstShownLine] starts the run. */
private class RcContextLayout(val layout: TextLayoutResult, val start: Int, val firstShownLine: Int)

/**
 * The text from the last of [lineStarts] to [end], laid out after as many of the lines before it as
 * keep its first line where the whole text starts it: a line laid out alone may shape its first
 * char without its neighbour (Arabic joining) and break elsewhere.
 */
private fun rcLaidOutAfterContext(
  text: String,
  lineStarts: List<Int>,
  end: Int,
  style: TextStyle,
  width: IntRange,
  textMeasurer: TextMeasurer,
): RcContextLayout {
  val shownStart = lineStarts.last()
  val contexts = (minOf(RC_CONTEXT_LINES, lineStarts.size - 1) downTo 0)
  for (contextLines in contexts) {
    val start = lineStarts[lineStarts.size - 1 - contextLines]
    val layout =
      textMeasurer.measure(
        text = text.substring(start, end),
        style = style,
        overflow = TextOverflow.Clip,
        maxLines = Int.MAX_VALUE,
        constraints = Constraints(minWidth = width.first, maxWidth = width.last),
      )
    val keepsTheBreaks =
      contextLines < layout.lineCount &&
        (1..contextLines).all { line ->
          start + layout.getLineStart(line) == lineStarts[lineStarts.size - 1 - contextLines + line]
        }
    if (keepsTheBreaks || contextLines == 0) {
      return RcContextLayout(layout = layout, start = start, firstShownLine = contextLines)
    }
  }
  error("unreachable: no context is always kept")
}

/** Whether [line] of [layout] ends at a line break or the text's end, not where it wrapped. */
private fun endsAtLineBreak(layout: TextLayoutResult, line: Int): Boolean {
  // A line's end leaves its line break out.
  val end = layout.getLineEnd(line)
  val laidOutText = layout.layoutInput.text
  return end == laidOutText.length || laidOutText[end] == '\n'
}

/** [text]'s first [RC_LONG_TEXT_LENGTH] chars, never between the halves of a surrogate pair. */
private fun longTextHead(text: String): String =
  text.take(surrogateSafeEnd(text = text, end = RC_LONG_TEXT_LENGTH))

/**
 * Text longer than this may be cut to what can be seen. One word this long took 19 ms per Skia
 * layout in a 200 px box on a desktop JVM, and a text lays out a few times a frame.
 */
internal const val RC_LONG_TEXT_LENGTH: Int = 16_384

/** The first prefix [rcVisibleTextPrefix] tries. */
internal const val RC_FIRST_TEXT_PREFIX_LENGTH: Int = 1024

/**
 * How much longer each prefix [rcVisibleTextPrefix] tries is: a geometric search lays out at most
 * log4(n) prefixes, and their total length stays under 4/3 of the last one.
 */
internal const val RC_TEXT_PREFIX_GROWTH: Int = 4

/** The prefix's last lines, which the word it cuts may break differently than the whole text. */
internal const val RC_UNSETTLED_PREFIX_LINES: Int = 2

/**
 * The chars past its first line each run of a fully shown long text is laid out from: a 2 KiB run
 * of one 200 px word is about 45 lines, so its quadratic break stays under 0.1 M cluster steps.
 */
internal const val RC_TEXT_CHUNK_LENGTH: Int = 2048

/** The most lines before a run it is laid out after, for the shaping of its first char. */
internal const val RC_CONTEXT_LINES: Int = 3

/**
 * The whole text's intrinsic sizes, as [BasicText] reports them: a [SubcomposeLayout] has none of
 * its own, and a parent that asks (a `FitBox`'s probe, an intrinsic row) would throw.
 */
private data class RcWholeTextIntrinsicsElement(
  val text: String,
  val style: TextStyle,
  val overflow: TextOverflow,
  val maxLines: Int,
  val textMeasurer: TextMeasurer,
) : ModifierNodeElement<RcWholeTextIntrinsicsNode>() {
  override fun create() = RcWholeTextIntrinsicsNode(this)

  override fun update(node: RcWholeTextIntrinsicsNode) {
    node.element = this
  }
}

private class RcWholeTextIntrinsicsNode(element: RcWholeTextIntrinsicsElement) :
  Modifier.Node(), LayoutModifierNode {
  var element: RcWholeTextIntrinsicsElement = element
    set(value) {
      field = value
      unboundedIntrinsics = null
      lastHeightLayout = null
    }

  /** The whole text's intrinsics, from one layout of it per element and set of fonts. */
  private var unboundedIntrinsics: MultiParagraphIntrinsics? = null

  /** The layout the height intrinsics last asked for, at its width. */
  private var lastHeightLayout: TextLayoutResult? = null

  override fun MeasureScope.measure(
    measurable: Measurable,
    constraints: Constraints,
  ): MeasureResult {
    val placeable = measurable.measure(constraints)
    return layout(placeable.width, placeable.height) { placeable.place(0, 0) }
  }

  /**
   * The text laid out at [width]. At a bounded width only its first [RC_LONG_TEXT_LENGTH] chars
   * are: Skia breaks a long word quadratically (a megabyte took 87 s under a `FitBox`), so the
   * height is then that prefix's, a lower bound, exact once the prefix fills [maxLines].
   */
  private fun laidOut(width: Int): TextLayoutResult =
    element.textMeasurer.measure(
      text = if (width == Constraints.Infinity) element.text else longTextHead(element.text),
      style = element.style,
      overflow = element.overflow,
      maxLines = element.maxLines,
      constraints =
        if (width == Constraints.Infinity) Constraints() else Constraints(maxWidth = width),
    )

  // A font that loads later lays the text out again, as `TextMeasurer`'s own cache does.
  private fun intrinsics(): MultiParagraphIntrinsics =
    unboundedIntrinsics?.takeUnless { it.hasStaleResolvedFonts }
      ?: laidOut(Constraints.Infinity).multiParagraph.intrinsics.also { unboundedIntrinsics = it }

  private fun heightAt(width: Int): Int =
    lastHeightLayout
      ?.takeIf {
        it.layoutInput.constraints.maxWidth == width &&
          !it.multiParagraph.intrinsics.hasStaleResolvedFonts
      }
      ?.size
      ?.height ?: laidOut(width).also { lastHeightLayout = it }.size.height

  override fun IntrinsicMeasureScope.minIntrinsicWidth(
    measurable: IntrinsicMeasurable,
    height: Int,
  ): Int = ceil(intrinsics().minIntrinsicWidth).toInt()

  override fun IntrinsicMeasureScope.maxIntrinsicWidth(
    measurable: IntrinsicMeasurable,
    height: Int,
  ): Int = ceil(intrinsics().maxIntrinsicWidth).toInt()

  override fun IntrinsicMeasureScope.minIntrinsicHeight(
    measurable: IntrinsicMeasurable,
    width: Int,
  ): Int = heightAt(width)

  override fun IntrinsicMeasureScope.maxIntrinsicHeight(
    measurable: IntrinsicMeasurable,
    width: Int,
  ): Int = heightAt(width)
}
