package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.background
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.*
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.*
import ee.schimke.composeai.rcplayer.runtime.RcInputDrafts
import kotlin.test.*

@OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
val RcInputComponentsTest by testSuite {
  test("typing survives live document replacement and submits once") {
    runSkikoComposeUiTest(size = Size(360f, 240f), density = Density(1f)) {
      val drafts = RcInputDrafts()
      val document =
        mutableStateOf(
          rcInputDocument(listOf(RcInputField("message", "Message", submit = "configured"))),
        )
      val events = mutableListOf<Pair<String, String>>()
      val submissions = mutableListOf<Map<String, String>>()
      val registry =
        rcInputComponents(
          drafts,
          editable = true,
          onChange = { key, value -> events += key to value },
          onSubmit = { action, values ->
            assertEquals("configured", action)
            submissions += values
          },
        )
      setContent { RcComposePlayer(document.value, customComponents = registry) }
      onNode(hasSetTextAction()).performTextInput("Hello 🏡")
      runOnIdle {
        assertEquals("Hello 🏡", drafts.snapshot()["message"])
        assertEquals("message" to "Hello 🏡", events.last())
        document.value =
          rcInputDocument(
            listOf(
              RcInputField(
                "message",
                "Message",
                "stale live state",
                submit = "configured",
                chrome = RcInputChrome.NONE,
              ),
            ),
          )
      }
      onNodeWithText("Message").assertDoesNotExist()
      onNode(hasContentDescription("Message")).assertIsFocused()
      onNode(hasSetTextAction()).assertTextEquals("Hello 🏡")
      onNode(hasSetTextAction()).performImeAction()
      runOnIdle { assertEquals(listOf(mapOf("message" to "Hello 🏡")), submissions) }
    }
  }

  for (density in listOf(2.625f, 4f)) {
    for ((control, matcher) in
      listOf(
        "choice" to hasContentDescription("Room"),
        "text field" to hasSetTextAction(),
        "Send button" to hasText("Send"),
      )) {
      test("a message form's $control has its full height at density $density") {
        // A field that is too short squeezes its controls, so compare with density 1.
        assertEquals(
          messageFormControlHeight(matcher, 1f),
          messageFormControlHeight(matcher, density),
          1f,
        )
      }
    }

    test("a message form can be sent at density $density") {
      val submissions = mutableListOf<String>()
      messageFormTest(density, onSubmit = { submissions += it }) {
        onNodeWithText("Send").performClick()
        runOnIdle { assertEquals(listOf("send"), submissions) }
      }
    }
  }

  test("submit omits removed fields but retains remaining drafts") {
    runSkikoComposeUiTest(size = Size(360f, 360f), density = Density(1f)) {
      val drafts = RcInputDrafts()
      val document =
        mutableStateOf(
          rcInputDocument(
            listOf(
              RcInputField("obsolete", "Old field", "old"),
              RcInputField("room", "Room", "Kitchen"),
              RcInputField("message", "Message", submit = "send"),
            ),
          ),
        )
      val submissions = mutableListOf<Map<String, String>>()
      setContent {
        RcComposePlayer(
          document.value,
          customComponents =
            rcInputComponents(
              drafts,
              editable = true,
              onSubmit = { _, values -> submissions += values },
            ),
        )
      }
      onNode(hasContentDescription("Message")).performTextInput("Keep me")
      runOnIdle {
        document.value =
          rcInputDocument(
            listOf(
              RcInputField("room", "Room", "Living room"),
              RcInputField("message", "Message", submit = "send"),
            ),
          )
      }
      onNode(hasContentDescription("Message")).performImeAction()
      runOnIdle {
        assertEquals(listOf(mapOf("room" to "Living room", "message" to "Keep me")), submissions)
      }
    }
  }

  test("read only host shows alternative and never accepts input") {
    runSkikoComposeUiTest(size = Size(360f, 240f), density = Density(1f)) {
      val registry =
        rcInputComponents(RcInputDrafts(), onSubmit = { _, _ -> fail("Read-only submit") })
      setContent {
        RcComposePlayer(
          rcInputDocument(
            listOf(RcInputField("message", "Message", "Hello", submit = "configured")),
          ),
          customComponents = registry,
        )
      }
      onAllNodes(hasSetTextAction()).assertCountEquals(0)
      onNodeWithText("Open in app to edit").assertExists()
      onNodeWithText("Send").assertDoesNotExist()
    }
  }

  for (editable in listOf(false, true)) {
    test("a control draws in the document's colours: editable=$editable") {
      runSkikoComposeUiTest(size = Size(360f, 240f), density = Density(1f)) {
        setContent {
          androidx.compose.foundation.layout.Box(
            androidx.compose.ui.Modifier.background(androidx.compose.ui.graphics.Color(CARD)),
          ) {
            RcComposePlayer(
              themedChoice(),
              customComponents = rcInputComponents(RcInputDrafts(), editable = editable),
            )
          }
        }
        assertTrue(darkerThanCard() == 0, "text darker than the card")
        assertTrue(lighterThanCard() > 50, "text in the light content colour")
        if (editable) {
          onNodeWithText("Kitchen").performClick()
          onNodeWithText("Living room").assertExists()
          assertTrue(darkerThanCard() == 0, "a menu on the card's colour")
        }
      }
    }
  }

  test("choice uses only declared options") {
    runSkikoComposeUiTest(size = Size(360f, 240f), density = Density(1f)) {
      val drafts = RcInputDrafts()
      setContent {
        RcComposePlayer(
          rcInputDocument(
            listOf(
              RcInputField("room", "Contact / Room", "Kitchen", listOf("Kitchen", "Living room")),
            ),
          ),
          customComponents = rcInputComponents(drafts, editable = true),
        )
      }
      onAllNodes(hasSetTextAction()).assertCountEquals(0)
      onNodeWithText("Kitchen").performClick()
      onNodeWithText("Living room").performClick()
      runOnIdle { assertEquals("Living room", drafts.snapshot()["room"]) }
    }
  }

  test("expanded controls return strings and reject invalid numeric submit") {
    runSkikoComposeUiTest(size = Size(360f, 440f), density = Density(1f)) {
      val drafts = RcInputDrafts()
      val submissions = mutableListOf<Map<String, String>>()
      val registry =
        rcInputComponents(
          drafts,
          editable = true,
          onSubmit = { _, values -> submissions += values },
        )
      setContent {
        RcComposePlayer(
          rcInputDocument(
            listOf(
              RcInputs.toggle("urgent", "Urgent"),
              RcInputs.number("temperature", "Temperature", 21.5, 0.0, 30.0, 0.5, "apply"),
              RcInputs.range("brightness", "Brightness", 10.0, 10.0, 20.0, 2.0),
            ),
          ),
          customComponents = registry,
        )
      }
      onNode(hasContentDescription("Urgent")).performClick()
      onNode(hasContentDescription("Temperature")).performTextReplacement("-")
      onNodeWithText("Send").performClick()
      runOnIdle { assertTrue(submissions.isEmpty()) }
      onNode(hasContentDescription("Temperature")).performTextReplacement("22.5")
      onNode(hasContentDescription("Brightness")).performSemanticsAction(
        androidx.compose.ui.semantics.SemanticsActions.SetProgress,
      ) {
        it(3f)
      }
      onNodeWithText("Send").performClick()
      runOnIdle {
        assertEquals(
          listOf(mapOf("urgent" to "true", "temperature" to "22.5", "brightness" to "16.0")),
          submissions,
        )
      }
    }
  }

  test("disabled control and read only expanded controls stay non interactive") {
    runSkikoComposeUiTest(size = Size(360f, 440f), density = Density(1f)) {
      setContent {
        RcComposePlayer(
          rcInputDocument(
            listOf(
              RcInputs.toggle("urgent", "Urgent"),
              RcInputs.number("temperature", "Temperature"),
              RcInputs.range("brightness", "Brightness", 50.0),
            ),
          ),
          customComponents = rcInputComponents(RcInputDrafts()),
        )
      }
      onAllNodes(hasSetTextAction()).assertCountEquals(0)
      onAllNodes(hasClickAction()).assertCountEquals(0)
      onAllNodesWithText("Open in app to edit").assertCountEquals(3)
    }
  }

  test("disabled fields are excluded and action captions are authored") {
    runSkikoComposeUiTest(size = Size(360f, 280f), density = Density(1f)) {
      val submissions = mutableListOf<Map<String, String>>()
      val registry =
        rcInputComponents(
          RcInputDrafts(),
          editable = true,
          onSubmit = { _, values -> submissions += values },
        )
      setContent {
        RcComposePlayer(
          rcInputDocument(
            listOf(
              RcInputs.toggle("disabled", "Disabled").copy(enabled = false),
              RcInputs.text("message", "Message", submit = "apply").copy(submitLabel = "Apply"),
            ),
          ),
          customComponents = registry,
        )
      }
      onNodeWithText("Unavailable").assertExists()
      onNode(hasContentDescription("Message")).performTextInput("hello")
      onNodeWithText("Apply").performClick()
      runOnIdle { assertEquals(listOf(mapOf("message" to "hello")), submissions) }
    }
  }

  test("opcode support alone does not advertise input capability") {
    val document = rcInputDocument(listOf(RcInputField("message", "Message")))
    assertFalse(document.composeSupportReport().fullyRenderable)
    val registry = rcInputComponents(RcInputDrafts(), editable = false)
    assertTrue(
      document.composeSupportReport(availableCustomComponents = registry.names).fullyRenderable,
    )
  }
}

/** The drawn height, in dp, of the message form's control that [matcher] finds. */
@OptIn(ExperimentalTestApi::class)
private fun messageFormControlHeight(matcher: SemanticsMatcher, density: Float): Float {
  var height = 0f
  messageFormTest(density) {
    height = onNode(matcher).fetchSemanticsNode().boundsInRoot.height / density
  }
  return height
}

/** Runs [block] on a message form, a choice and a multiline message, on a 392 x 400 dp screen. */
@OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
private fun messageFormTest(
  density: Float,
  onSubmit: (String) -> Unit = {},
  block: suspend SkikoComposeUiTest.() -> Unit,
) =
  runSkikoComposeUiTest(
    size = Size(392f * density, 400f * density),
    density = Density(density),
  ) {
    setContent {
      RcComposePlayer(
        rcInputDocument(
          listOf(
            RcInputField("room", "Room", "Kitchen", listOf("Kitchen", "Living room")),
            RcInputField(
              "message",
              "Message",
              "Dinner is ready\nCome down",
              multiline = true,
              submit = "send",
            ),
          ),
        ),
        customComponents =
          rcInputComponents(
            RcInputDrafts(),
            editable = true,
            onSubmit = { action, _ -> onSubmit(action) },
          ),
      )
    }
    block()
  }

private const val CARD = 0xff252a36.toInt()

/** A choice whose text is light and whose menu is the card's colour, as on a dark themed card. */
private fun themedChoice(): RcDocument {
  val document =
    rcInputDocument(
      listOf(RcInputField("room", "Room", "Kitchen", listOf("Kitchen", "Living room"))),
    )
  return document.copy(
    operations =
      document.operations.map { operation ->
        if (operation !is RcCustomLayout) operation
        else
          operation.copy(
            properties =
              operation.properties +
                RcCustomProperty(
                  RcInput.CONTENT_COLOR,
                  RcCustomProperty.COLOR_PROP,
                  0xfff3f5fa.toInt(),
                ) +
                RcCustomProperty(RcInput.CONTAINER_COLOR, RcCustomProperty.COLOR_PROP, CARD),
          )
      },
  )
}

@OptIn(ExperimentalTestApi::class)
private fun ComposeUiTest.pixels(count: (Float) -> Boolean): Int {
  var total = 0
  for (root in onAllNodes(isRoot()).fetchSemanticsNodes().indices) {
    val image = onAllNodes(isRoot())[root].captureToImage().toPixelMap()
    for (x in 0 until image.width) for (y in 0 until image.height) {
      val pixel = image[x, y]
      if (pixel.alpha == 1f && count(pixel.luminance())) total++
    }
  }
  return total
}

private val cardLuminance = androidx.compose.ui.graphics.Color(CARD).luminance()

@OptIn(ExperimentalTestApi::class)
private fun ComposeUiTest.darkerThanCard() = pixels { it < cardLuminance * 0.8f }

@OptIn(ExperimentalTestApi::class)
private fun ComposeUiTest.lighterThanCard() = pixels { it > 0.6f }
