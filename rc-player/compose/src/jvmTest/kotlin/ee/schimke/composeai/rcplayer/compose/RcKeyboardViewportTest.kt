@file:OptIn(ExperimentalTestApi::class)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.v2.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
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
import kotlin.test.assertTrue

/**
 * A window 400 px high whose keyboard takes 200. The inputs are 48 px high with the text at the
 * top, so a text at `y` has the whole input above the keyboard, with the gap, when `y` is 144.
 */
val RcKeyboardViewportTest by testSuite {
  testFixture {
    object {
      var keyboard by mutableIntStateOf(0)

      var window by mutableIntStateOf(400)

      fun SkikoComposeUiTest.play(
        rows: Int,
        scrolls: Boolean,
        rowHeight: Float = 48f,
        flags: Int = SINGLE_LINE,
      ) {
        val document = document(rows, scrolls, rowHeight, flags)
        val insets =
          object : WindowInsets {
            override fun getBottom(density: Density) = keyboard

            override fun getLeft(density: Density, layoutDirection: LayoutDirection) = 0

            override fun getTop(density: Density) = 0

            override fun getRight(density: Density, layoutDirection: LayoutDirection) = 0
          }
        setContent {
          Box(Modifier.fillMaxWidth().height(window.dp)) {
            CompositionLocalProvider(
              LocalRcTextInputHost provides RcTextInputHost { _, _, _ -> },
            ) {
              RcKeyboardViewport(insets) { RcComposePlayer(document, Modifier.fillMaxSize()) }
            }
          }
        }
      }

      /** The keyboard opens in steps, as it is animated. */
      fun SkikoComposeUiTest.open() {
        for (height in 20..200 step 20) {
          keyboard = height
          mainClock.advanceTimeByFrame()
        }
        waitForIdle()
      }
    }
  } asContextForEach
    {
      test("a document that does not scroll moves up for the input edited and back") {
        viewportTest {
          play(rows = 8, scrolls = false)
          assertEquals(listOf(0, 48, 336), listOf(0, 1, 7).map { top(it) })
          tap(7)
          open()
          assertEquals(144, top(7))
          keyboard = 0
          waitForIdle()
          assertEquals(336, top(7))
        }
      }

      test("the end of the document stops at the keyboard") {
        viewportTest {
          window = 384
          play(rows = 8, scrolls = false)
          tap(7)
          open()
          // No gap below the last row, as there is nothing of the document to show in it.
          assertEquals(384 - 200 - 48, top(7))
        }
      }

      test("an input the keyboard does not reach stays where it is") {
        viewportTest {
          play(rows = 8, scrolls = false)
          tap(1)
          open()
          assertEquals(48, top(1))
        }
      }

      test("next brings every input of a long form above the keyboard") {
        viewportTest {
          play(rows = 20, scrolls = true)
          tap(0)
          open()
          for (row in 1 until 20) {
            field(row - 1).performImeAction()
            waitForIdle()
            // The last row has nothing below it that would show in the gap.
            assertTrue(top(row) in 0..(if (row < 19) 144 else 152), "row $row is at ${top(row)}")
          }
        }
      }

      test("the cursor of a tall input is followed") {
        viewportTest {
          play(rows = 1, scrolls = false, rowHeight = 400f, flags = 0)
          tap(0)
          open()
          val lines = mutableListOf<Int>()
          repeat(14) {
            field(0).performTextInput("line\n")
            waitForIdle()
            // The text ends with the empty line the cursor is in.
            lines += top(0) + field(0).fetchSemanticsNode().size.height
          }
          assertTrue(
            lines.all { it <= 200 } && lines.last() > 190,
            "the cursor's line ends at $lines",
          )
        }
      }

      test("a window made smaller for the keyboard shows the whole input too") {
        viewportTest {
          play(rows = 20, scrolls = true)
          tap(7)
          window = 200
          waitForIdle()
          assertEquals(144, top(7))
        }
      }
    }
}

@OptIn(ExperimentalTestApi::class) private const val TEXT = 58

@OptIn(ExperimentalTestApi::class) private const val SINGLE_LINE = 1

@OptIn(ExperimentalTestApi::class) private const val NEXT = 6

private fun document(rows: Int, scrolls: Boolean, rowHeight: Float, flags: Int): RcDocument {
  val zero = RcFloatWord.literal(0f)
  val end = RcNoArg(RcOpcodes.CONTAINER_END)
  val operations =
    mutableListOf<RcOperation>(
      RcTextData(TEXT, ""),
      RcRootLayout(1),
      RcLayoutContent(2),
      RcColumnLayout(3, -1, 1, 4, zero),
      RcWidthModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
      RcHeightModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
    )
  if (scrolls) {
    operations += RcScrollModifier(RcScrollModifier.VERTICAL, zero, zero, zero)
    operations += end
  }
  operations += RcLayoutContent(4)
  for (id in 100 until 100 + 3 * rows step 3) {
    operations += RcTextInputLayout(id, -1, TEXT, imeAction = NEXT, inputFlags = flags)
    operations += RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(300f))
    operations += RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(rowHeight))
    operations += RcLayoutContent(id + 1)
    operations +=
      RcTextLayout(
        componentId = id + 2,
        animationId = -1,
        textId = TEXT,
        color = 0xff000000.toInt(),
        fontSize = RcFloatWord.literal(16f),
        fontStyle = 0,
        fontWeight = RcFloatWord.literal(400f),
        fontFamilyId = -1,
        textAlignAndFlags = RcTextLayout.ALIGN_LEFT,
        overflow = RcTextLayout.OVERFLOW_CLIP,
        maxLines = 1,
      )
    repeat(3) { operations += end }
  }
  repeat(4) { operations += end }
  return RcDocument(
    RcHeader(RcVersion(1, 1, 0), legacyWidth = 300, legacyHeight = 400, properties = emptyList()),
    operations,
  )
}

private fun viewportTest(block: SkikoComposeUiTest.() -> Unit) =
  runSkikoComposeUiTest(size = Size(300f, 400f), density = Density(1f)) { block() }

private fun SkikoComposeUiTest.tap(row: Int) {
  val y = top(row) + 10f
  onRoot().performTouchInput { click(Offset(20f, y)) }
  waitForIdle()
}

private fun SkikoComposeUiTest.field(row: Int) = onAllNodes(hasSetTextAction())[row]

private fun SkikoComposeUiTest.top(row: Int): Int =
  field(row).fetchSemanticsNode().positionInRoot.y.toInt()
