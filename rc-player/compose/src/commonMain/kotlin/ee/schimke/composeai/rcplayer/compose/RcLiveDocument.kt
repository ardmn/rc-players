package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.SnapshotStateMap
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import ee.schimke.composeai.rcplayer.editstream.RcEdits
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.editstream.applyEdits
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent

/**
 * A document that changes: the first version's bytes, then edit lists (`rc-player-edit-stream`'s
 * encoding, which `rc-player-edit`'s `RcEditEncoder` writes) that each turn the current version
 * into the next. Hand it to [RcComposePlayer] and call [applyEdits] as edits arrive.
 *
 * An update costs what changed, not the document. The edits are replayed onto the bytes already
 * held ([RcWireIndex.applyEdits]): only the operations they insert or patch are decoded, and every
 * other operation is the same decoded instance as before. The next [RcPreparedDocument] takes over
 * the previous one's decoded inline images and fonts wherever the bytes are unchanged, and the
 * player keeps its loaded URL images by URL rather than by id, so an image whose id a renumbering
 * moved is neither fetched again nor swapped for another for a frame. See
 * docs/design/RC_EDIT_STREAM.md.
 *
 * [applyEdits] and [replace] may be called from any thread; the player picks up the new version in
 * its next composition.
 */
@Stable
@ExperimentalRcPlayerApi
public class RcLiveDocument(bytes: ByteArray) {
  private var index: RcWireIndex = RcWireIndex.of(bytes)

  /** The current version, prepared. */
  public var prepared: RcPreparedDocument by
    mutableStateOf(RcPreparedDocument(index.document(), previous = null))
    private set

  /** The current version's bytes, exactly as the sender wrote them. */
  public val bytes: ByteArray
    get() = index.bytes

  /** The current version's content hash, as edit lists name the document they make. */
  public val contentHash: Int
    get() = index.contentHash

  /**
   * Turns the current version into the next by [edits]. Throws, leaving the current version as it
   * was, when the edits are not for it (a sender and receiver out of step): send a whole document
   * then.
   */
  public fun applyEdits(edits: ByteArray) {
    val next = index.applyEdits(edits)
    update(next)
  }

  /** Replaces the current version by [bytes], still reusing whatever images and fonts it can. */
  public fun replace(bytes: ByteArray) {
    update(RcWireIndex.of(bytes))
  }

  private fun update(next: RcWireIndex) {
    val document = next.document()
    prepared = RcPreparedDocument(document, previous = prepared)
    index = next
  }

  public companion object {
    /** A live document starting from an edit list that is a whole document ([RcEdits.whole]). */
    public fun fromEdits(edits: ByteArray): RcLiveDocument {
      require(RcEdits.isWhole(edits)) { "The first edits of a stream must be a whole document" }
      return RcLiveDocument(edits.copyOfRange(1, edits.size))
    }
  }
}

/**
 * Plays a [document] that changes by edits: each version is played as [RcComposePlayer] plays a
 * prepared document, with what the versions share carried from one to the next (see
 * [RcLiveDocument]).
 */
@Composable
@ExperimentalRcPlayerApi
public fun RcComposePlayer(
  document: RcLiveDocument,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  namedValues: SnapshotStateMap<String, RcNamedValue> = rememberRcNamedValues(),
  onEvent: (RcPlayerEvent) -> Unit = {},
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  systemColors: (name: String) -> Color? = rememberRcPlatformSystemColors(),
  customComponents: RcCustomComponentRegistry = RcCustomComponentRegistry.Empty,
) {
  RcComposePlayer(
    document.prepared,
    modifier,
    theme,
    namedValues,
    onEvent,
    typefaces,
    systemColors,
    customComponents,
  )
}
