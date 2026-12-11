package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcBinaryData
import ee.schimke.composeai.rcplayer.protocol.RcDocLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperationSpec
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.seconds
import kotlin.time.measureTimedValue

/** The strict report follows inline children exactly as `RenderEmbeddedDoc` plays them. */
class RcEmbeddedTextInputSupportTest {
  private val header = RcHeader(RcVersion(0, 1, 0), modern = false)
  private val end = RcNoArg(RcOpcodes.CONTAINER_END)
  private val oneLevel = RcEmbeddedDocuments(maxDepth = 1)

  @Test
  fun anEmbeddedTextInputIsRefusedByStrictPlaybackLikeTheChildItself() {
    val child = documentWithField()
    val byBlobId = embedding(child, urlId = CHILD_BLOB_ID)
    val byEmbeddedUrl = embedding(child, urlId = EMBEDDED_URL_TEXT_ID)

    assertFailsWith<IllegalArgumentException> {
      child.composeSupportReport().requireRenderable(lenient = false)
    }
    for (parent in listOf(byBlobId, byEmbeddedUrl)) {
      val report = parent.composeSupportReport(embeddedDocuments = oneLevel)
      assertEquals(listOf("TextInputLayout"), report.issues.map { it.operation })
      report.requireRenderable(lenient = true)
      assertFailsWith<IllegalArgumentException> { report.requireRenderable(lenient = false) }
    }
  }

  @Test
  fun aHostWithEmbeddedDocumentsDisabledIsNotRefusedForAChildItNeverPlays() {
    val parent = embedding(documentWithField(), urlId = CHILD_BLOB_ID)

    parent.composeSupportReport().requireRenderable(lenient = false)
    parent
      .composeSupportReport(embeddedDocuments = RcEmbeddedDocuments.Disabled)
      .requireRenderable(lenient = false)
  }

  @Test
  fun aChildBeyondTheHostsMaximumDepthIsNotChecked() {
    val grandparent =
      embedding(embedding(documentWithField(), urlId = CHILD_BLOB_ID), CHILD_BLOB_ID)

    grandparent
      .composeSupportReport(embeddedDocuments = oneLevel)
      .requireRenderable(lenient = false)
    val twoLevels = grandparent.composeSupportReport(embeddedDocuments = RcEmbeddedDocuments(2))
    assertEquals(listOf("TextInputLayout"), twoLevels.issues.map { it.operation })
  }

  @OptIn(ExperimentalRcPlayerApi::class, ExperimentalRcWireExtension::class)
  @Test
  fun aChildIsDecodedWithTheHostsExtensions() {
    val extensions = RcPlayerExtensions(MarkerExtension)
    val childBytes =
      RcDocumentCodec.encode(documentWithField(extra = listOf(MarkerOperation)), extensions.wire)
    val parent = embedding(childBytes, urlId = CHILD_BLOB_ID)

    val report = parent.composeSupportReport(embeddedDocuments = oneLevel, extensions = extensions)

    assertEquals(listOf("TextInputLayout"), report.issues.map { it.operation })
  }

  @Test
  fun aChildThatFailsToLinkPlaysNothingAndIsNotChecked() {
    val unclosedChild = documentWithField().let { it.copy(operations = it.operations.dropLast(1)) }
    val parent = embedding(unclosedChild, urlId = CHILD_BLOB_ID)

    parent.composeSupportReport(embeddedDocuments = oneLevel).requireRenderable(lenient = false)
  }

  @Test
  fun equalEmbeddingsReportTheirOwnWireIndices() {
    val distinct = embedding(documentWithField(), urlId = CHILD_BLOB_ID, embeddingCount = 2)
    val embeddingOperation = distinct.operations.filterIsInstance<RcDocLayout>().first()
    val parent =
      distinct.copy(
        operations =
          distinct.operations.map { if (it is RcDocLayout) embeddingOperation.copy() else it },
      )

    val indices =
      parent
        .composeSupportReport(embeddedDocuments = oneLevel)
        .issues
        .filter { it.operation == "TextInputLayout" }
        .map { it.operationIndex }

    assertEquals(parent.operations.indices.filter { parent.operations[it] is RcDocLayout }, indices)
  }

  @Test
  fun nestedFanOutWithoutATextInputIsCheckedWithinTheBudget() {
    var document = documentWithoutField()
    repeat(NESTED_LEVELS) {
      document = embedding(document, urlId = CHILD_BLOB_ID, embeddingCount = EMBEDDINGS_PER_LEVEL)
    }

    val (report, elapsed) =
      measureTimedValue {
        document.composeSupportReport(embeddedDocuments = RcEmbeddedDocuments(NESTED_LEVELS))
      }

    report.requireRenderable(lenient = false)
    assertTrue(elapsed < FAN_OUT_BUDGET, "report took $elapsed")
  }

  @Test
  fun manyEmbeddingsOfALargeChildAreCheckedWithinTheBudget() {
    val padding =
      List(LARGE_CHILD_TEXTS) { RcTextData(PADDING_FIRST_TEXT_ID + it, "x".repeat(MAX_TEXT_BYTES)) }
    val parent =
      embedding(
        documentWithField(extra = padding),
        urlId = CHILD_BLOB_ID,
        embeddingCount = LARGE_CHILD_EMBEDDINGS,
      )

    val (report, elapsed) =
      measureTimedValue { parent.composeSupportReport(embeddedDocuments = oneLevel) }

    assertEquals(LARGE_CHILD_EMBEDDINGS, report.issues.size)
    assertTrue(elapsed < FAN_OUT_BUDGET, "report took $elapsed")
  }

  private fun documentWithoutField(): RcDocument =
    RcDocument(header, listOf(RcRootLayout(ROOT_ID), RcLayoutContent(CONTENT_ID), end, end))

  private fun documentWithField(extra: List<RcOperation> = emptyList()): RcDocument =
    RcDocument(
      header,
      extra +
        listOf(
          RcTextData(BOUND_TEXT_ID, "field"),
          RcRootLayout(ROOT_ID),
          RcLayoutContent(CONTENT_ID),
          RcTextInputLayout(FIELD_ID, NO_ANIMATION_ID, BOUND_TEXT_ID, emptyList()),
          end,
          end,
          end,
        ),
    )

  private fun embedding(child: RcDocument, urlId: Int, embeddingCount: Int = 1): RcDocument =
    embedding(RcDocumentCodec.encode(child), urlId, embeddingCount)

  /** A layout document that shows [childBytes] [embeddingCount] times through `RcDocLayout`. */
  private fun embedding(childBytes: ByteArray, urlId: Int, embeddingCount: Int = 1): RcDocument =
    RcDocument(
      header,
      listOf(
        RcBinaryData(CHILD_BLOB_ID, RcBinaryData.TYPE_RC_DOC, 0, childBytes),
        RcTextData(EMBEDDED_URL_TEXT_ID, RcDocLayout.EMBEDDED_URL_PREFIX + CHILD_BLOB_ID),
        RcRootLayout(ROOT_ID),
        RcLayoutContent(CONTENT_ID),
      ) +
        List(embeddingCount) { listOf(RcDocLayout(EMBED_ID + it, NO_ANIMATION_ID, urlId), end) }
          .flatten() +
        listOf(end, end),
    )

  @OptIn(ExperimentalRcWireExtension::class)
  private object MarkerOperation : RcExtensionOperation {
    override val opcode: Int = MARKER_OPCODE
    override val extensionId: String = MARKER_EXTENSION_ID
  }

  @OptIn(ExperimentalRcWireExtension::class)
  private object MarkerCodec : RcOperationCodec<MarkerOperation> {
    override val spec = RcOperationSpec(MARKER_OPCODE, MARKER_EXTENSION_ID)

    override fun decode(input: RcWireReader): MarkerOperation = MarkerOperation

    override fun encode(output: RcWireWriter, value: MarkerOperation) = Unit
  }

  @OptIn(ExperimentalRcPlayerApi::class, ExperimentalRcWireExtension::class)
  private object MarkerExtension : RcPlayerExtension {
    override val wire: RcWireExtension =
      object : RcWireExtension {
        override val id: String = MARKER_EXTENSION_ID // lint-ok: RcWireExtension.id override
        override val codecs = listOf(MarkerCodec)
      }

    override fun createSession(document: RcDocument, state: RcPlayerState): RcExtensionSession =
      object : RcExtensionSession {
        override fun draw(operation: RcExtensionOperation, scope: RcExtensionDrawScope) = Unit
      }
  }

  private companion object {
    const val ROOT_ID = 1
    const val CONTENT_ID = 2
    const val FIELD_ID = 3
    /** The first embedding's id; later embeddings take the following ids. */
    const val EMBED_ID = 100
    const val BOUND_TEXT_ID = 42
    const val CHILD_BLOB_ID = 60
    const val EMBEDDED_URL_TEXT_ID = 61
    const val NO_ANIMATION_ID = -1

    /** The first 3D extension opcode (PROTOCOL_3D.md), outside the built-in table. */
    const val MARKER_OPCODE = 110
    const val MARKER_EXTENSION_ID = "test.marker"

    /** 12^6 child preparations without memoization, about 13 s measured on JVM. */
    const val NESTED_LEVELS = 6
    const val EMBEDDINGS_PER_LEVEL = 12

    /** About 1 MB of texts at the wire's 4000-byte string limit, shown 2000 times. */
    const val MAX_TEXT_BYTES = 4_000
    const val LARGE_CHILD_TEXTS = 250
    const val PADDING_FIRST_TEXT_ID = 1_000
    const val LARGE_CHILD_EMBEDDINGS = 2000

    /** Memoized, the walk prepares one child per level and takes milliseconds. */
    val FAN_OUT_BUDGET = 2.seconds
  }
}
