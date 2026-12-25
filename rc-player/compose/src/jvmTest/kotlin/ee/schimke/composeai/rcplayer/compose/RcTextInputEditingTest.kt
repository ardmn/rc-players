@file:OptIn(ExperimentalTestApi::class)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.SnapshotStateMap
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotFocused
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextInputSelection
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeUp
import androidx.compose.ui.test.v2.runSkikoComposeUiTest
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.editstream.RcChangeset
import ee.schimke.composeai.rcplayer.protocol.RcAccessibilitySemantics
import ee.schimke.composeai.rcplayer.protocol.RcBinaryData
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcValueStringChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcHostActionValue
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Every input is 48 px high, and its text 20 px or so: the rest of its box is padding. */
val RcTextInputEditingTest by testSuite {
  testFixture {
    object {
      val reports = mutableListOf<Report>()

      val events = mutableListOf<RcPlayerEvent>()

      val host = RcTextInputHost { name, value, edited ->
        reports += Report(name, value, edited)
      }

      fun SkikoComposeUiTest.play(
        document: RcDocument,
      ): SnapshotStateMap<String, RcNamedValue> {
        val values = mutableStateMapOf<String, RcNamedValue>()
        setContent {
          CompositionLocalProvider(LocalRcTextInputHost provides host) {
            RcComposePlayer(
              document,
              Modifier.fillMaxSize(),
              namedValues = values,
              onEvent = events::add,
            )
          }
        }
        return values
      }

      fun document(
        vararg components: List<RcOperation>,
        strings: List<RcOperation> = emptyList(),
        scrolls: Boolean = false,
      ): RcDocument {
        val zero = RcFloatWord.literal(0f)
        val scroll = RcScrollModifier(RcScrollModifier.VERTICAL, zero, zero, zero)
        val fill =
          listOf(
            RcWidthModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
            RcHeightModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
          )
        val column =
          container(
            RcColumnLayout(3, -1, 1, 4, zero),
            if (scrolls) fill + scroll + END else fill,
            *components,
          )
        return RcDocument(
          RcHeader(
            RcVersion(1, 1, 0),
            legacyWidth = 300,
            legacyHeight = 200,
            properties = emptyList(),
          ),
          listOf(
            RcTextData(NAME, ""),
            RcTextData(CITY, ""),
            RcTextData(EXTRA, ""),
            RcTextData(HINT, "hint"),
            RcTextData(EMPTY, ""),
            RcTextData(SEND, "send"),
            RcTextData(LABEL, "Your name"),
            RcIntegerConstant(INVISIBLE, 2),
            RcNamedVariable(NAME, RcNamedVariable.STRING_TYPE, "USER:input:name"),
            RcNamedVariable(CITY, RcNamedVariable.STRING_TYPE, "USER:input:city"),
          ) + strings + RcRootLayout(1) + RcLayoutContent(2) + column + END + END,
        )
      }

      fun container(
        layout: RcOperation,
        modifiers: List<RcOperation>,
        vararg children: List<RcOperation>,
      ): List<RcOperation> =
        listOf(layout) +
          modifiers +
          RcLayoutContent(nextContentId++) +
          children.flatMap { it } +
          END +
          END

      var nextContentId = 200

      fun input(
        componentId: Int = 10,
        textId: Int = NAME,
        imeAction: Int = 0,
        keyboardType: Int = 0,
        flags: Int = SINGLE_LINE,
        filter: Int = 0,
        maxLength: Int = 0,
        hintId: Int = 0,
        contentType: Int = 0,
        modifiers: List<RcOperation> = emptyList(),
      ): List<RcOperation> =
        container(
          RcTextInputLayout(
            componentId,
            -1,
            textId,
            keyboardType = keyboardType,
            inputFlags = flags,
            imeAction = imeAction,
            filter = filter,
            maxLength = maxLength,
            hintId = hintId,
            contentType = contentType,
          ),
          size(48f) + modifiers,
          text(componentId + 1, textId),
        )

      fun button(componentId: Int, label: String, vararg actions: RcOperation) =
        listOf(RcTextData(componentId + 100, label)) +
          container(
            RcBoxLayout(componentId, -1, 1, 4),
            listOf(RcClickModifier) + actions + END,
            text(componentId + 1, componentId + 100),
          )
    }
  } asContextForEach
    {
      test("without a host an input is read only") {
        editingTest {
          setContent { RcComposePlayer(document(input()), Modifier.fillMaxSize()) }
          onAllNodes(hasSetTextAction()).assertCountEquals(0)
        }
      }

      test("typing updates the string its readers and the host") {
        editingTest {
          play(document(input(hintId = HINT), text(20, NAME)))
          // Reported when first shown, so a host knows a value nobody typed.
          runOnIdle { assertEquals(listOf(Report("USER:input:name", "", edited = false)), reports) }
          onNodeWithText("hint").assertExists()
          field().performClick()
          field().performTextInput("Anouk")
          runOnIdle {
            assertEquals(Report("USER:input:name", "Anouk", edited = true), reports.last())
          }
          onNodeWithText("hint").assertDoesNotExist()
          // The label bound to the same string is not a second field, and follows the value.
          onAllNodes(hasSetTextAction()).assertCountEquals(1)
          onAllNodes(hasText("Anouk")).assertCountEquals(2)
        }
      }

      test("a tap in the box focuses and a touch outside ends editing") {
        editingTest {
          play(document(input()))
          onRoot().performTouchInput { click(PADDING) }
          field().assertIsFocused()
          onRoot().performTouchInput { click(OUTSIDE) }
          field().assertIsNotFocused()
        }
      }

      test("a tap on another input takes the editing there") {
        editingTest {
          play(document(input(), input(12, CITY)))
          field(0).performClick()
          field(1).performClick()
          field(1).assertIsFocused()
          // In its padding as well.
          onRoot().performTouchInput { click(PADDING) }
          field(0).assertIsFocused()
        }
      }

      test("scrolling ends editing unless the finger is on the input edited") {
        editingTest {
          val rows = (0 until 8).map { input(30 + 2 * it, CITY) }.toTypedArray()
          play(document(input(), *rows, scrolls = true))
          field(0).performClick()
          field(0).performTouchInput { swipeUp(startY = 10f, endY = -20f) }
          field(0).assertIsFocused()
          onRoot().performTouchInput { swipeUp(startY = 190f, endY = 150f) }
          field(0).assertIsNotFocused()
        }
      }

      test("commit on done writes when editing ends") {
        editingTest {
          play(document(input(flags = SINGLE_LINE or COMMIT_ON_DONE)))
          field().performClick()
          field().performTextInput("Utrecht")
          runOnIdle { assertEquals("", reports.last().value) }
          onRoot().performTouchInput { click(OUTSIDE) }
          runOnIdle { assertEquals("Utrecht", reports.last().value) }
          field().assertTextEquals("Utrecht")
        }
      }

      test("a click gets the text typed before it") {
        editingTest {
          play(
            document(input(flags = SINGLE_LINE or COMMIT_ON_DONE), button(20, "Send", SEND_NAME)),
          )
          field().performClick()
          field().performTextInput("Hoi")
          onNodeWithText("Send").performClick()
          runOnIdle { assertEquals(listOf<RcPlayerEvent>(sent("Hoi")), events) }
          // A screen reader clicks without a touch, which would have ended the editing.
          field().performClick()
          field().performTextInput("!")
          onNodeWithText("Send").performSemanticsAction(SemanticsActions.OnClick)
          runOnIdle { assertEquals(sent("Hoi!"), events.last()) }
        }
      }

      test("a click can send the text and empty the input") {
        editingTest {
          play(
            document(
              input(),
              button(20, "Send", SEND_NAME, RcValueStringChangeAction(NAME, EMPTY)),
            ),
          )
          repeat(2) {
            field().performClick()
            field().performTextInput("Hoi")
            onNodeWithText("Send").performClick()
            field().assertTextEquals("")
          }
          runOnIdle {
            assertEquals(listOf<RcPlayerEvent>(sent("Hoi"), sent("Hoi")), events)
            assertEquals(Report("USER:input:name", "", edited = false), reports.last())
          }
        }
      }

      test("a host write shows while the input is edited and stays") {
        editingTest {
          val values = play(document(input()))
          runOnIdle { values["USER:input:name"] = RcNamedValue.Text("Zosia") }
          field().assertTextEquals("Zosia")
          field().performClick()
          runOnIdle { values["USER:input:name"] = RcNamedValue.Text("Ola") }
          field().assertTextEquals("Ola")
          onRoot().performTouchInput { click(OUTSIDE) }
          field().assertTextEquals("Ola")
          runOnIdle {
            assertEquals(Report("USER:input:name", "Ola", edited = false), reports.last())
          }
        }
      }

      test("a host write leaves text not yet written alone") {
        editingTest {
          val values = play(document(input(flags = SINGLE_LINE or COMMIT_ON_DONE)))
          field().performClick()
          field().performTextInput("draft")
          runOnIdle { values["USER:input:name"] = RcNamedValue.Text("Ola") }
          field().assertTextEquals("draft")
          onRoot().performTouchInput { click(OUTSIDE) }
          field().assertTextEquals("draft")
          runOnIdle {
            assertEquals(Report("USER:input:name", "draft", edited = true), reports.last())
          }
        }
      }

      test("the filter and the maximum length keep the cursor in place") {
        editingTest {
          play(document(input(filter = FILTER_DIGITS, maxLength = 6)))
          field().performTextReplacement("10a-9 5")
          field().assertTextEquals("1095")
          field().performTextInputSelection(TextRange(1))
          field().performTextInput("x2y3z4")
          // What was there stays, and the cursor is after what was let in.
          field().assertTextEquals("123095")
          assertEquals(TextRange(3), field().selection())
        }
      }

      test("each character filter keeps only the characters it allows") {
        editingTest {
          play(
            document(
              input(10, NAME, filter = FILTER_DECIMAL),
              input(12, CITY, filter = FILTER_ALPHANUMERIC),
              input(14, EXTRA, filter = FILTER_HEXADECIMAL),
            ),
          )
          field(0).performTextReplacement("-12.3,a4+")
          field(0).assertTextEquals("-12.3,4")
          field(1).performTextReplacement("a1-b_2!")
          field(1).assertTextEquals("a1b2")
          field(2).performTextReplacement("0x1aF9gZ")
          field(2).assertTextEquals("01aF9")
        }
      }

      test("a password input is a secure single line field") {
        editingTest {
          play(document(input(keyboardType = KEYBOARD_PASSWORD, flags = 0)))
          assertTrue(SemanticsProperties.Password in field().fetchSemanticsNode().config)
          field().performClick()
          field().performTextInput("sec\nret")
          runOnIdle {
            assertEquals(Report("USER:input:name", "secret", edited = true), reports.last())
          }
        }
      }

      test("the maximum length does not cut a character in half") {
        editingTest {
          play(document(input(maxLength = 3)))
          field().performTextReplacement("ab\uD83D\uDE00")
          field().assertTextEquals("ab")
        }
      }

      test("a single line takes a paste without its line breaks") {
        editingTest {
          play(document(input(), input(12, CITY, flags = 0)))
          field(0).performTextReplacement("a\nb")
          field(0).assertTextEquals("ab")
          field(1).performTextReplacement("a\nb")
          field(1).assertTextEquals("a\nb")
        }
      }

      test("the keyboards action ends editing or moves to the next input") {
        editingTest {
          play(document(input(imeAction = NEXT), input(12, CITY, SEARCH)))
          field(0).performClick()
          field(0).performImeAction()
          field(1).assertIsFocused()
          field(1).performImeAction()
          field(1).assertIsNotFocused()
        }
      }

      test("a new version of a stream keeps what is being typed") {
        editingTest {
          val flags = SINGLE_LINE or COMMIT_ON_DONE
          val live = RcLiveDocument(RcDocumentCodec.encode(document(input(flags = flags))))
          setContent {
            CompositionLocalProvider(LocalRcTextInputHost provides host) {
              RcComposePlayer(live, Modifier.fillMaxSize())
            }
          }
          field().performClick()
          field().performTextInput("draft")
          val next =
            RcDocumentCodec.encode(document(input(flags = flags, contentType = 1), text(20, HINT)))
          runOnIdle { live.applyChangeset(RcChangeset.derive(live.bytes, next)) }
          onNodeWithText("hint").assertExists()
          field().assertIsFocused()
          field().assertTextEquals("draft")
        }
      }

      test("an input of an embedded document is edited") {
        editingTest {
          val embedded = RcDocumentCodec.encode(document(input()))
          val parent =
            document(
              listOf(RcDocLayout(componentId = 40, animationId = -1, urlId = 50)) +
                size(100f) +
                END,
              strings = listOf(RcBinaryData(50, RcBinaryData.TYPE_RC_DOC, 0, embedded)),
            )
          setContent {
            CompositionLocalProvider(
              LocalRcTextInputHost provides host,
              LocalRcEmbeddedDocuments provides RcEmbeddedDocuments(),
            ) {
              RcComposePlayer(parent, Modifier.fillMaxSize())
            }
          }
          onRoot().performTouchInput { click(PADDING) }
          field().assertIsFocused()
          field().performTextInput("Eva")
          runOnIdle {
            assertEquals(Report("USER:input:name", "Eva", edited = true), reports.last())
          }
          onRoot().performTouchInput { click(OUTSIDE) }
          field().assertIsNotFocused()
        }
      }

      test("an invisible input is not edited") {
        editingTest {
          play(document(input(modifiers = listOf(RcVisibilityModifier(INVISIBLE)))))
          onAllNodes(hasSetTextAction()).assertCountEquals(0)
        }
      }

      test("an input takes its taps and leaves the others to the card around it") {
        editingTest {
          val card =
            container(
              RcBoxLayout(20, -1, 1, 4),
              size(120f) + RcClickModifier + RcHostAction(7) + END,
              input(),
            )
          play(document(card))
          onRoot().performTouchInput { click(PADDING) }
          field().assertIsFocused()
          runOnIdle { assertEquals(emptyList(), events) }
          onRoot().performTouchInput { click(Offset(10f, 100f)) }
          field().assertIsNotFocused()
          runOnIdle { assertEquals(listOf<RcPlayerEvent>(RcPlayerEvent.HostAction(7)), events) }
        }
      }

      test("a button in an input gets its tap and the text") {
        editingTest {
          val withButton =
            container(
              RcTextInputLayout(10, -1, NAME, inputFlags = SINGLE_LINE or COMMIT_ON_DONE),
              size(48f),
              text(12, NAME, RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(100f))),
              // The box is start aligned, so the button is on top of the start of the text.
              button(20, "Send", SEND_NAME),
            )
          play(document(withButton))
          field().performSemanticsAction(SemanticsActions.RequestFocus)
          field().performTextInput("Hoi")
          onNodeWithText("Send").performClick()
          runOnIdle { assertEquals(listOf<RcPlayerEvent>(sent("Hoi")), events) }
        }
      }

      test("a screen reader finds one field with the inputs description") {
        editingTest {
          val semantics =
            RcAccessibilitySemantics(LABEL, -1, 0, 0, 1, enabled = true, clickable = false)
          play(document(input(modifiers = listOf(semantics))))
          onAllNodes(hasContentDescription("Your name")).assertCountEquals(1)
          val config = field().fetchSemanticsNode().config
          assertEquals(
            listOf("Your name"),
            config.getOrNull(SemanticsProperties.ContentDescription),
          )
          field().performClick()
          field().performTextInput("Jan")
          assertEquals(
            "Jan",
            field().fetchSemanticsNode().config[SemanticsProperties.EditableText].text,
          )
        }
      }

      test("an input says what it holds so the platform can fill it in") {
        editingTest {
          play(document(input(contentType = CONTENT_TYPE_ONE_TIME_CODE)))
          assertEquals(
            ContentType.SmsOtpCode,
            field().fetchSemanticsNode().config[SemanticsProperties.ContentType],
          )
        }
      }

      test("an input whose host goes away is read only again") {
        editingTest {
          var editable by mutableStateOf(true)
          val document = document(input(flags = SINGLE_LINE or COMMIT_ON_DONE), text(20, NAME))
          setContent {
            CompositionLocalProvider(LocalRcTextInputHost provides host.takeIf { editable }) {
              RcComposePlayer(document, Modifier.fillMaxSize())
            }
          }
          field().performClick()
          field().performTextInput("Hoi")
          runOnIdle { editable = false }
          onAllNodes(hasSetTextAction()).assertCountEquals(0)
          // What was typed is kept.
          runOnIdle { assertEquals("Hoi", reports.last().value) }
          onAllNodes(hasText("Hoi")).assertCountEquals(2)
        }
      }

      test("only the host that edits inputs accepts ones that need an editor") {
        val document = document(input(hintId = HINT, filter = FILTER_DIGITS))
        assertFalse(document.composeSupportReport().fullyRenderable)
        assertEquals(emptyList(), document.composeSupportReport(editsTextInputs = true).issues)
      }
    }
}

private data class Report(val name: String, val value: String, val edited: Boolean)

@OptIn(ExperimentalTestApi::class) private val END = RcNoArg(RcOpcodes.CONTAINER_END)

@OptIn(ExperimentalTestApi::class) private val PADDING = Offset(200f, 40f)

@OptIn(ExperimentalTestApi::class) private val OUTSIDE = Offset(10f, 190f)

@OptIn(ExperimentalTestApi::class) private const val NAME = 58

@OptIn(ExperimentalTestApi::class) private const val CITY = 59

@OptIn(ExperimentalTestApi::class) private const val HINT = 60

@OptIn(ExperimentalTestApi::class) private const val EMPTY = 61

@OptIn(ExperimentalTestApi::class) private const val SEND = 62

@OptIn(ExperimentalTestApi::class) private const val LABEL = 63

@OptIn(ExperimentalTestApi::class) private const val INVISIBLE = 64

@OptIn(ExperimentalTestApi::class) private const val EXTRA = 65

/** The click's action: sends the text typed. */
private val SEND_NAME = RcHostNamedAction(SEND, RcHostNamedActionValue.TextValue(NAME))

@OptIn(ExperimentalTestApi::class) private const val SINGLE_LINE = 1

@OptIn(ExperimentalTestApi::class) private const val COMMIT_ON_DONE = 2

@OptIn(ExperimentalTestApi::class) private const val FILTER_DIGITS = 1

@OptIn(ExperimentalTestApi::class) private const val FILTER_DECIMAL = 2

@OptIn(ExperimentalTestApi::class) private const val FILTER_ALPHANUMERIC = 3

@OptIn(ExperimentalTestApi::class) private const val FILTER_HEXADECIMAL = 4

@OptIn(ExperimentalTestApi::class) private const val KEYBOARD_PASSWORD = 7

@OptIn(ExperimentalTestApi::class) private const val SEARCH = 3

@OptIn(ExperimentalTestApi::class) private const val NEXT = 6

@OptIn(ExperimentalTestApi::class) private const val CONTENT_TYPE_ONE_TIME_CODE = 9

private fun editingTest(block: SkikoComposeUiTest.() -> Unit) =
  runSkikoComposeUiTest(size = Size(300f, 200f), density = Density(1f)) { block() }

private fun SkikoComposeUiTest.field(index: Int = 0): SemanticsNodeInteraction =
  onAllNodes(hasSetTextAction())[index]

private fun SemanticsNodeInteraction.selection(): TextRange =
  fetchSemanticsNode().config[SemanticsProperties.TextSelectionRange]

private fun sent(text: String): RcPlayerEvent =
  RcPlayerEvent.HostNamedAction("send", RcHostActionValue.TextValue(text))

private fun size(height: Float): List<RcOperation> =
  listOf(
    RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(300f)),
    RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(height)),
  )

private fun text(componentId: Int, textId: Int, vararg modifiers: RcOperation) =
  listOf(
    RcTextLayout(
      componentId = componentId,
      animationId = -1,
      textId = textId,
      color = 0xff000000.toInt(),
      fontSize = RcFloatWord.literal(16f),
      fontStyle = 0,
      fontWeight = RcFloatWord.literal(400f),
      fontFamilyId = -1,
      textAlignAndFlags = RcTextLayout.ALIGN_LEFT,
      overflow = RcTextLayout.OVERFLOW_CLIP,
      maxLines = 1,
    ),
  ) + modifiers + END
