package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.remember
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.state.DeclaredRemoteColor
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.lerp
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcColorExpression
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.filterIsInstance
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext

/**
 * A streamed document's ids are keyed, from 0x8000 up, and a colour expression's passes through a
 * `Short` on its way: what reads the colour has to name the id that was declared.
 */
val RcStreamedColorsTest by testSuite {
  val blue = 0xff0000ff.toInt()
  val red = 0xffff0000.toInt()
  val colors =
    mapOf<String, (RemoteFloat) -> RemoteColor>(
      "a blend of two colours" to { lerp(blue, red, it) },
      "a blend of two declared colours" to
        {
          lerp(DeclaredRemoteColor(blue), DeclaredRemoteColor(red), it)
        },
      "red, green and blue" to { RemoteColor.rgb(it, 0f.rf, 0f.rf) },
      "hue, saturation and value" to { RemoteColor.hsv(it, 1f.rf, 1f.rf) },
    )
  for ((name, color) in colors) {
    test("a streamed background reads $name by the id it has") {
      val operations = RcDocumentCodec.decode(streamed(color)).operations
      val expression = operations.filterIsInstance<RcColorExpression>().single()
      assertTrue(expression.outId >= 0x8000, "not a keyed id: ${expression.outId}")
      assertEquals(
        expression.outId,
        operations.filterIsInstance<RcBackgroundModifier>().single().colorId,
      )
      if (expression.modeAndAlpha and 0xff == BLEND_OF_IDS) {
        assertEquals(
          operations.filterIsInstance<RcColorConstant>().map { it.id }.toSet(),
          setOf(expression.first, expression.second),
        )
      }
    }
  }
}

private const val BLEND_OF_IDS = 3

/** The first document a stream sends for a box whose background is [color] of a state. */
private suspend fun streamed(color: (RemoteFloat) -> RemoteColor): ByteArray =
  withContext(Dispatchers.Default) {
    val host =
      rcDocumentHost(RemoteCreationDisplayInfo(400, 300, 160)) {
        val amount = remember { MutableRemoteFloat(0.5f) }
        RemoteBox(RemoteModifier.background(remember { color(amount) }))
      }
    try {
      host.connect(oneWay = true).filterIsInstance<RcStreamMessage.Document>().first().bytes
    } finally {
      host.close()
    }
  }
