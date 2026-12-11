package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout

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
  val fields = linkedOperations.filterIsInstance<RcTextInputLayout>()
  if (fields.isEmpty()) return emptyList()
  val wireIndices = buildMap {
    wireOperations.forEachIndexed { index, operation ->
      if (operation is RcTextInputLayout) put(operation, index)
    }
  }
  return buildList {
    for (field in fields) {
      val index = wireIndices[field] ?: -1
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
  }
}
