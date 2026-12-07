package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout

internal const val RC_TEXT_INPUT_LAYOUT_NAME =
  "TextInputLayout" // lint-ok: same name as the protocol codec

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
          "content renders read-only. Platform editing and IME are unavailable",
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
