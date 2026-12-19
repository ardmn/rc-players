package ee.schimke.composeai.rcplayer.trace

/**
 * Trace categories the player stack opens spans under.
 *
 * Categories exist so a capture can keep the cheap document-lifecycle spans and drop the per-frame
 * ones (or the other way round) without recompiling: `androidx.tracing`'s `TraceDriver` takes an
 * `isCategoryEnabled` predicate, and [RcTracePlatform.isEnabled] is checked before a span is
 * opened, so a disabled category costs one predicate call.
 *
 * Keep the set small. A new category is warranted when a whole phase is noisy enough that someone
 * profiling a *different* phase would want it gone — not merely because a span is new.
 */
public object RcTraceCategory {
  /**
   * Once-per-document work: wire decode, linking, layout-tree construction, inline image and font
   * decode. These fire on load and on document swap, so they are cheap to leave on.
   */
  public const val DOCUMENT: String = "rc-player.document"

  /**
   * Per-frame work: expression evaluation for the frame's time base, and the canvas draw pass. High
   * volume — an animated document opens these ~60 times a second.
   */
  public const val FRAME: String = "rc-player.frame"

  /**
   * Input and action dispatch: click-area hit tests, touch expression updates, and the action
   * blocks they run. Volume follows the user, so this is usually worth leaving on.
   */
  public const val INPUT: String = "rc-player.input"
}

/**
 * An open span. Opaque by design — it carries whatever the platform tracer handed back plus, when a
 * [RcTraceRecorder] is installed, the start mark used to time the span in common code.
 *
 * Instances are created only while something is listening; the disabled path returns `null` and
 * allocates nothing.
 */
public class RcTraceSpan
internal constructor(
  internal val category: String,
  internal val name: String,
  internal val platformToken: Any?,
  internal val recorder: RcTraceRecorder?,
  internal val startNanos: Long,
)

/**
 * The player stack's tracing entry point.
 *
 * Two listeners can be attached independently:
 * - the **platform tracer** ([RcTracePlatform]) — `androidx.tracing` on desktop/JVM, the browser's
 *   User Timing API on wasmJs, nothing on Apple targets. This is what produces a Perfetto trace or
 *   a DevTools performance profile.
 * - an optional **[recorder]** — a common-code span collector. It exists because the platform
 *   tracer is unavailable or unreadable on exactly the targets we most want numbers from (a
 *   Perfetto trace needs a driver and a reader; wasm's User Timing entries live in the browser),
 *   and because summary statistics are the deliverable of a profiling run, not a timeline.
 *
 * Both are off by default, and with both off [begin] returns `null` after a single predicate call.
 */
public object RcTrace {
  /**
   * Optional common-code span collector. Set it before the run you want to measure and read
   * [RcTraceRecorder.summary] afterwards; set it back to `null` to stop collecting.
   *
   * Process-global because the spans it collects are, and because the player is composed from
   * modules that have no other channel to a caller-supplied object.
   */
  public var recorder: RcTraceRecorder? = null

  /**
   * `true` when at least one listener would record a span in [category].
   *
   * **The single gate.** Every emission entry point — [begin], [instant], [counter], [frame] and
   * the inline [rcTrace] — checks this first and does nothing else when it is `false`. That is what
   * lets a release build remove the player's tracing entirely: an R8 rule that assumes this returns
   * `false` (`rc-player/trace/rc-player-no-trace.pro`) turns every emission into dead code, because
   * there is no other path to a listener.
   */
  public fun isEnabled(category: String): Boolean =
    recorder != null || RcTracePlatform.isEnabled(category)

  /**
   * Open a span, or return `null` when nothing is listening. Every non-null result must be passed
   * to [end]; prefer [rcTrace], which does that for you.
   */
  public fun begin(category: String, name: String): RcTraceSpan? {
    if (!isEnabled(category)) return null
    val recorder = recorder
    val platformEnabled = RcTracePlatform.isEnabled(category)
    return RcTraceSpan(
      category = category,
      name = name,
      platformToken = if (platformEnabled) RcTracePlatform.begin(category, name) else null,
      recorder = recorder,
      startNanos = if (recorder != null) recorder.elapsedNanos() else 0L,
    )
  }

  /** Close a span opened by [begin]. A `null` span is ignored, so callers need no branch. */
  public fun end(span: RcTraceSpan?) {
    if (span == null) return
    val recorder = span.recorder
    if (recorder != null) {
      recorder.record(
        category = span.category,
        name = span.name,
        startNanos = span.startNanos,
        endNanos = recorder.elapsedNanos(),
      )
    }
    val token = span.platformToken
    if (token != null) RcTracePlatform.end(token)
  }

  /**
   * Emit a point-in-time marker. Useful for events with no duration — a document swap, a dropped
   * frame, an action firing.
   */
  public fun instant(category: String, name: String) {
    if (!isEnabled(category)) return
    recorder?.recordInstant(category = category, name = name)
    if (RcTracePlatform.isEnabled(category)) RcTracePlatform.instant(category, name)
  }

  /**
   * Emit a counter sample. Perfetto renders these as a track graph; the recorder keeps every sample
   * ([RcTraceRecorder.counterSamples]) and the last value per name ([RcTraceRecorder.counters]).
   */
  public fun counter(category: String, name: String, value: Long) {
    if (!isEnabled(category)) return
    recorder?.recordCounter(category = category, name = name, value = value)
    if (RcTracePlatform.isEnabled(category)) RcTracePlatform.counter(category, name, value)
  }

  /**
   * Mark the start of one document frame: the player is about to evaluate and draw the document for
   * the wall-clock time [epochMillis], because of [reason] (one of [RcFrameReason]'s names).
   *
   * Emitted as an `rc:frame` instant under [RcTraceCategory.FRAME], carrying `reason`,
   * `epochMillis` and `frameId` as arguments where the platform tracer takes them (Perfetto debug
   * annotations on the JVM). The per-phase spans the frame opens nest after it on the same thread.
   * [frameId] increases by one per frame, so a frame can be joined to the wake that caused it
   * without matching on time.
   */
  public fun frame(reason: String, epochMillis: Long, frameId: Long) {
    if (!isEnabled(RcTraceCategory.FRAME)) return
    recorder?.recordFrame(reason = reason, epochMillis = epochMillis, frameId = frameId)
    if (RcTracePlatform.isEnabled(RcTraceCategory.FRAME)) {
      RcTracePlatform.frame(RcTraceCategory.FRAME, FRAME_NAME, reason, epochMillis, frameId)
    }
  }

  /** The name [frame] is emitted under. */
  public const val FRAME_NAME: String = "rc:frame"
}

/**
 * Why the player drew a frame, or woke at all: the reasons its scheduling loops report, as
 * `rc:wake/<name>` instants and as the `reason` of [RcTrace.frame].
 *
 * Constants, so emitting one never builds a string.
 */
public object RcFrameReason {
  /** The document's first frame. */
  public const val FIRST: String = "first"

  /** A frame no player loop asked for: a parent recomposition, a resize, a host redraw. */
  public const val EXTERNAL: String = "external"

  /** The document reads a continuous clock, so it is asking for every frame. */
  public const val CONTINUOUS: String = "continuous"

  /** A float tween or spring is moving. */
  public const val FLOAT_ANIMATION: String = "floatAnimation"

  /** The once-a-second tick for a document that reads the clock at second granularity. */
  public const val SECOND_TICK: String = "secondTick"

  /** The once-a-minute tick for a document that reads only minutes, hours or the calendar. */
  public const val MINUTE_TICK: String = "minuteTick"

  /** A document-requested wake after a delay. */
  public const val WAKE_INTERVAL: String = "wakeInterval"

  /** A document-requested single next frame. */
  public const val NEXT_FRAME: String = "nextFrame"

  /** A host named value changed. */
  public const val NAMED_VALUE: String = "namedValue"

  /** Published geometry changed values only drawing reads. */
  public const val REPAINT: String = "repaint"

  /** The `rc:wake/<reason>` instant name for each reason, precomputed. */
  public fun wakeName(reason: String): String =
    when (reason) {
      FIRST -> "rc:wake/first"
      CONTINUOUS -> "rc:wake/continuous"
      FLOAT_ANIMATION -> "rc:wake/floatAnimation"
      SECOND_TICK -> "rc:wake/secondTick"
      MINUTE_TICK -> "rc:wake/minuteTick"
      WAKE_INTERVAL -> "rc:wake/wakeInterval"
      NEXT_FRAME -> "rc:wake/nextFrame"
      NAMED_VALUE -> "rc:wake/namedValue"
      REPAINT -> "rc:wake/repaint"
      else -> "rc:wake/external"
    }
}

/**
 * Run [block] inside a trace span named [name] under [category].
 *
 * Inline so a disabled category costs one [RcTrace.isEnabled] call and nothing else — no lambda
 * object, no span object, no `try`/`finally` frame — and so an R8 rule folding that call to `false`
 * leaves only `block()` behind.
 *
 * Not usable around `@Composable` calls (the `try`/`finally` and the non-composable lambda type
 * both rule that out). Trace the work a composable *does* — decode, link, measure, draw — rather
 * than the composition itself.
 */
public inline fun <T> rcTrace(category: String, name: String, block: () -> T): T {
  if (!RcTrace.isEnabled(category)) return block()
  val span = RcTrace.begin(category, name)
  return try {
    block()
  } finally {
    RcTrace.end(span)
  }
}
