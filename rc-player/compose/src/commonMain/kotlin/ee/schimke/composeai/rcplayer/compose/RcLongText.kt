package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.FirstBaseline
import androidx.compose.ui.layout.IntrinsicMeasurable
import androidx.compose.ui.layout.IntrinsicMeasureScope
import androidx.compose.ui.layout.LastBaseline
import androidx.compose.ui.layout.Measurable
import androidx.compose.ui.layout.MeasureResult
import androidx.compose.ui.layout.MeasureScope
import androidx.compose.ui.layout.SubcomposeLayout
import androidx.compose.ui.node.LayoutModifierNode
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.text
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.isSpecified
import kotlin.math.ceil

// AndroidX counterpart: none. AndroidX lays the whole text out (a multi-line `CoreText` in a
// `StaticLayout`, AndroidPaintContext.java:701; the embedded Compose player in a `BasicText`).

/**
 * [BasicText] that lays out only the visible prefix of a text longer than [longTextLength], since
 * Skia breaks a too-long word in quadratic time; size, overflow and semantics stay the whole
 * text's.
 *
 * @param cuttable false where the whole text must be laid out (the Ahem metrics model).
 * @param autoSizeMinFontSize the smallest size [autoSize] may choose; the prefix is measured at it.
 */
@Composable
internal fun RcBasicText(
  text: String,
  modifier: Modifier,
  onTextLayout: (TextLayoutResult) -> Unit,
  style: TextStyle,
  overflow: TextOverflow,
  maxLines: Int,
  textMeasurer: TextMeasurer,
  autoSize: TextAutoSize? = null,
  autoSizeMinFontSize: TextUnit = TextUnit.Unspecified,
  cuttable: Boolean = true,
  longTextLength: Int = RC_LONG_TEXT_LENGTH,
) {
  val mayCut =
    rcTextBreaksLinesGreedily &&
      cuttable &&
      text.length > longTextLength &&
      overflow != TextOverflow.Visible &&
      (autoSize == null || autoSizeMinFontSize.isSpecified)
  if (!mayCut) {
    BasicText(
      text = text,
      modifier = modifier,
      style = style,
      onTextLayout = onTextLayout,
      overflow = overflow,
      maxLines = maxLines,
      autoSize = autoSize,
    )
    return
  }
  val measureStyle = if (autoSize != null) style.copy(fontSize = autoSizeMinFontSize) else style
  val prefixes =
    remember(text, measureStyle, maxLines, textMeasurer) {
      RcVisibleTextPrefixes(text, measureStyle, maxLines, textMeasurer)
    }
  val shownContent =
    remember(text, style, onTextLayout, overflow, maxLines, autoSize) {
      RcShownTextContent { shown ->
        BasicText(
          text = shown,
          // The outermost value of a key wins on a node: the whole text, not the prefix.
          modifier = Modifier.semantics { this.text = AnnotatedString(text) },
          style = style,
          onTextLayout = onTextLayout,
          overflow = overflow,
          maxLines = maxLines,
          autoSize = autoSize,
        )
      }
    }
  SubcomposeLayout(
    modifier.then(RcWholeTextIntrinsicsElement(text, style, overflow, maxLines, textMeasurer)),
  ) { constraints ->
    val shown = prefixes.at(constraints)
    val placeable = subcompose(Unit, shownContent.showing(shown)).single().measure(constraints)
    layout(
      placeable.width,
      placeable.height,
      mapOf(FirstBaseline to placeable[FirstBaseline], LastBaseline to placeable[LastBaseline]),
    ) {
      placeable.place(0, 0)
    }
  }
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
 * [rcVisibleTextPrefix] for one text, style and line limit: the text's scans run once, and the
 * prefix is searched again only when the constraints change.
 */
private class RcVisibleTextPrefixes(
  private val text: String,
  private val style: TextStyle,
  private val maxLines: Int,
  private val textMeasurer: TextMeasurer,
) {
  private val hasRightToLeft = text.any(::isRightToLeft)
  private val firstLetter = text.indexOfFirst { it.isLetter() }
  private var lastConstraints: Constraints? = null
  private var lastPrefix = text

  fun at(constraints: Constraints): String {
    if (constraints != lastConstraints) {
      lastConstraints = constraints
      lastPrefix =
        if (hasRightToLeft) {
          text
        } else {
          rcVisibleTextPrefix(text, firstLetter, constraints, style, maxLines, textMeasurer)
        }
    }
    return lastPrefix
  }
}

/**
 * The first prefix of [text], each try [RC_TEXT_PREFIX_GROWTH] times longer, that shows all of
 * [text] visible in [constraints]; [text] itself when none does. [firstLetter] is the index of its
 * first letter, -1 for none.
 */
internal fun rcVisibleTextPrefix(
  text: String,
  firstLetter: Int,
  constraints: Constraints,
  style: TextStyle,
  maxLines: Int,
  textMeasurer: TextMeasurer,
): String {
  if (!constraints.hasBoundedHeight || !constraints.hasBoundedWidth) return text
  var length = RC_FIRST_TEXT_PREFIX_LENGTH
  while (length < text.length) {
    // Never between the halves of a surrogate pair.
    val cut = if (text[length - 1].isHighSurrogate()) length + 1 else length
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
      val settled = laidOut.lineCount - RC_UNSETTLED_PREFIX_LINES
      if (
        settled > 0 &&
          laidOut.multiParagraph.intrinsics.maxIntrinsicWidth >= constraints.maxWidth &&
          (settled > maxLines || laidOut.getLineBottom(settled - 1) > constraints.maxHeight)
      ) {
        return text.substring(0, cut)
      }
    }
    length *= RC_TEXT_PREFIX_GROWTH
  }
  return text
}

/** [text]'s first [RC_LONG_TEXT_LENGTH] chars, never between the halves of a surrogate pair. */
private fun longTextHead(text: String): String {
  val length =
    if (text.length > RC_LONG_TEXT_LENGTH && text[RC_LONG_TEXT_LENGTH - 1].isHighSurrogate()) {
      RC_LONG_TEXT_LENGTH + 1
    } else {
      RC_LONG_TEXT_LENGTH
    }
  return text.take(length)
}

/** Right-to-left letters, Arabic digits and the bidi controls. */
private fun isRightToLeft(char: Char): Boolean =
  when (char.code) {
    in 0x0590..0x08FF, // Hebrew, Arabic, Syriac, Thaana, NKo, Samaritan, Mandaic
    in 0xFB1D..0xFDFF, // Hebrew and Arabic presentation forms A
    in 0xFE70..0xFEFF, // Arabic presentation forms B
    0x061C, // Arabic letter mark
    0x200F, // right-to-left mark
    in 0x202A..0x202E, // embeddings and overrides
    in 0x2066..0x2069 -> true // isolates
    // The supplementary right-to-left blocks, U+10800..U+10FFF and U+1E800..U+1EFFF.
    in 0xD802..0xD803,
    0xD83A,
    0xD83B -> true
    else -> false
  }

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
      unboundedWidths = null
      lastHeightWidth = UNMEASURED
    }

  /** The whole text's min and max intrinsic widths, from one layout of it per element. */
  private var unboundedWidths: RcIntrinsicWidths? = null

  /** The width the height intrinsics last asked for, and the height laid out at it. */
  private var lastHeightWidth = UNMEASURED
  private var lastHeight = 0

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

  private fun widths(): RcIntrinsicWidths =
    unboundedWidths
      ?: laidOut(Constraints.Infinity)
        .multiParagraph
        .intrinsics
        .let {
          RcIntrinsicWidths(
            min = ceil(it.minIntrinsicWidth).toInt(),
            max = ceil(it.maxIntrinsicWidth).toInt(),
          )
        }
        .also { unboundedWidths = it }

  private fun heightAt(width: Int): Int {
    if (width != lastHeightWidth) {
      lastHeight = laidOut(width).size.height
      lastHeightWidth = width
    }
    return lastHeight
  }

  override fun IntrinsicMeasureScope.minIntrinsicWidth(
    measurable: IntrinsicMeasurable,
    height: Int,
  ): Int = widths().min

  override fun IntrinsicMeasureScope.maxIntrinsicWidth(
    measurable: IntrinsicMeasurable,
    height: Int,
  ): Int = widths().max

  override fun IntrinsicMeasureScope.minIntrinsicHeight(
    measurable: IntrinsicMeasurable,
    width: Int,
  ): Int = heightAt(width)

  override fun IntrinsicMeasureScope.maxIntrinsicHeight(
    measurable: IntrinsicMeasurable,
    width: Int,
  ): Int = heightAt(width)

  private companion object {
    /** [lastHeightWidth] before any height was asked: no width a parent passes. */
    const val UNMEASURED = -1
  }
}

/** A text's min and max intrinsic widths in px. */
private class RcIntrinsicWidths(val min: Int, val max: Int)
