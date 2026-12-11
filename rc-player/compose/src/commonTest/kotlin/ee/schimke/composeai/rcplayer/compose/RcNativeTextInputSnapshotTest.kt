package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class RcNativeTextInputSnapshotTest {
  /** AndroidX TextInputLayout extends BoxLayout with START/TOP (TextInputLayout.java:70, :191). */
  @Test
  fun exportsATextInputAsATopStartBoxThatWarnsItIsReadOnly() {
    val fieldId = 3
    val boundTextId = 42
    val document =
      RcDocument(
        RcHeader(RcVersion(0, 1, 0)),
        listOf(
          RcTextData(boundTextId, "field"),
          RcRootLayout(1),
          RcTextInputLayout(fieldId, animationId = -1, textId = boundTextId, emptyList()),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )

    val snapshot = RcNativeSnapshotBridge.decode(RcDocumentCodec.encode(document))

    val field = snapshot.root.children.single().children.single()
    assertEquals(RcNativeNodeSnapshot.BOX, field.kind)
    assertEquals(RcBoxLayout.START, field.horizontalPositioning)
    assertEquals(RcBoxLayout.TOP, field.verticalPositioning)
    assertTrue(snapshot.unsupportedOpcodes.isEmpty(), snapshot.diagnostics.toString())
    val diagnostic = snapshot.diagnostics.single()
    assertEquals(RcNativeDiagnostic.WARNING, diagnostic.severity)
    assertEquals(fieldId, diagnostic.componentId)
  }
}
