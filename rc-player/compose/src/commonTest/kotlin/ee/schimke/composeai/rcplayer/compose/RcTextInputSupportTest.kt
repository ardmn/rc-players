package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcBinaryData
import ee.schimke.composeai.rcplayer.protocol.RcDocLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcMacroCall
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class RcTextInputSupportTest {
  private val header = RcHeader(RcVersion(0, 1, 0), modern = false)

  @Test
  fun aTextInputInACalledMacroIsSkippableButRefusedByStrictPlayback() {
    val report = macroDocument(callsMacro = true).composeSupportReport()

    assertEquals("TextInputLayout", report.issues.single().operation)
    report.requireRenderable(lenient = true)
    assertFailsWith<IllegalArgumentException> { report.requireRenderable(lenient = false) }
  }

  @Test
  fun aTextInputInAnUncalledMacroDoesNotAffectStrictPlayback() {
    macroDocument(callsMacro = false).composeSupportReport().requireRenderable(lenient = false)
  }

  @Test
  fun unusedReferencedTextInputDoesNotAffectStrictPlayback() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val document =
      RcDocument(
        header,
        listOf(
          RcTextData(BOUND_TEXT_ID, "field"),
          RcReferencedOperations(REFERENCE_ID),
          RcTextInputLayout(FIELD_ID, NO_ANIMATION_ID, BOUND_TEXT_ID, emptyList()),
          end,
          end,
          RcRootLayout(ROOT_ID),
          RcLayoutContent(CONTENT_ID),
          end,
          end,
        ),
      )

    document.composeSupportReport().requireRenderable(lenient = false)
  }

  @Test
  fun strictPlaybackReportsTheTextInputOfAnInlineEmbeddedDocument() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val child =
      RcDocument(
        header,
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
    val childBlob =
      RcBinaryData(CHILD_BLOB_ID, RcBinaryData.TYPE_RC_DOC, 0, RcDocumentCodec.encode(child))
    fun parentEmbedding(urlId: Int) =
      RcDocument(
        header,
        listOf(
          childBlob,
          RcTextData(EMBEDDED_URL_TEXT_ID, RcDocLayout.EMBEDDED_URL_PREFIX + CHILD_BLOB_ID),
          RcRootLayout(ROOT_ID),
          RcLayoutContent(CONTENT_ID),
          RcDocLayout(EMBED_ID, NO_ANIMATION_ID, urlId),
          end,
          end,
          end,
        ),
      )
    val direct = child.composeSupportReport()
    val byBlobId = parentEmbedding(urlId = CHILD_BLOB_ID).composeSupportReport()
    val byEmbeddedUrl = parentEmbedding(urlId = EMBEDDED_URL_TEXT_ID).composeSupportReport()

    assertFailsWith<IllegalArgumentException> { direct.requireRenderable(lenient = false) }
    for (embedded in listOf(byBlobId, byEmbeddedUrl)) {
      assertEquals(direct.issues.map { it.operation }, embedded.issues.map { it.operation })
      assertFailsWith<IllegalArgumentException> { embedded.requireRenderable(lenient = false) }
      embedded.requireRenderable(lenient = true)
    }
  }

  private fun macroDocument(callsMacro: Boolean): RcDocument {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val field = RcTextInputLayout(MACRO_FIELD_ID, NO_ANIMATION_ID, BOUND_TEXT_ID, emptyList())
    val body =
      RcWireWriter()
        .apply {
          RcDocumentCodec.encodeOperation(this, field)
          RcDocumentCodec.encodeOperation(this, end)
        }
        .toByteArray()
    val call = if (callsMacro) listOf(RcMacroCall(MACRO_ID, emptyList()), end) else emptyList()
    return RcDocument(
      header,
      listOf(
        RcTextData(BOUND_TEXT_ID, "field"),
        RcMacroDefine(MACRO_ID, emptyList(), body),
        RcRootLayout(ROOT_ID),
        RcLayoutContent(CONTENT_ID),
      ) + call + listOf(end, end),
    )
  }

  private companion object {
    const val ROOT_ID = 1
    const val CONTENT_ID = 2
    const val FIELD_ID = 3
    const val MACRO_ID = 9
    const val REFERENCE_ID = 9
    const val BOUND_TEXT_ID = 42
    const val MACRO_FIELD_ID = 50
    const val NO_ANIMATION_ID = -1
    const val EMBED_ID = 4
    const val CHILD_BLOB_ID = 60
    const val EMBEDDED_URL_TEXT_ID = 61
  }
}
