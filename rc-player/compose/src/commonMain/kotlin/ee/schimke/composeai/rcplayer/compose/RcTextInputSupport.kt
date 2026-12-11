package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcBinaryData
import ee.schimke.composeai.rcplayer.protocol.RcDocLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker

/** The protocol codec's name for the operation. */
internal val RC_TEXT_INPUT_LAYOUT_NAME: String =
  RcDocumentCodec.supportedOperations.single { it.opcode == RcOpcodes.LAYOUT_TEXT_INPUT }.name

/** What every player without a platform editor tells its host about a text input. */
internal const val RC_TEXT_INPUT_READ_ONLY_DETAIL =
  "content renders read-only. Platform editing and IME are unavailable"

internal fun textInputIssues(
  linkedOperations: List<RcOperation>,
  wireOperations: List<RcOperation>,
): List<RcComposeSupportIssue> {
  // Only linked fields enter playback. Uncalled macro and reference definitions do not.
  val playedOperations = linkedOperations.filter { it is RcTextInputLayout || it is RcDocLayout }
  if (playedOperations.isEmpty()) return emptyList()
  val wireIndices = buildMap {
    wireOperations.forEachIndexed { index, operation ->
      if (operation is RcTextInputLayout || operation is RcDocLayout) put(operation, index)
    }
  }
  val texts by lazy {
    wireOperations.filterIsInstance<RcTextData>().associate { it.id to it.text }
  }
  val blobs by lazy { wireOperations.filterIsInstance<RcBinaryData>().associateBy { it.id } }
  return buildList {
    for (operation in playedOperations) {
      val index = wireIndices[operation] ?: -1
      when (operation) {
        is RcTextInputLayout -> addAll(fieldIssues(operation, index))
        is RcDocLayout ->
          embeddedTextInputIssues(operation, texts, blobs).forEach {
            add(it.copy(operationIndex = index))
          }
        else -> Unit
      }
    }
  }
}

private fun fieldIssues(field: RcTextInputLayout, index: Int): List<RcComposeSupportIssue> =
  buildList {
    add(
      RcComposeSupportIssue(
        index,
        RC_TEXT_INPUT_LAYOUT_NAME,
        RC_TEXT_INPUT_READ_ONLY_DETAIL,
        RcComposeSupportSeverity.SKIPPABLE,
      ),
    )
    if (field.attribute(RcTextInputLayout.HINT_ID) != 0) {
      add(
        RcComposeSupportIssue(
          index,
          RC_TEXT_INPUT_LAYOUT_NAME,
          "the empty-value hint is not drawn",
          RcComposeSupportSeverity.SKIPPABLE,
        ),
      )
    }
  }

/**
 * The text input issues of the inline document [embedding] plays when the host enables embedded
 * documents. A host-resolved URL child is unknown until playback and is not checked.
 */
private fun embeddedTextInputIssues(
  embedding: RcDocLayout,
  texts: Map<Int, String>,
  blobs: Map<Int, RcBinaryData>,
): List<RcComposeSupportIssue> {
  val blob =
    findInlineEmbeddedDoc(embedding.urlId, texts[embedding.urlId], blobs::get) ?: return emptyList()
  // A child that does not decode plays nothing. Its bytes are strictly inside the parent's, so the
  // recursion ends.
  val child = runCatching { decodeCmpDocument(blob.data) }.getOrNull() ?: return emptyList()
  val linked = runCatching { RcDocumentLinker.link(child) }.getOrNull()
  return textInputIssues(
    linked?.let(::flattenLinkedOperations) ?: child.operations,
    child.operations,
  )
}
