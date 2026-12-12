package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.v2.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcBinaryData
import ee.schimke.composeai.rcplayer.protocol.RcDocLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperationProfiles
import ee.schimke.composeai.rcplayer.protocol.RcOperationSpec
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

@OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
class RcEmbeddedTextInputAdmissionTest {
  private val referenceBytes =
    checkNotNull(javaClass.getResourceAsStream("/rc-fixtures/TextInputLayout-160x100.rc")).use {
      it.readBytes()
    }

  private val reference = RcDocumentCodec.decode(referenceBytes)
  private val config = RcEmbeddedDocuments()
  private val profile = RcOperationProfiles.CMP_MACOS_ALPHA18
  private val end = RcNoArg(RcOpcodes.CONTAINER_END)
  private val viewport = Size(width = 160f, height = 100f)
  private val blobId = 200
  private val rootId = 1
  private val contentId = 2
  private val embeddingId = 3
  private val noAnimation = -1
  private val placementCount = 100

  @Test
  fun strictReportMatchesOptInPlayback() =
    runSkikoComposeUiTest(size = viewport, density = Density(1f)) {
      assertFailsWith<IllegalArgumentException> {
        reference.composeSupportReport(profile).requireRenderable(lenient = false)
      }
      val ordinary = parent(referenceBytes)
      ordinary.composeSupportReport(profile).requireRenderable(lenient = false)
      val strictReport = ordinary.composeSupportReport(profile, embeddedDocuments = config)
      assertEquals(listOf("TextInputLayout"), strictReport.issues.map { it.operation })
      assertFailsWith<IllegalArgumentException> { strictReport.requireRenderable(lenient = false) }
      strictReport.requireRenderable(lenient = true)
      setContent {
        CompositionLocalProvider(LocalRcEmbeddedDocuments provides config) {
          RcComposePlayer(RcDocumentCodec.encode(ordinary))
        }
      }
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(2)
      onAllNodes(hasSetTextAction(), useUnmergedTree = true).assertCountEquals(0)
    }

  @Test
  fun optInReportHonorsDepth() {
    val nested = parent(RcDocumentCodec.encode(parent(referenceBytes)))
    nested
      .composeSupportReport(profile, embeddedDocuments = config)
      .requireRenderable(lenient = false)
    val report =
      nested.composeSupportReport(profile, embeddedDocuments = RcEmbeddedDocuments(maxDepth = 2))
    assertFailsWith<IllegalArgumentException> { report.requireRenderable(lenient = false) }
  }

  @Test
  fun prewarmingUsesTheBlobThatPlaybackAndAdmissionResolve() =
    runSkikoComposeUiTest(size = viewport, density = Density(1f)) {
      val empty = RcDocument(reference.header, listOf(RcRootLayout(rootId), end))
      val source = parent(referenceBytes, RcDocumentCodec.encode(empty))
      source
        .composeSupportReport(profile, embeddedDocuments = config)
        .requireRenderable(lenient = false)
      val prepared = mutableStateOf(RcPreparedDocument(source))
      setContent {
        CompositionLocalProvider(LocalRcEmbeddedDocuments provides config) {
          RcComposePlayer(prepared.value)
        }
      }
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(0)
      runOnIdle {
        prepared.value = RcPreparedDocument(source).also { it.prepareEmbeddedDocuments() }
      }
      onAllNodesWithText("initial", useUnmergedTree = true).assertCountEquals(0)
    }

  @OptIn(ExperimentalRcPlayerApi::class, ExperimentalRcWireExtension::class)
  @Test
  fun repeatedPlacementsDecodeTheSharedChildOnlyOnce() {
    val codec = MarkerCodec()
    val extensions = RcPlayerExtensions(MarkerExtension(codec))
    val source = reference.copy(operations = listOf(MarkerOperation) + reference.operations)
    val childBytes = RcDocumentCodec.encode(source, extensions.wire)
    val placements =
      List(placementCount) { position ->
          listOf(RcDocLayout(embeddingId + position, noAnimation, blobId), end)
        }
        .flatten()
    val root =
      RcDocument(
        reference.header,
        listOf(
          RcBinaryData(blobId, RcBinaryData.TYPE_RC_DOC, 0, childBytes),
          RcRootLayout(rootId),
          RcLayoutContent(contentId),
        ) + placements + listOf(end, end),
      )
    val report =
      root.composeSupportReport(profile, embeddedDocuments = config, extensions = extensions)
    assertEquals(placementCount, report.issues.count { it.operation == "TextInputLayout" })
    assertEquals(1, codec.decodes)
  }

  private fun parent(vararg childBytes: ByteArray): RcDocument =
    RcDocumentCodec.decode(
      RcDocumentCodec.encode(
        RcDocument(
          reference.header,
          childBytes.map { RcBinaryData(blobId, RcBinaryData.TYPE_RC_DOC, 0, it) } +
            listOf(
              RcRootLayout(rootId),
              RcLayoutContent(contentId),
              RcDocLayout(embeddingId, noAnimation, blobId),
              end,
              end,
              end,
            ),
        ),
      ),
    )

  @OptIn(ExperimentalRcWireExtension::class)
  private object MarkerOperation : RcExtensionOperation {
    override val opcode: Int = markerOpcode
    override val extensionId: String = markerExtensionId
  }

  @OptIn(ExperimentalRcWireExtension::class)
  private class MarkerCodec : RcOperationCodec<MarkerOperation> {
    override val spec = RcOperationSpec(markerOpcode, markerExtensionId)
    var decodes = 0
      private set

    override fun decode(input: RcWireReader): MarkerOperation {
      decodes++
      return MarkerOperation
    }

    override fun encode(output: RcWireWriter, value: MarkerOperation) = Unit
  }

  @OptIn(ExperimentalRcPlayerApi::class, ExperimentalRcWireExtension::class)
  private class MarkerExtension(codec: MarkerCodec) : RcPlayerExtension {
    override val wire: RcWireExtension =
      object : RcWireExtension {
        override val id: String = markerExtensionId // lint-ok: RcWireExtension.id override
        override val codecs = listOf(codec)
      }

    override fun createSession(document: RcDocument, state: RcPlayerState): RcExtensionSession =
      object : RcExtensionSession {
        override fun draw(operation: RcExtensionOperation, scope: RcExtensionDrawScope) = Unit
      }
  }

  private companion object {
    /** The first wire extension opcode in the 3D protocol. */
    const val markerOpcode = 110
    const val markerExtensionId = "test.marker"
  }
}
