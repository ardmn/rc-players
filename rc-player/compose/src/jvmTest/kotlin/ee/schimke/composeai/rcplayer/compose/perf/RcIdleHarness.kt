package ee.schimke.composeai.rcplayer.compose.perf

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.compose.LocalRcTimeSource
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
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

  fun run(
    document: RcDocument,
    durationMillis: Long,
    startEpochMillis: Long = DEFAULT_START,
    initialValues: Map<String, RcNamedValue> = emptyMap(),
    steps: List<Step> = emptyList(),
    width: Int = document.header.width.coerceAtLeast(1),
    height: Int = document.header.height.coerceAtLeast(1),
    alongside: RcDocument? = null,
  ): RcIdleRun {
    val scheduler = TestCoroutineScheduler()
    val time = VirtualTimeSource(startEpochMillis) { scheduler.currentTime }
    val recorder = RcTraceRecorder(clock = { scheduler.currentTime * NANOS_PER_MILLI })
    val namedValues = mutableStateMapOf<String, RcNamedValue>().apply { putAll(initialValues) }
    val previous = RcTrace.recorder
    RcTrace.recorder = recorder
    val renders = mutableListOf<Long>()
    val barWidths = mutableListOf<Int>()
    val scene =
      ImageComposeScene(width, height, Density(1f), StandardTestDispatcher(scheduler)) {
        CompositionLocalProvider(LocalRcTimeSource provides time) {
          if (alongside == null) {
            RcComposePlayer(document, namedValues = namedValues)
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
        if (scene.hasInvalidations()) {
          val image = scene.render(vsync * NANOS_PER_MILLI)
          renders += vsync
          barWidths += barWidth(image, width)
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

  /** How many pixels of the fixtures' red bar the render shows along its middle row. */
  private fun barWidth(image: org.jetbrains.skia.Image, width: Int): Int {
    val bitmap = org.jetbrains.skia.Bitmap().apply { allocN32Pixels(image.width, image.height) }
    check(image.readPixels(bitmap))
    val row = 5.coerceAtMost(image.height - 1)
    return (0 until minOf(width, image.width)).count { x ->
      val colour = bitmap.getColor(x, row)
      (colour ushr 16 and 0xff) > 200 && (colour ushr 8 and 0xff) < 60
    }
  }

  private class VirtualTimeSource(private val start: Long, private val elapsed: () -> Long) :
    RcTimeSource {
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
      append("wakes=${wakesIn(from, to).size} ")
      append("reasons=${window.groupingBy { it.reason }.eachCount()} ")
      append(
        "wakeReasons=${wakesIn(from, to).groupingBy { it.name.removePrefix("rc:wake/") }.eachCount()}",
      )
    }
  }
}
