@file:Suppress("RestrictedApiAndroidX")

package ee.schimke.composeai.rcplayer.compat

import androidx.compose.remote.core.WireBuffer
import androidx.compose.remote.core.operations.Header
import androidx.compose.remote.core.operations.TextData
import androidx.compose.remote.core.operations.layout.ContainerEnd
import androidx.compose.remote.core.operations.layout.LayoutComponentContent
import androidx.compose.remote.core.operations.layout.RootLayoutComponent
import androidx.compose.remote.core.operations.layout.managers.CoreText
import androidx.compose.remote.core.operations.layout.managers.TextStyle
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcTextStyle
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcLayoutNode
import ee.schimke.composeai.rcplayer.runtime.RcLayoutTree
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNull

/**
 * AndroidX's `TextStyle` tests, run on styles AndroidX writes: our codec reads each property, and
 * the layout tree resolves a `CoreText`'s style chain as AndroidX's `CoreText` does.
 */
class AndroidxTextStyleTest {
  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/TextStyleTest.kt (testTextStyleSerialization).
  @Test
  fun aTextStyleReadsEveryPropertyAndroidXWrites() {
    val document = textDocument { buffer ->
      buffer.writeTextStyle(
        SERIALIZED_STYLE_ID,
        color = RED,
        fontSize = SERIALIZED_FONT_SIZE,
        fontWeight = BOLD,
        textAlign = CoreText.TEXT_ALIGN_CENTER,
        overflow = CoreText.OVERFLOW_ELLIPSIS,
        maxLines = SERIALIZED_MAX_LINES,
        letterSpacing = SERIALIZED_LETTER_SPACING,
        lineHeightAdd = SERIALIZED_LINE_HEIGHT_ADD,
        lineHeightMultiplier = SERIALIZED_LINE_HEIGHT_MULTIPLIER,
        lineBreakStrategy = CoreText.BREAK_STRATEGY_HIGH_QUALITY,
        hyphenationFrequency = CoreText.HYPHENATION_FREQUENCY_FULL,
        justificationMode = CoreText.JUSTIFICATION_MODE_INTER_CHARACTER,
        underline = true,
      )
    }

    val style = document.onlyTextStyle()

    val properties = style.properties.associateBy { it.id }
    assertEquals(SERIALIZED_STYLE_ID, properties.int(TextStyle.P_ID))
    assertEquals(RED, properties.int(TextStyle.P_COLOR))
    assertEquals(SERIALIZED_FONT_SIZE, properties.float(TextStyle.P_FONT_SIZE))
    assertEquals(BOLD, properties.float(TextStyle.P_FONT_WEIGHT))
    assertEquals(CoreText.TEXT_ALIGN_CENTER, properties.int(TextStyle.P_TEXT_ALIGN))
    assertEquals(CoreText.OVERFLOW_ELLIPSIS, properties.int(TextStyle.P_OVERFLOW))
    assertEquals(SERIALIZED_MAX_LINES, properties.int(TextStyle.P_MAX_LINES))
    assertEquals(true, properties.boolean(TextStyle.P_UNDERLINE))
    assertEquals(SERIALIZED_LETTER_SPACING, properties.float(TextStyle.P_LETTER_SPACING))
    assertEquals(SERIALIZED_LINE_HEIGHT_ADD, properties.float(TextStyle.P_LINE_HEIGHT_ADD))
    assertEquals(
      SERIALIZED_LINE_HEIGHT_MULTIPLIER,
      properties.float(TextStyle.P_LINE_HEIGHT_MULTIPLIER),
    )
    assertEquals(CoreText.BREAK_STRATEGY_HIGH_QUALITY, properties.int(TextStyle.P_BREAK_STRATEGY))
    assertEquals(
      CoreText.HYPHENATION_FREQUENCY_FULL,
      properties.int(TextStyle.P_HYPHENATION_FREQUENCY),
    )
    assertEquals(
      CoreText.JUSTIFICATION_MODE_INTER_CHARACTER,
      properties.int(TextStyle.P_JUSTIFICATION_MODE),
    )
    assertNull(style.parentStyleId)
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/TextStyleTest.kt (testTextStyleDefaults).
  @Test
  fun aTextStyleWithDefaultsLeavesTheRestUnset() {
    val document = textDocument { buffer ->
      buffer.writeTextStyle(
        SERIALIZED_STYLE_ID,
        color = BLACK,
        fontSize = TextStyle.DEFAULT_FONT_SIZE,
        fontWeight = TextStyle.DEFAULT_FONT_WEIGHT,
      )
    }

    val style = document.onlyTextStyle()

    val properties = style.properties.associateBy { it.id }
    assertEquals(SERIALIZED_STYLE_ID, properties.int(TextStyle.P_ID))
    assertEquals(BLACK, properties.int(TextStyle.P_COLOR))
    assertEquals(TextStyle.DEFAULT_FONT_SIZE, properties.float(TextStyle.P_FONT_SIZE))
    assertEquals(TextStyle.DEFAULT_FONT_WEIGHT, properties.float(TextStyle.P_FONT_WEIGHT))
    assertNull(properties[TextStyle.P_TEXT_ALIGN.toInt()])
    assertNull(properties[TextStyle.P_UNDERLINE.toInt()])
    assertNull(style.parentStyleId)
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/TextStyleTest.kt (testTextStyleInheritance).
  @Test
  fun aChildStyleInheritsWhatItLeavesUnset() {
    val document = textDocument { buffer ->
      buffer.writeTextStyle(
        PARENT_STYLE_ID,
        color = RED,
        fontSize = SERIALIZED_FONT_SIZE,
        fontWeight = BOLD,
        underline = true,
      )
      buffer.writeTextStyle(CHILD_STYLE_ID, color = GREEN, parentId = PARENT_STYLE_ID)
      buffer.writeDefaultCoreText(textStyleId = CHILD_STYLE_ID)
    }

    val style = document.resolvedCoreTextStyle()

    assertEquals(GREEN, style.int(TextStyle.P_COLOR))
    assertEquals(SERIALIZED_FONT_SIZE, style.float(TextStyle.P_FONT_SIZE))
    assertEquals(BOLD, style.float(TextStyle.P_FONT_WEIGHT))
    assertEquals(true, style.boolean(TextStyle.P_UNDERLINE))
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/TextStyleTest.kt (testCoreTextIntegration).
  @Test
  fun aCoreTextLeftAtItsDefaultsTakesItsStyle() {
    val document = textDocument { buffer ->
      buffer.writeTextStyle(
        INTEGRATION_STYLE_ID,
        color = GREEN,
        fontSize = INTEGRATION_FONT_SIZE,
        fontStyle = ITALIC,
        fontWeight = BLACK_WEIGHT,
        textAlign = CoreText.TEXT_ALIGN_RIGHT,
        overflow = CoreText.OVERFLOW_VISIBLE,
        maxLines = INTEGRATION_MAX_LINES,
        letterSpacing = INTEGRATION_LETTER_SPACING,
        lineHeightAdd = INTEGRATION_LINE_HEIGHT_ADD,
        lineHeightMultiplier = INTEGRATION_LINE_HEIGHT_MULTIPLIER,
        lineBreakStrategy = CoreText.BREAK_STRATEGY_BALANCED,
        hyphenationFrequency = CoreText.HYPHENATION_FREQUENCY_NORMAL,
        justificationMode = CoreText.JUSTIFICATION_MODE_INTER_WORD,
        underline = true,
        strikethrough = true,
        autosize = false,
      )
      buffer.writeDefaultCoreText(textStyleId = INTEGRATION_STYLE_ID)
    }

    val style = document.resolvedCoreTextStyle()

    assertEquals(GREEN, style.int(TextStyle.P_COLOR))
    assertEquals(INTEGRATION_FONT_SIZE, style.float(TextStyle.P_FONT_SIZE))
    assertEquals(BLACK_WEIGHT, style.float(TextStyle.P_FONT_WEIGHT))
    assertEquals(CoreText.TEXT_ALIGN_RIGHT, style.int(TextStyle.P_TEXT_ALIGN))
    assertEquals(CoreText.OVERFLOW_VISIBLE, style.int(TextStyle.P_OVERFLOW))
    assertEquals(INTEGRATION_MAX_LINES, style.int(TextStyle.P_MAX_LINES))
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/TextStyleTest.kt (testTextStylePrecedence).
  @Test
  fun aCoreTextsOwnValueWinsOverItsStyle() {
    val document = textDocument { buffer ->
      buffer.writeTextStyle(
        PRECEDENCE_STYLE_ID,
        color = GREEN,
        fontSize = PRECEDENCE_FONT_SIZE,
        fontWeight = BLACK_WEIGHT,
        textAlign = CoreText.TEXT_ALIGN_CENTER,
        overflow = CoreText.OVERFLOW_ELLIPSIS,
        maxLines = 1,
      )
      buffer.writeDefaultCoreText(textStyleId = PRECEDENCE_STYLE_ID, color = RED)
    }

    val style = document.resolvedCoreTextStyle()

    assertEquals(RED, style.int(TextStyle.P_COLOR))
    assertEquals(PRECEDENCE_FONT_SIZE, style.float(TextStyle.P_FONT_SIZE))
    assertEquals(BLACK_WEIGHT, style.float(TextStyle.P_FONT_WEIGHT))
    assertEquals(CoreText.OVERFLOW_ELLIPSIS, style.int(TextStyle.P_OVERFLOW))
    assertEquals(1, style.int(TextStyle.P_MAX_LINES))
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/TextStyleInheritanceTest.kt (testCoreTextFontSizeInheritance).
  @Test
  fun aStylesExplicitDefaultSizeHidesItsParentsSize() {
    val document = textDocument { buffer ->
      buffer.writeFullTextStyle(
        GRANDPARENT_STYLE_ID,
        fontSize = GRANDPARENT_FONT_SIZE,
        fontWeight = NORMAL_WEIGHT,
      )
      buffer.writeFullTextStyle(
        PARENT_STYLE_ID,
        fontSize = TextStyle.DEFAULT_FONT_SIZE,
        fontWeight = TextStyle.DEFAULT_FONT_WEIGHT,
        parentId = GRANDPARENT_STYLE_ID,
      )
      buffer.writeDefaultCoreText(textStyleId = PARENT_STYLE_ID)
    }

    val style = document.resolvedCoreTextStyle()

    assertEquals(TextStyle.DEFAULT_FONT_SIZE, style.float(TextStyle.P_FONT_SIZE))
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/TextStyleInheritanceTest.kt (testDeepInheritance).
  @Test
  fun aStyleInheritsThroughEveryAncestor() {
    val document = textDocument { buffer ->
      buffer.writeTextStyle(
        GRANDPARENT_STYLE_ID,
        color = RED,
        fontSize = INHERITED_FONT_SIZE,
        fontWeight = NORMAL_WEIGHT,
      )
      buffer.writeTextStyle(PARENT_STYLE_ID, color = GREEN, parentId = GRANDPARENT_STYLE_ID)
      buffer.writeTextStyle(
        CHILD_STYLE_ID,
        fontSize = PRECEDENCE_FONT_SIZE,
        parentId = PARENT_STYLE_ID,
      )
      buffer.writeDefaultCoreText(textStyleId = CHILD_STYLE_ID)
    }

    val style = document.resolvedCoreTextStyle()

    assertEquals(PRECEDENCE_FONT_SIZE, style.float(TextStyle.P_FONT_SIZE))
    assertEquals(GREEN, style.int(TextStyle.P_COLOR))
    assertEquals(NORMAL_WEIGHT, style.float(TextStyle.P_FONT_WEIGHT))
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/TextStyleInheritanceTest.kt (testPrecedenceWithExplicitDefaults).
  @Test
  fun aChildsExplicitDefaultValuesWinOverItsParent() {
    val document = textDocument { buffer ->
      buffer.writeFullTextStyle(
        PARENT_STYLE_ID,
        color = RED,
        fontSize = INHERITED_FONT_SIZE,
        fontWeight = BOLD,
        underline = true,
      )
      buffer.writeTextStyle(
        CHILD_STYLE_ID,
        color = BLACK,
        underline = false,
        parentId = PARENT_STYLE_ID,
      )
      buffer.writeDefaultCoreText(textStyleId = CHILD_STYLE_ID)
    }

    val style = document.resolvedCoreTextStyle()

    assertEquals(BLACK, style.int(TextStyle.P_COLOR))
    assertEquals(INHERITED_FONT_SIZE, style.float(TextStyle.P_FONT_SIZE))
    assertEquals(false, style.boolean(TextStyle.P_UNDERLINE))
    assertEquals(BOLD, style.float(TextStyle.P_FONT_WEIGHT))
  }

  private companion object {
    // The source tests' style ids, colours, sizes, weights and spacings.
    const val SERIALIZED_STYLE_ID = 42
    const val GRANDPARENT_STYLE_ID = 1
    const val PARENT_STYLE_ID = 2
    const val CHILD_STYLE_ID = 3
    const val INTEGRATION_STYLE_ID = 100
    const val PRECEDENCE_STYLE_ID = 101
    const val RED = 0xFFFF0000.toInt()
    const val GREEN = 0xFF00FF00.toInt()
    const val ITALIC = 1
    const val NORMAL_WEIGHT = 400f
    const val BOLD = 700f
    const val BLACK_WEIGHT = 900f
    const val SERIALIZED_FONT_SIZE = 24f
    const val SERIALIZED_MAX_LINES = 10
    const val SERIALIZED_LETTER_SPACING = 0.5f
    const val SERIALIZED_LINE_HEIGHT_ADD = 2f
    const val SERIALIZED_LINE_HEIGHT_MULTIPLIER = 1.5f
    const val INTEGRATION_FONT_SIZE = 32f
    const val INTEGRATION_MAX_LINES = 5
    const val INTEGRATION_LETTER_SPACING = 1.2f
    const val INTEGRATION_LINE_HEIGHT_ADD = 4f
    const val INTEGRATION_LINE_HEIGHT_MULTIPLIER = 2f
    const val PRECEDENCE_FONT_SIZE = 50f
    const val INHERITED_FONT_SIZE = 30f
    const val GRANDPARENT_FONT_SIZE = 42f
  }
}

/**
 * A sparse `TextStyle` as AndroidX writes one, `TextStyle.apply` with named parameters: a property
 * left null is not on the wire.
 */
private fun WireBuffer.writeTextStyle(
  id: Int,
  color: Int? = null,
  colorId: Int? = null,
  fontSize: Float? = null,
  minFontSize: Float? = null,
  maxFontSize: Float? = null,
  fontStyle: Int? = null,
  fontWeight: Float? = null,
  fontFamilyId: Int? = null,
  textAlign: Int? = null,
  overflow: Int? = null,
  maxLines: Int? = null,
  letterSpacing: Float? = null,
  lineHeightAdd: Float? = null,
  lineHeightMultiplier: Float? = null,
  lineBreakStrategy: Int? = null,
  hyphenationFrequency: Int? = null,
  justificationMode: Int? = null,
  underline: Boolean? = null,
  strikethrough: Boolean? = null,
  fontAxis: IntArray? = null,
  fontAxisValues: FloatArray? = null,
  autosize: Boolean? = null,
  parentId: Int? = null,
) =
  TextStyle.apply(
    this,
    id,
    color,
    colorId,
    fontSize,
    minFontSize,
    maxFontSize,
    fontStyle,
    fontWeight,
    fontFamilyId,
    textAlign,
    overflow,
    maxLines,
    letterSpacing,
    lineHeightAdd,
    lineHeightMultiplier,
    lineBreakStrategy,
    hyphenationFrequency,
    justificationMode,
    underline,
    strikethrough,
    fontAxis,
    fontAxisValues,
    autosize,
    parentId,
  )

/**
 * A `TextStyle` that sets every property, the rest at `CoreText`'s defaults, as
 * TextStyleInheritanceTest's full constructor does.
 */
private fun WireBuffer.writeFullTextStyle(
  id: Int,
  fontSize: Float,
  fontWeight: Float,
  color: Int = BLACK,
  underline: Boolean = false,
  parentId: Int? = null,
) =
  writeTextStyle(
    id,
    color = color,
    colorId = UNSET,
    fontSize = fontSize,
    minFontSize = UNSET.toFloat(),
    maxFontSize = UNSET.toFloat(),
    fontStyle = 0,
    fontWeight = fontWeight,
    fontFamilyId = UNSET,
    textAlign = CoreText.TEXT_ALIGN_LEFT,
    overflow = CoreText.OVERFLOW_CLIP,
    maxLines = Int.MAX_VALUE,
    letterSpacing = 0f,
    lineHeightAdd = 0f,
    lineHeightMultiplier = 1f,
    lineBreakStrategy = CoreText.BREAK_STRATEGY_SIMPLE,
    hyphenationFrequency = CoreText.HYPHENATION_FREQUENCY_NONE,
    justificationMode = CoreText.JUSTIFICATION_MODE_NONE,
    underline = underline,
    strikethrough = false,
    autosize = false,
    parentId = parentId,
  )

/**
 * A `CoreText` of [TEXT_ID] at AndroidX's defaults but [color], using [textStyleId], and its end.
 * AndroidX writes only the values that differ from a default.
 */
private fun WireBuffer.writeDefaultCoreText(textStyleId: Int, color: Int = BLACK) {
  CoreText.apply(
    this,
    CORE_TEXT_COMPONENT_ID,
    UNSET,
    TEXT_ID,
    color,
    UNSET,
    TextStyle.DEFAULT_FONT_SIZE,
    UNSET.toFloat(),
    UNSET.toFloat(),
    0,
    TextStyle.DEFAULT_FONT_WEIGHT,
    UNSET,
    CoreText.TEXT_ALIGN_LEFT,
    CoreText.OVERFLOW_CLIP,
    Int.MAX_VALUE,
    0f,
    0f,
    1f,
    CoreText.BREAK_STRATEGY_SIMPLE,
    CoreText.HYPHENATION_FREQUENCY_NONE,
    CoreText.JUSTIFICATION_MODE_NONE,
    false,
    false,
    null,
    null,
    false,
    0,
    textStyleId,
  )
  ContainerEnd.apply(this)
}

/** A one-text layout document: a header, the text and a root holding [content]. */
private fun textDocument(content: (WireBuffer) -> Unit): ByteArray {
  val buffer = WireBuffer()
  Header.apply(buffer, DOCUMENT_SIDE, DOCUMENT_SIDE, 1f, 0L)
  TextData.apply(buffer, TEXT_ID, "TestString")
  RootLayoutComponent.apply(buffer, ROOT_COMPONENT_ID)
  LayoutComponentContent.apply(buffer, CONTENT_COMPONENT_ID)
  content(buffer)
  repeat(2) { ContainerEnd.apply(buffer) }
  return buffer.buffer.copyOf(buffer.size())
}

/** The document's one `TextStyle`, as our codec reads it. */
private fun ByteArray.onlyTextStyle(): RcTextStyle =
  RcDocumentCodec.decode(this).operations.filterIsInstance<RcTextStyle>().single()

/** The properties our layout tree resolves for the document's one `CoreText`, by property id. */
private fun ByteArray.resolvedCoreTextStyle(): Map<Int, RcTextStyleProperty> {
  val root = requireNotNull(RcLayoutTree.build(RcDocumentLinker.link(RcDocumentCodec.decode(this))))
  val content = assertIs<RcLayoutNode.Content>(root.children.single())
  val text = assertIs<RcLayoutNode.CoreText>(content.children.single())
  return text.resolvedStyle.associateBy { it.id }
}

private fun Map<Int, RcTextStyleProperty>.int(id: Byte): Int? =
  (get(id.toInt()) as? RcTextStyleProperty.IntValue)?.value

private fun Map<Int, RcTextStyleProperty>.float(id: Byte): Float? =
  (get(id.toInt()) as? RcTextStyleProperty.FloatValue)?.value?.value

private fun Map<Int, RcTextStyleProperty>.boolean(id: Byte): Boolean? =
  (get(id.toInt()) as? RcTextStyleProperty.BooleanValue)?.value

private const val DOCUMENT_SIDE = 100
private const val TEXT_ID = 1
private const val ROOT_COMPONENT_ID = 10
private const val CONTENT_COMPONENT_ID = 11
private const val CORE_TEXT_COMPONENT_ID = 12

/** AndroidX's "none" for an id or a size bound. */
private const val UNSET = -1

/** Opaque black: `CoreText`'s default colour, and the source tests' black. */
private const val BLACK = 0xFF000000.toInt()
