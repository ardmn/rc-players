package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals

class RcTextInputLayoutSupportTest {
  private fun issues(input: RcTextInputLayout): List<RcComposeSupportIssue> =
    RcDocument(RcHeader(RcVersion(1, 1, 0)), listOf(input, RcNoArg(RcOpcodes.CONTAINER_END)))
      .composeSupportReport()
      .issues
      .filter { it.operation == "TextInputLayout" }

  @Test
  fun aPlainSingleLineInputIsDrawnAsAndroidXDrawsIt() {
    assertEquals(emptyList(), issues(RcTextInputLayout(10, -1, 58, inputFlags = 1)))
    assertEquals(
      emptyList(),
      issues(RcTextInputLayout(10, -1, 58, keyboardType = 1, imeAction = 1, inputFlags = 1)),
    )
  }

  @Test
  fun aHintOrAnEditorAttributeIsSkippableSoOnlyALenientHostPlaysTheBox() {
    listOf(
        RcTextInputLayout(10, -1, 58, inputFlags = 1, hintId = 59),
        RcTextInputLayout(10, -1, 58, keyboardType = 3, inputFlags = 1),
        RcTextInputLayout(10, -1, 58, inputFlags = 1, maxLength = 4),
        RcTextInputLayout(10, -1, 58),
      )
      .forEach { input ->
        assertEquals(
          listOf(RcComposeSupportSeverity.SKIPPABLE),
          issues(input).map { it.severity },
          "$input",
        )
      }
  }
}
