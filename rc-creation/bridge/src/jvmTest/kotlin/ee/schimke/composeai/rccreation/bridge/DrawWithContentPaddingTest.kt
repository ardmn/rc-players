package ee.schimke.composeai.rccreation.bridge

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteLayoutDirection
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.drawWithContent
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.modifier.size
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTransform2
import kotlin.test.assertEquals
import kotlinx.coroutines.runBlocking

/**
 * A `drawWithContent` after padding draws inside the padding, as AndroidX writes it: translated
 * past it with its scope's size reduced by it, its content drawn back at the component's origin.
 * Without padding before it, nothing extra is written.
 */
val DrawWithContentPaddingTest by testSuite {
  test("a draw after padding draws inside it") {
    assertEquals(
      listOf("save", "translate", "rect", "translate", "content", "translate", "restore"),
      canvasOperations(RemoteModifier.size(100.rdp).padding(6.rdp)),
    )
  }

  test("a draw with no padding before it is unchanged") {
    assertEquals(
      listOf("rect", "content"),
      canvasOperations(RemoteModifier.size(100.rdp)),
    )
  }

  test("chained draws nest around one content marker") {
    val shapes =
      canvasOperations(
        RemoteModifier.size(100.rdp).drawWithContent {
          drawRect(RemotePaint())
          drawContent()
        },
      )
    assertEquals(listOf("rect", "rect", "content"), shapes)
  }

  test("a right to left draw is inset by the end padding") {
    val rtl =
      firstTranslate(
        RemoteModifier.size(100.rdp).padding(start = 6.rdp, end = 20.rdp),
        RemoteLayoutDirection.Rtl,
      )
    val mirroredLtr =
      firstTranslate(
        RemoteModifier.size(100.rdp).padding(start = 20.rdp, end = 6.rdp),
        RemoteLayoutDirection.Ltr,
      )
    assertEquals(mirroredLtr, rtl)
  }
}

private const val TRANSLATE = 127

private const val SAVE = 130

private const val RESTORE = 131

private const val DRAW_CONTENT = 139

private fun capture(
  modifier: RemoteModifier,
  layoutDirection: RemoteLayoutDirection = RemoteLayoutDirection.Ltr,
): List<RcOperation> = runBlocking {
  val bytes =
    captureCommonRemoteDocument(
      RemoteCreationDisplayInfo(360, 480, 160),
      layoutDirection = layoutDirection,
    ) {
      RemoteBox(
        modifier.drawWithContent {
          drawRect(RemotePaint())
          drawContent()
        },
      ) {}
    }
  RcDocumentCodec.decode(bytes).operations
}

private fun canvasOperations(modifier: RemoteModifier): List<String> =
  capture(modifier).mapNotNull(::shape)

private fun firstTranslate(modifier: RemoteModifier, layoutDirection: RemoteLayoutDirection) =
  capture(modifier, layoutDirection).filterIsInstance<RcTransform2>().first {
    it.opcode == TRANSLATE
  }

private fun shape(operation: RcOperation): String? =
  when (operation) {
    is RcNoArg ->
      when (operation.opcode) {
        SAVE -> "save"
        RESTORE -> "restore"
        DRAW_CONTENT -> "content"
        else -> null
      }
    is RcTransform2 -> if (operation.opcode == TRANSLATE) "translate" else null
    is RcDraw4 -> "rect"
    else -> null
  }
