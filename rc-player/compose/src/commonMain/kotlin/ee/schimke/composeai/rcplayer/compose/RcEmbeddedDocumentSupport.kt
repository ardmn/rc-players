package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcBinaryData
import ee.schimke.composeai.rcplayer.protocol.RcDocLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationProfile
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout

/**
 * Checks this document for a player configured with [embeddedDocuments], following the inline
 * embedded documents that player plays.
 *
 * A child loaded through the host's [RcDocumentResolver], or named by a URL text that changes
 * during playback, is only known then and is not checked.
 */
@OptIn(ExperimentalRcPlayerApi::class, ExperimentalRcWireExtension::class)
public fun RcDocument.composeSupportReport(
  profile: RcOperationProfile? = null,
  availableFontFamilies: Set<String> = emptySet(),
  allowExternalImagePlaceholders: Boolean = false,
  availableCustomComponents: Set<String> = emptySet(),
  availableImageIds: Set<Int> = emptySet(),
  embeddedDocuments: RcEmbeddedDocuments,
): RcComposeSupportReport =
  supportReport(
    profile,
    availableFontFamilies,
    allowExternalImagePlaceholders,
    availableCustomComponents,
    availableImageIds,
    RcEmbeddedTextInputScan(embeddedDocuments.maxDepth, RcPlayerExtensions.None),
  )

/**
 * As the overload without [extensions], decoding embedded documents with the player's [extensions].
 */
@ExperimentalRcPlayerApi
@ExperimentalRcWireExtension
public fun RcDocument.composeSupportReport(
  profile: RcOperationProfile? = null,
  availableFontFamilies: Set<String> = emptySet(),
  allowExternalImagePlaceholders: Boolean = false,
  availableCustomComponents: Set<String> = emptySet(),
  availableImageIds: Set<Int> = emptySet(),
  embeddedDocuments: RcEmbeddedDocuments,
  extensions: RcPlayerExtensions,
): RcComposeSupportReport =
  supportReport(
    profile,
    availableFontFamilies,
    allowExternalImagePlaceholders,
    availableCustomComponents,
    availableImageIds,
    RcEmbeddedTextInputScan(embeddedDocuments.maxDepth, extensions),
  )

/**
 * Finds the text inputs of the inline embedded documents a player plays, the way
 * [RenderEmbeddedDoc] plays them: a `RcDocLayout` in a document at depth `d` plays its child when
 * `d < maxDepth`, the child is decoded with the player's [extensions], and a child that cannot be
 * prepared draws nothing.
 */
@OptIn(ExperimentalRcPlayerApi::class, ExperimentalRcWireExtension::class)
internal class RcEmbeddedTextInputScan(
  private val maxDepth: Int,
  private val extensions: RcPlayerExtensions,
) {
  /** Whether the child [embedding] shows from a document at [depth] plays a text input. */
  fun childPlaysTextInput(embedding: RcDocLayout, depth: Int, inlineData: RcInlineData): Boolean {
    if (depth >= maxDepth) return false
    val blob = inlineData.embeddedDocument(embedding) ?: return false
    return inlineData.childPlaysTextInput.getOrPut(blob.id) {
      documentPlaysTextInput(blob, depth + 1)
    }
  }

  private fun documentPlaysTextInput(blob: RcBinaryData, depth: Int): Boolean {
    val prepared =
      runCatching { RcPreparedDocument(decodeCmpDocument(blob.data, extensions)) }.getOrNull()
        ?: return false
    val operations = flattenLinkedOperations(prepared.linked)
    val inlineData = RcInlineData(prepared.document.operations)
    return operations.any {
      it is RcTextInputLayout || (it is RcDocLayout && childPlaysTextInput(it, depth, inlineData))
    }
  }
}

/** A document's texts and binary blobs, the values [findInlineEmbeddedDoc] reads during play. */
internal class RcInlineData(wireOperations: List<RcOperation>) {
  private val texts = wireOperations.filterIsInstance<RcTextData>().associate { it.id to it.text }
  private val blobs = wireOperations.filterIsInstance<RcBinaryData>().associateBy { it.id }

  /** Answers per blob id, so a child embedded many times is prepared once, as the player does. */
  val childPlaysTextInput: MutableMap<Int, Boolean> = mutableMapOf()

  fun embeddedDocument(embedding: RcDocLayout): RcBinaryData? =
    findInlineEmbeddedDoc(embedding.urlId, texts[embedding.urlId], blobs::get)
}
