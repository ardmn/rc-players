package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.layout.FirstBaseline
import androidx.compose.ui.layout.LastBaseline
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds
import kotlin.time.measureTime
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
    val rightToLeft = CUT_TEXT_CASES.filter { case -> case.text.any(::isRightToLeft) }
    val rightToLeftCutCount = rightToLeft.count { case -> comparisons.getValue(case.label).wasCut }
    assertTrue(
      differing.isEmpty(),
      "${differing.size} of ${comparisons.size} differ:\n" + differing.joinToString("\n"),
    )
    // Most are cut: a check that only ever compared the whole text with itself would pass too.
    assertTrue(cutCount > comparisons.size / 2, "only $cutCount of ${comparisons.size} were cut")
    assertTrue(
      rightToLeftCutCount > rightToLeft.size / 2,
      "only $rightToLeftCutCount of ${rightToLeft.size} right-to-left texts were cut",
    )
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

  /**
   * A text crossing its long-text length either way keeps its modifier's nodes, and so a marquee's
   * position or the focus they hold.
   */
  @Test
  fun aTextCrossingTheLongTextLengthKeepsItsModifiersNodes() {
    val short = "word ".repeat(WORDS_UP_TO_THE_LONG_TEXT_LENGTH)
    val long = short + "word "
    for ((before, after) in listOf(short to long, long to short)) {
      var text by mutableStateOf(before)
      val createdNodes = mutableListOf<Modifier.Node>()

      renderAfterChange(width = SMALL_BOX, height = SMALL_BOX, change = { text = after }) {
        RcBasicText(
          text = text,
          modifier = RecordedNodeElement(createdNodes),
          onTextLayout = {},
          style = STYLE,
          overflow = TextOverflow.Clip,
          maxLines = Int.MAX_VALUE,
          textMeasurer = rememberTextMeasurer(),
          longTextLength = short.length,
        )
      }

      assertEquals(1, createdNodes.size, "${before.length} to ${after.length} chars")
    }
  }

  /** A modifier whose every node is added to [createdNodes] when made. */
  private data class RecordedNodeElement(val createdNodes: MutableList<Modifier.Node>) :
    ModifierNodeElement<Modifier.Node>() {
    override fun create(): Modifier.Node = object : Modifier.Node() {}.also { createdNodes += it }

    override fun update(node: Modifier.Node) {}
  }

  private fun isRightToLeft(char: Char): Boolean =
    Character.getDirectionality(char) in RIGHT_TO_LEFT_DIRECTIONALITIES

  /**
   * A text whose every line shows, below an unbounded height or past its box, is laid out in runs
   * of lines that break, stack and align as the whole text's lines. Pixels are not compared: Skia
   * draws a glyph deep in a long run on another subpixel than the same glyph near its start.
   */
  @Test(timeout = 300_000)
  fun aTextThatShowsEveryLineBreaksItsLinesAsTheWholeText() {
    val comparisons = EVERY_LINE_CASES.associate { case -> case.label to linesOfTheWhole(case) }

    val differing = comparisons.filterValues { !it.drawsTheSame }.keys
    val chunkedCount = comparisons.values.count { it.wasCut }
    assertTrue(
      differing.isEmpty(),
      "${differing.size} of ${comparisons.size} differ:\n" + differing.joinToString("\n"),
    )
    assertTrue(
      chunkedCount > comparisons.size / 2,
      "only $chunkedCount of ${comparisons.size} were laid out in runs",
    )
  }

  /**
   * The runs of a text whose every line shows draw each line where the whole text stands it: the
   * reference draws every line of the whole text by itself on that line's baseline.
   */
  @Test(timeout = 300_000)
  fun theRunsOfATextThatShowsEveryLineDrawItsLinesAtTheWholeTextsTops() {
    val differing = STACKED_RUN_CASES.filterNot { (_, text, style) ->
      val whole = layOut(text = text, width = PREFIX_BOX_WIDTH, style = style)
      val height = whole.size.height
      val lineByLine =
        render(width = PREFIX_BOX_WIDTH, height = height) {
          LinesDrawnOneByOne(whole = whole, style = style)
        }
      var runCount = 0
      val inRuns =
        render(width = PREFIX_BOX_WIDTH, height = height) {
          Box(Modifier.wrapContentHeight(align = Alignment.Top, unbounded = true)) {
            RcBasicText(
              text = text,
              modifier = Modifier,
              onTextLayout = { runCount = it.size },
              style = style,
              overflow = TextOverflow.Clip,
              maxLines = Int.MAX_VALUE,
              textMeasurer = rememberTextMeasurer(),
              longTextLength = 0,
              chunkLength = TEST_CHUNK_LENGTH,
            )
          }
        }

      runCount > 1 && lineByLine.contentEquals(inRuns)
    }

    assertTrue(differing.isEmpty(), differing.joinToString("\n") { it.first })
  }

  /** Each line of [whole] laid out by itself and drawn on the baseline [whole] gives that line. */
  @Composable
  private fun LinesDrawnOneByOne(whole: TextLayoutResult, style: TextStyle) {
    val textMeasurer = rememberTextMeasurer()
    val text = whole.layoutInput.text.text
    Spacer(
      Modifier.fillMaxWidth().drawBehind {
        for (line in 0 until whole.lineCount) {
          val lineAlone =
            textMeasurer.measure(
              text = text.substring(whole.getLineStart(line), whole.getLineEnd(line)),
              style = style,
              constraints = Constraints(maxWidth = size.width.toInt()),
            )
          translate(top = whole.getLineBaseline(line) - lineAlone.getLineBaseline(0)) {
            drawText(lineAlone)
          }
        }
      },
    )
  }

  /** A megabyte of one word draws its first frame within a budget wherever it is shown. */
  @Test(timeout = 300_000)
  fun aMegabyteWordDrawsItsFirstFrameInTime() {
    val slow = MEGABYTE_CASES.mapNotNull { (label, budget, content) ->
      val elapsed = measureTime { render(SMALL_BOX * 2, SMALL_BOX * 2, content) }
      "$label: $elapsed, budget $budget".takeIf { elapsed > budget }
    }

    assertTrue(slow.isEmpty(), slow.joinToString("\n"))
  }

  /**
   * A text whose every line shows, laid out in runs, takes the whole text's height and baselines,
   * so a scroll or a column places it as [BasicText].
   */
  @Test
  fun aTextThatShowsEveryLineTakesTheWholeTextsHeightAndBaselines() {
    for ((name, style) in listOf(STYLES.first(), STYLES.last())) {
      for (unit in listOf("x", "word ")) {
        val text = unit.repeat(STACKED_RUN_TEXT_CHARS / unit.length)

        val reference = measuredUnbounded { modifier ->
          BasicText(text = text, modifier = modifier, style = style)
        }
        val inRuns = measuredUnbounded { modifier ->
          RcBasicText(
            text = text,
            modifier = modifier,
            onTextLayout = {},
            style = style,
            overflow = TextOverflow.Clip,
            maxLines = Int.MAX_VALUE,
            textMeasurer = rememberTextMeasurer(),
            longTextLength = 0,
            chunkLength = TEST_CHUNK_LENGTH,
          )
        }

        assertEquals(reference, inRuns, "$name, ${unit.trim()}")
      }
    }
  }

  /**
   * A cut text whose box becomes unbounded, and so shows every line in runs, draws as one composed
   * that way from the start: nothing of the prefix it showed before stays.
   */
  @Test
  fun aCutTextThatComesToShowEveryLineDrawsAsOneComposedThatWay() {
    val text = "word ".repeat(STACKED_RUN_TEXT_CHARS / "word ".length)
    var unbounded by mutableStateOf(false)
    @Composable
    fun shown(showsEveryLine: Boolean) =
      Box(
        if (showsEveryLine) Modifier.wrapContentHeight(align = Alignment.Top, unbounded = true)
        else Modifier.height(SMALL_BOX.dp),
      ) {
        RcBasicText(
          text = text,
          modifier = Modifier,
          onTextLayout = {},
          style = STYLE,
          overflow = TextOverflow.Clip,
          maxLines = Int.MAX_VALUE,
          textMeasurer = rememberTextMeasurer(),
          longTextLength = 0,
          chunkLength = TEST_CHUNK_LENGTH,
        )
      }

    val reference = render(width = PREFIX_BOX_WIDTH, height = TALL_BOX) { shown(true) }
    val switched =
      renderAfterChange(
        width = PREFIX_BOX_WIDTH,
        height = TALL_BOX,
        change = { unbounded = true },
      ) {
        shown(unbounded)
      }

    assertContentEquals(reference, switched)
  }

  /** A text's height and first and last baselines, px, below an unbounded height. */
  private data class TextBox(val height: Int, val firstBaseline: Int, val lastBaseline: Int)

  private fun measuredUnbounded(content: @Composable (Modifier) -> Unit): TextBox {
    var measured: TextBox? = null
    render(width = PREFIX_BOX_WIDTH, height = SMALL_BOX) {
      Layout(content = { content(Modifier) }) { measurables, constraints ->
        val placeable =
          measurables
            .single()
            .measure(constraints.copy(minHeight = 0, maxHeight = Constraints.Infinity))
        measured =
          TextBox(
            height = placeable.height,
            firstBaseline = placeable[FirstBaseline],
            lastBaseline = placeable[LastBaseline],
          )
        layout(width = constraints.maxWidth, height = constraints.maxHeight) {}
      }
    }
    return checkNotNull(measured)
  }

  /** One text shown whole: below an unbounded height, or [visibleOverflow] past a short box. */
  private class EveryLineCase(
    val label: String,
    val text: String,
    val width: Int,
    val style: TextStyle,
    val visibleOverflow: Boolean,
  )

  /** Where a line of a text starts, and its box in the whole text's coordinates, px. */
  private data class LineGeometry(
    val start: Int,
    val top: Float,
    val bottom: Float,
    val left: Float,
    val right: Float,
  ) {
    fun matches(other: LineGeometry): Boolean =
      start == other.start &&
        abs(top - other.top) <= WHOLE_TEXT_VERTICAL_DRIFT &&
        abs(bottom - other.bottom) <= WHOLE_TEXT_VERTICAL_DRIFT &&
        abs(left - other.left) <= WHOLE_TEXT_HORIZONTAL_DRIFT &&
        abs(right - other.right) <= WHOLE_TEXT_HORIZONTAL_DRIFT
  }

  private fun linesOfTheWhole(case: EveryLineCase): CutTextComparison {
    val overflow = if (case.visibleOverflow) TextOverflow.Visible else TextOverflow.Clip
    val whole = layOut(case.text, case.width, case.style)
    var runs: List<RcShownTextLayout> = emptyList()
    render(case.width, whole.size.height) {
      Box(
        if (case.visibleOverflow) Modifier.height(SMALL_BOX.dp)
        else Modifier.wrapContentHeight(align = Alignment.Top, unbounded = true),
      ) {
        RcBasicText(
          text = case.text,
          modifier = Modifier,
          onTextLayout = { runs = it },
          style = case.style,
          overflow = overflow,
          maxLines = Int.MAX_VALUE,
          textMeasurer = rememberTextMeasurer(),
          longTextLength = 0,
          chunkLength = TEST_CHUNK_LENGTH,
        )
      }
    }

    val expected =
      (0 until whole.lineCount).map { line ->
        LineGeometry(
          start = whole.getLineStart(line),
          top = whole.getLineTop(line),
          bottom = whole.getLineBottom(line),
          left = whole.getLineLeft(line),
          right = whole.getLineRight(line),
        )
      }
    val shown = shownLineGeometry(runs)
    return CutTextComparison(
      drawsTheSame =
        shown.size == expected.size && shown.zip(expected).all { (a, b) -> a.matches(b) },
      wasCut = runs.size > 1,
    )
  }

  /**
   * The shown lines of [runs], placed in the whole text: each next line starts and stands where the
   * run's own next line does, measured from the first run's first line.
   */
  private fun shownLineGeometry(runs: List<RcShownTextLayout>): List<LineGeometry> {
    var textOffset = 0
    var top = runs.firstOrNull()?.let { it.layout.getLineTop(it.shownLines.first) } ?: 0f
    return runs.flatMap { run ->
      val layout = run.layout
      run.shownLines.map { line ->
        val geometry =
          LineGeometry(
            start = textOffset,
            top = top,
            bottom = top + layout.getLineBottom(line) - layout.getLineTop(line),
            left = layout.getLineLeft(line),
            right = layout.getLineRight(line),
          )
        if (line + 1 < layout.lineCount) {
          textOffset += layout.getLineStart(line + 1) - layout.getLineStart(line)
          top += layout.getLineTop(line + 1) - layout.getLineTop(line)
        }
        geometry
      }
    }
  }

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
   * Whether [case]'s shown lines, cut to [shownLength], break as in a text [LONGER_RTL_REFERENCE]
   * times as long: Skia places RTL glyphs from the run's end, so pixels drift with its length.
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

    /** The words of a text exactly as long as the long-text length one test gives it. */
    const val WORDS_UP_TO_THE_LONG_TEXT_LENGTH = 40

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

    /**
     * How far the whole text's own line edges drift from exact: deep in a long run Skia's glyph
     * coordinates are coarse (a centred 9 sp word's line 83 starts at 0.906 px, its line 0 at
     * 0.886).
     */
    const val WHOLE_TEXT_HORIZONTAL_DRIFT = 0.05f

    /** The same for line tops, rounded from float sums: line 630 of 24 px lines stands 1 px off. */
    const val WHOLE_TEXT_VERTICAL_DRIFT = 1f

    /** Chars of each text shown whole: tall enough for many runs, short enough to render. */
    const val EVERY_LINE_TEXT_CHARS = 4_000

    /** Runs this long put several run boundaries in every text shown whole. */
    const val TEST_CHUNK_LENGTH = 256

    val EVERY_LINE_TEXTS =
      listOf(
        "one word" to "x",
        "words" to "word ",
        "mixed" to "Abc 123, d\u00e9f-ghi; ",
        "lines" to "line\n",
        "cjk" to "\u6f22\u5b57\u304b\u306a",
        "emoji" to "\ud83d\ude00\ud83d\udc4d\ud83c\udffd",
        "combining" to "e\u0301",
        "arabic word" to "\u0628",
        "hebrew words" to "\u05e9\u05dc\u05d5\u05dd ",
        // A paragraph that changes direction, so a run may start in either.
        "left to right, then Arabic" to "Abc \u0643\u062a\u0627\u0628 ",
        "Arabic, then left to right" to "\u0643\u062a\u0627\u0628 Abc ",
      )

    /** Narrower than a word, and wide: px. */
    val EVERY_LINE_WIDTHS = listOf(37, 200)

    /** Every text at every width and style, below an unbounded height and past a short box. */
    val EVERY_LINE_CASES: List<EveryLineCase> = EVERY_LINE_TEXTS.flatMap { (textName, unit) ->
      val text = unit.repeat(EVERY_LINE_TEXT_CHARS / unit.length)
      EVERY_LINE_WIDTHS.flatMap { width ->
        STYLES.flatMap { (styleName, style) ->
          listOf(false, true).map { visibleOverflow ->
            val shown = if (visibleOverflow) "past a short box" else "unbounded"
            EveryLineCase(
              "$textName at $width, $styleName, $shown",
              text,
              width,
              style,
              visibleOverflow,
            )
          }
        }
      }
    }

    /** Chars of each text whose runs are compared pixel for pixel: several runs, one image. */
    const val STACKED_RUN_TEXT_CHARS = 1_500

    /**
     * Texts whose lines draw alone as in the whole text (start-aligned, left to right): at 14 sp a
     * line's bottom stands below the next line's top, with a line height it does not.
     */
    val STACKED_RUN_CASES: List<Triple<String, String, TextStyle>> =
      listOf("one word" to "x", "words" to "word ").flatMap { (name, unit) ->
        val text = unit.repeat(STACKED_RUN_TEXT_CHARS / unit.length)
        listOf(
          Triple("$name, 14 sp", text, STYLE),
          Triple("$name, line height 2", text, STYLE.copy(fontSize = 12.sp, lineHeight = 24.sp)),
        )
      }

    /** A megabyte of one char. */
    fun megabyteOf(unit: String): String = unit.repeat(MEGABYTE_CHARS)

    /** A megabyte of one-unit chars, 2^20. */
    const val MEGABYTE_CHARS = 1_048_576

    /**
     * A frame for a box: 50 x the 19 ms one 16K-char word took per Skia layout on a desktop JVM.
     */
    val BOX_FRAME_BUDGET = 1.seconds

    /** A frame that shows every line: the time to shape a megabyte of Arabic, 1.2 s, x 4. */
    val EVERY_LINE_FRAME_BUDGET = 5.seconds

    /** A megabyte word in a box, below an unbounded height and past its box, each with a budget. */
    val MEGABYTE_CASES: List<Triple<String, Duration, @Composable () -> Unit>> =
      listOf("x", "\u0628", "\u05d0").flatMap { unit ->
        val text = megabyteOf(unit)
        @Composable
        fun player(overflow: TextOverflow, modifier: Modifier) =
          RcBasicText(
            text = text,
            modifier = modifier,
            onTextLayout = {},
            style = STYLE,
            overflow = overflow,
            maxLines = Int.MAX_VALUE,
            textMeasurer = rememberTextMeasurer(),
          )
        listOf(
          Triple("U+${unit[0].code.toString(16)} in a box", BOX_FRAME_BUDGET) {
            player(TextOverflow.Clip, Modifier)
          },
          Triple("U+${unit[0].code.toString(16)} unbounded", EVERY_LINE_FRAME_BUDGET) {
            Box(Modifier.wrapContentHeight(align = Alignment.Top, unbounded = true)) {
              player(TextOverflow.Clip, Modifier)
            }
          },
          Triple("U+${unit[0].code.toString(16)} past its box", EVERY_LINE_FRAME_BUDGET) {
            player(TextOverflow.Visible, Modifier)
          },
        )
      }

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
