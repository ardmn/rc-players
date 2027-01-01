@file:OptIn(ExperimentalTestApi::class)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.input.InputMode
import androidx.compose.ui.input.InputModeManager
import androidx.compose.ui.platform.LocalInputModeManager
import androidx.compose.ui.platform.LocalTextToolbar
import androidx.compose.ui.platform.TextToolbar
import androidx.compose.ui.platform.TextToolbarStatus
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.click
import androidx.compose.ui.test.doubleClick
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.isFocused
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeUp
import androidx.compose.ui.test.v2.runComposeUiTest
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.uikit.LocalUIViewController
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.test.assertEquals
import platform.UIKit.UIViewController

/** A touch on an input does what it does to the system's fields. */
val RcIosTextInputTouchTest by
  testSuite(testConfig = TestConfig.onMainThread()) {
    testFixture {
      object {
        /**
         * The menus Compose asked for: at the cursor ("Paste"), or for the text selected ("Copy").
         */
        val menus = mutableListOf<String>()

        fun ComposeUiTest.play(inputs: Int) {
          setContent {
            CompositionLocalProvider(
              LocalUIViewController provides UIViewController(),
              LocalTextToolbar provides toolbar,
              LocalInputModeManager provides TouchMode,
            ) {
              RcIosTextInputs({ _, _, _ -> }) {
                RcComposePlayer(document(inputs), Modifier.fillMaxSize())
              }
            }
          }
        }

        val toolbar =
          object : TextToolbar {
            override var status = TextToolbarStatus.Hidden

            override fun showMenu(
              rect: Rect,
              onCopyRequested: (() -> Unit)?,
              onPasteRequested: (() -> Unit)?,
              onCutRequested: (() -> Unit)?,
              onSelectAllRequested: (() -> Unit)?,
            ) {
              menus += if (onCopyRequested == null) "cursor" else "selection"
              status = TextToolbarStatus.Shown
            }

            override fun hide() {
              status = TextToolbarStatus.Hidden
            }
          }
      }
    } asContextForEach
      {
        test("the tap that starts editing does not ask for the menu") {
          runComposeUiTest {
            play(inputs = 2)
            field(0).tap()
            field(0).assertIsFocused()
            // Nor when another input is being edited.
            field(1).tap()
            field(1).assertIsFocused()
            runOnIdle { assertEquals(emptyList(), menus) }

            field(1).tap()
            field(1).assertIsFocused()
            runOnIdle { assertEquals(listOf("cursor"), menus) }
          }
        }

        test("nor does one that leaves the cursor in its place") {
          runComposeUiTest {
            play(inputs = 2)
            field(0).tap()
            field(0).performTextInput("Anouk")
            field(1).tap()
            // After the text, where the cursor was left.
            field(0).tap()
            field(0).assertIsFocused()
            field(0).assert(hasSelection(TextRange(5)))
            runOnIdle { assertEquals(emptyList(), menus) }

            field(0).tap()
            runOnIdle { assertEquals(listOf("cursor"), menus) }
          }
        }

        test("a double tap starts editing with a word") {
          runComposeUiTest {
            play(inputs = 2)
            field(0).tap()
            field(0).performTextInput("Anouk")
            field(1).tap()
            field(0).performTouchInput {
              advanceEventTime(PAUSE)
              doubleClick()
            }
            field(0).assertIsFocused()
            field(0).assert(hasSelection(TextRange(0, 5)))
            runOnIdle { assertEquals(listOf("selection"), menus) }
          }
        }

        test("a finger held starts editing") {
          runComposeUiTest {
            play(inputs = 2)
            field(0).performTouchInput { longClick() }
            field(0).assertIsFocused()
            runOnIdle { assertEquals(listOf("cursor"), menus) }
          }
        }

        test("a touch that stops a scroll does not start editing") {
          runComposeUiTest {
            play(inputs = 60)
            mainClock.autoAdvance = false
            onRoot().performTouchInput { swipeUp(durationMillis = 60) }
            mainClock.advanceTimeByFrame()
            field(inSight()).tap()
            mainClock.autoAdvance = true
            onAllNodes(isFocused()).assertCountEquals(0)

            // The same once it has stopped.
            val still = field(inSight())
            still.tap()
            still.assertIsFocused()
          }
        }
      }
  }

/** How a phone starts; a test starts as if a keyboard was used, and Compose shows no menu then. */
private object TouchMode : InputModeManager {
  override val inputMode = InputMode.Touch

  override fun requestInputMode(inputMode: InputMode) = inputMode == InputMode.Touch
}

private const val PAUSE = 1_000L

/** The first input in the lower half. */
private fun ComposeUiTest.inSight(): Int {
  val middle = onRoot().fetchSemanticsNode().size.height / 2
  return onAllNodes(hasSetTextAction()).fetchSemanticsNodes().indexOfFirst {
    it.boundsInRoot.top > middle
  }
}

/** A tap on the field, after its text, and not so soon that it makes a double tap of the last. */
private fun SemanticsNodeInteraction.tap() = performTouchInput {
  advanceEventTime(PAUSE)
  click()
}

private fun hasSelection(range: TextRange) =
  SemanticsMatcher.expectValue(SemanticsProperties.TextSelectionRange, range)

private fun ComposeUiTest.field(index: Int): SemanticsNodeInteraction =
  onAllNodes(hasSetTextAction())[index]

/** [inputs] below each other in a column that scrolls, each 48 px high. */
private fun document(inputs: Int): RcDocument {
  val zero = RcFloatWord.literal(0f)
  val fill = RcFloatWord.literal(1f)
  val end = RcNoArg(RcOpcodes.CONTAINER_END)
  val rows =
    (0 until inputs).flatMap { row ->
      val id = 100 + 10 * row
      listOf<RcOperation>(
        RcTextInputLayout(id, -1, textId(row), inputFlags = 1),
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(300f)),
        RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(48f)),
        RcLayoutContent(id + 1),
        RcTextLayout(
          componentId = id + 2,
          animationId = -1,
          textId = textId(row),
          color = 0xff000000.toInt(),
          fontSize = RcFloatWord.literal(16f),
          fontStyle = 0,
          fontWeight = RcFloatWord.literal(400f),
          fontFamilyId = -1,
          textAlignAndFlags = RcTextLayout.ALIGN_LEFT,
          overflow = RcTextLayout.OVERFLOW_CLIP,
          maxLines = 1,
        ),
        end,
        end,
        end,
      )
    }
  return RcDocument(
    RcHeader(RcVersion(1, 1, 0), legacyWidth = 300, legacyHeight = 200, properties = emptyList()),
    (0 until inputs).map { RcTextData(textId(it), "") } +
      RcRootLayout(1) +
      RcLayoutContent(2) +
      RcColumnLayout(3, -1, 1, 4, zero) +
      RcWidthModifier(RcDimensionType.FILL, fill) +
      RcHeightModifier(RcDimensionType.FILL, fill) +
      RcScrollModifier(RcScrollModifier.VERTICAL, zero, zero, zero) +
      end +
      RcLayoutContent(4) +
      rows +
      end +
      end +
      end +
      end,
  )
}

private fun textId(row: Int) = 2000 + row
