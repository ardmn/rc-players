package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDocument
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
 * The support report reads a `CoreText` alignment as the player lays it out: the low 16 bits of a
 * word that may carry flags (`mTextAlign & 0xFFFF`, CoreText.java:173 at androidx-main 66ea9cc4).
 */
class RcPackedTextAlignmentSupportTest {
  @Test
  fun aCoreTextWithFlagsAboveACentreAlignmentIsRenderableOnEveryProfile() {
    val document = coreTextDocument(alignmentAndFlags = PACKED_CENTER)

    val issues =
      listOf(null, RcOperationProfiles.CMP_WASM_ALPHA18, RcOperationProfiles.CMP_IOS_ALPHA18)
        .flatMap { document.composeSupportReport(profile = it).issues }

    assertEquals(emptyList(), issues)
  }

  @Test
  fun aCoreTextAlignmentOutsideTheAndroidXValuesIsStillRefused() {
    val document = coreTextDocument(alignmentAndFlags = UNDEFINED_ALIGNMENT)

    val details = document.composeSupportReport().issues.map { it.detail }

    assertEquals(listOf("text alignment $UNDEFINED_ALIGNMENT is not implemented"), details)
  }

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
                RcTextStyleProperty.IntValue(
                  id = RcTextStylePropertyIds.P_TEXT_ALIGN,
                  value = alignmentAndFlags,
                ),
              ),
          ),
          RcNoArg(opcode = RcOpcodes.CONTAINER_END),
          RcNoArg(opcode = RcOpcodes.CONTAINER_END),
        ),
    )

  private companion object {
    /** The alignment's bits, below the flags: CoreText.java:173 masks `0xFFFF`. */
    const val ALIGNMENT_BITS = 16
    /** CoreTextAutosizeTest's packed word: `(1 shl 16) or CoreText.TEXT_ALIGN_CENTER`. */
    const val PACKED_CENTER = (1 shl ALIGNMENT_BITS) or RcTextLayout.ALIGN_CENTER
    /** The first value past `CoreText.TEXT_ALIGN_END`, which AndroidX does not define. */
    const val UNDEFINED_ALIGNMENT = RcTextLayout.ALIGN_END + 1
    const val TEXT_ID = 1
    const val TEXT = "centred"
    /** Any root id the document's other components do not use. */
    const val ROOT_COMPONENT_ID = -2
  }
}
