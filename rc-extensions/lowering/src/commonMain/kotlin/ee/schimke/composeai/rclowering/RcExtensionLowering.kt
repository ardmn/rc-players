package ee.schimke.composeai.rclowering

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions

/** How an extension's operations are written with built-in ones. */
public interface RcExtensionLowering {
  /** The extension whose operations these are. */
  public val extension: RcWireExtension

  /**
   * Writes [operation] to [scope] with built-in operations that declare the same ids. What they
   * can't do as the extension does is a note ([RcLoweringScope.note]). One that writes nothing
   * takes the operation out.
   */
  public fun lower(operation: RcExtensionOperation, scope: RcLoweringScope)
}

/** What a player shows differently once an operation is lowered. */
public data class RcLoweringNote(val operation: String, val change: Change, val message: String) {
  public enum class Change {
    /** Still worked out by the player, though not in every case as the extension does it. */
    Approximate,
    /** As it was when the document was lowered, from now on. */
    Fixed,
    /** Gone. */
    Removed,
  }

  override fun toString(): String = "$operation: $message"
}

/** A document without the operations that were lowered, and [notes] on what became of them. */
public class RcLoweredDocument(
  public val document: RcDocument,
  /** Each once, however many operations it is about. */
  public val notes: List<RcLoweringNote>,
)

/**
 * This document with the operations of the extensions [lowerings] are for written with built-in
 * ones. Those of any other extension stay, and then the document still says that it may have a
 * vendor's operations. [extensions] are those whose operations have no codec of their own.
 *
 * Every id keeps its meaning, so what reads an operation's text or number needs no change, and the
 * new ids are ones this document doesn't use. What is in a macro's body is lowered there, once for
 * all its calls.
 */
public fun RcDocument.lowerExtensions(
  lowerings: List<RcExtensionLowering>,
  extensions: RcWireExtensions = RcWireExtensions.None,
): RcLoweredDocument {
  val byExtension = lowerings.associateBy { it.extension.id }
  val known = RcWireExtensions.of(operations, extensions)
  val macros = RcMacroBodies(known)
  val unfolded = copy(operations = macros.unfold(operations))
  if (unfolded.operations.none { it is RcExtensionOperation && it.extensionId in byExtension }) {
    return RcLoweredDocument(this, emptyList())
  }
  val scope = RcLoweringScope(unfolded, known)
  for ((index, operation) in unfolded.operations.withIndex()) {
    val lowering = (operation as? RcExtensionOperation)?.let { byExtension[it.extensionId] }
    if (lowering == null) {
      scope.emit(operation)
    } else {
      scope.begin(index, known.codec(operation.opcode)?.spec?.name ?: "Extension")
      lowering.lower(operation, scope)
    }
  }
  val lowered: List<RcOperation> = scope.operations()
  val vendors = lowered.any { it is RcExtensionOperation }
  return RcLoweredDocument(
    copy(
      header = if (vendors) header else header.withoutVendors(),
      operations = macros.fold(lowered),
    ),
    scope.notes(),
  )
}

/**
 * The operations of this document, with those in each macro's body after the macro. [extensions]
 * are those whose operations have no codec of their own.
 */
public fun RcDocument.operationsWithMacroBodies(
  extensions: RcWireExtensions = RcWireExtensions.None,
): List<RcOperation> = RcMacroBodies(RcWireExtensions.of(operations, extensions)).unfold(operations)

/** This header no longer saying that the document may have a vendor's operations. */
private fun RcHeader.withoutVendors(): RcHeader =
  copy(
    properties =
      properties.map { property ->
        val value = property.value
        if (property.key != RcHeader.DOC_PROFILES || value !is RcHeaderValue.IntValue) property
        else
          property.copy(
            value = RcHeaderValue.IntValue(value.value and RcExtendedOpcode.PROFILE_OEM.inv()),
          )
      },
  )
