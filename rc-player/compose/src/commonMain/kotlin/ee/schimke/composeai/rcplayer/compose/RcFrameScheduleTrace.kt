package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.trace.RcFrameReason
import ee.schimke.composeai.rcplayer.trace.RcFrameStats
import ee.schimke.composeai.rcplayer.trace.RcTrace
import ee.schimke.composeai.rcplayer.trace.RcTraceCategory

/**
 * What the player's frame scheduling tells a trace: why it woke, why it drew, and what it plans
 * next. See `docs/design/RC_IDLE_BENCHMARKS.md` §2.
 *
 * - [wake] is called as a scheduling loop **resumes** (a `delay` returned, a frame callback ran, a
 *   host value arrived), before the loop decides whether to ask for a frame, so a wake that draws
 *   nothing is still on the timeline as an `rc:wake/<reason>` instant.
 * - [cause] records why the next frame will happen without claiming a wake: a loop that bumps an
 *   invalidation after its own frame causes a second frame, but did not wake the CPU again.
 * - [frame] marks each document frame (`RcPlayerState.beginFrame`) with the pending reason, then
 *   clears it to [RcFrameReason.EXTERNAL]: a frame no loop asked for says so.
 *
 * Every method returns at once unless [RcTrace.isEnabled] says something listens to
 * [RcTraceCategory.FRAME]. With nothing listening the player pays one call per wake or frame, and
 * an R8 rule folding that call (`rc-player/trace/rc-player-no-trace.pro`) removes even that. The
 * reason is a `const` string and the instant names are precomputed, so nothing allocates either
 * way.
 */
internal class RcFrameScheduleTrace {
  private var pendingReason: String = RcFrameReason.FIRST
  private var frameId: Long = 0L
  private var lastClockReads: Long = -1L
  private var lastNextWake: Long = Long.MIN_VALUE
  // Each scheduling loop's outstanding deadline, [Long.MAX_VALUE] when it has none: the trace
  // publishes the earliest, since that is when the player next wakes.
  private val deadlines = LongArray(WAKE_SOURCES) { Long.MAX_VALUE }
  private var namedValueObserved = false
  private var stats: RcFrameStats? = null

  fun wake(reason: String) {
    if (!RcTrace.isEnabled(RcTraceCategory.FRAME)) return
    pendingReason = reason
    RcTrace.instant(RcTraceCategory.FRAME, RcFrameReason.wakeName(reason))
  }

  fun cause(reason: String) {
    if (!RcTrace.isEnabled(RcTraceCategory.FRAME)) return
    pendingReason = reason
  }

  /**
   * A host value change was first seen: the event a settle time is measured from. A player that
   * lays its tree out under the lookahead pass before applying the change sees it frames before
   * [namedValueApplied], and those frames belong to the settle.
   */
  fun namedValueObserved() {
    if (!RcTrace.isEnabled(RcTraceCategory.FRAME)) return
    if (namedValueObserved) return
    namedValueObserved = true
    RcTrace.instant(RcTraceCategory.FRAME, NAMED_VALUE_EVENT)
  }

  /**
   * A host value change was applied: a wake, after the event unless [namedValueObserved] gave it.
   */
  fun namedValueApplied() {
    if (!RcTrace.isEnabled(RcTraceCategory.FRAME)) return
    if (!namedValueObserved) RcTrace.instant(RcTraceCategory.FRAME, NAMED_VALUE_EVENT)
    namedValueObserved = false
    wake(RcFrameReason.NAMED_VALUE)
  }

  /**
   * A change [namedValueObserved] saw was never applied (the host put the old values back while the
   * lookahead pass settled): the next change is a new event of its own.
   */
  fun namedValueAbandoned() {
    namedValueObserved = false
  }

  fun frame(epochMillis: Long) {
    if (!RcTrace.isEnabled(RcTraceCategory.FRAME)) {
      RcFrameStats.current = null
      return
    }
    // This player's frame starts: what it does next in this composition or draw counts as its own.
    RcFrameStats.current = workStats()
    frameId += 1
    RcTrace.frame(pendingReason, epochMillis, frameId)
    pendingReason = RcFrameReason.EXTERNAL
  }

  /**
   * The player's own work counts ([RcFrameStats]), made the first time something listens; `null`
   * while nothing does.
   */
  fun workStats(): RcFrameStats? {
    if (!RcTrace.isEnabled(RcTraceCategory.FRAME)) return null
    return stats ?: RcFrameStats().also { stats = it }
  }

  /** The player's root has drawn: its counts for the frame are emitted, and start again. */
  fun endFrame() {
    stats?.endFrame()
  }

  /** The player's clock-read classification: 0 none, 1 every second, 2 continuous. */
  fun clockReads(value: Int) {
    if (!RcTrace.isEnabled(RcTraceCategory.FRAME)) return
    if (value.toLong() == lastClockReads) return
    lastClockReads = value.toLong()
    RcTrace.counter(RcTraceCategory.FRAME, CLOCK_READS, value.toLong())
  }

  /**
   * When [source] (one of [CLOCK_TICK], [WAKE_INTERVAL]) next means to wake; [Long.MAX_VALUE] once
   * it has no deadline. The counter carries the earliest across sources: two loops can be waiting
   * at once, and the player wakes for whichever comes first.
   */
  fun nextWake(source: Int, epochMillis: Long) {
    if (!RcTrace.isEnabled(RcTraceCategory.FRAME)) return
    deadlines[source] = epochMillis
    val earliest = deadlines.min()
    if (earliest == lastNextWake) return
    lastNextWake = earliest
    RcTrace.counter(RcTraceCategory.FRAME, NEXT_WAKE, earliest)
  }

  companion object {
    const val NAMED_VALUE_EVENT: String = "rc:event/namedValue"
    const val CLOCK_READS: String = "rc:clockReads"
    const val NEXT_WAKE: String = "rc:nextWakeEpochMillis"

    /** [nextWake]'s sources: the second or minute tick and a document's `WakeIn`. */
    const val CLOCK_TICK: Int = 0
    const val WAKE_INTERVAL: Int = 1
    private const val WAKE_SOURCES = 2
  }
}
