@file:OptIn(ExperimentalTestApi::class, InternalComposeTracingApi::class)

package ee.schimke.composeai.rcplayer.embedded

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composer
import androidx.compose.runtime.CompositionTracer
import androidx.compose.runtime.InternalComposeTracingApi
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.bridge.rcDocumentStream
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.height
import ee.schimke.composeai.rccreation.compose.modifier.width
import ee.schimke.composeai.rccreation.compose.state.DeclaredRemoteColor
import ee.schimke.composeai.rccreation.compose.state.DeclaredRemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.compose.RcStreamPlayer
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.receiveAsFlow

/**
 * What a creator's recomposition costs a player that follows it as a stream (`RC_STREAM.md`): a
 * colour and a size that come from state, declared with [DeclaredRemoteColor] and
 * [DeclaredRemoteFloat], change only their declarations, so the player takes the version in place
 * and recomposes none of the layout; written as literals, they change the swatch's operations, and
 * the player recomposes the swatch and the components around it, and reuses every label.
 */
val RcStreamRecompositionTest by testSuite {
  test("declared values from state recompose no layout") {
    val (declared, literal) = recompositions(declared = true) to recompositions(declared = false)
    assertEquals(0, declared, "declared values recomposed $declared layout nodes")
    // The root, the column, its content and the swatch: never a label.
    assertTrue(literal in 1..SPINE + 1, "literal values recomposed $literal layout nodes")
  }

  /**
   * A structural change in one place of a keyed list: an inserted row, and one row's literal width.
   * The player keeps its state and reuses every layout node the version did not change, so it
   * recomposes the row that changed and the components around it (the root, the column and its
   * content): never another row.
   */
  test("a structural change recomposes only what it changed") {
    val (inserted, widened) = structural()
    println("insert $inserted, widen $widened")
    assertTrue(inserted <= SPINE + 1, "an inserted row recomposed $inserted nodes")
    assertTrue(widened <= SPINE + 1, "a widened row recomposed $widened nodes")
  }
}

@OptIn(ExperimentalTestApi::class) private const val LABELS = 5

@OptIn(ExperimentalTestApi::class) private const val ROWS = 8

/** The root, the column and the column's content: what encloses every row. */
private const val SPINE = 3

private const val RENDER_LAYOUT_NODE = "ee.schimke.composeai.rcplayer.compose.RenderLayoutNode"

private fun structural(): Pair<Int, Int> {
  var result = -1 to -1
  runSkikoComposeUiTest(Size(200f, 400f), Density(1f)) {
    val rows = mutableStateListOf(*Array(ROWS) { "Row $it" })
    val wide = mutableStateOf("")
    val upstream = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
    val stream =
      rcDocumentStream(
        RemoteCreationDisplayInfo(200, 400, 160),
        upstream.receiveAsFlow(),
        applyNotifications = false,
      ) {
        RemoteColumn {
          for (row in rows) {
            key(row) {
              RemoteBox(
                RemoteModifier.width(if (row == wide.value) 150.rf else 50.rf)
                  .height(20.rf)
                  .background(RemoteColor(Color.Red.toArgb())),
              ) {}
            }
          }
        }
      }
    setContent {
      RcStreamPlayer(stream, onUpstream = { upstream.trySend(it) }, Modifier.fillMaxSize())
    }
    awaitPixel(10, 10, Color.Red)
    settle()
    val inserted = countingLayoutNodes {
      rows.add(0, "New")
      awaitPixel(10, 20 * ROWS + 10, Color.Red)
      settle()
    }
    val widened = countingLayoutNodes {
      wide.value = "Row 3"
      awaitPixel(100, 20 * 4 + 10, Color.Red)
      settle()
    }
    result = inserted to widened
  }
  return result
}

/** Layout nodes the player recomposed for a change of the swatch's colour and width. */
private fun recompositions(declared: Boolean): Int {
  var result = -1
  runSkikoComposeUiTest(Size(200f, 200f), Density(1f)) {
    val wide = mutableIntStateOf(0)
    val upstream = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
    val stream =
      rcDocumentStream(
        RemoteCreationDisplayInfo(200, 200, 160),
        upstream.receiveAsFlow(),
        applyNotifications = false,
      ) {
        val on = wide.intValue == 1
        val argb = (if (on) Color.Blue else Color.Red).toArgb()
        val width = if (on) 150f else 50f
        RemoteColumn {
          RemoteBox(
            RemoteModifier.width(if (declared) DeclaredRemoteFloat(width) else width.rf)
              .height(40.rf)
              .background(if (declared) DeclaredRemoteColor(argb) else RemoteColor(argb)),
          ) {}
          repeat(LABELS) { RemoteText("Label $it".rs) }
        }
      }
    setContent {
      RcStreamPlayer(stream, onUpstream = { upstream.trySend(it) }, Modifier.fillMaxSize())
    }
    awaitPixel(10, 10, Color.Red)
    settle()
    result = countingLayoutNodes {
      wide.intValue = 1
      awaitPixel(100, 10, Color.Blue)
      settle()
    }
  }
  return result
}

private fun SkikoComposeUiTest.pixel(x: Int, y: Int): Color =
  onRoot().captureToImage().toPixelMap()[x, y]

private fun SkikoComposeUiTest.awaitPixel(x: Int, y: Int, color: Color) =
  waitUntil(timeoutMillis = 10_000) { pixel(x, y) == color }

/** The stream and its acks run off the test's clock: real time for what they still owe. */
private fun SkikoComposeUiTest.settle() {
  repeat(3) {
    Thread.sleep(150)
    waitForIdle()
  }
}

private fun countingLayoutNodes(block: () -> Unit): Int {
  var count = 0
  Composer.setTracer(
    object : CompositionTracer {
      override fun isTraceInProgress() = true

      override fun traceEventStart(key: Int, dirty1: Int, dirty2: Int, info: String) {
        if (info.substringBefore(" (") == RENDER_LAYOUT_NODE) count++
      }

      override fun traceEventEnd() {}
    },
  )
  try {
    block()
  } finally {
    Composer.setTracer(
      object : CompositionTracer {
        override fun isTraceInProgress() = false

        override fun traceEventStart(key: Int, dirty1: Int, dirty2: Int, info: String) {}

        override fun traceEventEnd() {}
      },
    )
  }
  return count
}
