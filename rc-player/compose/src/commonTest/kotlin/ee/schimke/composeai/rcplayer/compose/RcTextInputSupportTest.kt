package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcCustomLayout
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
  private val end = RcNoArg(RcOpcodes.CONTAINER_END)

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

  @Test
  fun anUnusedReferencedTextInputBesideAPlayedOneIsNotReported() {
    val operations =
      listOf(
        RcTextData(BOUND_TEXT_ID, "field"),
        RcReferencedOperations(REFERENCE_ID),
        RcTextInputLayout(REFERENCED_FIELD_ID, NO_ANIMATION_ID, BOUND_TEXT_ID, emptyList()),
        end,
        end,
        RcRootLayout(ROOT_ID),
        RcLayoutContent(CONTENT_ID),
        RcTextInputLayout(FIELD_ID, NO_ANIMATION_ID, BOUND_TEXT_ID, emptyList()),
        end,
        end,
        end,
      )

    val indices = textInputIssueIndices(RcDocument(header, operations))

    assertEquals(listOf(operations.indexOfLast { it is RcTextInputLayout }), indices)
  }

  @Test
  fun aPlayedTextInputEqualToAnUnusedReferencedOneReportsItsOwnPosition() {
    val field = RcTextInputLayout(FIELD_ID, NO_ANIMATION_ID, BOUND_TEXT_ID, emptyList())
    for (unusedField in listOf(field.copy(), field)) {
      val operations =
        listOf(
          RcTextData(BOUND_TEXT_ID, "field"),
          RcReferencedOperations(REFERENCE_ID),
          unusedField,
          end,
          end,
          RcRootLayout(ROOT_ID),
          RcLayoutContent(CONTENT_ID),
          field,
          end,
          end,
          end,
        )

      val indices = textInputIssueIndices(RcDocument(header, operations))

      assertEquals(listOf(operations.indexOfLast { it is RcTextInputLayout }), indices)
    }
  }

  @Test
  fun aTextInputOnlyAMacroCallHoldsHasNoWirePosition() {
    val indices = textInputIssueIndices(macroDocument(callsMacro = true))

    assertEquals(listOf(NO_WIRE_POSITION), indices)
  }

  @Test
  fun aTextInputInsideACustomComponentIsReported() {
    val operations =
      listOf(
        RcTextData(BOUND_TEXT_ID, "field"),
        RcTextData(CUSTOM_CONFIG_ID, "custom"),
        RcRootLayout(ROOT_ID),
        RcLayoutContent(CONTENT_ID),
        RcCustomLayout(CUSTOM_ID, NO_ANIMATION_ID, CUSTOM_CONFIG_ID, emptyList()),
        RcLayoutContent(CUSTOM_CONTENT_ID),
        RcTextInputLayout(FIELD_ID, NO_ANIMATION_ID, BOUND_TEXT_ID, emptyList()),
        end,
        end,
        end,
        end,
        end,
      )

    val indices = textInputIssueIndices(RcDocument(header, operations))

    assertEquals(listOf(operations.indexOfFirst { it is RcTextInputLayout }), indices)
  }

  private fun textInputIssueIndices(document: RcDocument): List<Int> =
    document
      .composeSupportReport()
      .issues
      .filter { it.operation == "TextInputLayout" }
      .map {
        it.operationIndex
      }

  private fun macroDocument(callsMacro: Boolean): RcDocument {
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
    const val REFERENCED_FIELD_ID = 51
    const val NO_ANIMATION_ID = -1
    const val CUSTOM_ID = 20
    const val CUSTOM_CONTENT_ID = 21
    const val CUSTOM_CONFIG_ID = 22

    /** The index the report gives an issue whose operation has no wire position. */
    const val NO_WIRE_POSITION = -1
  }
}
