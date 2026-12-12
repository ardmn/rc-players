package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcBinaryData
import ee.schimke.composeai.rcplayer.protocol.RcDocLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationProfile
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.runtime.RcLayoutNode

/**
 * Also reports read-only text inputs inside inline documents that [embeddedDocuments] enables.
 * URL-resolved documents and URL text changed during playback are outside this static check.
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
  composeSupportReport(
    profile,
    availableFontFamilies,
    allowExternalImagePlaceholders,
    availableCustomComponents,
    availableImageIds,
    embeddedDocuments,
    RcPlayerExtensions.None,
  )

/**
 * Also checks inline text inputs, decoding children with [extensions] as the player does.
 * URL-resolved documents and URL text changed during playback are outside this static check.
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
    if (embeddedDocuments.isEnabled) RcEmbeddedTextInputScan(embeddedDocuments.maxDepth, extensions)
    else null,
  )

/** The last binary declaration wins, as in RcPlayerStateSeed's wire-order scan. */
internal fun List<RcOperation>.binaryDataById(): Map<Int, RcBinaryData> =
  filterIsInstance<RcBinaryData>().associateBy { it.id }

@OptIn(ExperimentalRcPlayerApi::class, ExperimentalRcWireExtension::class)
internal class RcEmbeddedTextInputScan(
  private val maxDepth: Int,
  private val extensions: RcPlayerExtensions,
) {
  fun issues(layout: RcLayoutNode, operations: List<RcOperation>): List<RcComposeSupportIssue> {
    val sources by lazy { InlineSources(operations) }
    val wirePositions by lazy {
      operations
        .withIndex()
        .filter { it.value is RcDocLayout }
        .groupBy {
          (it.value as RcDocLayout).componentId
        }
    }
    return buildList {
      fun visit(node: RcLayoutNode) {
        if (node is RcLayoutNode.EmbeddedDoc && childHasTextInput(node.operation, 0, sources)) {
          val index =
            wirePositions[node.componentId]?.firstOrNull { it.value === node.operation }?.index
          add(
            RcComposeSupportIssue(
              index ?: -1,
              RC_TEXT_INPUT_LAYOUT_NAME,
              "the embedded document's $RC_TEXT_INPUT_READ_ONLY_DETAIL",
              RcComposeSupportSeverity.SKIPPABLE,
            ),
          )
        }
        node.textInputSupportChildren().forEach(::visit)
      }
      visit(layout)
    }
  }

  private fun childHasTextInput(
    embedding: RcDocLayout,
    depth: Int,
    sources: InlineSources,
  ): Boolean {
    if (depth >= maxDepth) return false
    val blob = sources.blob(embedding) ?: return false
    return sources.answers.getOrPut(blob.id) {
      val prepared =
        runCatching { RcPreparedDocument(decodeCmpDocument(blob.data, extensions)) }.getOrNull()
          ?: return@getOrPut false
      val childSources by lazy { InlineSources(prepared.document.operations) }
      fun hasTextInput(node: RcLayoutNode): Boolean =
        node is RcLayoutNode.TextInput ||
          (node is RcLayoutNode.EmbeddedDoc &&
            childHasTextInput(node.operation, depth + 1, childSources)) ||
          node.textInputSupportChildren().any(::hasTextInput)
      prepared.layout?.let(::hasTextInput) == true
    }
  }

  private class InlineSources(operations: List<RcOperation>) {
    private val blobs = operations.binaryDataById()
    private val texts = operations.filterIsInstance<RcTextData>().associate { it.id to it.text }
    val answers = mutableMapOf<Int, Boolean>()

    fun blob(embedding: RcDocLayout): RcBinaryData? =
      findInlineEmbeddedDoc(embedding.urlId, texts[embedding.urlId], blobs::get)
  }
}
