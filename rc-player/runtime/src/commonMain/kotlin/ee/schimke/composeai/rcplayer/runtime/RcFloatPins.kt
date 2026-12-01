package ee.schimke.composeai.rcplayer.runtime

/**
 * Float ids a host or a document action pinned (AndroidX `RemoteComposeState.mFloatOverride`): the
 * document's own writes skip them until [unpin], so a clicked `rememberMutableRemoteFloat` holds.
 * Confined to the thread that composes and draws, like the rest of [RcPlayerState].
 */
internal class RcFloatPins {
  private val pinnedIds = mutableSetOf<Int>()

  operator fun contains(id: Int): Boolean = id in pinnedIds

  /**
   * Pins [id] for an override of [value] unless it equals [heldValue] (0 for an unset id) or [id]
   * is below 0, as AndroidX `overrideFloat` (RemoteComposeState.java:314-324); returns whether the
   * override is written.
   */
  fun pinIfChanged(id: Int, value: Float, heldValue: Float): Boolean {
    val writes = id >= 0 && value != heldValue
    if (writes) pinnedIds += id
    return writes
  }

  /** Whether a document write lands on [id], as AndroidX `updateFloat` (java:295-297). */
  fun allowsDocumentWrite(id: Int): Boolean = id >= 0 && id !in pinnedIds

  /** AndroidX `clearFloatOverride` (java:492). */
  fun unpin(id: Int) {
    pinnedIds -= id
  }

  /** Puts [id]'s pin back to [pinned], for a write that is rolled back. */
  fun restore(id: Int, pinned: Boolean) {
    if (pinned) pinnedIds += id else pinnedIds -= id
  }
}
