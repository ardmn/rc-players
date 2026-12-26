@file:OptIn(ExperimentalRcCreationApi::class)

package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableIntStateOf
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.capture.RemotePngImage
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteSize
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxWidth
import ee.schimke.composeai.rccreation.compose.modifier.height
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.modifier.size
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.edit.RcHardcodedValue
import ee.schimke.composeai.rcplayer.edit.RcRewrite
import ee.schimke.composeai.rcplayer.edit.hardcodeNamedValues
import ee.schimke.composeai.rcplayer.edit.namedVariables
import ee.schimke.composeai.rcplayer.edit.optimize
import ee.schimke.composeai.rcplayer.edit.rewriteOperations
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import kotlin.io.encoding.Base64
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * A document made from `@RemoteComposable` content and then edited, on every target the creation
 * and editing modules have, native Linux included, where Compose UI is not published.
 */
val RcCreateAndEditTest by testSuite {
  test("the same content is the same document on every target") {
    val bytes = capture { Card() }
    // The size and hash of the JVM's: a target that writes a float, a string or an id otherwise
    // differs. When a change to the writer changes the document, take the new ones from jvmTest.
    assertEquals("$CARD_SIZE bytes, $CARD_HASH", "${bytes.size} bytes, ${bytes.contentHashCode()}")
  }

  test("a document decodes to what its content said") {
    val document = RcDocumentCodec.decode(capture { Card() })
    assertEquals(400, document.header.width)
    assertEquals(
      setOf("USER:title", "USER:votes", "USER:accent"),
      document.namedVariables.map { it.name }.toSet(),
    )
    assertTrue(document.operations.any { it is RcTextData && it.text == "Åse’s talk · 🎤" })
  }

  test("a document can be edited and encoded again") {
    val document = RcDocumentCodec.decode(capture { Card() })
    val edited =
      document
        .hardcodeNamedValues(
          mapOf(
            "title" to RcHardcodedValue.Text("Native"),
            "votes" to RcHardcodedValue.FloatValue(41.5f),
            "accent" to RcHardcodedValue.Color(0xFF00FF00.toInt()),
          ),
        )
        .rewriteOperations { _, operation ->
          if (operation is RcTextData && operation.text == "Vote")
            RcRewrite.Replace(listOf(operation.copy(text = "Voted")))
          else RcRewrite.Keep
        }
        .optimize()
    val read = RcDocumentCodec.decode(RcDocumentCodec.encode(edited))
    val texts = read.operations.filterIsInstance<RcTextData>().map { it.text }
    assertTrue("Native" in texts && "Voted" in texts && "Vote" !in texts, "$texts")
    assertEquals(emptyList(), read.namedVariables)
  }

  test("a change of state reaches a player as a changeset") {
    val count = mutableIntStateOf(1)
    val player = RcStreamReceiver()
    val messages = ArrayList<RcStreamMessage.Downstream>()
    withContext(Dispatchers.Default) {
      val host =
        rcDocumentHost(DISPLAY) { RemoteColumn { RemoteText("Count ${count.intValue}".rs) } }
      val following = launch {
        host.connect(oneWay = true).first { message ->
          messages += message
          val shown = player.receive(message).version
          val texts =
            shown
              ?.let { RcDocumentCodec.decode(it.bytes).operations }
              .orEmpty()
              .filterIsInstance<RcTextData>()
          if (texts.any { it.text == "Count 1" }) count.intValue = 2
          texts.any { it.text == "Count 2" }
        }
      }
      following.join()
      host.close()
    }
    assertIs<RcStreamMessage.Changeset>(messages.last())
  }
}

private val DISPLAY = RemoteCreationDisplayInfo(400, 300, 160)

private const val CARD_SIZE = 825

private const val CARD_HASH = -1592006212

private suspend fun capture(content: @Composable @RemoteComposable () -> Unit): ByteArray =
  captureCommonRemoteDocument(DISPLAY, content = content)

@Composable
@RemoteComposable
private fun Card() {
  val bridge = LocalRcHostBridge.current
  val votes = bridge.float("votes") { 3.25f }
  val accent = bridge.argb("accent") { 0xFF4FC3F7.toInt() }
  RemoteColumn(RemoteModifier.fillMaxWidth().padding(12.rdp)) {
    RemoteText(bridge.text("title") { "Åse’s talk · 🎤" })
    RemoteText("Votes ".rs + votes.toRemoteString())
    RemoteCanvas(RemoteModifier.fillMaxWidth().height(24.rdp)) {
      drawRect(RemotePaint { color = accent }, size = RemoteSize(width * votes / 100f.rf, height))
      drawImage(RemoteImageBitmap(PIXEL))
    }
    RemoteBox(
      RemoteModifier.size(40.rdp)
        .background(RemoteColor(0xFF1E1E1E.toInt()))
        .clickable(bridge.action("vote") {}),
    ) {
      RemoteText("Vote".rs)
    }
  }
}

/** A 1 x 1 PNG: a picture that is already encoded needs no UI toolkit. */
private val PIXEL =
  RemotePngImage(
    Base64.decode(
      "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==",
    ),
    width = 1,
    height = 1,
  )
