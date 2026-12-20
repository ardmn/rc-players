package ee.schimke.composeai.rcplayer.compose.perf

import ee.schimke.composeai.rcplayer.compose.RcFrameScheduleTrace
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.trace.RcFrameReason
import ee.schimke.composeai.rcplayer.trace.RcFrameStats
import ee.schimke.composeai.rcplayer.trace.RcTraceFrame
import java.io.File
import java.time.LocalTime
import java.time.ZoneOffset
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

/**
 * The idle budget DSL of `docs/design/RC_IDLE_BENCHMARKS.md` §4, evaluated on Lane A: each scenario
 * plays its document on [RcIdleHarness] and every assertion is an exact predicate over what the run
 * recorded.
 *
 * ```
 * rcPerfBudget("digital-seconds", RcIdleFixtures.secondOfMinuteBar(inLayout = false)) {
 *   scenario("interactive", duration = 60.seconds) {
 *     frames { exactly(1).perSecond().aligned(within = 20.milliseconds) }
 *     wakeReasons { only(RcFrameReason.SECOND_TICK) }
 *     quiet { betweenTicks() }
 *     opsPerFrame { max(5) }
 *     wastedFrames { max(0) }
 *   }
 * }.assertMet()
 * ```
 *
 * [RcPerfBudget.check] returns every violation rather than stopping at the first, so one failing
 * run says everything it broke.
 */
internal fun rcPerfBudget(
  name: String,
  document: RcDocument,
  block: RcPerfBudget.Builder.() -> Unit,
): RcPerfBudget = RcPerfBudget.Builder(name, document).apply(block).build()

internal class RcPerfBudget(val name: String, val scenarios: List<Scenario>) {
  class Violation(val scenario: String, val message: String, val summary: String) {
    override fun toString(): String = "$scenario: $message\n    $summary"
  }

  /** Plays every scenario and returns what each broke; empty when the budget is met. */
  fun check(): List<Violation> = scenarios.flatMap { scenario ->
    val run = scenario.play()
    File("build/rc-idle")
      .apply { mkdirs() }
      .resolve("$name-${scenario.name}.json".replace(' ', '-'))
      .writeText(run.chromeTrace)
    scenario.assertions.flatMap { assertion ->
      assertion(run).map { Violation(scenario.name, it, run.summary()) }
    }
  }

  fun assertMet() {
    val violations = check()
    if (violations.isNotEmpty()) {
      throw AssertionError(
        "budget $name: ${violations.size} violation(s)\n  " + violations.joinToString("\n  "),
      )
    }
  }

  class Scenario(
    val name: String,
    val document: RcDocument,
    val durationMillis: Long,
    val startEpochMillis: Long,
    val initialValues: Map<String, RcNamedValue>,
    val steps: List<RcIdleHarness.Step>,
    val assertions: List<(RcIdleRun) -> List<String>>,
  ) {
    fun play(): RcIdleRun =
      RcIdleHarness.run(
        document,
        durationMillis = durationMillis,
        startEpochMillis = startEpochMillis,
        initialValues = initialValues,
        steps = steps,
      )
  }

  class Builder(private val name: String, private val document: RcDocument) {
    private val scenarios = mutableListOf<Scenario>()

    /**
     * A scenario of [duration] virtual time. [start] is a wall-clock time of day (`"12:00:30"`) on
     * the harness's default date, in UTC; omitted, the run starts at [RcIdleHarness.DEFAULT_START].
     */
    fun scenario(
      name: String,
      duration: Duration = 10.seconds,
      start: String? = null,
      block: ScenarioBuilder.() -> Unit,
    ) {
      val startEpochMillis =
        if (start == null) RcIdleHarness.DEFAULT_START
        else {
          val day =
            java.time.Instant.ofEpochMilli(RcIdleHarness.DEFAULT_START)
              .atOffset(ZoneOffset.UTC)
              .toLocalDate()
          day.atTime(LocalTime.parse(start)).toInstant(ZoneOffset.UTC).toEpochMilli()
        }
      scenarios +=
        ScenarioBuilder(name, document, duration.inWholeMilliseconds, startEpochMillis)
          .apply(block)
          .build()
    }

    fun build(): RcPerfBudget = RcPerfBudget(name, scenarios.toList())
  }

  class ScenarioBuilder(
    private val name: String,
    private val document: RcDocument,
    private val durationMillis: Long,
    private val startEpochMillis: Long,
  ) {
    private val initialValues = mutableMapOf<String, RcNamedValue>()
    private val steps = mutableListOf<RcIdleHarness.Step>()
    private val assertions = mutableListOf<(RcIdleRun) -> List<String>>()

    /** The value [name] holds before the document's first frame. */
    fun initialValue(name: String, value: Float) {
      initialValues[name] = RcNamedValue.FloatValue(value)
    }

    /** The host sets [name] to [value] at [at] of virtual time: an event `afterEvent` measures. */
    fun setNamedValue(name: String, value: Float, at: Duration) {
      steps +=
        RcIdleHarness.Step(at.inWholeMilliseconds) { it[name] = RcNamedValue.FloatValue(value) }
    }

    /** Frame cadence, counted per period window from the first boundary on. */
    fun frames(block: Cadence.Builder.() -> Unit) {
      val cadence = Cadence.Builder().apply(block)
      assertions += { run -> cadence.rules.flatMap { it.check(run) } }
    }

    /** No frame and no wake in a window. */
    fun quiet(block: Quiet.() -> Unit) {
      val quiet = Quiet().apply(block)
      assertions += { run -> quiet.windows.flatMap { it(run) } }
    }

    /** Which scheduling loops may wake in this scenario (the first frame aside). */
    fun wakeReasons(block: WakeReasons.() -> Unit) {
      val reasons = WakeReasons().apply(block)
      assertions += { run -> reasons.check(run) }
    }

    /** What each [setNamedValue] may cost: from its time to the next step or the run's end. */
    fun afterEvent(block: AfterEvent.() -> Unit) {
      val after = AfterEvent().apply(block)
      assertions += { run ->
        val times = steps.map { it.atMillis }.sorted()
        times.flatMapIndexed { index, at ->
          val until = times.getOrNull(index + 1) ?: run.durationMillis
          after.check(run, at, until)
        }
      }
    }

    fun opsPerFrame(block: PerFrame.() -> Unit) = perFrame(RcFrameStats.OPS_EXECUTED, block)

    fun exprsPerFrame(block: PerFrame.() -> Unit) = perFrame(RcFrameStats.EXPRS_EVALUATED, block)

    fun drawCommandsPerFrame(block: PerFrame.() -> Unit) =
      perFrame(RcFrameStats.DRAW_COMMANDS, block)

    private fun perFrame(counter: String, block: PerFrame.() -> Unit) {
      val limits = PerFrame(counter).apply(block)
      assertions += { run -> limits.check(run) }
    }

    /** Renders whose pixels equal the render before's ([RcIdleRun.wastedRenders]). */
    fun wastedFrames(block: Count.() -> Unit) {
      val count = Count("wasted frames").apply(block)
      assertions += { run -> count.check(run.wastedRenders.size, "at ${run.wastedRenders}") }
    }

    /** The fraction of the screen each render after the first changed (its bounding box). */
    fun damageArea(block: Fraction.() -> Unit) {
      val fraction = Fraction("damage area").apply(block)
      assertions += { run -> fraction.check(run.damage.drop(1)) }
    }

    /**
     * No scheduled wake (`secondTick`, `minuteTick`, `wakeInterval`) and no scheduled frame (those
     * and `continuous`) before the `rc:nextWakeEpochMillis` the player last declared. Wakes are
     * checked as well as frames: a loop that woke early and drew late, or not at all, still woke
     * the CPU before it said it would. A frame is held to the deadline declared before the wake it
     * answered. Frames answering an event are exempt.
     */
    fun nextWakeHonoured() {
      assertions += { run ->
        val declared = run.counters.filter { it.name == RcFrameScheduleTrace.NEXT_WAKE }
        fun promiseBefore(timeNanos: Long): Long? =
          declared.lastOrNull { it.timeNanos < timeNanos }?.value
        val wakes =
          run.instants
            .filter { it.name in SCHEDULED_WAKES }
            .mapNotNull { wake ->
              val promise = promiseBefore(wake.startNanos) ?: return@mapNotNull null
              val wokeAt = run.startEpochMillis + wake.startNanos / 1_000_000L
              if (wokeAt < promise) "${wake.name} at $wokeAt came before the declared wake $promise"
              else null
            }
        val frames =
          run.frames
            .filter { it.reason in SCHEDULED }
            .mapNotNull { frame ->
              // Held to the deadline its wake answered: the player clears the declared deadline
              // (to Long.MAX_VALUE) once a wake fires, before the frame it asked for is drawn.
              val answered =
                run.instants.lastOrNull {
                  it.name in SCHEDULED_WAKES && it.startNanos <= frame.timeNanos
                }
              val promise =
                promiseBefore(answered?.startNanos ?: frame.timeNanos) ?: return@mapNotNull null
              if (frame.epochMillis < promise) {
                "${frame.reason} frame at ${frame.epochMillis} came before the declared wake $promise"
              } else null
            }
        wakes + frames
      }
    }

    fun build(): Scenario =
      Scenario(
        name,
        document,
        durationMillis,
        startEpochMillis,
        initialValues.toMap(),
        steps.toList(),
        assertions.toList(),
      )
  }

  /** `exactly(1).perSecond().aligned(within = 20.milliseconds)` and its kin. */
  class Cadence(
    private val min: Int,
    private val max: Int,
    private val periodMillis: Long,
    private val alignWithinMillis: Long?,
  ) {
    fun check(run: RcIdleRun): List<String> {
      val boundaries = run.boundaries(periodMillis)
      return boundaries.zipWithNext().flatMap { (from, to) ->
        val frames = run.framesIn(from, to)
        buildList {
          if (frames.size !in min..max) {
            add("${frames.size} frames in ${from}..${to}ms, expected ${range()} per ${period()}")
          }
          if (alignWithinMillis != null) {
            frames
              .filter { it.epochMillis.mod(periodMillis) >= alignWithinMillis }
              .forEach {
                add(
                  "frame at ${run.frameMillis(it)}ms is ${it.epochMillis.mod(periodMillis)}ms " +
                    "past the ${period()} boundary (allowed $alignWithinMillis ms)",
                )
              }
          }
        }
      }
    }

    private fun range() = if (min == max) "$min" else "$min..$max"

    private fun period() =
      when (periodMillis) {
        1_000L -> "second"
        60_000L -> "minute"
        else -> "${periodMillis}ms"
      }

    class Builder {
      internal val rules = mutableListOf<Cadence>()

      fun exactly(count: Int) = Rule(count, count)

      fun atMost(count: Int) = Rule(0, count)

      fun between(min: Int, max: Int) = Rule(min, max)

      inner class Rule(private val min: Int, private val max: Int) {
        fun perSecond() = every(1.seconds)

        fun perMinute() = every(60.seconds)

        /** Per window between wall-clock boundaries of [period]. */
        fun every(period: Duration): Aligned {
          val rule = Cadence(min, max, period.inWholeMilliseconds, null)
          rules += rule
          return Aligned(rule, period.inWholeMilliseconds)
        }

        inner class Aligned(private var rule: Cadence, private val periodMillis: Long) {
          /** Every counted frame lands within [within] of its period's wall-clock boundary. */
          fun aligned(within: Duration = 20.milliseconds) {
            rules.remove(rule)
            rule = Cadence(min, max, periodMillis, within.inWholeMilliseconds)
            rules += rule
          }
        }
      }
    }
  }

  class Quiet {
    internal val windows = mutableListOf<(RcIdleRun) -> List<String>>()

    /** From [from] of virtual time to the end of the run. */
    fun after(from: Duration) = between(from, null)

    /** From [from] to [to] (the end of the run when null). */
    fun between(from: Duration, to: Duration?) {
      windows += { run ->
        window(run, from.inWholeMilliseconds, to?.inWholeMilliseconds ?: run.durationMillis)
      }
    }

    /**
     * Between ticks: nothing in the window from [settle] after one wall-clock boundary of [period]
     * to the next. A tick's own frame lands in the first [settle].
     */
    fun betweenTicks(period: Duration = 1.seconds, settle: Duration = 100.milliseconds) {
      windows += { run ->
        run.boundaries(period.inWholeMilliseconds).zipWithNext().flatMap { (from, to) ->
          window(run, from + settle.inWholeMilliseconds, to)
        }
      }
    }

    private fun window(run: RcIdleRun, from: Long, to: Long): List<String> {
      val frames = run.framesIn(from, to)
      val wakes = run.wakesIn(from, to)
      if (frames.isEmpty() && wakes.isEmpty()) return emptyList()
      return listOf(
        "not quiet in ${from}..${to}ms: ${frames.size} frames " +
          "${frames.map(RcTraceFrame::reason)}, ${wakes.size} wakes ${wakes.map { it.name }}",
      )
    }
  }

  class WakeReasons {
    private var only: Set<String>? = null
    private val none = mutableSetOf<String>()

    /** Every wake has one of [reasons] ([RcFrameReason] constants). */
    fun only(vararg reasons: String) {
      only = reasons.toSet()
    }

    /** No wake has any of [reasons]. */
    fun none(vararg reasons: String) {
      none += reasons
    }

    internal fun check(run: RcIdleRun): List<String> {
      val reasons =
        run
          .wakesIn(0, run.durationMillis + 1)
          .map { it.name.removePrefix("rc:wake/") }
          .filter { it != RcFrameReason.FIRST }
      return buildList {
        only?.let { allowed ->
          val other = reasons.filter { it !in allowed }.toSet()
          if (other.isNotEmpty()) add("wake reasons $other outside $allowed")
        }
        val forbidden = reasons.filter { it in none }.toSet()
        if (forbidden.isNotEmpty()) add("forbidden wake reasons $forbidden")
      }
    }
  }

  class AfterEvent {
    private var settleMillis: Long? = null
    private var maxFrames: Int? = null

    /** The last frame after the event comes within [duration] of it. */
    fun settlesWithin(duration: Duration) {
      settleMillis = duration.inWholeMilliseconds
    }

    /** The event costs at most [count] frames. */
    fun framesAtMost(count: Int) {
      maxFrames = count
    }

    internal fun check(run: RcIdleRun, at: Long, until: Long): List<String> {
      val frames = run.framesIn(at, until)
      return buildList {
        val settle = settleMillis
        if (settle != null && frames.isNotEmpty()) {
          val settled = run.frameMillis(frames.last()) - at
          if (settled > settle) add("event at ${at}ms settled after ${settled}ms (allowed $settle)")
        }
        val most = maxFrames
        if (most != null && frames.size > most) {
          add("event at ${at}ms cost ${frames.size} frames (allowed $most)")
        }
      }
    }
  }

  /** A limit on one of the [RcFrameStats] counters, over every frame's sample. */
  class PerFrame(private val counter: String) {
    private var max: Long? = null
    private var p95: Long? = null

    fun max(value: Long) {
      max = value
    }

    fun p95(value: Long) {
      p95 = value
    }

    internal fun check(run: RcIdleRun): List<String> {
      val values = run.counterValues(counter).sorted()
      if (values.isEmpty()) return emptyList()
      return buildList {
        max?.let { if (values.last() > it) add("$counter max ${values.last()} > $it") }
        p95?.let {
          val at = values[((values.size - 1) * 95) / 100]
          if (at > it) add("$counter p95 $at > $it")
        }
      }
    }
  }

  class Count(private val what: String) {
    private var max: Int? = null
    private var exactly: Int? = null

    fun max(value: Int) {
      max = value
    }

    fun exactly(value: Int) {
      exactly = value
    }

    internal fun check(actual: Int, detail: String): List<String> = buildList {
      max?.let { if (actual > it) add("$actual $what (allowed $it) $detail") }
      exactly?.let { if (actual != it) add("$actual $what (expected $it) $detail") }
    }
  }

  class Fraction(private val what: String) {
    private var max: Double? = null
    private var p95: Double? = null

    fun max(value: Double) {
      max = value
    }

    fun p95(value: Double) {
      p95 = value
    }

    internal fun check(values: List<Double>): List<String> = buildList {
      if (values.isEmpty()) return@buildList
      val sorted = values.sorted()
      max?.let { if (sorted.last() > it) add("$what max ${"%.3f".format(sorted.last())} > $it") }
      p95?.let {
        val at = sorted[((sorted.size - 1) * 95) / 100]
        if (at > it) add("$what p95 ${"%.3f".format(at)} > $it")
      }
    }
  }

  private companion object {
    /** The wakes that declare their deadline first (`rc:nextWakeEpochMillis`). */
    val SCHEDULED_WAKES =
      setOf(
        RcFrameReason.wakeName(RcFrameReason.SECOND_TICK),
        RcFrameReason.wakeName(RcFrameReason.MINUTE_TICK),
        RcFrameReason.wakeName(RcFrameReason.WAKE_INTERVAL),
      )

    val SCHEDULED =
      setOf(
        RcFrameReason.SECOND_TICK,
        RcFrameReason.MINUTE_TICK,
        RcFrameReason.WAKE_INTERVAL,
        RcFrameReason.CONTINUOUS,
      )
  }
}
