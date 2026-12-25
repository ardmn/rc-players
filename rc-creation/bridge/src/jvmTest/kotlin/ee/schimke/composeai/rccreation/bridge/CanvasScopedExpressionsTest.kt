package ee.schimke.composeai.rccreation.bridge

import androidx.compose.ui.graphics.Color
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.common.RemoteDocumentWriter
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocumentInto
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import kotlin.test.assertEquals
import kotlinx.coroutines.runBlocking

/**
 * The fork's writer declares an expression where it is first asked for, so one first asked for in a
 * canvas's drawing is evaluated only when that canvas paints. A later canvas that asks for the same
 * expression declares it again rather than reading the first canvas's paint-only id; see the canvas
 * scope frames in `RemoteComposeCreationState`.
 */
val CanvasScopedExpressionsTest by testSuite {
  test("an expression first drawn in a canvas is declared again in the next") {
    val bytes = runBlocking {
      val display = RemoteCreationDisplayInfo(200, 200, 160)
      val writer = RemoteDocumentWriter(200, 200, profiles = ProfileAndroidx or ProfileExperimental)
      captureCommonRemoteDocumentInto(writer, display) {
        RemoteColumn(RemoteModifier.fillMaxSize()) {
          repeat(2) {
            RemoteCanvas(RemoteModifier.fillMaxSize()) {
              drawCircle(RemotePaint { color = RemoteColor(Color.Red) }, level * 3f + 1f)
            }
          }
        }
      }
      writer.encodeToByteArray()
    }
    val expressions = RcDocumentCodec.decode(bytes).operations.filterIsInstance<RcFloatExpression>()
    val radius = expressions.groupBy { it.expression to it.animation }.values.maxBy { it.size }
    assertEquals(2, radius.size, "the radius is declared in each canvas: $expressions")
    assertEquals(2, radius.map { it.id }.distinct().size)
  }
}

private val level = RemoteFloat.createNamedRemoteFloat("level", 2f)
