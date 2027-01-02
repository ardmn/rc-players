package ee.schimke.composeai.rcplayer.editstream

import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Ack
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Changeset
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Document
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Downstream
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.End
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Hello
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Resync
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Start
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Upstream
import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits

/**
 * A player's end of a stream (docs/design/RC_STREAM.md): it holds one version, applies what the
 * creator sends when it can, and otherwise says what it holds so the creator can send what fits.
 *
 * [receive] returns the new version, if the message made one, and what to send back. The player
 * shows the version, then sends [ack] for it. A player that lost its version (evicted, restarted)
 * calls [forget] and sends what it returns.
 *
 * Not thread-safe: one receiver per stream, driven by one consumer.
 */
public class RcStreamReceiver
private constructor(
  /** What this player can apply: [RcStreamMessage.FEATURE_REMAP], or 0. */
  public val features: Int,
  private val limits: RcWireLimits,
  /**
   * Whether each version is decoded before it is taken, so one that does not decode is answered
   * with a resync rather than failing where the player shows it. A receiver whose player decodes
   * elsewhere (a page's TypeScript player) passes false and keeps only the bytes.
   */
  private val decode: Boolean,
  private val extensions: RcWireExtensions,
) {
  public constructor(
    features: Int = RcStreamMessage.FEATURE_REMAP,
    limits: RcWireLimits = RcWireLimits(),
    decode: Boolean = true,
  ) : this(features, limits, decode, RcWireExtensions.None)

  /** For binaries that call the constructor with no arguments, as it was published. */
  @Deprecated("Use the constructor with defaults", level = DeprecationLevel.HIDDEN)
  public constructor() : this(RcStreamMessage.FEATURE_REMAP)

  /**
   * A receiver of documents that may use the operations of [extensions]. The creator's end needs
   * the same ones; see [RcWireIndex.of].
   */
  @ExperimentalRcWireExtension
  public constructor(
    extensions: RcWireExtensions,
    features: Int = RcStreamMessage.FEATURE_REMAP,
    limits: RcWireLimits = RcWireLimits(),
    decode: Boolean = true,
  ) : this(features, limits, decode, extensions)

  /** What one message did. */
  public class Update
  internal constructor(
    /** The version the message made, or null when it made none. */
    public val version: RcWireIndex?,
    /** The message's sequence number, for [ack]; 0 when it made no version. */
    public val seq: Long,
    /** What to send the creator now. */
    public val upstream: List<Upstream>,
    /**
     * True when the creator ended the stream for good ([RcStreamMessage.End]): nothing more of it
     * arrives, and it cannot be resumed.
     */
    public val ended: Boolean = false,
    /**
     * How [version] continues the version before it in the same stream: the changeset's id moves,
     * or [RcIdRemap.Identity] for a whole document resent. Null when it continues nothing (the
     * stream's first version), so a player starts its runtime state afresh rather than carrying it.
     */
    public val remap: RcIdRemap? = null,
    /**
     * For a version a changeset made: the keys of the groups it changed ([RcSlotTable.apply]),
     * innermost first. Every other group is as it was. Null for a whole document, which says
     * nothing about what changed.
     */
    public val changes: RcChangesetResult? = null,
    /** When [ended], why ([RcStreamMessage.END_DONE] …); -1 otherwise. */
    public val endReason: Int = -1,
  )

  /** The version this player holds, or null. */
  public var current: RcWireIndex? = null
    private set

  /** The stream [current] came from, or 0. */
  public var stream: Long = 0L
    private set

  private var oneWay = false

  /** [current] as a slot table, kept while changesets arrive; null until one does. */
  private var table: RcSlotTable? = null
  private var lastSeq = 0L
  /** The `held` of the last [Resync] sent: further misses send no more until something lands. */
  private var resyncSentFor: Long? = null
  private var requestedWhole = false
  /**
   * The version last refused whole while a [Resync] was outstanding, or 0. Asking again would only
   * bring it again; once the creator moves on from it, there is something new to ask for.
   */
  private var refusedAgain = 0L

  /** Applies [message]. Never throws for a bad message: it is answered with a [Resync]. */
  public fun receive(message: Downstream): Update =
    when (message) {
      is Start -> start(message)
      is Document -> document(message)
      is Changeset -> changeset(message)
      is End -> end(message)
      // For the extension's own half, which the player hands it to.
      is RcStreamMessage.ToExtension -> Update(null, 0, emptyList())
    }

  /** The reason the stream [current] came from was ended with, or null while it may continue. */
  public var endReason: Int? = null
    private set

  /** The [Ack] for [update]'s version, to send once it is on screen; null if it made none. */
  public fun ack(update: Update): Ack? =
    update.version?.let { if (oneWay) null else Ack(update.seq, it.contentHash64) }

  /**
   * Holds [document], a version of [stream] this player got another way: a chat's page of messages
   * gives the newest version of a reply still being written, and the stream then continues from it
   * with a changeset. Throws [IllegalArgumentException] for bytes that are not a document.
   */
  public fun hold(stream: Long, document: ByteArray) {
    current =
      try {
        RcWireIndex.of(document, extensions, limits)
      } catch (e: IllegalArgumentException) {
        throw e
      } catch (e: RuntimeException) {
        throw IllegalArgumentException("Not an RC document", e)
      }
    this.stream = stream
    heldFromStream = true
    endReason = null
    table = null
    lastSeq = 0
    resyncSentFor = null
  }

  /** Drops the version held, and returns what to tell the creator so it sends a whole one. */
  public fun forget(): List<Upstream> {
    current = null
    table = null
    return resync(RcStreamMessage.RESYNC_LOST_STATE)
  }

  private fun end(message: End): Update {
    if (endReason == null) {
      endReason = message.reason
      // Kept to show, but no longer a version of a live stream: nothing names it again.
      heldFromStream = false
      table = null
    }
    return Update(null, 0, emptyList(), ended = true, endReason = message.reason)
  }

  private fun start(message: Start): Update {
    if (message.stream != stream || endReason != null) {
      // Another stream: what this player holds is not a version of it. Keep showing it until the
      // new stream's first document arrives, but name nothing.
      stream = message.stream
      heldFromStream = false
      endReason = null
    }
    // Each connection's sender numbers its messages from 1.
    lastSeq = 0
    oneWay = message.oneWay
    resyncSentFor = null
    val held = if (heldFromStream) current?.contentHash64 ?: 0L else 0L
    return Update(null, 0, if (oneWay) emptyList() else listOf(Hello(stream, held, features)))
  }

  /** Whether [current] is a version of [stream] rather than of an earlier one. */
  private var heldFromStream = false

  private fun document(message: Document): Update {
    if (message.seq <= lastSeq || endReason != null) return Update(null, 0, emptyList())
    val next =
      try {
        RcWireIndex.of(message.bytes, extensions, limits).also { if (decode) it.document() }
      } catch (e: RuntimeException) {
        return refuse(message)
      }
    if (next.contentHash64 != message.to) return refuse(message)
    return landed(next, message.seq, if (continues()) RcIdRemap.Identity else null)
  }

  private fun refuse(message: Document): Update {
    val asked = resync(RcStreamMessage.RESYNC_DOCUMENT_REJECTED)
    if (asked.isEmpty()) refusedAgain = message.to
    return Update(null, 0, asked)
  }

  /** Whether the version held is one of this stream's, so the next one continues it. */
  private fun continues(): Boolean = heldFromStream && current != null

  /** [message]'s changeset, applied to the table the version it starts from is held as. */
  private fun changeset(message: Changeset): Update {
    if (message.seq <= lastSeq || endReason != null) return Update(null, 0, emptyList())
    val base = current?.takeIf { heldFromStream && it.contentHash64 == message.from }
    if (base == null) {
      lastSeq = message.seq
      if (message.from == refusedAgain) resyncSentFor = null
      return Update(null, 0, resync(RcStreamMessage.RESYNC_UNKNOWN_FROM))
    }
    val held = table ?: RcSlotTable.of(base)
    val applied =
      try {
        val changes = held.apply(message.changeset)
        // Decoded here, where a failure is answered, rather than where the player shows it. Only
        // what the changeset wrote is decoded: every other operation is [base]'s instance.
        val next = held.index().also { if (decode) it.document() }
        if (next.contentHash64 == message.to) next to changes else null
      } catch (e: RuntimeException) {
        // A malformed changeset throws whatever the reader hit first; any of it means "not `to`".
        null
      }
    if (applied == null) {
      // Part applied, perhaps: the table is no longer [base].
      table = null
      lastSeq = message.seq
      return Update(null, 0, resync(RcStreamMessage.RESYNC_REPLAY_FAILED))
    }
    val update = landed(applied.first, message.seq, RcChangeset.remapOf(message.changeset))
    table = held
    return Update(
      update.version,
      update.seq,
      update.upstream,
      remap = update.remap,
      changes = applied.second,
    )
  }

  private fun landed(next: RcWireIndex, seq: Long, remap: RcIdRemap?): Update {
    table = null
    current = next
    heldFromStream = true
    lastSeq = seq
    resyncSentFor = null
    return Update(next, seq, emptyList(), remap = remap)
  }

  private fun resync(reason: Int): List<Upstream> {
    if (oneWay) return emptyList()
    val held = current?.takeIf { heldFromStream }?.contentHash64 ?: 0L
    // One resync per miss: the creator answers it once, and the messages it already sent behind
    // the miss would each ask again.
    // A rejected recovery delta needs a stronger request even when we still hold the same
    // version. Suppress subsequent failures until the sender answers with a whole document.
    val whole = reason == RcStreamMessage.RESYNC_REPLAY_FAILED
    if (
      resyncSentFor == held &&
        reason != RcStreamMessage.RESYNC_LOST_STATE &&
        (!whole || requestedWhole)
    )
      return emptyList()
    resyncSentFor = held
    requestedWhole = whole
    refusedAgain = 0
    return listOf(Resync(held, reason))
  }
}
