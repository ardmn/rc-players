package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation

/**
 * What a player's extensions do with their operations while [RcPlayerState] evaluates a document,
 * beside drawing them ([RcPlayerState.extensionHandler]). A state without one leaves a vendor's
 * values as they are and refuses its actions.
 */
public interface RcExtensionHandler {
  /** Works out the values [operation] declares, and hands them to [values]. */
  public fun evaluate(operation: RcExtensionOperation, values: RcExtensionValues)

  /**
   * Runs [operation], which is in an action the user started; [values] are kept from then on. It
   * runs between frames, so a text it reads is [RcPlayerState.currentText].
   */
  public fun perform(operation: RcExtensionOperation, values: RcExtensionValues)
}

/**
 * Where an extension's operation writes the document's values, by id.
 *
 * What an operation *evaluates* is worked out again each frame, and does not replace what a host or
 * an action set. What it *performs*, as an action, does: it is a document's value change, and
 * stays.
 */
public interface RcExtensionValues {
  /** The document's state, to read values and ids of the operation's fields from. */
  public val state: RcPlayerState

  public fun setText(id: Int, value: String)

  /** Sets a float, which an integer read of [id] sees truncated. */
  public fun setFloat(id: Int, value: Float)

  /** Sets an integer, or a boolean as 0 or 1. */
  public fun setInteger(id: Int, value: Int)

  /** Sets a colour, as ARGB. One the host sets by name keeps the host's value. */
  public fun setColor(id: Int, argb: Int)
}
