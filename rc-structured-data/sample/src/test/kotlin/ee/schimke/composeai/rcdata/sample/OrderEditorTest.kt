@file:OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)

package ee.schimke.composeai.rcdata.sample

import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.asSkiaBitmap
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.Image

/** An edit that orders more bread, in each format's text. */
private val moreBread =
  mapOf(
    "JSON" to ("\"qty\": 1" to "\"qty\": 5"),
    "Protobuf" to ("\"quantity\": 1" to "\"quantity\": 5"),
    "XML" to ("quantity=\"1\"" to "quantity=\"5\""),
  )

val OrderEditorTest by testSuite {
  for ((title, edit) in moreBread) {
    testSuite("editing $title") {
      test("an edit shows in the card") {
        val editor = OrderEditor.of(SampleOrder)
        editing(editor) {
          open(title)
          replace(edit.first, edit.second)
          assertNull(editor.page.error)
          assertNull(editor.page.warning)
          assertShows("5 ×")
        }
      }

      for (other in moreBread.keys - title) {
        test("an edit shows in $other") {
          val editor = OrderEditor.of(SampleOrder)
          editing(editor) {
            open(title)
            replace(edit.first, edit.second)
            open(other)
            assertTrue(moreBread.getValue(other).second in editor.page.text.text)
            assertShows("5 ×")
          }
        }
      }

      test("a tap shows in the text") {
        val editor = OrderEditor.of(SampleOrder)
        editing(editor) {
          open(title)
          tap("1 ×")
          assertTrue(edit.first !in editor.page.text.text)
          assertShows("2 ×", count = 2)
          assertTrue(editor.events.single().startsWith("Wrote "))
          tap("Bread")
          assertTrue("title=Bread, quantity=2" in editor.events.first())
          shows("editor-${title.lowercase()}")
        }
      }

      test("text that can't be read leaves the card as it was") {
        val editor = OrderEditor.of(SampleOrder)
        editing(editor) {
          open(title)
          val whole = editor.page.text.text
          edit(whole.dropLast(1))
          assertNotNull(editor.page.error)
          assertShows("1 ×")
          if (title == "JSON") shows("editor-error")
          // Another format doesn't lose it.
          open(moreBread.keys.first { it != title })
          assertNull(editor.page.error)
          open(title)
          assertEquals(whole.dropLast(1), editor.page.text.text)
          edit(whole)
          assertNull(editor.page.error)
        }
      }
    }
  }

  for ((title, missing) in mapOf("JSON" to "\"price\": 2.25,", "XML" to "<price>2.25</price>")) {
    test("$title the app can't read as an order still shows in the card") {
      val editor = OrderEditor.of(SampleOrder)
      editing(editor) {
        open(title)
        replace(missing, "")
        assertNull(editor.page.error)
        assertNotNull(editor.page.warning)
        assertShows("0.0")
        // The other formats keep the last whole order.
        open("Protobuf")
        assertShows("2.25")
        open(title)
        assertTrue(missing !in editor.page.text.text)
      }
    }
  }

  test("a write adds no space to XML on one line, where it could be part of a title") {
    val editor = OrderEditor.of(SampleOrder)
    editing(editor) {
      open("XML")
      val line =
        editor.page.text.text
          .replace(Regex("\\n *"), "")
          .replace("<title>Bread</title>", "<title>Br<b>ea</b>d</title>")
      edit(line)
      tap("1 ×")
      assertEquals(line.replace("quantity=\"1\"", "quantity=\"2\""), editor.page.text.text)
    }
  }

  test("a price that is not a number stays out of the other formats") {
    val editor = OrderEditor.of(SampleOrder)
    editing(editor) {
      open("XML")
      replace("<price>2.25</price>", "<price>NaN</price>")
      assertNotNull(editor.page.warning)
      open("Protobuf")
      assertShows("2.25")
    }
  }

  test("a character that XML can't have still opens as XML") {
    val editor = OrderEditor.of(SampleOrder)
    editing(editor) {
      replace("Bread", "Br\\u0001ead")
      assertNull(editor.page.warning)
      open("XML")
      assertNotNull(editor.page.warning)
    }
  }

  test("a write keeps what the app has no field for, and the text's own lines") {
    val editor = OrderEditor.of(SampleOrder)
    editing(editor) {
      open("XML")
      replace("<id>1</id>", "<id>1</id>\n\n  <gift wrap=\"red\"/>")
      val before = editor.page.text.text
      tap("1 ×")
      assertEquals(before.replace("quantity=\"1\"", "quantity=\"2\""), editor.page.text.text)
    }
  }
}

private fun editing(editor: OrderEditor, block: ComposeUiTest.() -> Unit) =
  runSkikoComposeUiTest(Size(2000f, 1440f), Density(2f)) {
    setContent { OrderEditorScreen(editor) }
    waitForIdle()
    block()
  }

private fun ComposeUiTest.open(title: String) {
  onNode(
      hasText(title) and SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Tab),
    )
    .performTouchInput { click() }
  waitForIdle()
}

private fun ComposeUiTest.edit(text: String) {
  onNode(hasSetTextAction()).performTextReplacement(text)
  waitForIdle()
}

private fun ComposeUiTest.replace(old: String, new: String) {
  val text =
    onNode(hasSetTextAction()).fetchSemanticsNode().config[SemanticsProperties.EditableText].text
  assertTrue(old in text, "No $old in $text")
  edit(text.replace(old, new))
}

private fun ComposeUiTest.tap(text: String) {
  onNode(hasText(text), useUnmergedTree = true).performTouchInput { click() }
  waitForIdle()
}

private fun ComposeUiTest.assertShows(text: String, count: Int = 1) {
  assertEquals(
    count,
    onAllNodes(hasText(text), useUnmergedTree = true).fetchSemanticsNodes().size,
    text,
  )
}

/** Keeps a picture of the window where `rc.structured.data.renders` says. */
private fun ComposeUiTest.shows(name: String) {
  val directory = System.getProperty("rc.structured.data.renders") ?: return
  val image = Image.makeFromBitmap(onRoot().captureToImage().asSkiaBitmap())
  File(directory).mkdirs()
  File(directory, "$name.png").writeBytes(image.encodeToData(EncodedImageFormat.PNG)!!.bytes)
}
