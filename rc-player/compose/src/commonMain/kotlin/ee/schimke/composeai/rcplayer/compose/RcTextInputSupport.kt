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
  val linkedFields = linkedOperations.filterIsInstance<RcTextInputLayout>()
  if (linkedFields.isEmpty()) return emptyList()
  val playedFields = linkedFields.toSet()
  val wireFields =
    wireOperations.withIndex().mapNotNull { (index, operation) ->
      (operation as? RcTextInputLayout)?.let { IndexedValue(index, it) }
    }
  val wireFieldValues = wireFields.mapTo(mutableSetOf()) { it.value }
  // A field a macro expanded has no wire position of its own.
  val macroFields = linkedFields.filter { it !in wireFieldValues }
  return wireFields
    .filter { it.value in playedFields }
    .flatMap { (index, field) -> fieldIssues(field, index) } +
    macroFields.flatMap { fieldIssues(it, index = -1) }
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
