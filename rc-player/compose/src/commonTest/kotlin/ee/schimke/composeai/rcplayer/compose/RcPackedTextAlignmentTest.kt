package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.text.style.TextAlign
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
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
  // Ports
  // CoreTextAutosizeTest.testCoreTextAndTextLayout_withPackedFlags_passesMaskedAlignmentToLayoutComplexText:
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/CoreTextAutosizeTest.kt
  @Test
  fun aCoreTextLaysOutWithItsAlignmentBelowThePackedFlags() {
    val coreText =
      RcCoreText(
        TEXT_ID,
        listOf(RcTextStyleProperty.IntValue(RcTextStylePropertyIds.P_TEXT_ALIGN, PACKED_CENTER)),
      )

    val alignment = textAlignment(coreText)

    assertEquals(RcTextLayout.ALIGN_CENTER, alignment)
    assertEquals(TextAlign.Center, androidXTextAlign(PACKED_CENTER))
  }

  // Ports the same test's TextLayout half (link above).
  @Test
  fun aTextLayoutLaysOutWithItsAlignmentBelowThePackedFlags() {
    val textLayout =
      RcTextLayout(
        componentId = TEXT_COMPONENT_ID,
        animationId = -1,
        textId = TEXT_ID,
        color = INK,
        fontSize = RcFloatWord.literal(TEXT_SIZE),
        fontStyle = 0,
        fontWeight = RcFloatWord.literal(NORMAL_WEIGHT),
        fontFamilyId = -1,
        textAlignAndFlags = PACKED_CENTER,
        overflow = RcTextLayout.OVERFLOW_ELLIPSIS,
        maxLines = 2,
      )

    val alignment = textAlignment(textLayout)

    assertEquals(RcTextLayout.ALIGN_CENTER, alignment)
  }

  /** The alignment the native snapshot gives [text], the one text in a document's root. */
  private fun textAlignment(text: RcOperation): Int {
    val document =
      RcDocument(
        RcHeader(RcVersion(0, 1, 0), legacyWidth = SIDE, legacyHeight = SIDE),
        listOf(RcTextData(TEXT_ID, TEXT), RcRootLayout(ROOT_COMPONENT_ID), text, END, END),
      )
    val snapshot = RcNativeSnapshotBridge.decode(RcDocumentCodec.encode(document))
    return snapshot.root.allDrawCommands().mapNotNull { it.textStyle }.single().alignment
  }

  private companion object {
    /** The source test's alignment word: `(1 shl 16) or CoreText.TEXT_ALIGN_CENTER`. */
    const val PACKED_CENTER = (1 shl 16) or RcTextLayout.ALIGN_CENTER
    const val TEXT_ID = 1
    const val TEXT = "Line 1\nLine 2"
    const val TEXT_COMPONENT_ID = 105
    const val ROOT_COMPONENT_ID = -2
    const val TEXT_SIZE = 14f
    const val NORMAL_WEIGHT = 400f
    const val INK = 0xff000000.toInt()

    /** The source test's box width, 300, as the document's side: room for both lines. */
    const val SIDE = 300
    val END = RcNoArg(RcOpcodes.CONTAINER_END)
  }
}
