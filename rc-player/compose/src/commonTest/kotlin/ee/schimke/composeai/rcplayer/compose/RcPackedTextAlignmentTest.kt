package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperationProfiles
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * A `CoreText` alignment word may carry flags above its low 16 bits; AndroidX lays the text out
 * with the low half alone (`mTextAlignValue = (short) (mTextAlign & 0xFFFF)`, CoreText.java:173 at
 * androidx 4cd983e9).
 *
 * Ported from AndroidX `CoreTextAutosizeTest.kt:406`
 * (`testCoreTextAndTextLayout_withPackedFlags_passesMaskedAlignmentToLayoutComplexText`, at
 * 4cd983e9): the same packed word, checked where this player reads it.
 */
class RcPackedTextAlignmentTest {
  @Test
  fun aCoreTextSnapshotTakesTheAlignmentBelowThePackedFlags() {
    val document = coreTextDocument(alignmentAndFlags = PACKED_CENTER)

    val snapshot = RcNativeSnapshotBridge.decode(RcDocumentCodec.encode(document))

    val style = snapshot.root.drawCommandsBelow().mapNotNull { it.textStyle }.single()
    assertEquals(RcTextLayout.ALIGN_CENTER, style.alignment)
  }

  @Test
  fun aPackedAlignmentWordAlignsAsItsLowHalf() {
    assertEquals(TextAlign.Center, androidXTextAlign(PACKED_CENTER))
  }

  @Test
  fun anAlignmentAndroidXDoesNotNameFallsBackToStart() {
    // CoreText's alignment switch places the run at the start for any value it does not name; the
    // Lean oracle golds write 0.
    assertEquals(TextAlign.Start, androidXTextAlign(0))
    assertEquals(TextAlign.Start, androidXTextAlign(0x7f))
  }

  @Test
  fun anOverflowAndroidXDoesNotNameClips() {
    assertEquals(TextOverflow.Clip, androidXTextOverflow(0))
    assertEquals(TextOverflow.Clip, androidXTextOverflow(RcTextLayout.OVERFLOW_CLIP))
  }

  @Test
  fun aCoreTextWithFlagsAboveACentreAlignmentIsRenderableOnEveryProfile() {
    val document = coreTextDocument(alignmentAndFlags = PACKED_CENTER)
    val profiles =
      listOf(null, RcOperationProfiles.CMP_WASM_ALPHA18, RcOperationProfiles.CMP_IOS_ALPHA18)

    val issues = profiles.flatMap { document.composeSupportReport(profile = it).issues }

    assertEquals(emptyList(), issues)
  }

  /** Every draw command of [this] node and of the nodes under it. */
  private fun RcNativeNodeSnapshot.drawCommandsBelow(): List<RcNativeDrawCommand> =
    commands + children.flatMap { it.drawCommandsBelow() }

  private fun coreTextDocument(alignmentAndFlags: Int): RcDocument =
    RcDocument(
      header = RcHeader(version = RcVersion(major = 0, minor = 1, patch = 0)),
      operations =
        listOf(
          RcTextData(id = TEXT_ID, text = TEXT),
          RcRootLayout(componentId = ROOT_COMPONENT_ID),
          RcCoreText(
            textId = TEXT_ID,
            properties =
              listOf(
                RcTextStyleProperty.IntValue(id = TEXT_ALIGN_PROPERTY, value = alignmentAndFlags),
              ),
          ),
          RcNoArg(opcode = RcOpcodes.CONTAINER_END),
          RcNoArg(opcode = RcOpcodes.CONTAINER_END),
        ),
    )

  private companion object {
    /** AndroidX `TextStyle.P_TEXT_ALIGN` (TextStyle.java:56). */
    const val TEXT_ALIGN_PROPERTY = 9

    /** The first bit above the alignment: CoreText.java:173 keeps `0xFFFF`. */
    const val FIRST_BIT_ABOVE_ALIGNMENT = 16

    /** The source test's word: `(1 shl 16) or CoreText.TEXT_ALIGN_CENTER`. */
    const val PACKED_CENTER = (1 shl FIRST_BIT_ABOVE_ALIGNMENT) or RcTextLayout.ALIGN_CENTER

    const val ROOT_COMPONENT_ID = 1
    const val TEXT_ID = 1
    const val TEXT = "Line 1\nLine 2"
  }
}
