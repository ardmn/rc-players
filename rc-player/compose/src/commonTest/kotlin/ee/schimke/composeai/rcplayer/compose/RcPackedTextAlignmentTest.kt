package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.text.style.TextAlign
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * A text's alignment word may carry flags above its low 16 bits; AndroidX lays the text out with
 * the low half alone (`mTextAlignValue = (short) (mTextAlign & 0xFFFF)`, CoreText.java:173).
 */
class RcPackedTextAlignmentTest {
  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/CoreTextAutosizeTest.kt (testCoreTextAndTextLayout_withPackedFlags_passesMaskedAlignmentToLayoutComplexText).
  @Test
  fun aCoreTextLaysOutWithItsAlignmentBelowThePackedFlags() {
    val coreText =
      RcCoreText(
        textId = TEXT_ID,
        properties =
          listOf(
            RcTextStyleProperty.IntValue(
              id = RcTextStylePropertyIds.P_TEXT_ALIGN,
              value = PACKED_CENTER,
            ),
          ),
      )

    val alignment = textAlignment(coreText)

    assertEquals(RcTextLayout.ALIGN_CENTER, alignment)
    assertEquals(TextAlign.Center, androidXTextAlign(PACKED_CENTER))
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/CoreTextAutosizeTest.kt (testCoreTextAndTextLayout_withPackedFlags_passesMaskedAlignmentToLayoutComplexText), its TextLayout half.
  @Test
  fun aTextLayoutLaysOutWithItsAlignmentBelowThePackedFlags() {
    val textLayout =
      RcTextLayout(
        componentId = TEXT_COMPONENT_ID,
        animationId = RC_NO_ANIMATION_ID,
        textId = TEXT_ID,
        color = COLOR_ID_OF_THE_SOURCE_TEST,
        fontSize = RcFloatWord.literal(TEXT_SIZE),
        fontStyle = 0,
        fontWeight = RcFloatWord.literal(NORMAL_WEIGHT),
        fontFamilyId = DEFAULT_FONT_FAMILY,
        textAlignAndFlags = PACKED_CENTER,
        overflow = RcTextLayout.OVERFLOW_ELLIPSIS,
        maxLines = SOURCE_MAX_LINES,
      )

    val alignment = textAlignment(textLayout)

    assertEquals(RcTextLayout.ALIGN_CENTER, alignment)
  }

  /** The alignment the native snapshot gives [text], the one text in a document's root. */
  private fun textAlignment(text: RcOperation): Int {
    val document =
      RcDocument(
        RcHeader(RcVersion(0, 1, 0), legacyWidth = SIDE, legacyHeight = SIDE),
        listOf(
          RcTextData(id = TEXT_ID, text = TEXT),
          RcRootLayout(componentId = ROOT_COMPONENT_ID),
          text,
          RC_CONTAINER_END,
          RC_CONTAINER_END,
        ),
      )
    val snapshot = RcNativeSnapshotBridge.decode(RcDocumentCodec.encode(document))
    return snapshot.root.allDrawCommands().mapNotNull { it.textStyle }.single().alignment
  }

  internal companion object {
    /** The alignment is a word's low 16 bits (CoreText.java:173 at 66ea9cc4); flags sit above. */
    const val FIRST_BIT_ABOVE_ALIGNMENT = 16

    /** The source test's alignment word: `(1 shl 16) or CoreText.TEXT_ALIGN_CENTER`. */
    const val PACKED_CENTER = (1 shl FIRST_BIT_ABOVE_ALIGNMENT) or RcTextLayout.ALIGN_CENTER
    const val TEXT_ID = 1
    const val TEXT = "Line 1\nLine 2"
    const val TEXT_COMPONENT_ID = 105
    const val TEXT_SIZE = 14f
    const val NORMAL_WEIGHT = 400f
    const val SOURCE_MAX_LINES = 2

    /** The source test's colour word, `0xFF000000`, which `TextLayout` reads as a colour id. */
    const val COLOR_ID_OF_THE_SOURCE_TEST = 0xff000000.toInt()

    /** `TextLayout`'s font family when the document names none. */
    const val DEFAULT_FONT_FAMILY = -1

    /**
     * The root's id as AndroidX's writer generates it, the first generated id
     * (RemoteComposeBuffer.java:1761-1762, 2284 at 66ea9cc4).
     */
    const val ROOT_COMPONENT_ID = -2

    /** The source test's box width, 300, as the document's side: room for both lines. */
    const val SIDE = 300
  }
}
