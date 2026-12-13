package ee.schimke.composeai.rcplayer.edit

import ee.schimke.composeai.rcplayer.protocol.RcBinaryData
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIncludeReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcMacroForEach
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class RcInlineExpandedDeclarationsTest {
  private val header = RcHeader(RcVersion(1, 1, 0), legacyWidth = 300, legacyHeight = 100)

  @Test
  fun leavesAnEmbeddingThatAMacroLoopRedirects() {
    val alternateUrl = RcDocLayout.EMBEDDED_URL_PREFIX + OTHER_CHILD_BLOB_ID
    assertInlinesOnlyTheStaticSibling(
      loopTargetId = URL_TEXT_ID,
      urlId = URL_TEXT_ID,
      declaration = RcTextData(FIELD_PARAMETER_ID, alternateUrl),
    )
  }

  @Test
  fun leavesAnEmbeddingWhosePrefixedBlobAMacroLoopReplaces() {
    assertInlinesOnlyTheStaticSibling(
      loopTargetId = CHILD_BLOB_ID,
      urlId = URL_TEXT_ID,
      declaration =
        RcBinaryData(
          FIELD_PARAMETER_ID,
          RcBinaryData.TYPE_RC_DOC,
          0,
          RcDocumentCodec.encode(child("replacement")),
        ),
    )
  }

  @Test
  fun leavesAnEmbeddingWhoseDirectBlobAMacroLoopReplaces() {
    assertInlinesOnlyTheStaticSibling(
      loopTargetId = CHILD_BLOB_ID,
      urlId = CHILD_BLOB_ID,
      declaration =
        RcBinaryData(
          FIELD_PARAMETER_ID,
          RcBinaryData.TYPE_RC_DOC,
          0,
          RcDocumentCodec.encode(child("replacement")),
        ),
    )
  }

  @Test
  fun leavesAnEmbeddingWhoseUrlDeclarationAnEmptyMacroLoopDrops() {
    val alternateUrl = RcDocLayout.EMBEDDED_URL_PREFIX + OTHER_CHILD_BLOB_ID
    assertInlinesOnlyTheStaticSibling(
      loopTargetId = null,
      urlId = URL_TEXT_ID,
      declaration = RcTextData(URL_TEXT_ID, alternateUrl),
    )
  }

  @Test
  fun leavesAnEmbeddingWhoseBlobAReferencedBlockReplacesWhenIncluded() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    assertInlinesOnlyTheStaticSibling(
      urlId = URL_TEXT_ID,
      declarations =
        listOf(
          RcReferencedOperations(REFERENCED_BLOB_BLOCK),
          blob(CHILD_BLOB_ID, "included"),
          end,
          blob(CHILD_BLOB_ID, "raw"),
          RcTextData(URL_TEXT_ID, RcDocLayout.EMBEDDED_URL_PREFIX + CHILD_BLOB_ID),
          RcIncludeReferencedOperations(REFERENCED_BLOB_BLOCK),
        ),
    )
  }

  private fun assertInlinesOnlyTheStaticSibling(
    loopTargetId: Int?,
    urlId: Int,
    declaration: RcOperation,
  ) {
    assertInlinesOnlyTheStaticSibling(
      urlId,
      listOf(
        blob(CHILD_BLOB_ID, "initial"),
        blob(OTHER_CHILD_BLOB_ID, "redirected"),
        RcTextData(URL_TEXT_ID, RcDocLayout.EMBEDDED_URL_PREFIX + CHILD_BLOB_ID),
        RcIdList(LOOP_IDS, listOfNotNull(loopTargetId)),
        RcMacroForEach(LOOP_IDS, FIELD_PARAMETER_ID),
        declaration,
        RcNoArg(RcOpcodes.CONTAINER_END),
      ),
    )
  }

  private fun assertInlinesOnlyTheStaticSibling(urlId: Int, declarations: List<RcOperation>) {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val embeddingId = PARENT_FIELD_ID
    val parent =
      RcDocument(
        header,
        declarations +
          listOf(
            blob(SIBLING_BLOB_ID, "static sibling"),
            RcRootLayout(PARENT_ROOT_ID),
            RcDocLayout(embeddingId, -1, urlId),
            end,
            RcDocLayout(SIBLING_DOC_ID, -1, SIBLING_BLOB_ID),
            end,
            end,
          ),
      )

    val transformed = parent.inlineEmbeddedDocuments()

    assertEquals(
      listOf(embeddingId),
      transformed.operations.filterIsInstance<RcDocLayout>().map { it.componentId },
    )
    assertTrue(transformed.operations.any { it is RcBoxLayout && it.componentId == SIBLING_DOC_ID })
    assertEquals(declarations, transformed.operations.take(declarations.size))
  }

  private fun blob(blobId: Int, label: String) =
    RcBinaryData(blobId, RcBinaryData.TYPE_RC_DOC, 0, RcDocumentCodec.encode(child(label)))

  private fun child(label: String): RcDocument {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    return RcDocument(
      header,
      listOf(
        RcTextData(CHILD_LABEL_ID, label),
        RcRootLayout(PARENT_ROOT_ID),
        RcLayoutContent(CONTENT_ID),
        end,
        end,
      ),
    )
  }

  private companion object {
    const val PARENT_ROOT_ID = 1
    const val CONTENT_ID = 2
    const val SIBLING_DOC_ID = 11
    const val PARENT_FIELD_ID = 12
    const val CHILD_LABEL_ID = 42
    const val CHILD_BLOB_ID = 50
    const val URL_TEXT_ID = 61
    const val OTHER_CHILD_BLOB_ID = 82
    const val SIBLING_BLOB_ID = 83
    const val FIELD_PARAMETER_ID = 100
    const val LOOP_IDS = 102
    const val REFERENCED_BLOB_BLOCK = 103
  }
}
