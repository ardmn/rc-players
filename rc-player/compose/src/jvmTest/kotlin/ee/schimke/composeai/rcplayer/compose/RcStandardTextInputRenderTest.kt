package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.v2.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

@OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
class RcStandardTextInputRenderTest {
  @Test
  fun referenceWriterFieldRendersWithReadOnlySemantics() =
    runSkikoComposeUiTest(size = referenceViewport, density = Density(1f)) {
      val bytes = referenceBytes()
      val document = RcDocumentCodec.decode(bytes)
      assertContentEquals(bytes, RcDocumentCodec.encode(document))
      val field = document.operations.filterIsInstance<RcTextInputLayout>().single()
      assertEquals(REFERENCE_FIELD_ID, field.componentId)
      assertEquals(1, field.attribute(RcTextInputLayout.KEYBOARD_TYPE))
      assertEquals(1, field.attribute(RcTextInputLayout.IME_ACTION))
      assertEquals(1, field.attribute(RcTextInputLayout.INPUT_FLAGS))
      assertEquals(0, field.attribute(RcTextInputLayout.HINT_ID))

      val report = document.composeSupportReport()
      assertTrue(report.playable)
      assertEquals("TextInputLayout", report.issues.single().operation)
      assertEquals(RcComposeSupportSeverity.SKIPPABLE, report.issues.single().severity)
      report.requireRenderable(lenient = true)
      assertFailsWith<IllegalArgumentException> { report.requireRenderable(lenient = false) }

      setContent {
        CompositionLocalProvider(LocalRcInspection provides true) {
          RcComposePlayer(bytes)
        }
      }
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(2)
      onAllNodes(hasSetTextAction(), useUnmergedTree = true).assertCountEquals(0)
      val bounds =
        onNode(
            SemanticsMatcher.expectValue(RcComponentKindKey, "TextInputLayout"),
            useUnmergedTree = true,
          )
          .fetchSemanticsNode()
          .boundsInRoot
      assertEquals(referenceFieldSize, bounds.size)
    }

  @Test
  fun bothLabelsFollowAHostTextOverrideAndTheReportIdentifiesTheMissingHint() =
    runSkikoComposeUiTest(size = referenceViewport, density = Density(1f)) {
      val original = RcDocumentCodec.decode(referenceBytes())
      val field = original.operations.filterIsInstance<RcTextInputLayout>().single()
      val hint = RcTextData(HINT_TEXT_ID, "Guide")
      val binding = RcNamedVariable(field.textId, RcNamedVariable.STRING_TYPE, "USER:value")
      val document =
        original.copy(
          operations =
            listOf(hint, binding) +
              original.operations.map { op ->
                if (op === field) {
                  field.copy(
                    attributes =
                      field.attributes +
                        RcTextInputLayout.Attribute(RcTextInputLayout.HINT_ID, hint.id),
                  )
                } else op
              },
        )
      val report = document.composeSupportReport()
      assertTrue(report.playable)
      assertEquals(2, report.issues.size)
      assertTrue(report.issues.any { it.detail.contains("empty-value hint") })

      val namedValues = mutableStateMapOf<String, RcNamedValue>()
      setContent { RcComposePlayer(document, namedValues = namedValues) }
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(2)
      runOnIdle { namedValues["USER:value"] = RcNamedValue.Text("updated remotely") }

      onAllNodesWithText("updated remotely", useUnmergedTree = true).assertCountEquals(2)
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(0)
      onAllNodes(hasSetTextAction(), useUnmergedTree = true).assertCountEquals(0)

      runOnIdle { namedValues["USER:value"] = RcNamedValue.Text("") }
      onAllNodesWithText("updated remotely", useUnmergedTree = true).assertCountEquals(0)
      onAllNodesWithText("Guide", useUnmergedTree = true).assertCountEquals(0)
    }

  private fun referenceBytes(): ByteArray =
    checkNotNull(javaClass.getResourceAsStream("/rc-fixtures/TextInputLayout-160x100.rc")).use {
      it.readBytes()
    }

  private companion object {
    val referenceViewport = Size(width = 160f, height = 100f)
    val referenceFieldSize = Size(width = 120f, height = 32f)
    const val REFERENCE_FIELD_ID = 3
    const val HINT_TEXT_ID = 43
  }
}
