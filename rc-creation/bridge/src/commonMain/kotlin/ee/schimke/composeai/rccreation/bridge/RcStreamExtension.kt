package ee.schimke.composeai.rccreation.bridge

import ee.schimke.composeai.rcplayer.editstream.RcStreamEvent
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emptyFlow

/**
 * A creator's half of a vendor's extension in a live document: what it makes of the extension's
 * operations for a player that does not read them, and what it sends the player's half of a player
 * that does. Hand it to [rcDocumentHost].
 */
@ExperimentalRcCreationApi
public interface RcStreamExtension {
  /**
   * The operations. A player reads them when it says it has the extension, at this
   * [RcWireExtension.version] or a later one.
   */
  public val wire: RcWireExtension

  /**
   * Makes one of these for each display the document is flattened for; null when the operations
   * have no plain form, and then every player is sent them. [extensions] are the host's
   * ([ee.schimke.composeai.rcplayer.editstream.RcStreamOptions.extensions]), for a flattener that
   * encodes the document: another vendor's operations may be in it too.
   */
  public fun createFlattener(extensions: RcWireExtensions): RcStreamFlattener? = null

  /**
   * What to send the extension's half in one player, given all it says in [player]. It is called
   * once the player has said something, so never for a player without the extension; for a one-way
   * player that is known to have it, at once and with null. It has to go on collecting [player],
   * whose messages keep their order. They are from outside: do not trust them. One that throws ends
   * the document, as its content throwing does.
   *
   * A player that reads slowly holds up the flow's collection, so emit what the player lacks at the
   * time rather than each thing that happened.
   */
  public fun connect(player: Flow<ByteArray>?): Flow<ByteArray> = emptyFlow()

  /**
   * Takes [event] if it is of an action this made a plain one of ([createFlattener]); false for any
   * other, which goes on to `onPlayerEvent`.
   */
  public fun onEvent(event: RcStreamEvent): Boolean = false
}

/** Makes the versions of one document without an extension's operations, on one thread. */
@ExperimentalRcCreationApi
public interface RcStreamFlattener {
  /** Emits at once, and whenever [flatten] may give something else for the same document. */
  public val changes: Flow<*>

  /**
   * [document] in operations any player has. [moved] is what each id of the document this was last
   * given is in this one, or null when this one does not continue it. What is the same thing in two
   * versions should have the same id, by which a player keeps what it holds.
   */
  public fun flatten(document: RcDocument, moved: ((Int) -> Int)?): RcFlattenedDocument
}

/** A flattened [document], and what each id of the last one is in it, where that is another. */
@ExperimentalRcCreationApi
public class RcFlattenedDocument(
  public val document: RcDocument,
  public val moved: Map<Int, Int>,
)

/** Which players of a document are sent the operations of its [RcStreamExtension]s. */
@ExperimentalRcCreationApi
public enum class RcExtensionForm {
  /** Those that say they read them; the others get the document flattened. */
  Negotiated,

  /** None: every player gets the document flattened. */
  Flattened,
}
