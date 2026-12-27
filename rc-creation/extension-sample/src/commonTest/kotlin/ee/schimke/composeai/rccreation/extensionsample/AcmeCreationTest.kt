package ee.schimke.composeai.rccreation.extensionsample

import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateOf
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.bridge.rcDocumentHost
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.edit.RcRewrite
import ee.schimke.composeai.rcplayer.edit.optimize
import ee.schimke.composeai.rcplayer.edit.rewriteOperations
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamOptions
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.startsContainer
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcLinkedNode
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlin.test.assertTrue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext

/** A vendor's operations written, read, edited and streamed, on every target creation has. */
val AcmeCreationTest by testSuite {
  test("content writes each kind of operation, the same on every target") {
    val bytes = ratingCard(SPEAKERS)
    val document = RcDocumentCodec.decode(bytes, AcmeExtension.wire)
    assertEquals(
      listOf("EachText", "Initials", "Cycle", "DrawStar"),
      document.operations.filterIsInstance<AcmeOperation>().map { it.codec.spec.name },
    )
    // The JVM's: when a change to the writer changes the document, take the new ones from jvmTest.
    assertEquals("$CARD_SIZE bytes, $CARD_HASH", "${bytes.size} bytes, ${bytes.contentHashCode()}")
  }

  test("what the block computes from its item is in the block, and nothing after it reads it") {
    val operations = RcDocumentCodec.decode(ratingCard(SPEAKERS), AcmeExtension.wire).operations
    val block = operations.indexOfFirst { it is RcEachText }
    val initials = operations.indexOfFirst { it is RcInitials }
    assertTrue(initials in block + 1..<operations.containerEnd(block), "$block $initials")
    assertEquals(
      (operations[block] as RcEachText).itemId,
      (operations[initials] as RcInitials).textId,
    )
  }

  test("a player's linker makes a row of the block for each of its items") {
    val linked =
      RcDocumentLinker.link(RcDocumentCodec.decode(ratingCard(SPEAKERS), AcmeExtension.wire))
    val initials = linked.operations.flatten().filterIsInstance<RcInitials>()
    val texts =
      linked.operations.flatten().filterIsInstance<RcTextData>().associate { it.id to it.text }
    assertEquals(SPEAKERS, initials.map { texts[it.textId] })
    assertEquals(2, initials.map { it.outId }.distinct().size, "each row has an id of its own")
  }

  test("a player without the extension leaves its operations and block out") {
    val plain = RcDocumentCodec.decode(ratingCard(SPEAKERS)).operations
    assertTrue(plain.none { it is AcmeOperation })
    assertEquals(SPEAKERS, plain.filterIsInstance<RcTextData>().map { it.text })
    // Whole: every container that opens closes.
    assertEquals(
      plain.count { it.startsContainer },
      plain.count { it.opcode == RcOpcodes.CONTAINER_END },
    )
  }

  test("content for a profile with no vendors' operations says so") {
    val failure =
      assertFailsWith<IllegalStateException> {
        captureCommonRemoteDocument(DISPLAY, profile = RcPlatformProfiles.ANDROIDX) {
          RatingCard(SPEAKERS)
        }
      }
    assertTrue("withVendorExtensions" in failure.message.orEmpty(), failure.message)
  }

  test("a value read twice is declared once, after the text it reads and ahead of what reads it") {
    val operations = capture {
      val initials = rememberInitials("Mary Jackson".rs)
      RemoteColumn {
        RemoteText(initials)
        RemoteText(initials)
      }
    }
    val initials = operations.withIndex().single { it.value is RcInitials }.index
    assertTrue(operations.indexOfFirst { it is RcTextData } < initials)
    assertTrue(initials < operations.indexOfFirst { it is RcCoreText })
  }

  test("a document can be edited and encoded with no word of its extensions") {
    val document = RcDocumentCodec.decode(ratingCard(SPEAKERS), AcmeExtension.wire)
    val edited =
      document
        .rewriteOperations { _, operation ->
          if (operation is RcDrawStar) RcRewrite.Replace(listOf(operation.copy(points = 7)))
          else RcRewrite.Keep
        }
        .optimize()
    val read = RcDocumentCodec.decode(RcDocumentCodec.encode(edited), AcmeExtension.wire)
    assertEquals(listOf(7), read.operations.filterIsInstance<RcDrawStar>().map { it.points })
    assertEquals(1, read.operations.count { it is RcEachText })
  }

  test("a changed list reaches a player as a changeset") {
    val speakers = mutableStateOf(SPEAKERS)
    val player = RcStreamReceiver(AcmeExtension.wire)
    var last: RcStreamMessage.Downstream? = null
    withContext(Dispatchers.Default) {
      val host =
        rcDocumentHost(
          DISPLAY,
          options = RcStreamOptions(extensions = AcmeExtension.wire),
          profile = PROFILE,
        ) {
          RatingCard(speakers.value)
        }
      host.connect(oneWay = true).first { message ->
        last = message
        val shown = player.receive(message).version ?: return@first false
        val items = shown.document().operations.filterIsInstance<RcEachText>().single().textIds
        if (items.size == 2) speakers.value = SPEAKERS + "Mary Jackson"
        items.size == 3
      }
      host.close()
    }
    assertIs<RcStreamMessage.Changeset>(last)
  }

  test("an index of a document names a vendor's operation by its whole opcode") {
    val index = RcWireIndex.of(ratingCard(SPEAKERS), AcmeExtension.wire)
    val opcodes = (0 until index.operationCount).map(index::opcode)
    assertTrue(CycleCodec.spec.opcode in opcodes)
  }
}

private const val CARD_SIZE = 660

private const val CARD_HASH = 2029660189

private suspend fun capture(content: @Composable @RemoteComposable () -> Unit): List<RcOperation> =
  RcDocumentCodec.decode(
      captureCommonRemoteDocument(DISPLAY, profile = PROFILE, content = content),
      AcmeExtension.wire,
    )
    .operations

private fun List<RcOperation>.containerEnd(start: Int): Int {
  var depth = 0
  for (i in start until size) {
    if (this[i].startsContainer) depth++
    if (this[i].opcode == RcOpcodes.CONTAINER_END && --depth == 0) return i
  }
  error("Not closed")
}

private fun List<RcLinkedNode>.flatten(): List<RcOperation> = flatMap { node ->
  when (node) {
    is RcLinkedNode.Operation -> listOf(node.operation)
    is RcLinkedNode.Container -> listOf(node.operation) + node.children.flatten()
  }
}
