@file:OptIn(ExperimentalJsExport::class)

package ee.schimke.composeai.rcplayer.editstream.js

import ee.schimke.composeai.rcplayer.editstream.RcEdits
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.editstream.applyEdits

/**
 * The edit stream's replay, for a page that plays documents with the TypeScript player.
 *
 * A page holds one stream per document it shows, by a name it picks. [rcEditsApply] takes the
 * stream's next edit list, either a whole document ([RcEdits.WHOLE]) or edits to the one before,
 * and returns the next document's bytes for the player to load. The stream keeps that document's
 * [RcWireIndex] for the next call, so replay reuses every unchanged operation's span rather than
 * scanning the document again.
 *
 * A failed replay returns null, leaves the stream without a document (only a whole one can follow)
 * and puts the reason in [rcEditsLastError]: the page asks the server to start again.
 */
private val streams = HashMap<String, RcWireIndex>()

private var lastError: String? = null

/**
 * Applies [edits] to [stream]'s document and returns the next one, or null with [rcEditsLastError]
 * set.
 */
@JsExport
public fun rcEditsApply(stream: String, edits: Uint8Array): Uint8Array? {
  lastError = null
  val bytes = edits.toByteArray()
  return try {
    require(bytes.isNotEmpty()) { "Empty edit list" }
    val next =
      if (RcEdits.isWhole(bytes)) {
        RcWireIndex.of(bytes.copyOfRange(1, bytes.size))
      } else {
        val previous =
          streams[stream] ?: error("Stream '$stream' has no document to apply edits to")
        previous.applyEdits(bytes)
      }
    streams[stream] = next
    next.bytes.toUint8Array()
  } catch (e: Exception) {
    streams.remove(stream)
    lastError = e.message ?: e.toString()
    null
  }
}

/** Forgets [stream]'s document. */
@JsExport
public fun rcEditsClose(stream: String) {
  streams.remove(stream)
}

/** Why the last [rcEditsApply] returned null; null after one that succeeded. */
@JsExport public fun rcEditsLastError(): String? = lastError
