package ee.schimke.composeai.rcplayer.trace

import kotlin.jvm.JvmField

/**
 * The work one player's document frame did, counted while something listens to
 * [RcTraceCategory.FRAME] and emitted as counter samples when the frame ends. See
 * `docs/design/RC_IDLE_BENCHMARKS.md` §2.2.
 *
 * Player instrumentation rather than an API for hosts. Each player owns one, made the first time
 * something listens, and makes it [current] around its own work (with [counting]: its frame's
 * start, its root draw, a host value it applies); the player's modules count into [current], and
 * the player calls [endFrame] once its root has drawn. Players that share a scene, or one embedded
 * in another, so each count their own work: the samples of several players share the counters'
 * names, interleaved in time. A host reads them from a trace or an [RcTraceRecorder].
 *
 * **What it costs.** [current] is `null` unless the gate ([RcTrace.isEnabled]) is on, so with
 * nothing listening each counting site is one static read and a branch that is never taken, and
 * nothing allocates. A loop reads [current] once into a local, not once per step. The R8 rule that
 * folds the gate (`rc-player/trace/rc-player-no-trace.pro`) leaves [current] only ever assigned
 * `null`, so the counting branches go with it.
 */
public class RcFrameStats {
  /** Operations the draw stream walked, containers and loop iterations included. */
  @JvmField public var opsExecuted: Int = 0

  /** Float, integer and colour expressions evaluated. */
  @JvmField public var exprsEvaluated: Int = 0

  /** Drawing operations issued to a canvas: shapes, paths, text, bitmaps. */
  @JvmField public var drawCommands: Int = 0

  /** Text layouts requested. */
  @JvmField public var textMeasures: Int = 0

  /** Of [textMeasures], those that laid the text out afresh rather than reusing a layout. */
  @JvmField public var textMeasureMisses: Int = 0

  /** Bitmaps created while drawing (text ink, decoded images): each is uploaded on first draw. */
  @JvmField public var bitmapUploads: Int = 0

  /** Offscreen render targets allocated rather than reused. */
  @JvmField public var offscreenAllocs: Int = 0

  /** Host values written into the document. */
  @JvmField public var namedValueWrites: Int = 0

  // The text layouts handed out lately, by identity, with when each was last seen: a layout cache
  // hands the same object back, so one seen before was a hit. The least recently seen makes way for
  // a new one, so a layout reused every frame stays, however many others come and go. Sized above
  // Compose's own cache, so its hits are all seen.
  private val recentLayouts = arrayOfNulls<Any>(RECENT_LAYOUTS)
  private val lastSeen = LongArray(RECENT_LAYOUTS)
  private var requests = 0L

  /**
   * Counts one text layout request, whose result's layout is [layout]: the object a layout cache
   * hands back again on a hit.
   */
  public fun textMeasured(layout: Any) {
    textMeasures++
    requests++
    var oldest = 0
    for (index in recentLayouts.indices) {
      if (recentLayouts[index] === layout) {
        lastSeen[index] = requests
        return
      }
      if (lastSeen[index] < lastSeen[oldest]) oldest = index
    }
    textMeasureMisses++
    recentLayouts[oldest] = layout
    lastSeen[oldest] = requests
  }

  /**
   * The frame has drawn: emits one sample of each counter and starts the counts again from zero.
   */
  public fun endFrame() {
    if (RcTrace.isEnabled(RcTraceCategory.FRAME)) emit()
    reset()
  }

  private fun emit() {
    RcTrace.counter(RcTraceCategory.FRAME, OPS_EXECUTED, opsExecuted.toLong())
    RcTrace.counter(RcTraceCategory.FRAME, EXPRS_EVALUATED, exprsEvaluated.toLong())
    RcTrace.counter(RcTraceCategory.FRAME, DRAW_COMMANDS, drawCommands.toLong())
    RcTrace.counter(RcTraceCategory.FRAME, TEXT_MEASURES, textMeasures.toLong())
    RcTrace.counter(RcTraceCategory.FRAME, TEXT_MEASURE_MISSES, textMeasureMisses.toLong())
    RcTrace.counter(RcTraceCategory.FRAME, BITMAP_UPLOADS, bitmapUploads.toLong())
    RcTrace.counter(RcTraceCategory.FRAME, OFFSCREEN_ALLOCS, offscreenAllocs.toLong())
    RcTrace.counter(RcTraceCategory.FRAME, NAMED_VALUE_WRITES, namedValueWrites.toLong())
  }

  private fun reset() {
    opsExecuted = 0
    exprsEvaluated = 0
    drawCommands = 0
    textMeasures = 0
    textMeasureMisses = 0
    bitmapUploads = 0
    offscreenAllocs = 0
    namedValueWrites = 0
  }

  public companion object {
    /**
     * Where this frame's work is counted, or `null` when nothing listens. Read it once per loop:
     * `val stats = RcFrameStats.current` then `if (stats != null) stats.opsExecuted++`.
     */
    @JvmField public var current: RcFrameStats? = null

    /**
     * Runs [block] with [stats] [current], then puts back whatever was current before: the counts
     * of a player drawn inside another player's draw go to the inner one, and the outer one's
     * resume after it. A `null` [stats], as when nothing listens, counts [block] nowhere.
     */
    public inline fun <T> counting(stats: RcFrameStats?, block: () -> T): T {
      val previous = current
      current = stats
      try {
        return block()
      } finally {
        current = previous
      }
    }

    public const val OPS_EXECUTED: String = "rc:opsExecuted"
    public const val EXPRS_EVALUATED: String = "rc:exprsEvaluated"
    public const val DRAW_COMMANDS: String = "rc:drawCommands"
    public const val TEXT_MEASURES: String = "rc:textMeasures"
    public const val TEXT_MEASURE_MISSES: String = "rc:textMeasureMisses"
    public const val BITMAP_UPLOADS: String = "rc:bitmapUploads"
    public const val OFFSCREEN_ALLOCS: String = "rc:offscreenAllocs"
    public const val NAMED_VALUE_WRITES: String = "rc:namedValueWrites"

    private const val RECENT_LAYOUTS = 32
  }
}
