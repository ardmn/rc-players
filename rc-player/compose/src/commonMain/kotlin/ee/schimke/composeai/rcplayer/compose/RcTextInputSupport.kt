package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcDocLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.runtime.RcLayoutNode

/** The protocol codec's name for the operation. */
internal val RC_TEXT_INPUT_LAYOUT_NAME: String =
  RcDocumentCodec.supportedOperations.single { it.opcode == RcOpcodes.LAYOUT_TEXT_INPUT }.name

/** What every player without a platform editor tells its host about a text input. */
internal const val RC_TEXT_INPUT_READ_ONLY_DETAIL =
  "content renders read-only. Platform editing and IME are unavailable"

/** Keeps a distinct operation at each wire position the text-input checks may report. */
internal fun RcDocument.distinguishTextInputOccurrences(): RcDocument {
  val seen = mutableSetOf<RcOperation>()
  val copies = buildMap {
    operations.forEachIndexed { index, operation ->
      when (operation) {
        is RcTextInputLayout -> if (!seen.add(operation)) put(index, operation.copy())
        is RcDocLayout -> if (!seen.add(operation)) put(index, operation.copy())
        else -> Unit
      }
    }
  }
  if (copies.isEmpty()) return this
  return copy(operations = operations.mapIndexed { index, operation -> copies[index] ?: operation })
}

/** The issues of every field [layout] plays, at its wire index or -1 for one a macro expanded. */
internal fun textInputIssues(
  layout: RcLayoutNode,
  wireOperations: List<RcOperation>,
): List<RcComposeSupportIssue> {
  val playedFields = layout.playedTextInputs()
  if (playedFields.isEmpty()) return emptyList()
  // A built tree has unique component ids, so each wire copy is compared with one played field.
  val wireIndicesByComponentId =
    buildMap<Int, MutableList<Int>> {
      wireOperations.forEachIndexed { index, operation ->
        if (operation is RcTextInputLayout)
          getOrPut(operation.componentId) { mutableListOf() } += index
      }
    }
  return playedFields.flatMap { field ->
    val wireIndex =
      wireIndicesByComponentId[field.componentId].orEmpty().firstOrNull {
        wireOperations[it] === field
      }
    fieldIssues(field, index = wireIndex ?: -1)
  }
}

/** The text inputs in this subtree, in tree order. */
private fun RcLayoutNode.playedTextInputs(): List<RcTextInputLayout> = buildList {
  fun visit(node: RcLayoutNode) {
    if (node is RcLayoutNode.TextInput) add(node.operation)
    node.textInputSupportChildren().forEach(::visit)
  }
  visit(this@playedTextInputs)
}

/** Layout branches the player can draw, including canvas and custom content. */
internal fun RcLayoutNode.textInputSupportChildren(): List<RcLayoutNode> =
  when (this) {
    is RcLayoutNode.Canvas -> listOfNotNull(content)
    is RcLayoutNode.Custom -> children
    else -> layoutChildren()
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
