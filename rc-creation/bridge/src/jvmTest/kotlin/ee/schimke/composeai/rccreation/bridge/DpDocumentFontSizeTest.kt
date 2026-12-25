package ee.schimke.composeai.rccreation.bridge

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensityBehavior
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rccreation.compose.state.rsp
import ee.schimke.composeai.rccreation.compose.text.RemoteTextOverflow
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import kotlin.test.assertEquals
import kotlinx.coroutines.runBlocking

/**
 * A DP document writes a literal font size in dp, which remote-core scales by the host density, as
 * it does padding; other documents keep the capture's pixels.
 */
val DpDocumentFontSizeTest by testSuite {
  test("a dp document writes its font size in dp") {
    assertEquals(14f, fontSize(RemoteDensityBehavior.Dp))
  }

  test("a legacy document writes its font size in pixels") {
    assertEquals(28f, fontSize(RemoteDensityBehavior.Legacy))
  }
}

private fun fontSize(densityBehavior: RemoteDensityBehavior): Float = runBlocking {
  val bytes =
    captureCommonRemoteDocument(
      RemoteCreationDisplayInfo(360, 480, 320, densityBehavior = densityBehavior),
    ) {
      RemoteText("Hello".rs, fontSize = 14.rsp, overflow = RemoteTextOverflow.Clip)
    }
  val text = RcDocumentCodec.decode(bytes).operations.filterIsInstance<RcCoreText>().single()
  val size =
    text.properties.filterIsInstance<RcTextStyleProperty.FloatValue>().last { it.id == 5 }.value
  assertEquals(false, size.isNaNEncoded)
  size.value
}
