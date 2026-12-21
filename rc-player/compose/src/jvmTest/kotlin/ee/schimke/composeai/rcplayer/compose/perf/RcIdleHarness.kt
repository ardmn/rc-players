package ee.schimke.composeai.rcplayer.compose.perf

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi
import ee.schimke.composeai.rcplayer.compose.LocalRcTimeSource
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcLiveDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcTimeSnapshot
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import ee.schimke.composeai.rcplayer.trace.RcTrace
import ee.schimke.composeai.rcplayer.trace.RcTraceCounterSample
import ee.schimke.composeai.rcplayer.trace.RcTraceEvent
import ee.schimke.composeai.rcplayer.trace.RcTraceFrame
import ee.schimke.composeai.rcplayer.trace.RcTraceRecorder
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestCoroutineScheduler

/**
 * Lane A of `docs/design/RC_IDLE_BENCHMARKS.md`: plays a document on **virtual time** and records
 * every frame, wake and scheduling counter the player emits, so idle behaviour is an exact count.
 *
 * Three clocks are driven from one [TestCoroutineScheduler]:
 * - the coroutine clock, so the player's `delay`s (the second tick, wake intervals) resume at
 *   virtual times;
 * - the frame clock: the scene renders one vsync every [VSYNC_MILLIS] **only when it has pending
 *   work** ([ImageComposeScene.hasInvalidations]), as a real display would only produce frames on
 *   request;
 * - the wall clock the document reads ([LocalRcTimeSource]), `startEpochMillis` plus virtual time.
 *
 * The trace recorder is stamped from the same scheduler, so every recorded time is virtual
 * milliseconds since the run started (in nanoseconds).
 */
internal object RcIdleHarness {
  const val VSYNC_MILLIS: Long = 16L

  /** A host action at [atMillis] of virtual time, e.g. a complication value landing. */
  class Step(val atMillis: Long, val apply: (MutableMap<String, RcNamedValue>) -> Unit)

  @OptIn(ExperimentalRcPlayerApi::class)
  fun run(
    document: RcDocument,
    durationMillis: Long,
    startEpochMillis: Long = DEFAULT_START,
    initialValues: Map<String, RcNamedValue> = emptyMap(),
    steps: List<Step> = emptyList(),
    width: Int = document.header.width.coerceAtLeast(1),
    height: Int = document.header.height.coerceAtLeast(1),
    alongside: RcDocument? = null,
    live: RcLiveDocument? = null,
    replacement: Pair<Long, RcDocument>? = null,
  ): RcIdleRun {
    val scheduler = TestCoroutineScheduler()
    val time = VirtualTimeSource(startEpochMillis, scheduler.timeSource) { scheduler.currentTime }
    val recorder = RcTraceRecorder(clock = { scheduler.currentTime * NANOS_PER_MILLI })
    val namedValues = mutableStateMapOf<String, RcNamedValue>().apply { putAll(initialValues) }
    // The document the player shows, swapped at the same call site at `replacement`'s time.
    var shown by mutableStateOf(document)
    val previous = RcTrace.recorder
    RcTrace.recorder = recorder
    val renders = mutableListOf<Long>()
    val barWidths = mutableListOf<Int>()
    val damage = mutableListOf<Double>()
    var previousPixels: ByteArray? = null
    val scene =
      ImageComposeScene(width, height, Density(1f), StandardTestDispatcher(scheduler)) {
        CompositionLocalProvider(LocalRcTimeSource provides time) {
          if (live != null) {
            RcComposePlayer(live, namedValues = namedValues)
          } else if (alongside == null) {
            RcComposePlayer(shown, namedValues = namedValues)
          } else {
            // Two players in one scene, as the cards of a feed share one.
            androidx.compose.foundation.layout.Column {
              RcComposePlayer(document, namedValues = namedValues)
              RcComposePlayer(alongside)
            }
          }
        }
      }
    try {
      val pending = steps.sortedBy { it.atMillis }.toMutableList()
      var vsync = 0L
      while (vsync <= durationMillis) {
        while (pending.isNotEmpty() && pending.first().atMillis <= vsync) {
          val step = pending.removeAt(0)
          scheduler.advanceTimeBy(step.atMillis - scheduler.currentTime)
          scheduler.runCurrent()
          step.apply(namedValues)
          Snapshot.sendApplyNotifications()
        }
        scheduler.advanceTimeBy(vsync - scheduler.currentTime)
        scheduler.runCurrent()
        if (replacement != null && vsync >= replacement.first && shown !== replacement.second) {
          shown = replacement.second
          Snapshot.sendApplyNotifications()
        }
        if (scene.hasInvalidations()) {
          val image = scene.render(vsync * NANOS_PER_MILLI)
          renders += vsync
          val pixels = pixels(image)
          barWidths += barWidth(pixels, image.width, image.height, width)
          damage += damageFraction(previousPixels, pixels, image.width, image.height)
          previousPixels = pixels
          scheduler.runCurrent()
        }
        vsync += VSYNC_MILLIS
      }
    } finally {
      scene.close()
      RcTrace.recorder = previous
    }
    return RcIdleRun(
      startEpochMillis = startEpochMillis,
      durationMillis = durationMillis,
      renders = renders,
      barWidths = barWidths,
      damage = damage,
      frames = recorder.frames(),
      instants = recorder.instants(),
      counters = recorder.counterSamples(),
      spans = recorder.events(),
      chromeTrace = recorder.toChromeTraceJson("rc-idle-harness"),
    )
  }

  /** 2026-08-19T16:30:45.250Z: a quarter-second past a boundary, so alignment is visible. */
  const val DEFAULT_START: Long = 1_787_157_045_250L

  private const val NANOS_PER_MILLI = 1_000_000L

  /** The render's pixels, 4 bytes each (N32: B, G, R, A on every platform the JVM lane runs). */
  private fun pixels(image: org.jetbrains.skia.Image): ByteArray {
    val bitmap = org.jetbrains.skia.Bitmap().apply { allocN32Pixels(image.width, image.height) }
    check(image.readPixels(bitmap))
    return checkNotNull(bitmap.readPixels()).also { bitmap.close() }
  }

  /** How many pixels of the fixtures' red bar the render shows along its middle row. */
  private fun barWidth(pixels: ByteArray, imageWidth: Int, imageHeight: Int, width: Int): Int {
    val row = 5.coerceAtMost(imageHeight - 1)
    return (0 until minOf(width, imageWidth)).count { x ->
      val at = (row * imageWidth + x) * 4
      val red = pixels[at + 2].toInt() and 0xff
      val green = pixels[at + 1].toInt() and 0xff
      red > 200 && green < 60
    }
  }

  /**
   * The bounding box of the pixels that differ from the render before, as a fraction of the screen:
   * 1 for the first render, 0 for a render that changed nothing (a wasted frame).
   */
  private fun damageFraction(
    previous: ByteArray?,
    pixels: ByteArray,
    imageWidth: Int,
    imageHeight: Int,
  ): Double {
    if (previous == null || previous.size != pixels.size) return 1.0
    var left = imageWidth
    var top = imageHeight
    var right = -1
    var bottom = -1
    for (y in 0 until imageHeight) {
      for (x in 0 until imageWidth) {
        val at = (y * imageWidth + x) * 4
        if (
          previous[at] != pixels[at] ||
            previous[at + 1] != pixels[at + 1] ||
            previous[at + 2] != pixels[at + 2] ||
            previous[at + 3] != pixels[at + 3]
        ) {
          if (x < left) left = x
          if (x > right) right = x
          if (y < top) top = y
          if (y > bottom) bottom = y
        }
      }
    }
    if (right < 0) return 0.0
    return (right - left + 1).toDouble() * (bottom - top + 1) /
      (imageWidth.toDouble() * imageHeight)
  }

  private class VirtualTimeSource(
    private val start: Long,
    override val wakeClock: kotlin.time.TimeSource.WithComparableMarks,
    private val elapsed: () -> Long,
  ) : RcTimeSource, ee.schimke.composeai.rcplayer.compose.RcWakeClockProvider {
    override fun currentTimeMillis(): Long = start + elapsed()

    override fun snapshot(epochMillis: Long): RcTimeSnapshot {
      val local = java.time.Instant.ofEpochMilli(epochMillis).atOffset(java.time.ZoneOffset.UTC)
      return RcTimeSnapshot(
        epochMillis = epochMillis,
        year = local.year,
        month = local.monthValue,
        dayOfMonth = local.dayOfMonth,
        dayOfYear = local.dayOfYear,
        hour = local.hour,
        minute = local.minute,
        second = local.second,
        isoDayOfWeek = local.dayOfWeek.value,
      )
    }
  }
}

/** What one [RcIdleHarness.run] recorded. Times are virtual milliseconds since the run started. */
internal class RcIdleRun(
  val startEpochMillis: Long,
  val durationMillis: Long,
  /** Virtual times at which the scene had work and rendered a vsync. */
  val renders: List<Long>,
  /** The red bar's width in pixels after each of [renders]: what the frame showed. */
  val barWidths: List<Int>,
  /**
   * For each of [renders], the bounding box of the pixels it changed, as a fraction of the screen
   * (`docs/design/RC_IDLE_BENCHMARKS.md` §3, Lane A): 1 for the first render, 0 for a wasted one.
   */
  val damage: List<Double>,
  val frames: List<RcTraceFrame>,
  val instants: List<RcTraceEvent>,
  val counters: List<RcTraceCounterSample>,
  val spans: List<RcTraceEvent>,
  val chromeTrace: String,
) {
  fun frameMillis(frame: RcTraceFrame): Long = frame.timeNanos / 1_000_000L

  /** Document frames whose virtual time is in `[from, to)`. */
  fun framesIn(from: Long, to: Long): List<RcTraceFrame> = frames.filter {
    frameMillis(it) in from until to
  }

  /** Wake instants (`rc:wake/<reason>`) in `[from, to)`. */
  fun wakesIn(from: Long, to: Long): List<RcTraceEvent> = instants.filter {
    it.name.startsWith("rc:wake/") && it.startNanos / 1_000_000L in from until to
  }

  fun rendersIn(from: Long, to: Long): List<Long> = renders.filter { it in from until to }

  /**
   * Renders whose pixels equal the render before's: a frame that showed nothing new. The harness
   * delivers no input, so every such render is waste: a tick for a clock nothing shows, a tail
   * frame after an animation, a recomposition for a value that changed nothing drawn.
   */
  val wastedRenders: List<Long>
    get() = renders.indices.filter { damage[it] == 0.0 }.map { renders[it] }

  /** Virtual time of each wall-clock boundary of [periodMillis] inside the run. */
  fun boundaries(periodMillis: Long): List<Long> {
    val first = (startEpochMillis / periodMillis + 1) * periodMillis - startEpochMillis
    return generateSequence(first) { it + periodMillis }.takeWhile { it <= durationMillis }.toList()
  }

  fun counterValues(name: String): List<Long> = counters.filter { it.name == name }.map { it.value }

  /** A one-line-per-metric summary, for baselines and failure messages. */
  fun summary(from: Long = 0L, to: Long = durationMillis): String {
    val window = framesIn(from, to)
    val seconds = (to - from) / 1000.0
    return buildString {
      append("window=${from}..${to}ms ")
      append("frames=${window.size} (${"%.2f".format(window.size / seconds)}/s) ")
      append("renders=${rendersIn(from, to).size} ")
      append("wasted=${wastedRenders.count { it in from until to }} ")
      append("wakes=${wakesIn(from, to).size} ")
      append("reasons=${window.groupingBy { it.reason }.eachCount()} ")
      append(
        "wakeReasons=${wakesIn(from, to).groupingBy { it.name.removePrefix("rc:wake/") }.eachCount()}",
      )
    }
  }
}
