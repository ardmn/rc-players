package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcMacroCall
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class RcTextInputSupportTest {
  private val header = RcHeader(RcVersion(0, 1, 0), modern = false)

  @Test
  fun aTextInputInACalledMacroIsSkippableButRefusedByStrictPlayback() {
    val report = macroDocument(callsMacro = true).composeSupportReport()

    assertEquals("TextInputLayout", report.issues.single().operation)
    report.requireRenderable(lenient = true)
    assertFailsWith<IllegalArgumentException> { report.requireRenderable(lenient = false) }
  }

  @Test
  fun aTextInputInAnUncalledMacroDoesNotAffectStrictPlayback() {
    macroDocument(callsMacro = false).composeSupportReport().requireRenderable(lenient = false)
  }

  @Test
  fun unusedReferencedTextInputDoesNotAffectStrictPlayback() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val document =
      RcDocument(
        header,
        listOf(
          RcTextData(BOUND_TEXT_ID, "field"),
          RcReferencedOperations(REFERENCE_ID),
          RcTextInputLayout(FIELD_ID, NO_ANIMATION_ID, BOUND_TEXT_ID, emptyList()),
          end,
          end,
          RcRootLayout(ROOT_ID),
          RcLayoutContent(CONTENT_ID),
          end,
          end,
        ),
      )

    document.composeSupportReport().requireRenderable(lenient = false)
  }

  private fun macroDocument(callsMacro: Boolean): RcDocument {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val field = RcTextInputLayout(MACRO_FIELD_ID, NO_ANIMATION_ID, BOUND_TEXT_ID, emptyList())
    val body =
      RcWireWriter()
        .apply {
          RcDocumentCodec.encodeOperation(this, field)
          RcDocumentCodec.encodeOperation(this, end)
        }
        .toByteArray()
    val call = if (callsMacro) listOf(RcMacroCall(MACRO_ID, emptyList()), end) else emptyList()
    return RcDocument(
      header,
      listOf(
        RcTextData(BOUND_TEXT_ID, "field"),
        RcMacroDefine(MACRO_ID, emptyList(), body),
        RcRootLayout(ROOT_ID),
        RcLayoutContent(CONTENT_ID),
      ) + call + listOf(end, end),
    )
  }

  private companion object {
    const val ROOT_ID = 1
    const val CONTENT_ID = 2
    const val FIELD_ID = 3
    const val MACRO_ID = 9
    const val REFERENCE_ID = 9
    const val BOUND_TEXT_ID = 42
    const val MACRO_FIELD_ID = 50
    const val NO_ANIMATION_ID = -1
  }
}
