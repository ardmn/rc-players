package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.jetbrains.skia.Bitmap
import org.jetbrains.skia.Image

/**
 * [RcBasicText] draws the same pixels as [BasicText] with the whole text. The threshold is 0, so
 * every text may be cut; the reference takes an `onTextLayout`, as the player's text does, since
 * without one [BasicText] draws some cases a pixel row differently.
 */
class RcLongTextTest {
  @Test(timeout = 300_000)
  fun aCutTextDrawsWhatTheWholeTextDraws() {
    val comparisons = CUT_TEXT_CASES.associate { it.label to drawsTheWhole(it) }

    val differing = comparisons.filterValues { !it.drawsTheSame }.keys
    val cutCount = comparisons.values.count { it.wasCut }
    assertTrue(
      differing.isEmpty(),
      "${differing.size} of ${comparisons.size} differ:\n" + differing.joinToString("\n"),
    )
    // Most are cut: a check that only ever compared the whole text with itself would pass too.
    assertTrue(cutCount > comparisons.size / 2, "only $cutCount of ${comparisons.size} were cut")
  }

  /**
   * A prefix whose unsettled last lines show in the box is not taken: they break where the prefix
   * ends, not where the whole text does. Each box shows the top of one of those lines.
   */
  @Test
  fun aPrefixWhoseLastLinesShowIsNotTaken() {
    for (text in listOf(longText("x"), "w ".repeat(SHORT_WORDS) + longText("y"))) {
      val prefix = layOut(text.take(RC_FIRST_TEXT_PREFIX_LENGTH), PREFIX_BOX_WIDTH)

      for (shown in 1..RC_UNSETTLED_PREFIX_LINES) {
        val boxHeight = prefix.getLineTop(prefix.lineCount - shown).toInt() + GLYPH_TOP
        val comparison =
          drawsTheWhole(
            CutTextCase("line ${-shown}", text, PREFIX_BOX_WIDTH, boxHeight, STYLE, UNLIMITED),
          )

        assertTrue(
          comparison.drawsTheSame,
          "${text.take(4)}: the box shows the prefix's line ${-shown}, drawn otherwise",
        )
      }
    }
  }

  @Test
  fun anAutoSizedCutTextDrawsWhatTheWholeTextDraws() {
    val text = longText("x")
    val style = TextStyle(color = Color.Black)
    val autoSize =
      TextAutoSize.StepBased(
        minFontSize = AUTO_SIZE_MIN,
        maxFontSize = AUTO_SIZE_MAX,
        stepSize = AUTO_SIZE_STEP,
      )

    val reference =
      render(AUTO_SIZE_BOX_WIDTH, AUTO_SIZE_BOX_HEIGHT) {
        BasicText(
          text,
          Modifier,
          style,
          onTextLayout = {},
          overflow = TextOverflow.Clip,
          autoSize = autoSize,
        )
      }
    var shownLength = -1
    val candidate =
      render(AUTO_SIZE_BOX_WIDTH, AUTO_SIZE_BOX_HEIGHT) {
        RcBasicText(
          text = text,
          modifier = Modifier,
          onTextLayout = { shownLength = it.single().layout.layoutInput.text.length },
          style = style,
          overflow = TextOverflow.Clip,
          maxLines = Int.MAX_VALUE,
          textMeasurer = rememberTextMeasurer(),
          autoSize = autoSize,
          autoSizeMinFontSize = AUTO_SIZE_MIN,
          longTextLength = 0,
        )
      }

    assertTrue(shownLength in 0 until text.length, "the text was not cut")
    assertContentEquals(reference, candidate)
  }

  /** The semantics hold the whole text, not the part laid out. */
  @OptIn(ExperimentalComposeUiApi::class)
  @Test
  fun theSemanticsHoldTheWholeText() {
    val text = longText("word ")

    val texts = semanticsTexts(SMALL_BOX) { cutText(text) }

    assertEquals(listOf(text), texts)
  }

  /**
   * A parent that asks a cut text its intrinsic size gets the whole text's, as from [BasicText]: a
   * `SubcomposeLayout` has none of its own and threw.
   */
  @Test
  fun anIntrinsicParentGetsTheWholeTextsSize() {
    val text = longText("word ")
    fun intrinsicRow(content: @Composable () -> Unit): IntArray =
      render(SMALL_BOX, TALL_BOX) { Row(Modifier.height(IntrinsicSize.Min)) { content() } }

    val reference = intrinsicRow { BasicText(text, Modifier, STYLE, onTextLayout = {}) }
    val candidate = intrinsicRow { cutText(text) }

    assertContentEquals(reference, candidate)
  }

  /**
   * A parent that asks again after the text changed gets the new text's size, not the old one's.
   */
  @Test
  fun anIntrinsicParentGetsTheChangedTextsHeight() {
    val after = "word ".repeat(WORDS_IN_A_TALL_BOX)
    var text by mutableStateOf("word ".repeat(WORDS_IN_A_TALL_BOX / 2))

    val reference =
      render(width = SMALL_BOX, height = TALL_BOX) {
        Row(Modifier.height(IntrinsicSize.Min)) {
          BasicText(text = after, style = STYLE)
        }
      }
    val candidate =
      renderAfterChange(width = SMALL_BOX, height = TALL_BOX, change = { text = after }) {
        Row(Modifier.height(IntrinsicSize.Min)) { cutText(text) }
      }

    assertContentEquals(reference, candidate)
  }

  /**
   * A parent that asks again after the text changed gets the new text's width, not the old one's.
   */
  @Test
  fun anIntrinsicParentGetsTheChangedTextsWidth() {
    val after = "word word"
    var text by mutableStateOf("word")
    @Composable
    fun underlined(content: @Composable () -> Unit) =
      Column(Modifier.width(IntrinsicSize.Max)) {
        content()
        Box(Modifier.fillMaxWidth().height(UNDERLINE_HEIGHT.dp).background(Color.Black))
      }

    val reference =
      render(width = SMALL_BOX, height = SMALL_BOX) {
        underlined { BasicText(text = after, style = STYLE) }
      }
    val candidate =
      renderAfterChange(width = SMALL_BOX, height = SMALL_BOX, change = { text = after }) {
        underlined { cutText(text) }
      }

    assertContentEquals(reference, candidate)
  }

  /** A cut text in a box that changed shows what the whole text shows in the new box. */
  @Test
  fun aCutTextInAResizedBoxDrawsWhatTheWholeTextDraws() {
    val text = longText("word ")
    var height by mutableStateOf(SMALL_BOX)

    val reference =
      render(width = SMALL_BOX, height = TALL_BOX) { BasicText(text = text, style = STYLE) }
    val candidate =
      renderAfterChange(width = SMALL_BOX, height = TALL_BOX, change = { height = TALL_BOX }) {
        Box(Modifier.size(SMALL_BOX.dp, height.dp)) { cutText(text) }
      }

    assertContentEquals(reference, candidate)
  }

  private fun isRightToLeft(char: Char): Boolean =
    Character.getDirectionality(char) in RIGHT_TO_LEFT_DIRECTIONALITIES

  /** One text in one box, style and line limit. */
  private class CutTextCase(
    val label: String,
    val text: String,
    val width: Int,
    val height: Int,
    val style: TextStyle,
    val limit: LineLimit,
  )

  private data class LineLimit(val overflow: TextOverflow, val maxLines: Int)

  /**
   * Whether [RcBasicText] drew a case as [BasicText] does, and whether it cut the text to do so.
   */
  private class CutTextComparison(val drawsTheSame: Boolean, val wasCut: Boolean)

  private fun drawsTheWhole(case: CutTextCase): CutTextComparison {
    var shownLength = -1
    val candidate =
      render(case.width, case.height) {
        RcBasicText(
          text = case.text,
          modifier = Modifier,
          onTextLayout = { shownLength = it.single().layout.layoutInput.text.length },
          style = case.style,
          overflow = case.limit.overflow,
          maxLines = case.limit.maxLines,
          textMeasurer = rememberTextMeasurer(),
          longTextLength = 0,
        )
      }
    val wasCut = shownLength in 0 until case.text.length
    val rightToLeft = case.text.any(::isRightToLeft)
    val referenceText = if (rightToLeft && wasCut) case.text.take(shownLength) else case.text
    val reference =
      render(case.width, case.height) {
        BasicText(
          referenceText,
          Modifier,
          case.style,
          onTextLayout = {},
          overflow = case.limit.overflow,
          maxLines = case.limit.maxLines,
        )
      }
    val breaksAsALongerText = !rightToLeft || !wasCut || breaksAsALongerText(case, shownLength)
    return CutTextComparison(
      drawsTheSame = breaksAsALongerText && reference.contentEquals(candidate),
      wasCut = wasCut,
    )
  }

  /**
   * Whether the lines a box shows of [case]'s text cut to [shownLength] break where they do in the
   * text [LONGER_RTL_REFERENCE] times as long. Pixels are compared against the cut text itself:
   * Skia measures a right-to-left run's glyphs from its logical end, so its subpixel positions
   * change with the run's length (a 20K-char Arabic word even fits a glyph more per line).
   */
  private fun breaksAsALongerText(case: CutTextCase, shownLength: Int): Boolean {
    val longer = case.text.take(shownLength * LONGER_RTL_REFERENCE)
    fun lineEnds(text: String): List<Int> {
      val layout = layOut(text, case.width, case.style)
      return (0 until layout.lineCount)
        .takeWhile { it < case.limit.maxLines && layout.getLineTop(it) < case.height }
        .map { layout.getLineEnd(it) }
    }
    return lineEnds(case.text.take(shownLength)) == lineEnds(longer)
  }

  @Composable
  private fun cutText(text: String) =
    RcBasicText(
      text = text,
      modifier = Modifier,
      onTextLayout = {},
      style = STYLE,
      overflow = TextOverflow.Clip,
      maxLines = Int.MAX_VALUE,
      textMeasurer = rememberTextMeasurer(),
      longTextLength = 0,
    )

  /** [text] laid out by [BasicText] at [width] in [style], in a box tall enough for its lines. */
  private fun layOut(text: String, width: Int, style: TextStyle = STYLE): TextLayoutResult {
    var layout: TextLayoutResult? = null
    render(width, TALL_BOX) { BasicText(text, Modifier, style, onTextLayout = { layout = it }) }
    return checkNotNull(layout)
  }

  /** The `Text` semantics of [content] in a [side] px square, in tree order. */
  @OptIn(ExperimentalComposeUiApi::class)
  private fun semanticsTexts(side: Int, content: @Composable () -> Unit): List<String> {
    val scene =
      ImageComposeScene(width = side, height = side, density = Density(1f)) {
        Box(Modifier.size(side.dp)) { content() }
      }
    try {
      scene.render(0L)
      return buildList {
        fun walk(node: SemanticsNode) {
          node.config.getOrNull(SemanticsProperties.Text)?.forEach { add(it.text) }
          node.children.forEach(::walk)
        }
        scene.semanticsOwners.firstOrNull()?.unmergedRootSemanticsNode?.let(::walk)
      }
    } finally {
      scene.close()
    }
  }

  /** [content] rendered, then rendered again after [change]: the second frame's pixels. */
  private fun renderAfterChange(
    width: Int,
    height: Int,
    change: () -> Unit,
    content: @Composable () -> Unit,
  ): IntArray {
    val scene =
      ImageComposeScene(width = width, height = height, density = Density(1f)) {
        Box(Modifier.size(width.dp, height.dp)) { content() }
      }
    try {
      scene.render(0L)
      change()
      return scene.render(0L).pixels(width, height)
    } finally {
      scene.close()
    }
  }

  private fun render(width: Int, height: Int, content: @Composable () -> Unit): IntArray {
    val scene =
      ImageComposeScene(width = width, height = height, density = Density(1f)) {
        Box(Modifier.size(width.dp, height.dp)) { content() }
      }
    try {
      return scene.render(0L).pixels(width, height)
    } finally {
      scene.close()
    }
  }

  private fun Image.pixels(width: Int, height: Int): IntArray {
    val bitmap = Bitmap().apply { allocN32Pixels(width, height) }
    check(readPixels(bitmap))
    return IntArray(width * height) { bitmap.getColor(it % width, it / width) }
  }

  private companion object {
    val STYLE = TextStyle(color = Color.Black, fontSize = 14.sp)

    /**
     * A text's length: past the third prefix try (1,024 x 4 x 4 = 16,384 chars), so the search can
     * run every step it takes before reaching the whole text.
     */
    const val LONG_TEXT_CHARS = 20_000

    /** [unit] repeated to about [LONG_TEXT_CHARS]. */
    fun longText(unit: String): String = unit.repeat(LONG_TEXT_CHARS / unit.length)

    /** Short words before a long one, so the prefix's last line breaks inside the long word. */
    const val SHORT_WORDS = 500

    /** Words whose lines, two to a [SMALL_BOX], end above the [TALL_BOX]'s bottom. */
    const val WORDS_IN_A_TALL_BOX = 400

    /** A line under a text, as wide as the text's max intrinsic width. */
    const val UNDERLINE_HEIGHT = 4

    /** Words of a last line wider than the widest box at the smallest style. */
    const val LONG_LINE_WORDS = 400

    const val PREFIX_BOX_WIDTH = 200

    /** Far enough into a line for an `x`'s ink to show. */
    const val GLYPH_TOP = 10

    /** A box tall enough that the line limit, not the height, ends the intrinsic layouts. */
    const val TALL_BOX = 4_000
    const val SMALL_BOX = 100

    const val AUTO_SIZE_BOX_WIDTH = 120
    const val AUTO_SIZE_BOX_HEIGHT = 90
    val AUTO_SIZE_MIN = 6.sp
    val AUTO_SIZE_MAX = 40.sp
    val AUTO_SIZE_STEP = 0.5.sp

    val UNLIMITED = LineLimit(TextOverflow.Clip, Int.MAX_VALUE)

    /** How much longer a text a cut right-to-left text's shown lines are checked against. */
    const val LONGER_RTL_REFERENCE = 4

    val RIGHT_TO_LEFT_DIRECTIONALITIES =
      setOf(
        Character.DIRECTIONALITY_RIGHT_TO_LEFT,
        Character.DIRECTIONALITY_RIGHT_TO_LEFT_ARABIC,
      )

    val TEXTS =
      listOf(
        "one word" to longText("x"),
        "words" to longText("word "),
        "mixed" to longText("Abc 123, déf-ghi; "),
        "lines" to longText("line\n"),
        "cjk" to longText("漢字かな"),
        "emoji" to longText("😀👍🏽"),
        "combining" to longText("é"),
        "digits" to longText("1234567890"),
        // A prefix of the short lines is narrower than the box, the whole text is not.
        "short lines, then a long one" to longText("ab\n") + "x ".repeat(LONG_LINE_WORDS),
        "arabic word" to longText("\u0628"),
        "arabic words" to longText("\u0643\u062a\u0627\u0628 "),
        "hebrew word" to longText("\u05d0"),
        "hebrew words" to longText("\u05e9\u05dc\u05d5\u05dd "),
        "both directions" to longText("abc \u05d0\u05d1\u05d2 123 "),
      )

    /** Narrower than a word, square, and wider than tall: width x height in px. */
    val BOXES = listOf(37 to 300, 200 to 200, 400 to 50)

    val STYLES =
      listOf(
        "14 sp start" to STYLE,
        "9 sp centred" to STYLE.copy(fontSize = 9.sp, textAlign = TextAlign.Center),
        "20 sp justified" to STYLE.copy(fontSize = 20.sp, textAlign = TextAlign.Justify),
        "12 sp end, line height 2" to
          STYLE.copy(fontSize = 12.sp, textAlign = TextAlign.End, lineHeight = 24.sp),
        "unspecified size" to STYLE.copy(fontSize = TextUnit.Unspecified),
      )

    /** Unlimited and limited lines, each clipped and ellipsized. */
    val LIMITS =
      listOf(
        UNLIMITED,
        LineLimit(TextOverflow.Ellipsis, Int.MAX_VALUE),
        LineLimit(TextOverflow.Clip, 3),
        LineLimit(TextOverflow.Ellipsis, 2),
      )

    /** Every text in every box, style and line limit: 14 x 3 x 5 x 4 cases. */
    val CUT_TEXT_CASES: List<CutTextCase> = TEXTS.flatMap { (textName, text) ->
      BOXES.flatMap { (width, height) ->
        STYLES.flatMap { (styleName, style) ->
          LIMITS.map { limit ->
            val label = "$textName in ${width}x$height, $styleName, $limit"
            CutTextCase(label, text, width, height, style, limit)
          }
        }
      }
    }
  }
}
