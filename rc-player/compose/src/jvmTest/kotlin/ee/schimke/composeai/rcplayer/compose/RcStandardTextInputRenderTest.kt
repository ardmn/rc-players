package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.v2.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue
import org.jetbrains.skia.Bitmap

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
  fun theReportIdentifiesTheUndrawnHint() {
    val report = hintedHostBoundDocument().composeSupportReport()

    assertTrue(report.playable)
    assertEquals(2, report.issues.size)
    assertTrue(report.issues.any { it.detail.contains("empty-value hint") })
  }

  @Test
  fun bothLabelsFollowAHostTextOverride() =
    runSkikoComposeUiTest(size = referenceViewport, density = Density(1f)) {
      val namedValues = mutableStateMapOf<String, RcNamedValue>()
      setContent { RcComposePlayer(hintedHostBoundDocument(), namedValues = namedValues) }
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(2)

      runOnIdle { namedValues[HOST_VALUE_NAME] = RcNamedValue.Text("updated remotely") }

      onAllNodesWithText("updated remotely", useUnmergedTree = true).assertCountEquals(2)
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(0)
      onAllNodes(hasSetTextAction(), useUnmergedTree = true).assertCountEquals(0)
    }

  /** A known limitation the report names: the read-only fallback never paints AndroidX's hint. */
  @Test
  fun theCmpFallbackLeavesTheHintUndrawnForAnEmptyHostValue() =
    runSkikoComposeUiTest(size = referenceViewport, density = Density(1f)) {
      val namedValues = mutableStateMapOf<String, RcNamedValue>()
      setContent { RcComposePlayer(hintedHostBoundDocument(), namedValues = namedValues) }

      runOnIdle { namedValues[HOST_VALUE_NAME] = RcNamedValue.Text("") }

      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(0)
      onAllNodesWithText(HINT_TEXT, useUnmergedTree = true).assertCountEquals(0)
    }

  @Test
  fun composedFieldPlacesItsChildAtTheLeftInEitherHostDirection() {
    assertChildAtLeft(flatten = false)
  }

  @Test
  fun flattenedFieldPlacesItsChildAtTheLeftInEitherHostDirection() {
    assertChildAtLeft(flatten = true, groupInParent = false)
  }

  @Test
  fun fieldFlattenedIntoItsParentPlacesItsChildAtTheLeftInEitherHostDirection() {
    assertChildAtLeft(flatten = true, groupInParent = true)
  }

  /** AndroidX's BoxLayout START puts the child at physical x = 0 (eea249910d72:177–188). */
  private fun assertChildAtLeft(flatten: Boolean, groupInParent: Boolean = false) {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val outerId = 2
    val fieldId = 3
    val childId = 4
    val textId = 70
    val width = 100
    val height = 30
    val leftPadding = 13
    val topPadding = 3
    val rightPadding = 41
    val childWidth = 20
    val childHeight = 10
    fun background(red: Float, blue: Float) =
      RcBackgroundModifier(
        flags = 0,
        colorId = 0,
        reserved1 = 0,
        reserved2 = 0,
        red = RcFloatWord.literal(red),
        green = RcFloatWord.literal(0f),
        blue = RcFloatWord.literal(blue),
        alpha = RcFloatWord.literal(1f),
        shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
      )
    val document =
      RcDocument(
        RcDocumentCodec.decode(referenceBytes()).header,
        listOf(
          RcTextData(textId, "field"),
          RcRootLayout(1),
          if (groupInParent) RcBoxLayout(outerId, -1, RcBoxLayout.START, RcBoxLayout.TOP)
          else RcLayoutContent(outerId),
          RcTextInputLayout(fieldId, -1, textId, emptyList()),
          RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(width.toFloat())),
          RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(height.toFloat())),
          background(red = 0f, blue = 1f),
          RcPaddingModifier(
            RcFloatWord.literal(leftPadding.toFloat()),
            RcFloatWord.literal(topPadding.toFloat()),
            RcFloatWord.literal(rightPadding.toFloat()),
            RcFloatWord.literal(0f),
          ),
          RcBoxLayout(childId, -1, RcBoxLayout.START, RcBoxLayout.TOP),
          RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(childWidth.toFloat())),
          RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(childHeight.toFloat())),
          background(red = 1f, blue = 0f),
          end,
          end,
          end,
          end,
        ),
      )
    val prepared = RcPreparedDocument(RcDocumentCodec.decode(RcDocumentCodec.encode(document)))
    assertTrue(prepared.plainComponents.containsAll(setOf(fieldId, childId)))
    for (direction in LayoutDirection.entries) {
      val scene =
        ImageComposeScene(width, height, density = Density(1f)) {
          CompositionLocalProvider(
            LocalLayoutDirection provides direction,
            LocalRcDeferLayoutAnimations provides true,
            LocalRcFlattenLayout provides flatten,
          ) {
            RcComposePlayer(prepared)
          }
        }
      try {
        val bitmap = Bitmap().apply { allocN32Pixels(width, height) }
        assertTrue(scene.render(0L).readPixels(bitmap))
        val sampleY = topPadding + childHeight / 2
        assertEquals(0xff0000ff.toInt(), bitmap.getColor(leftPadding - 1, sampleY), direction.name)
        assertEquals(0xffff0000.toInt(), bitmap.getColor(leftPadding, sampleY), direction.name)
        assertEquals(
          0xff0000ff.toInt(),
          bitmap.getColor(leftPadding + childWidth, sampleY),
          direction.name,
        )
      } finally {
        scene.close()
      }
    }
  }

  /** The reference field with a hint and its text bound to the host value [HOST_VALUE_NAME]. */
  private fun hintedHostBoundDocument(): RcDocument {
    val original = RcDocumentCodec.decode(referenceBytes())
    val field = original.operations.filterIsInstance<RcTextInputLayout>().single()
    val hint = RcTextData(HINT_TEXT_ID, HINT_TEXT)
    val binding = RcNamedVariable(field.textId, RcNamedVariable.STRING_TYPE, HOST_VALUE_NAME)
    val hintedField =
      field.copy(
        attributes =
          field.attributes + RcTextInputLayout.Attribute(RcTextInputLayout.HINT_ID, hint.id),
      )
    return original.copy(
      operations =
        listOf(hint, binding) + original.operations.map { if (it === field) hintedField else it },
    )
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
    const val HINT_TEXT = "Guide"
    const val HOST_VALUE_NAME = "USER:value"
  }
}
