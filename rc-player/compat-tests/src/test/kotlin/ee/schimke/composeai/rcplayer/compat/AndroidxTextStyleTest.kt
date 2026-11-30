@file:Suppress("RestrictedApiAndroidX")

package ee.schimke.composeai.rcplayer.compat

import androidx.compose.remote.core.Operations
import androidx.compose.remote.core.WireBuffer
import androidx.compose.remote.core.operations.Header
import androidx.compose.remote.core.operations.TextData
import androidx.compose.remote.core.operations.layout.ContainerEnd
import androidx.compose.remote.core.operations.layout.LayoutComponentContent
import androidx.compose.remote.core.operations.layout.RootLayoutComponent
import androidx.compose.remote.core.operations.layout.managers.CoreText
import androidx.compose.remote.core.operations.layout.managers.TextStyle
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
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
  // androidx-main 66ea9cc404a4 TextStyleTest.kt testTextStyleSerialization
  @Test
  fun aTextStyleReadsEveryPropertyAndroidXWrites() {
    val document = textDocument { buffer ->
      TextStyle.apply(
        buffer,
        SERIALIZED_STYLE_ID,
        RED,
        null,
        24f,
        null,
        null,
        null,
        700f,
        null,
        CoreText.TEXT_ALIGN_CENTER,
        CoreText.OVERFLOW_ELLIPSIS,
        10,
        0.5f,
        2f,
        1.5f,
        CoreText.BREAK_STRATEGY_HIGH_QUALITY,
        CoreText.HYPHENATION_FREQUENCY_FULL,
        CoreText.JUSTIFICATION_MODE_INTER_CHARACTER,
        true,
        null,
        null,
        null,
        null,
        null,
      )
    }

    val style = document.onlyTextStyle()

    assertEquals(Operations.TEXT_STYLE, RcOpcodes.TEXT_STYLE)
    val properties = style.properties.associateBy { it.id }
    assertEquals(SERIALIZED_STYLE_ID, properties.int(TextStyle.P_ID))
    assertEquals(RED, properties.int(TextStyle.P_COLOR))
    assertEquals(24f, properties.float(TextStyle.P_FONT_SIZE))
    assertEquals(700f, properties.float(TextStyle.P_FONT_WEIGHT))
    assertEquals(CoreText.TEXT_ALIGN_CENTER, properties.int(TextStyle.P_TEXT_ALIGN))
    assertEquals(true, properties.boolean(TextStyle.P_UNDERLINE))
    assertEquals(0.5f, properties.float(TextStyle.P_LETTER_SPACING))
    assertEquals(2f, properties.float(TextStyle.P_LINE_HEIGHT_ADD))
    assertEquals(1.5f, properties.float(TextStyle.P_LINE_HEIGHT_MULTIPLIER))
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

  // androidx-main 66ea9cc404a4 TextStyleTest.kt testTextStyleDefaults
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

  // androidx-main 66ea9cc404a4 TextStyleTest.kt testTextStyleInheritance
  @Test
  fun aChildStyleInheritsWhatItLeavesUnset() {
    val document = textDocument { buffer ->
      buffer.writeTextStyle(
        PARENT_STYLE_ID,
        color = RED,
        fontSize = 24f,
        fontWeight = 700f,
        underline = true,
      )
      buffer.writeTextStyle(CHILD_STYLE_ID, color = GREEN, parentId = PARENT_STYLE_ID)
      buffer.writeDefaultCoreText(textStyleId = CHILD_STYLE_ID)
    }

    val style = document.resolvedCoreTextStyle()

    assertEquals(GREEN, style.int(TextStyle.P_COLOR))
    assertEquals(24f, style.float(TextStyle.P_FONT_SIZE))
    assertEquals(700f, style.float(TextStyle.P_FONT_WEIGHT))
    assertEquals(true, style.boolean(TextStyle.P_UNDERLINE))
  }

  // androidx-main 66ea9cc404a4 TextStyleTest.kt testCoreTextIntegration
  @Test
  fun aCoreTextLeftAtItsDefaultsTakesItsStyle() {
    val document = textDocument { buffer ->
      TextStyle.apply(
        buffer,
        INTEGRATION_STYLE_ID,
        GREEN,
        null,
        32f,
        null,
        null,
        ITALIC,
        900f,
        null,
        CoreText.TEXT_ALIGN_RIGHT,
        CoreText.OVERFLOW_VISIBLE,
        5,
        1.2f,
        4f,
        2.0f,
        CoreText.BREAK_STRATEGY_BALANCED,
        CoreText.HYPHENATION_FREQUENCY_NORMAL,
        CoreText.JUSTIFICATION_MODE_INTER_WORD,
        true,
        true,
        null,
        null,
        false,
        null,
      )
      buffer.writeDefaultCoreText(textStyleId = INTEGRATION_STYLE_ID)
    }

    val style = document.resolvedCoreTextStyle()

    assertEquals(GREEN, style.int(TextStyle.P_COLOR))
    assertEquals(32f, style.float(TextStyle.P_FONT_SIZE))
    assertEquals(900f, style.float(TextStyle.P_FONT_WEIGHT))
    assertEquals(CoreText.TEXT_ALIGN_RIGHT, style.int(TextStyle.P_TEXT_ALIGN))
  }

  // androidx-main 66ea9cc404a4 TextStyleTest.kt testTextStylePrecedence
  @Test
  fun aCoreTextsOwnValueWinsOverItsStyle() {
    val document = textDocument { buffer ->
      buffer.writeTextStyle(
        PRECEDENCE_STYLE_ID,
        color = GREEN,
        fontSize = 50f,
        fontWeight = 900f,
        textAlign = CoreText.TEXT_ALIGN_CENTER,
        overflow = CoreText.OVERFLOW_ELLIPSIS,
        maxLines = 1,
      )
      buffer.writeDefaultCoreText(textStyleId = PRECEDENCE_STYLE_ID, color = RED)
    }

    val style = document.resolvedCoreTextStyle()

    assertEquals(RED, style.int(TextStyle.P_COLOR))
    assertEquals(50f, style.float(TextStyle.P_FONT_SIZE))
    assertEquals(900f, style.float(TextStyle.P_FONT_WEIGHT))
  }

  // androidx-main 66ea9cc404a4 TextStyleInheritanceTest.kt testCoreTextFontSizeInheritance
  @Test
  fun aStylesExplicitDefaultSizeHidesItsParentsSize() {
    val document = textDocument { buffer ->
      buffer.writeFullTextStyle(GRANDPARENT_STYLE_ID, fontSize = 42f, fontWeight = 400f)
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

  // androidx-main 66ea9cc404a4 TextStyleInheritanceTest.kt testDeepInheritance
  @Test
  fun aStyleInheritsThroughEveryAncestor() {
    val document = textDocument { buffer ->
      buffer.writeTextStyle(GRANDPARENT_STYLE_ID, color = RED, fontSize = 30f, fontWeight = 400f)
      buffer.writeTextStyle(PARENT_STYLE_ID, color = GREEN, parentId = GRANDPARENT_STYLE_ID)
      buffer.writeTextStyle(CHILD_STYLE_ID, fontSize = 50f, parentId = PARENT_STYLE_ID)
      buffer.writeDefaultCoreText(textStyleId = CHILD_STYLE_ID)
    }

    val style = document.resolvedCoreTextStyle()

    assertEquals(50f, style.float(TextStyle.P_FONT_SIZE))
    assertEquals(GREEN, style.int(TextStyle.P_COLOR))
    assertEquals(400f, style.float(TextStyle.P_FONT_WEIGHT))
  }

  // androidx-main 66ea9cc404a4 TextStyleInheritanceTest.kt testPrecedenceWithExplicitDefaults
  @Test
  fun aChildsExplicitDefaultValuesWinOverItsParent() {
    val document = textDocument { buffer ->
      buffer.writeFullTextStyle(
        PARENT_STYLE_ID,
        color = RED,
        fontSize = 30f,
        fontWeight = 700f,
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
    assertEquals(30f, style.float(TextStyle.P_FONT_SIZE))
    assertEquals(false, style.boolean(TextStyle.P_UNDERLINE))
    assertEquals(700f, style.float(TextStyle.P_FONT_WEIGHT))
  }

  private companion object {
    // The source tests' style ids, colours and italic font style.
    const val SERIALIZED_STYLE_ID = 42
    const val GRANDPARENT_STYLE_ID = 1
    const val PARENT_STYLE_ID = 2
    const val CHILD_STYLE_ID = 3
    const val INTEGRATION_STYLE_ID = 100
    const val PRECEDENCE_STYLE_ID = 101
    const val RED = 0xFFFF0000.toInt()
    const val GREEN = 0xFF00FF00.toInt()
    const val BLACK = 0xFF000000.toInt()
    const val ITALIC = 1
  }
}

/** A sparse `TextStyle` as AndroidX writes one: a property left null is not on the wire. */
private fun WireBuffer.writeTextStyle(
  id: Int,
  color: Int? = null,
  fontSize: Float? = null,
  fontWeight: Float? = null,
  textAlign: Int? = null,
  overflow: Int? = null,
  maxLines: Int? = null,
  underline: Boolean? = null,
  parentId: Int? = null,
) =
  TextStyle.apply(
    this,
    id,
    color,
    null,
    fontSize,
    null,
    null,
    null,
    fontWeight,
    null,
    textAlign,
    overflow,
    maxLines,
    null,
    null,
    null,
    null,
    null,
    null,
    underline,
    null,
    null,
    null,
    null,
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
  color: Int = DEFAULT_TEXT_COLOR,
  underline: Boolean = false,
  parentId: Int? = null,
) =
  TextStyle.apply(
    this,
    id,
    color,
    UNSET,
    fontSize,
    UNSET.toFloat(),
    UNSET.toFloat(),
    0,
    fontWeight,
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
    underline,
    false,
    null,
    null,
    false,
    parentId,
  )

/**
 * A `CoreText` of [TEXT_ID] at AndroidX's defaults but [color], using [textStyleId], and its end.
 * AndroidX writes only the values that differ from a default.
 */
private fun WireBuffer.writeDefaultCoreText(textStyleId: Int, color: Int = DEFAULT_TEXT_COLOR) {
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

/** `CoreText`'s default colour, opaque black. */
private const val DEFAULT_TEXT_COLOR = 0xFF000000.toInt()
