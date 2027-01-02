package ee.schimke.composeai.rcplayer.editstream

import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Ack
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Changeset
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Document
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Downstream
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Hello
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Resync
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Start
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Upstream
import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import kotlin.random.Random

/** How a creator's end of a stream behaves; see docs/design/RC_STREAM.md. */
public data class RcStreamOptions(
  /**
   * How many versions before the newest a creator keeps, so a player holding one of them, even one
   * that was away while many were made, gets one changeset from it to the newest.
   */
  val ringSize: Int = 64,
  /**
   * The most bytes the kept versions may take. All but the newest are kept as the changesets
   * between them, so many small edits fit where a few whole documents would not. A player holding a
   * version that no longer fits gets a whole document. 0 keeps the newest version only.
   */
  val historyBytes: Int = 1 shl 20,
  /** Unacknowledged messages a player may have before the creator waits and coalesces. */
  val maxInFlight: Int = 2,
  /** One-way streams: a whole document at least this often, in versions. */
  val keyframeEvery: Int = 30,
  /** How many derived changesets to keep, by (from, to), for players on the same version. */
  val changesetCacheSize: Int = 16,
  /**
   * The vendors' operations the versions may use. Each player's [RcStreamReceiver] needs the same
   * ones; see [RcWireIndex.of].
   */
  @property:ExperimentalRcWireExtension val extensions: RcWireExtensions = RcWireExtensions.None,
) {
  // As published before [extensions], for binaries built against that.
  @Deprecated("Use the constructor with extensions", level = DeprecationLevel.HIDDEN)
  public constructor(
    ringSize: Int = 64,
    historyBytes: Int = 1 shl 20,
    maxInFlight: Int = 2,
    keyframeEvery: Int = 30,
    changesetCacheSize: Int = 16,
  ) : this(
    ringSize,
    historyBytes,
    maxInFlight,
    keyframeEvery,
    changesetCacheSize,
    RcWireExtensions.None,
  )

  @Deprecated("Use the copy with extensions", level = DeprecationLevel.HIDDEN)
  public fun copy(
    ringSize: Int = this.ringSize,
    historyBytes: Int = this.historyBytes,
    maxInFlight: Int = this.maxInFlight,
    keyframeEvery: Int = this.keyframeEvery,
    changesetCacheSize: Int = this.changesetCacheSize,
  ): RcStreamOptions =
    RcStreamOptions(
      ringSize,
      historyBytes,
      maxInFlight,
      keyframeEvery,
      changesetCacheSize,
      extensions,
    )
}

/**
 * The creator's end of a stream, shared by every player of it: the newest version, the versions
 * before it (by [RcWireIndex.contentHash64]) and the changesets already derived between them.
 * [publish] each version as it is made, and [connect] one [RcStreamSender] per player.
 *
 * Versions are kept with no player connected, so a player that comes back after a gap gets one
 * changeset from the version it holds to the newest, however many were made in between: the
 * changeset between two versions is derived from the two, never by chaining the ones between. What
 * is kept is bounded by [RcStreamOptions.ringSize] and [RcStreamOptions.historyBytes], not by time;
 * [forgetHistory] drops it, for a document nobody has followed for long.
 *
 * [close] ends the stream for good: every player is told, with [RcStreamMessage.End], and none can
 * resume it.
 *
 * Not thread-safe: a creator drives its source and senders from one thread or under one lock.
 */
public class RcStreamSource(
  public val options: RcStreamOptions = RcStreamOptions(),
  /** This stream's id; random, so a restarted creator is a new stream. */
  public val stream: Long = Random.nextLong().let { if (it == 0L) 1L else it },
) {
  /** The oldest version kept, whole; every later one is a [Step] from the one before. */
  private var base: RcWireIndex? = null
  private val steps = ArrayDeque<Step>()
  private var stepBytes = 0L
  /** Versions made whole again from [base] and [steps], most recently used last. */
  private val materialized = LinkedHashMap<Long, RcWireIndex>()
  private val cache = LinkedHashMap<ChangesetKey, ByteArray?>()
  private val senders = ArrayList<RcStreamSender>()

  /** The newest version, or null before the first [publish]. */
  public var latest: RcWireIndex? = null
    private set

  /** The [RcStreamMessage.End] reason the stream was closed with, or null while it is open. */
  public var closed: Int? = null
    private set

  /**
   * Where else a version a player holds may be kept, by hash, when this source does not keep it: a
   * creator that renders one stream as several sources (one per display) looks in the others, so a
   * player that reconnects holding another display's version still gets a changeset.
   */
  public var elsewhere: ((hash: Long) -> RcWireIndex?)? = null

  /** How many versions are kept, the newest included. */
  public val keptVersions: Int
    get() = if (base == null) 0 else steps.size + 1

  /** The bytes the kept versions take: the oldest whole, the rest as changesets. */
  public val keptBytes: Long
    get() = (base?.bytes?.size ?: 0) + stepBytes

  /**
   * Makes [document] the newest version and returns, per connected sender, what to send it now
   * (nothing for a sender that is waiting on acks; it catches up from its next ack).
   */
  public fun publish(document: ByteArray): Map<RcStreamSender, List<Downstream>> =
    publish(RcWireIndex.of(document, options.extensions))

  /** [publish], for a version already indexed. */
  public fun publish(document: RcWireIndex): Map<RcStreamSender, List<Downstream>> =
    publish(document, captured = null)

  /**
   * [publish], with what the creator saw change since the version it published before
   * ([RcCapturedChanges]): a changeset from that version uses it.
   */
  public fun publish(
    document: ByteArray,
    captured: RcCapturedChanges?,
  ): Map<RcStreamSender, List<Downstream>> =
    publish(RcWireIndex.of(document, options.extensions), captured)

  /** [publish], for a version already indexed, with what the creator saw change. */
  public fun publish(
    document: RcWireIndex,
    captured: RcCapturedChanges?,
  ): Map<RcStreamSender, List<Downstream>> =
    if (update(document, captured)) senders.associateWith { it.pending() } else emptyMap()

  /**
   * Makes [document] the newest version, as [publish] does, without asking the senders what to
   * send: each says so from [RcStreamSender.pending] when its player is ready for more, so a player
   * that reads slowly gets one changeset to the newest rather than one per version. Returns false
   * when [document] is the newest version already.
   */
  public fun update(document: RcWireIndex, captured: RcCapturedChanges? = null): Boolean {
    check(closed == null) { "The stream is closed" }
    val previous = latest
    if (previous?.bytes?.contentEquals(document.bytes) == true) return false
    latest = document
    remember(document)
    if (previous == null || options.historyBytes <= 0) {
      restart(document)
      return true
    }
    // The step from the version before, which is also what a player on it is sent next.
    val step = changeset(previous, document, remap = true, captured = captured, cap = false)!!
    steps.addLast(Step(document.contentHash64, step, captured))
    stepBytes += step.size
    trim()
    return true
  }

  /**
   * What a restarted creator needs to continue this stream ([restore]): its id and the versions
   * kept, the oldest whole and the rest as the changesets between them. Save it as the creator
   * stops (or as it goes); a creator restored from it is the same stream, so each player that comes
   * back gets a changeset from the version it holds, as after any gap.
   */
  public fun save(): ByteArray {
    check(closed == null) { "A closed stream cannot be continued" }
    val out = RcStreamWriter()
    SAVED_MAGIC.forEach { out.u8(it.code) }
    out.varint(SAVED_VERSION.toLong())
    out.u64(stream)
    val base = base
    out.varint(if (base == null) 0 else 1)
    if (base != null) {
      out.bytes(base.bytes)
      out.varint(steps.size.toLong())
      for (step in steps) {
        out.u64(step.hash)
        out.bytes(step.changeset)
      }
    }
    return out.toByteArray()
  }

  /** Keeps the newest version only: a player holding any other gets a whole document. */
  public fun forgetHistory() {
    latest?.let(::restart)
  }

  /**
   * Ends the stream for good with [reason] ([RcStreamMessage.END_DONE] …): returns, per connected
   * sender, what to send it, after which it sends nothing. Nothing can resume the stream.
   *
   * [RcStreamMessage.END_DONE] finishes it: the newest version is final, and every player is sent
   * it, if it does not hold it, before [RcStreamMessage.End]; a sender connected later sends
   * `Start`, the final version and `End` (or, started with a [Hello], a changeset from what it
   * holds). The kept versions stay, for those changesets, until the source is dropped or
   * [forgetHistory]. Any other reason ends it where each player is, and drops what was kept.
   */
  public fun close(
    reason: Int = RcStreamMessage.END_DONE,
  ): Map<RcStreamSender, List<Downstream>> {
    end(reason)
    return senders.associateWith { it.pending() }
  }

  /**
   * Ends the stream, as [close] does, without asking the senders what to send: each says so from
   * [RcStreamSender.pending]. A later call keeps the first [reason].
   */
  public fun end(reason: Int = RcStreamMessage.END_DONE) {
    if (closed != null) return
    closed = reason
    if (reason == RcStreamMessage.END_DONE) return
    base = null
    steps.clear()
    stepBytes = 0
    materialized.clear()
    cache.clear()
  }

  /**
   * A sender for one more player. Start it with [RcStreamSender.start]. A one-way player sends no
   * [Hello], so [oneWayFeatures] says what it can apply instead.
   */
  public fun connect(
    oneWay: Boolean = false,
    oneWayFeatures: Int = RcStreamMessage.FEATURE_REMAP,
  ): RcStreamSender = RcStreamSender(this, oneWay, oneWayFeatures).also { senders += it }

  /**
   * Moves the player [from] follows to this source, which must be of the same [stream]: a creator
   * that renders one stream as several documents (one per display) moves a player whose display
   * changed. The returned sender continues [from]'s numbering, and its next message is a changeset
   * from the version the player holds, whichever source made it, to this source's newest. [from] is
   * closed.
   */
  public fun adopt(from: RcStreamSender): RcStreamSender {
    require(from.streamId == stream) { "A sender of another stream" }
    from.close()
    return RcStreamSender(this, from.oneWay, 0).also {
      it.continueFrom(from)
      senders += it
    }
  }

  /** The version [hash], kept here or [elsewhere]. */
  internal fun held(hash: Long): RcWireIndex? =
    version(hash) ?: if (hash == 0L) null else elsewhere?.invoke(hash)

  internal fun disconnect(sender: RcStreamSender) {
    senders -= sender
  }

  /** The version [hash], if it is still kept. */
  public fun version(hash: Long): RcWireIndex? {
    if (hash == 0L || base == null) return null
    latest
      ?.takeIf { it.contentHash64 == hash }
      ?.let {
        return it
      }
    materialized.remove(hash)?.let {
      return it.also(::remember)
    }
    val at = indexOf(hash)
    if (at < -1) return null
    if (at == -1) return base
    val table = RcSlotTable.of(base!!)
    for (i in 0..at) table.apply(steps[i].changeset)
    return table.index().also(::remember)
  }

  /**
   * The changeset that makes [to] from [from], derived once per pair while the pair is cached; null
   * when it would be larger than [to] itself, which is then sent whole.
   */
  internal fun changeset(from: RcWireIndex, to: RcWireIndex, remap: Boolean): ByteArray? =
    changeset(from, to, remap, captured(from.contentHash64, to.contentHash64), cap = true)

  private fun changeset(
    from: RcWireIndex,
    to: RcWireIndex,
    remap: Boolean,
    captured: RcCapturedChanges?,
    cap: Boolean,
  ): ByteArray? {
    val key = ChangesetKey(from.contentHash64, to.contentHash64, remap)
    val changeset =
      if (key in cache) {
        cache.remove(key)
      } else {
        // Checked before it is used: what a component writes can depend on what another wrote
        // before it (a paint carried over), so the creator can be wrong, and a one-way player
        // cannot resync.
        RcChangeset.deriveChecked(from, to, remap, captured)
      }
    cache[key] = changeset
    while (cache.size > options.changesetCacheSize) cache.remove(cache.keys.first())
    return if (cap) changeset?.takeIf { it.size <= to.bytes.size } else changeset
  }

  /**
   * What the creator saw change from the version [from] to the version [to], over every version
   * between them; null unless it said so for each.
   */
  private fun captured(from: Long, to: Long): RcCapturedChanges? {
    val end = indexOf(to)
    if (end < 0) return null
    // The newest [from] before [to]: the changes between them are each step after it.
    val start = indexOf(from, before = end) + 1
    if (start < 0) return null
    var merged: RcCapturedChanges? = null
    for (i in start..end) {
      val seen = steps[i].captured ?: return null
      merged = merged?.then(seen) ?: seen
    }
    return merged
  }

  /**
   * Where the version [hash] is: the index of its newest [Step] before [before], -1 for [base], or
   * -2 when it is not kept.
   */
  private fun indexOf(hash: Long, before: Int = steps.size): Int {
    for (i in before - 1 downTo 0) if (steps[i].hash == hash) return i
    return if (base?.contentHash64 == hash) -1 else -2
  }

  private fun restart(document: RcWireIndex) {
    base = document
    steps.clear()
    stepBytes = 0
    materialized.keys.retainAll { it == document.contentHash64 }
  }

  /** Drops the oldest versions while more are kept than [options] allow. */
  private fun trim() {
    val budget = options.historyBytes.toLong()
    while (steps.isNotEmpty() && (steps.size > options.ringSize || keptBytes > budget)) {
      val oldest = steps.removeFirst()
      stepBytes -= oldest.changeset.size
      val dropped = base!!.contentHash64
      base =
        materialized[oldest.hash]
          ?: RcSlotTable.of(base!!).also { it.apply(oldest.changeset) }.index()
      if (indexOf(dropped) < -1) materialized.remove(dropped)
    }
  }

  private fun remember(version: RcWireIndex) {
    materialized.remove(version.contentHash64)
    materialized[version.contentHash64] = version
    while (materialized.size > MATERIALIZED) materialized.remove(materialized.keys.first())
  }

  /** A version kept as the changeset from the one before, and what the creator saw change. */
  private class Step(val hash: Long, val changeset: ByteArray, val captured: RcCapturedChanges?)

  private data class ChangesetKey(val from: Long, val to: Long, val remap: Boolean)

  public companion object {
    private const val MATERIALIZED = 4
    private const val SAVED_MAGIC = "RCSS"
    private const val SAVED_VERSION = 1

    /**
     * The stream [saved] ([save]) continued: the same [stream] id, and every version it kept that
     * [options] allow, the newest last. Each version is checked to be the one it was saved as;
     * throws [IllegalArgumentException] for bytes that are not a saved stream, or not whole.
     */
    public fun restore(
      saved: ByteArray,
      options: RcStreamOptions = RcStreamOptions(),
      limits: RcWireLimits = RcWireLimits(),
    ): RcStreamSource =
      try {
        restoreUnchecked(saved, options, limits)
      } catch (e: IllegalArgumentException) {
        throw e
      } catch (e: RuntimeException) {
        // A changeset that does not apply throws whatever the reader hit first.
        throw IllegalArgumentException("Not a whole saved RC stream", e)
      }

    private fun restoreUnchecked(
      saved: ByteArray,
      options: RcStreamOptions,
      limits: RcWireLimits,
    ): RcStreamSource {
      val r = RcStreamReader(saved)
      require(SAVED_MAGIC.all { r.u8() == it.code }) { "Not a saved RC stream" }
      val version = r.varint()
      require(version == SAVED_VERSION.toLong()) { "Saved RC stream version $version" }
      val source = RcStreamSource(options, stream = r.u64())
      if (r.varint() == 0L) return source
      val base = RcWireIndex.of(r.bytes(), options.extensions, limits)
      source.restart(base)
      source.latest = base
      val table = RcSlotTable.of(base)
      repeat(r.count(9)) {
        val hash = r.u64()
        val changeset = r.bytes()
        table.apply(changeset)
        val version = table.index()
        require(version.contentHash64 == hash) { "A saved version is not the one it names" }
        source.steps.addLast(Step(hash, changeset, captured = null))
        source.stepBytes += changeset.size
        source.latest = version
      }
      source.latest?.let(source::remember)
      source.trim()
      return source
    }
  }
}

/**
 * The creator's end of a stream for one player: what to send it, given what it said. Every method
 * returns the messages to send now, in order. [onUpstream] takes [Hello], [Ack] and [Resync];
 * `Display` and `Event` are for the creator itself and change nothing here.
 */
public class RcStreamSender
internal constructor(
  private val source: RcStreamSource,
  /** No upstream will be read: keyframes instead of resyncs, and no waiting on acks. */
  public val oneWay: Boolean,
  oneWayFeatures: Int,
) {
  private var started = false
  private var greeted = false
  private var features = if (oneWay) oneWayFeatures else 0
  private var seq = 0L
  private var ackedSeq = 0L
  /**
   * The version the player holds, as far as this end knows: what the next changeset starts from.
   */
  private var sent: RcWireIndex? = null
  // A greeting, resync or matching acknowledgement confirms the base for a terminal delta.
  private var confirmed = false
  internal val streamId: Long
    get() = source.stream

  /** Takes over [previous]'s player: what it holds, its numbering and what it can apply. */
  internal fun continueFrom(previous: RcStreamSender) {
    started = previous.started
    greeted = previous.greeted
    features = previous.features
    seq = previous.seq
    ackedSeq = previous.ackedSeq
    sent = previous.sent
    confirmed = previous.confirmed
    ended = previous.ended
    sinceKeyframe = previous.sinceKeyframe
    changesetBytesSinceKeyframe = previous.changesetBytesSinceKeyframe
  }

  /** Whether this sender has sent [RcStreamMessage.End]: it sends nothing after it. */
  private var ended = false
  private var sinceKeyframe = 0
  private var changesetBytesSinceKeyframe = 0L

  /**
   * The messages that open the stream: [Start], and for a one-way stream the newest version.
   *
   * [hello] is the player's, when it said it before the stream started: a long-poll names the
   * version it holds in its request, and gets a changeset from it at once.
   */
  public fun start(hello: Hello? = null): List<Downstream> {
    started = true
    val start = Start(source.stream, oneWay)
    if (hello != null && !oneWay) return listOf(start) + onUpstream(hello)
    if (source.closed != null) return listOf(start) + pending()
    return if (oneWay) listOf(start) + sendLatest() else listOf(start)
  }

  /** What to send after [message] from the player. */
  public fun onUpstream(message: Upstream): List<Downstream> {
    if (!started || oneWay || ended) return emptyList()
    when (message) {
      is Hello -> {
        greeted = true
        features = message.features
        sent = if (message.stream == source.stream) source.held(message.held) else null
        confirmed = sent != null
        ackedSeq = seq
      }
      is Ack -> {
        if (message.seq <= seq) {
          ackedSeq = maxOf(ackedSeq, message.seq)
          if (message.seq == seq) {
            // A Resync or Hello that crossed the last message named what the player held before it.
            if (message.version != sent?.contentHash64) sent = source.held(message.version)
            confirmed = sent != null
          }
        }
      }
      is Resync -> {
        if (!greeted) return emptyList()
        // A failed replay may mean the version itself is bad on that player: send it whole.
        sent =
          if (message.reason == RcStreamMessage.RESYNC_REPLAY_FAILED) null
          else source.held(message.held)
        confirmed = sent != null
        ackedSeq = seq
        if (source.closed != null) return pending()
        // A player that refuses this whole version too says nothing, since asking again would only
        // bring it again. So no acknowledgement is waited for before the next version.
        return sendLatest().also { if (it.singleOrNull() is Document) ackedSeq = seq }
      }
      else -> return emptyList()
    }
    if (source.closed != null) return pending()
    return sendLatest()
  }

  /** Stops sending to this player; the source forgets it. */
  public fun close() {
    source.disconnect(this)
  }

  /**
   * What to send now: a changeset or document to the newest version when the player is ready for
   * one, or [RcStreamMessage.End] once the stream is closed; nothing otherwise. A transport that
   * delivers slowly asks when it can take more, so its player skips the versions it missed.
   */
  public fun pending(): List<Downstream> {
    if (!started || ended) return emptyList()
    source.closed?.let { reason ->
      ended = true
      val final = if (reason == RcStreamMessage.END_DONE) sendFinal() else emptyList()
      return final + RcStreamMessage.End(reason)
    }
    return if (!oneWay && !greeted) emptyList() else sendLatest()
  }

  /** Whether this sender has ended its player's stream: it will send nothing more. */
  public val isEnded: Boolean
    get() = ended

  /** The final version, whatever is in flight, unless the player holds it. */
  private fun sendFinal(): List<Downstream> {
    val final = source.latest ?: return emptyList()
    // End closes the recovery path. A lost in-flight message must not strand the receiver
    // on an older version, so finish with a self-contained keyframe when delivery is unknown.
    val base = sent.takeIf { confirmed }
    if (base?.contentHash64 == final.contentHash64) return emptyList()
    return listOf(message(base, final)).also { sent = final }
  }

  private fun sendLatest(): List<Downstream> {
    val next = source.latest ?: return emptyList()
    if (!oneWay && seq - ackedSeq >= source.options.maxInFlight) return emptyList()
    val base = sent
    if (base != null && base.contentHash64 == next.contentHash64) return emptyList()
    val message = message(base, next)
    sent = next
    confirmed = false
    return listOf(message)
  }

  private fun message(base: RcWireIndex?, next: RcWireIndex): Downstream {
    seq++
    val keyframeDue =
      oneWay &&
        (sinceKeyframe + 1 >= source.options.keyframeEvery ||
          changesetBytesSinceKeyframe >= next.bytes.size)
    if (base != null && !keyframeDue) {
      val remap = features and RcStreamMessage.FEATURE_REMAP != 0
      val changeset = source.changeset(base, next, remap)
      if (changeset != null) {
        sinceKeyframe++
        changesetBytesSinceKeyframe += changeset.size
        return Changeset(seq, base.contentHash64, next.contentHash64, changeset)
      }
    }
    sinceKeyframe = 0
    changesetBytesSinceKeyframe = 0
    return Document(seq, next.contentHash64, next.bytes)
  }
}
