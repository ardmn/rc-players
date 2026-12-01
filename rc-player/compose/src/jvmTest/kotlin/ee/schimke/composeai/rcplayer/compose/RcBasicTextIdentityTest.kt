package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.v2.runSkikoComposeUiTest
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * [RcBasicText] is one node on both sides of its long-text length: a text that grows past it or
 * shrinks below it keeps its modifier's state, a screen reader finds it once with the whole text,
 * and it draws as a text composed at its new length.
 */
@OptIn(ExperimentalTestApi::class)
class RcBasicTextIdentityTest {
  @Test
  fun aTextCrossingTheLongTextLengthKeepsItsModifiersState() {
    for ((before, after) in CROSSINGS) {
      val createdNodes = mutableListOf<Modifier.Node>()

      runTextTest {
        var text by mutableStateOf(before)
        setContent { RcText(text = text, modifier = NodeCreationRecorder(createdNodes)) }
        waitForIdle()
        text = after
        waitForIdle()
      }

      assertEquals(1, createdNodes.size, "${before.length} to ${after.length} chars")
    }
  }

  @Test
  fun aTextCrossingTheLongTextLengthDrawsAsATextComposedAtItsNewLength() {
    for ((before, after) in CROSSINGS) {
      val crossed = runTextTest {
        var text by mutableStateOf(before)
        setContent { RcText(text = text) }
        waitForIdle()
        text = after
        waitForIdle()
        pixels()
      }
      val composedAtItsLength = runTextTest {
        setContent { RcText(text = after) }
        pixels()
      }

      assertContentEquals(composedAtItsLength, crossed, "${before.length} to ${after.length} chars")
    }
  }

  /** Android's accessibility focuses a node with text only when it has no semantics children. */
  @Test
  fun aTextIsOneSemanticsNodeWithItsModifiersSemanticsAndTheWholeText() {
    for (text in listOf(SHORT_TEXT, LONG_TEXT)) {
      val nodes = runTextTest {
        setContent {
          RcText(text = text, modifier = Modifier.semantics { contentDescription = DESCRIPTION })
        }
        textNodes()
      }

      assertEquals(
        listOf(TextNode(texts = listOf(text), descriptions = listOf(DESCRIPTION), childCount = 0)),
        nodes.merged,
        "${text.length} chars",
      )
      assertEquals(1, nodes.unmergedCount, "${text.length} chars, unmerged")
    }
  }

  /** A clickable parent merges its children's text, as it does a [BasicText]'s. */
  @Test
  fun aMergingParentReadsTheText() {
    for (text in listOf(SHORT_TEXT, LONG_TEXT)) {
      val nodes = runTextTest {
        setContent {
          Box(Modifier.semantics(mergeDescendants = true) {}) { RcText(text = text) }
        }
        textNodes()
      }

      assertEquals(
        listOf(TextNode(texts = listOf(text), descriptions = emptyList(), childCount = 0)),
        nodes.merged,
        "${text.length} chars",
      )
    }
  }

  /** A platform translation is drawn in place of the text, as [BasicText] draws it. */
  @Test
  fun aShownTranslationIsDrawnInPlaceOfTheText() {
    val translated = runTextTest {
      setContent { RcText(text = SHORT_TEXT) }
      val node = onNode(HAS_TEXT)
      node.performSemanticsAction(SemanticsActions.SetTextSubstitution) {
        it(AnnotatedString(TRANSLATION))
      }
      node.performSemanticsAction(SemanticsActions.ShowTextSubstitution) { it(true) }
      waitForIdle()
      pixels() to node.fetchSemanticsNode().config[SemanticsProperties.IsShowingTextSubstitution]
    }
    val composedTranslated = runTextTest {
      setContent { RcText(text = TRANSLATION) }
      pixels()
    }

    assertContentEquals(composedTranslated, translated.first)
    assertTrue(translated.second)
  }

  /** Accessibility reads a short text's layout from its node, as from a [BasicText]. */
  @Test
  fun aShortTextGivesItsLayoutToAccessibility() {
    val layouts = runTextTest {
      setContent { RcText(text = SHORT_TEXT) }
      buildList<TextLayoutResult> {
        onNode(HAS_TEXT).performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(this) }
      }
    }

    assertEquals(listOf(SHORT_TEXT), layouts.map { it.layoutInput.text.text })
  }

  /**
   * A long text drawn whole in a box, then in runs at another width, gives accessibility the layout
   * at the width it is drawn at, not the box's.
   */
  @Test
  fun aLongTextGivesAccessibilityTheLayoutOfTheWidthItIsDrawnAt() {
    val layoutWidths = runTextTest {
      var showsEveryLine by mutableStateOf(false)
      setContent {
        val box =
          if (showsEveryLine) {
            Modifier.width(NARROW_WIDTH.dp).wrapContentHeight(unbounded = true)
          } else {
            Modifier.size(BOX_SIDE.dp)
          }
        Box(box) {
          RcBasicText(
            text = LONG_TEXT,
            modifier = Modifier,
            onTextLayout = {},
            style = STYLE,
            overflow = TextOverflow.Clip,
            maxLines = Int.MAX_VALUE,
            textMeasurer = rememberTextMeasurer(),
            longTextLength = LONG_TEXT_LENGTH,
          )
        }
      }
      waitForIdle()
      showsEveryLine = true
      waitForIdle()
      buildList<TextLayoutResult> {
          onNode(HAS_TEXT).performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(this) }
        }
        .map { it.layoutInput.constraints.maxWidth }
    }

    assertEquals(listOf(NARROW_WIDTH), layoutWidths)
  }

  @Composable
  private fun RcText(text: String, modifier: Modifier = Modifier) =
    Box(Modifier.size(BOX_SIDE.dp)) {
      RcBasicText(
        text = text,
        modifier = modifier,
        onTextLayout = {},
        style = STYLE,
        overflow = TextOverflow.Clip,
        maxLines = Int.MAX_VALUE,
        textMeasurer = rememberTextMeasurer(),
        longTextLength = LONG_TEXT_LENGTH,
      )
    }

  private fun <T> runTextTest(block: SkikoComposeUiTest.() -> T): T {
    var result: Result<T>? = null
    runSkikoComposeUiTest(
      size = Size(BOX_SIDE.toFloat(), BOX_SIDE.toFloat()),
      density = Density(1f),
    ) {
      result = runCatching { block() }
    }
    return checkNotNull(result).getOrThrow()
  }

  private fun SkikoComposeUiTest.pixels(): IntArray =
    onRoot().captureToImage().toPixelMap().let { map ->
      IntArray(map.width * map.height) { map[it % map.width, it / map.width].hashCode() }
    }

  /** A node with text as a screen reader sees it: its semantics children keep it from a stop. */
  private data class TextNode(
    val texts: List<String>,
    val descriptions: List<String>,
    val childCount: Int,
  )

  /** The nodes with text in the merged tree, and the count in the unmerged one. */
  private class TextNodes(val merged: List<TextNode>, val unmergedCount: Int)

  /** Read while the content is composed: a node's semantics are gone once it is disposed. */
  private fun SkikoComposeUiTest.textNodes(): TextNodes {
    fun SemanticsNode.read() =
      TextNode(
        texts = config.getOrNull(SemanticsProperties.Text).orEmpty().map { it.text },
        descriptions = config.getOrNull(SemanticsProperties.ContentDescription).orEmpty(),
        childCount = children.size,
      )
    return TextNodes(
      merged = onAllNodes(HAS_TEXT).fetchSemanticsNodes().map { it.read() },
      unmergedCount = onAllNodes(HAS_TEXT, useUnmergedTree = true).fetchSemanticsNodes().size,
    )
  }

  /** A modifier whose every node is added to [createdNodes] when made. */
  private data class NodeCreationRecorder(val createdNodes: MutableList<Modifier.Node>) :
    ModifierNodeElement<Modifier.Node>() {
    override fun create(): Modifier.Node = object : Modifier.Node() {}.also { createdNodes += it }

    override fun update(node: Modifier.Node) {}
  }

  private companion object {
    val STYLE = TextStyle(color = Color.Black, fontSize = 14.sp)
    const val BOX_SIDE = 100

    /** Narrower than [BOX_SIDE], so a layout at the box's width is told apart. */
    const val NARROW_WIDTH = 80

    /** The long-text length these tests give: a short text is one word below it. */
    const val WORDS_UP_TO_THE_LONG_TEXT_LENGTH = 40
    const val WORD = "word "
    val SHORT_TEXT = WORD.repeat(WORDS_UP_TO_THE_LONG_TEXT_LENGTH)
    val LONG_TEXT = SHORT_TEXT + WORD
    val LONG_TEXT_LENGTH = SHORT_TEXT.length

    /** Each way across the long-text length. */
    val CROSSINGS = listOf(SHORT_TEXT to LONG_TEXT, LONG_TEXT to SHORT_TEXT)

    const val DESCRIPTION = "a description"
    const val TRANSLATION = "translated"

    val HAS_TEXT = SemanticsMatcher.keyIsDefined(SemanticsProperties.Text)
  }
}
