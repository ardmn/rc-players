package ee.schimke.composeai.rcconformance.engine

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.InternalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.asSkiaBitmap
import androidx.compose.ui.platform.FrameRecomposer
import androidx.compose.ui.platform.LocalViewConfiguration
import androidx.compose.ui.platform.ViewConfiguration
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsPropertyKey
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.TouchInjectionScope
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntSize
import ee.schimke.composeai.rcconformance.corpus.Check
import ee.schimke.composeai.rcconformance.corpus.Gold
import ee.schimke.composeai.rcconformance.corpus.Step
import ee.schimke.composeai.rcconformance.runner.ConformanceEngine
import ee.schimke.composeai.rcconformance.runner.ConformanceSession
import ee.schimke.composeai.rcconformance.runner.Observation
import ee.schimke.composeai.rcconformance.runner.UnsupportedStepKind
import ee.schimke.composeai.rcconformance.runner.toRgba
import ee.schimke.composeai.rcplayer.compose.LocalRcAhemTextMetrics
import ee.schimke.composeai.rcplayer.compose.LocalRcAnimationClock
import ee.schimke.composeai.rcplayer.compose.LocalRcDrawObserver
import ee.schimke.composeai.rcplayer.compose.LocalRcInspection
import ee.schimke.composeai.rcplayer.compose.LocalRcLayoutAnimations
import ee.schimke.composeai.rcplayer.compose.LocalRcTimeSource
import ee.schimke.composeai.rcplayer.compose.RcAccessibilityOnlyClickKey
import ee.schimke.composeai.rcplayer.compose.RcBranch
import ee.schimke.composeai.rcplayer.compose.RcComponentIdKey
import ee.schimke.composeai.rcplayer.compose.RcComponentKindKey
import ee.schimke.composeai.rcplayer.compose.RcComponentVisibilityKey
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcContentInsetKey
import ee.schimke.composeai.rcplayer.compose.RcDocumentStateKey
import ee.schimke.composeai.rcplayer.compose.RcDrawObserver
import ee.schimke.composeai.rcplayer.compose.RcPlayerTheme
import ee.schimke.composeai.rcplayer.compose.RcPressBoundsKey
import ee.schimke.composeai.rcplayer.compose.RcScrollOffsetKey
import ee.schimke.composeai.rcplayer.compose.RcTextRun
import ee.schimke.composeai.rcplayer.protocol.RcAccessibilitySemantics
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcFloatList
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcImpulseStart
import ee.schimke.composeai.rcplayer.protocol.RcLayoutAnimation
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcMatrixConstant
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperationInventory
import ee.schimke.composeai.rcplayer.protocol.RcParticleDefine
import ee.schimke.composeai.rcplayer.protocol.RcPathAppend
import ee.schimke.composeai.rcplayer.protocol.RcPathCreate
import ee.schimke.composeai.rcplayer.protocol.RcPathData
import ee.schimke.composeai.rcplayer.protocol.RcPathTween
import ee.schimke.composeai.rcplayer.protocol.RcShaderData
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcHostActionValue
import ee.schimke.composeai.rcplayer.runtime.RcLinkedNode
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.RcTimeSnapshot
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import java.awt.image.BufferedImage
import java.io.ByteArrayInputStream
import java.io.File
import java.time.Instant
import java.time.ZoneOffset
import java.util.IdentityHashMap
import javax.imageio.ImageIO
import kotlin.math.abs
import kotlin.math.roundToLong
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.Image

/**
 * The supported CMP player — `rc-player-compose` — driven through the Compose **test** API.
 *
 * The host is [SkikoComposeUiTest]: the same `ComposeUiTest` surface that exists on every Compose
 * target, so this engine is the one that can be lifted to macOS, iOS and wasm rather than a
 * JVM-only harness. It also means animation is advanced by `mainClock` — the framework's own
 * deterministic clock — instead of a nanosecond counter this file increments by hand, and gestures
 * go through `performTouchInput`, the path the player's own passing interaction tests use.
 *
 * It still rasterizes through skiko's software path with no `DISPLAY`, which is what lets this lane
 * produce a real score on a CI runner rather than only on a desktop.
 *
 * ### The viewport and the surface are not the same thing
 *
 * `SkikoComposeUiTest` fixes its output **surface** at construction, and a `raster` check must be
 * compared at the reference image's own dimensions. So the surface is sized once to the largest
 * viewport the gold's timeline ever asks for, and the **viewport** — `scene.size` — is what a
 * `resize` step moves. Content sits at the origin, so a frame is the surface snapshot cropped to
 * the current viewport.
 *
 * That is why there is no longer a rebuild-and-replay: the old host could not be resized, so every
 * resize meant a new scene and a replay of the steps so far, which risked silently resetting
 * accumulated state. One composition now survives the whole timeline.
 *
 * ### What it observes
 *
 * `tree` and the scalar state probes both go through the player's semantics seam. `raster` renders
 * real pixels through the real renderer with the corpus font registered. `ops:*` is a census of the
 * decoded document, named through the generated AndroidX inventory so `DRAW_RECT` reports as
 * `DrawRect` without a translation table that could drift.
 *
 * What remains unobserved is the four **transient-event** channels — `records:glyph_runs`,
 * `records:anchor_runs`, `draw_log:commands`, `trace:branches`. Those are not state a probe can
 * read after the fact: once the paint returns there is nothing left to query, so capturing them
 * needs the player to surface each event as it happens. They report [Observation.NotImplemented],
 * which the runner scores as a failure — the guide's instruction, and the honest answer.
 */
public class CmpEngine(specDir: File) : ConformanceEngine {
  override val name: String = "cmp"

  /**
   * The player's version, from the build rather than from a manifest.
   *
   * `Package.getImplementationVersion()` reads a JAR manifest, and a Gradle test runs against class
   * directories -- so it was null on every run and every published score recorded this player as
   * `dev`. The Gradle task passes the real version instead; `dev` remains the answer only for a run
   * launched without it.
   */
  override val version: String =
    System.getProperty("rc.player.version")?.takeIf { it.isNotBlank() } ?: "dev"

  private val typefaces = AhemTypefaces(corpusFont(specDir))

  @OptIn(ExperimentalTestApi::class)
  override fun <T> withSession(gold: Gold, block: (ConformanceSession) -> T): T {
    val surface = surfaceSize(gold)
    val test =
      SkikoComposeUiTest(
        width = surface.width,
        height = surface.height,
        effectContext = SixtyHertzFrames,
        density = Density(gold.parameters.floatOr("density", 1f)),
      )
    // `runTest` owns the composition for the duration of the block and closes the scene after it,
    // which is why the engine SPI hands the session to a caller-supplied block rather than
    // returning something closeable: there is no point at which a session outlives its host.
    var outcome: Result<T>? = null
    test.runTest { outcome = runCatching { block(CmpSession(this, gold, typefaces)) } }
    return checkNotNull(outcome) { "the ${gold.name} session never ran" }.getOrThrow()
  }
}

/**
 * The surface the whole timeline has to fit in.
 *
 * Every viewport the gold will ever ask for, because the surface cannot grow once the host is
 * constructed. Missing a resize here does not fail loudly — it silently clips the frame — so both
 * the `resize` step and the `resize` trigger are counted.
 */
private fun surfaceSize(gold: Gold): IntSize {
  var width = gold.parameters.intOr("width", 400)
  var height = gold.parameters.intOr("height", 400)
  gold.timeline.forEach { step ->
    when (step.kind) {
      "resize" -> {
        width = maxOf(width, step.int("width", 0))
        height = maxOf(height, step.int("height", 0))
      }
      "trigger" -> {
        val trigger = step.obj("trigger") ?: return@forEach
        if ((trigger["type"] as? JsonPrimitive)?.content != "resize") return@forEach
        width = maxOf(width, trigger.floatOr("width", 0f).toInt())
        height = maxOf(height, trigger.floatOr("height", 0f).toInt())
      }
    }
  }
  return IntSize(width, height)
}

// `scene` is internal compose-ui API. That is acceptable in a measurement harness pinned to one
// Compose version: if it moves, this lane fails to compile rather than silently measuring something
// else.
@OptIn(ExperimentalTestApi::class, InternalComposeUiApi::class)
private class CmpSession(
  private val test: SkikoComposeUiTest,
  private val gold: Gold,
  typefaces: AhemTypefaces,
) : ConformanceSession {

  private val document: RcDocument = RcDocumentCodec.decode(gold.documentBytes())

  /**
   * The document after linking, which is also after macro and loop *expansion*.
   *
   * That expansion is the point for the census probes: the corpus counts what a document resolves
   * to, so a `foreach` over three items reports three draws and a referenced block included twice
   * reports its contents twice. The flat decoded list in [document] is the unexpanded form and
   * answers a different question.
   */
  private val linked = runCatching { RcDocumentLinker.link(document) }.getOrNull()

  private var width = gold.parameters.intOr("width", 400)
  private var height = gold.parameters.intOr("height", 400)

  /** Explicit theme, when a `theme` step has selected one. Light `-3`, dark `-2`, normal `-1`. */
  private var theme by mutableStateOf(RcPlayerTheme.System)

  /**
   * Bumped to force the player to be composed afresh.
   *
   * `clock_snapshot` is the one step that needs it: the clock is consulted at *construction*, so
   * repainting an existing document would not re-derive the values and the run would silently
   * compare the same instant at every snapshot (guide §8).
   */
  private var generation by mutableStateOf(0)

  /**
   * The wall clock the player reads. The system clock until a `clock_snapshot` freezes it; kept
   * frozen afterwards, because later steps are measured against the same snapshot.
   */
  /**
   * Text runs the player reported, each stamped with the frame that drew it.
   *
   * The corpus's text records are transient: they describe a paint, not state that outlives it. A
   * frame that does not redraw a canvas leaves what it last drew on screen, so the runs that answer
   * a probe are those of the latest frame that drew any.
   */
  private val textRuns = mutableListOf<Pair<Int, RcTextRun>>()
  private var frameStamp = 0
  /** The last frame the player began drawing, so an empty frame replaces the previous runs. */
  private var drawnFrame = -1

  /**
   * Each conditional's latest evaluation, as the player made it. Keyed by identity: two identical
   * conditionals are equal as data but are still two branches.
   */
  private val branchEvaluations = IdentityHashMap<RcConditionalOperations, RcBranch>()

  private val drawObserver =
    object : RcDrawObserver {
      override fun onTextRun(run: RcTextRun) {
        textRuns += frameStamp to run
      }

      override fun onFrame() {
        drawnFrame = frameStamp
      }

      override fun onConditional(branch: RcBranch) {
        branchEvaluations[branch.operation] = branch
      }
    }

  /** Whether each gesture step landed on something that handles it, by step id. */
  private val handled = mutableMapOf<String, Boolean>()

  /** Host actions the document dispatched, in order — what the host's action callback received. */
  private val hostActions = mutableListOf<JsonObject>()

  /** Where the current gesture went down on a scroll container, until its first drag. */
  private var downPoint: Offset? = null

  /**
   * How far the pointer runs ahead of the positions the corpus names, for the rest of a drag.
   *
   * The reference harness hands a drag straight to the document (`CoreDocument.touchDrag`), so
   * content follows the finger from its first pixel. A Compose player recognises a drag the way the
   * platform does: nothing scrolls until the pointer has moved `touchSlop`, and only the movement
   * past it scrolls. The corpus measures the second part — how the document answers a drag — so the
   * lane pays the recognizer's slop up front, in the drag's own direction, rather than asking the
   * player to drop platform gesture recognition. Recorded in `RC_CONFORMANCE_PUSHBACK.md` §18.
   */
  private var slopAllowance = Offset.Zero

  private fun slopAllowance(travel: Offset): Offset {
    val distance = travel.getDistance()
    if (distance == 0f) return Offset.Zero
    return travel * (viewConfiguration.touchSlop / distance)
  }

  /** The gesture timeouts the player itself uses, read from the composition. */
  private lateinit var viewConfiguration: ViewConfiguration

  /**
   * The reference harness's wall clock, in epoch milliseconds (§3). It is not the machine's: the
   * generator binds `RemoteClock` to its own timeline, holding it at one second before
   * `base_time_millis` through the warm-up paints and walking it from `base_time_millis` through a
   * frame sequence. Anything that latches a wall-clock instant — the marquee's first paint — only
   * lines up with the corpus on that same axis.
   */
  private var harnessMillis = WARM_UP_MILLIS

  /** AndroidX's `setAnimationEnabled`, as the reference harness sets it. */
  private var layoutAnimations by mutableStateOf(true)

  private var timeSource: RcTimeSource = HarnessClock { harnessMillis }
  private val clock = FrozenOrSystem { timeSource }

  /**
   * Milliseconds the **current composition** has been advanced by, which is what the player sees.
   *
   * The player rebases: it records the first frame it is given as its origin and reports elapsed
   * time relative to that, per document. So the absolute value of `mainClock.currentTime` is not
   * observable and only the delta since the last rebuild matters — which is why this resets to zero
   * with [generation] rather than tracking the clock.
   */
  private var elapsedMillis = 0L

  /**
   * The document's animation time, in seconds, set the way the reference harness sets it: one
   * sixtieth of a second per frame, a step's `advance_millis` exactly, and a paint's
   * `animation_time_seconds` as given. The test clock cannot carry it — its frame is 16 ms, and it
   * rounds every advance up to whole frames — so it reaches the player through
   * `LocalRcAnimationClock`, while layout transitions keep running on the test clock.
   */
  private var animationSeconds by mutableDoubleStateOf(0.0)

  /** The reference time the `advance_time` steps since the last other step have moved. */
  private val referenceFrames = ReferenceFrames()

  init {
    // Deterministic from the first frame: nothing may advance the clock except this engine.
    test.mainClock.autoAdvance = false
    test.scene.size = IntSize(width, height)
    test.setContent {
      CompositionLocalProvider(
        LocalRcInspection provides true,
        // Per gold: the closed-form model and a real text stack agree on a single-line run and
        // disagree on line breaking (§2.3), so a gold measured with the real stack must not be
        // replayed through the model.
        LocalRcAhemTextMetrics provides (gold.textMetrics == "ahem"),
        LocalRcTimeSource provides clock,
        LocalRcAnimationClock provides { animationSeconds.toFloat() },
        LocalRcLayoutAnimations provides layoutAnimations,
        LocalRcDrawObserver provides drawObserver,
      ) {
        viewConfiguration = LocalViewConfiguration.current
        key(generation) {
          // `fillMaxSize()` is load-bearing. The player's raw-document path paints into a `Canvas`
          // sized by the modifier the host supplies; with the default `Modifier` that canvas
          // measures 0x0, and anything sized *from* the `DrawScope` — canvas-drawn text especially
          // — lays out into nothing while explicitly positioned draws still land. The result looks
          // like a partial render rather than a misconfigured harness.
          RcComposePlayer(
            document,
            Modifier.fillMaxSize(),
            theme = theme,
            typefaces = typefaces,
            onEvent = ::recordEvent,
          )
        }
      }
    }
    test.waitForIdle()
  }

  override fun execute(step: Step, onCapture: (String) -> Unit) {
    // The reference turns animation off for a step that declines it and never back on
    // (`setAnimationEnabled(false)` ahead of its resize sweep), so neither does the lane.
    if (!step.bool("animation_enabled", true)) layoutAnimations = false
    // A step that paints with frames of its own is the reference's "now": the advances that follow
    // count their frames from it. An advance continues the count, and so does a gesture, which is
    // painted without moving the clock (see `afterGesture`).
    if (step.kind != "advance_time" && step.kind !in SAME_TIME_GESTURES) referenceFrames.anchor()
    when (step.kind) {
      "paint" -> paintStep(step)
      "resize" -> resize(step.int("width", width), step.int("height", height), step.frames)
      // `settle` runs nothing by definition (§3): a terminal marker so a check can bind to "after
      // everything". Treating it as unsupported would fail its checks as STEP_NOT_RUN.
      "settle" -> Unit
      "theme" -> themeStep(step)
      "advance_time" -> {
        val millis = step.int("advance_millis", 0).toLong()
        advanceFrames(referenceFrames.advance(millis))
        animationSeconds += millis / MILLIS_PER_SECOND
        paintAtSameTime(step.frames.coerceAtLeast(1))
      }
      "time" -> paintAt(step.float("seconds"), step.frames, step.bool("measure", true))
      "frame_sequence" -> frameSequence(step, onCapture)
      "trigger" -> trigger(step)
      "click",
      "doubleClick" -> {
        val point = Offset(step.float("x") ?: 0f, step.float("y") ?: 0f)
        handled[step.id] = handlesAt(point, SemanticsActions.OnClick)
        repeat(if (step.kind == "doubleClick") 2 else 1) { press(point, release = true) }
        afterGesture(step)
      }
      // A long press is a press *held* past the long-press timeout; releasing at once, as this
      // used to, is a click.
      "longPress" -> {
        val point = Offset(step.float("x") ?: 0f, step.float("y") ?: 0f)
        handled[step.id] = handlesAt(point, SemanticsActions.OnLongClick)
        press(point, release = false)
        advanceBy(viewConfiguration.longPressTimeoutMillis + FRAME_MILLIS)
        test.waitForIdle()
        touch { up() }
        afterGesture(step)
      }
      "touch_down" -> {
        val point = Offset(step.float("x") ?: 0f, step.float("y") ?: 0f)
        // Only a scroll container recognises a drag; a touch expression reads the raw pointer.
        downPoint = point.takeIf { handlesAt(it, SemanticsActions.ScrollBy) }
        slopAllowance = Offset.Zero
        press(point, release = false)
        afterGesture(step)
      }
      "touch_drag" -> {
        val point = Offset(step.float("x") ?: 0f, step.float("y") ?: 0f)
        downPoint?.let { down ->
          slopAllowance = slopAllowance(point - down)
          downPoint = null
        }
        touch { moveTo(point + slopAllowance) }
        afterGesture(step)
      }
      // A touch-up names where the pointer is lifted (§3); lifting wherever the last drag left it
      // reported the drag's position as the release point.
      "touch_up" -> {
        val x = step.float("x")
        val y = step.float("y")
        touch {
          // Lifted *at* the named point: the pointer is repositioned without a move event, so a
          // drag handler sees only the release, as it does from a reference `ACTION_UP` there.
          if (x != null && y != null) updatePointerTo(0, Offset(x, y) + slopAllowance)
          up()
        }
        afterGesture(step)
      }
      "clock_snapshot" -> clockSnapshot(step)
      else -> throw UnsupportedStepKind(step.kind)
    }
  }

  private fun paintStep(step: Step) {
    paintAt(step.float("animation_time_seconds"), step.frames, step.bool("measure", true))
  }

  /**
   * Paints with the document's animation time pinned to [seconds], when the step names one.
   *
   * The reference harness sets the time and then draws, so every frame of the step reads exactly
   * that value — and a step that names a time draws even when it declines a measure, since the time
   * is the point of it.
   */
  private fun paintAt(seconds: Float?, frames: Int, measure: Boolean) {
    if (seconds == null) return paint(frames, measure)
    advanceTo((seconds * MILLIS_PER_SECOND).toLong())
    repeat(frames.coerceAtLeast(1)) {
      test.waitForIdle()
      advanceFrame()
      animationSeconds = seconds.toDouble()
    }
    test.waitForIdle()
  }

  private fun themeStep(step: Step) {
    theme =
      when (step.int("theme", -1)) {
        LIGHT_THEME -> RcPlayerTheme.Light
        DARK_THEME -> RcPlayerTheme.Dark
        else -> RcPlayerTheme.System
      }
    paint(step.frames)
  }

  private fun resize(newWidth: Int, newHeight: Int, frames: Int) {
    if (newWidth != width || newHeight != height) {
      width = newWidth
      height = newHeight
      test.scene.size = IntSize(width, height)
    }
    paint(frames)
  }

  /**
   * A `trigger` is a one-shot stimulus followed by a single measure/paint (§3).
   *
   * Only `resize` and `click` triggers appear in the corpus; anything else throws rather than being
   * silently treated as a no-op, which would turn the step's checks into false passes.
   */
  private fun trigger(step: Step) {
    val trigger = step.obj("trigger") ?: throw UnsupportedStepKind("trigger(no payload)")
    fun number(key: String): Float? = (trigger[key] as? JsonPrimitive)?.content?.toFloatOrNull()
    when ((trigger["type"] as? JsonPrimitive)?.content) {
      "resize" ->
        resize(number("width")?.toInt() ?: width, number("height")?.toInt() ?: height, frames = 1)
      "click" -> {
        press(Offset(number("x") ?: 0f, number("y") ?: 0f), release = true)
        paint(frames = 1)
      }
      else -> throw UnsupportedStepKind("trigger(${trigger["type"]})")
    }
  }

  /**
   * Paints frames `0…total_frames`, walking the clock from the declared base and snapshotting each
   * frame the step names.
   *
   * The `capture` list is the point of the step. Checks bind to `frame_<n>`, where `n` is the frame
   * *number* rather than its index in the list, so a capture of `[0, 5, 10, 18]` answers to
   * `frame_0`, `frame_5`, `frame_10` and `frame_18`.
   *
   * Each frame is exactly **one** frame of the test clock, and frame 0 is the frame the previous
   * step left. Walking a millisecond target instead — `base + n * 1000 / 60` — does not do that:
   * `mainClock.advanceTimeBy` rounds every delta *up* to whole frames, so a 17 ms step runs two,
   * and a particle system that moves once per frame drifted +1, +2, +2, +1, +2 against the corpus's
   * one step per capture. `base_time_millis` is the reference clock's reading at frame 0, and only
   * deltas are observable here (see [elapsedMillis]); jumping the clock to it ran every
   * resize-triggered layout animation to completion before its first capture.
   */
  private fun frameSequence(step: Step, onCapture: (String) -> Unit) {
    val capture = step.ints("capture")
    val baseMillis = step.float("base_time_millis")?.toLong()
    for (frame in 0..step.int("total_frames", 0)) {
      // The reference restarts the sequence's animation time at zero and walks its wall clock from
      // the base, both a sixtieth of a second a frame — set before the frame is drawn, since the
      // frame is what reads them.
      if (baseMillis != null) {
        animationSeconds = frame / FRAMES_PER_SECOND
        harnessMillis = baseMillis + (frame * MILLIS_PER_SECOND / FRAMES_PER_SECOND).roundToLong()
      }
      if (frame > 0) advanceFrame()
      if (baseMillis != null) animationSeconds = frame / FRAMES_PER_SECOND
      test.waitForIdle()
      if (frame in capture) onCapture("frame_$frame")
    }
  }

  /**
   * Rebuilds the document against a frozen **wall** clock, then paints (§3).
   *
   * The corpus writes the clock three ways — an instant (`timestamp_millis`), a time of day
   * (`hour`/`minute`/`second`), or seconds into the day (`continuous_seconds`) — and all three are
   * wall-clock readings. They reach the player through `LocalRcTimeSource`, the clock
   * `TimeAttribute` and the calendar variables read. Advancing the animation clock instead, as this
   * used to, left every one of them on the machine's real time: the two snapshots of
   * `clock_analog_hands` reported identical hands.
   *
   * The corpus does not name a zone; UTC is the one that makes `fixedTimestamp` in the gold's own
   * parameters agree with its expected calendar fields.
   */
  private fun clockSnapshot(step: Step) {
    val clock = step.obj("clock") ?: throw UnsupportedStepKind("clock_snapshot(no clock)")
    fun number(key: String): Double? = (clock[key] as? JsonPrimitive)?.content?.toDoubleOrNull()
    val epochMillis =
      number("timestamp_millis")?.toLong()
        ?: number("continuous_seconds")?.let { (it * MILLIS_PER_SECOND).toLong() }
        ?: run {
          val hour = number("hour") ?: throw UnsupportedStepKind("clock_snapshot($clock)")
          val seconds = hour * 3_600 + (number("minute") ?: 0.0) * 60 + (number("second") ?: 0.0)
          (seconds * MILLIS_PER_SECOND).toLong()
        }
    timeSource = FrozenUtcClock(epochMillis)
    rebuild()
    paint(frames = 2)
  }

  /**
   * The measure/paint that follows a gesture, unless the step declines it.
   *
   * `repaint: false` is honoured because the post-gesture repaint clears the transient
   * touch-coordinate slots (13 = x, 14 = y) that the interactivity checks read — repainting anyway
   * makes those checks compare against cleared values (§3).
   */
  /**
   * Whether a gesture at [point] lands on something that handles it (§4.2 `trace:handled`).
   *
   * Read, like the tree, from the unmerged semantics: a component that reacts to a click publishes
   * the click action, and the one under the pointer is the one a hit test reaches. Taken before the
   * gesture, because what the gesture does can move or remove the very node it hit. A click that
   * only accessibility services can trigger has no pointer handler, so it does not count.
   */
  private fun handlesAt(point: Offset, action: SemanticsPropertyKey<*>): Boolean {
    fun handles(node: SemanticsNode): Boolean =
      action in node.config &&
        !(action == SemanticsActions.OnClick &&
          node.config.getOrElseNullable(RcAccessibilityOnlyClickKey) { false } == true)
    fun bounds(node: SemanticsNode): Rect =
      handlerHitBounds(
        action,
        node.config.getOrElseNullable(RcPressBoundsKey) { null },
        node.boundsInRoot,
      )
    fun hit(node: SemanticsNode): Boolean =
      (node.layoutInfo.isPlaced && handles(node) && bounds(node).contains(point)) ||
        node.children.any(::hit)
    return semanticsRoot()?.let(::hit) ?: false
  }

  private fun recordEvent(event: RcPlayerEvent) {
    val (name, value) =
      when (event) {
        is RcPlayerEvent.HostNamedAction -> event.name to event.value.toJson()
        is RcPlayerEvent.HostAction -> event.actionId.toString() to JsonNull
        is RcPlayerEvent.HostActionMetadata ->
          event.actionId.toString() to JsonPrimitive(event.metadata)
        else -> return
      }
    hostActions += buildJsonObject {
      put("name", JsonPrimitive(name))
      put("value", value)
    }
  }

  private fun RcHostActionValue.toJson(): JsonElement =
    when (this) {
      RcHostActionValue.None -> JsonNull
      is RcHostActionValue.FloatValue -> JsonPrimitive(value)
      is RcHostActionValue.IntegerValue -> JsonPrimitive(value)
      is RcHostActionValue.TextValue -> JsonPrimitive(value)
      is RcHostActionValue.FloatListValue -> value.toFloatArray().toJsonArray()
    }

  private fun afterGesture(step: Step) {
    // Delivery first, whatever the step says about repainting: Compose hands a tap to its gesture
    // detector's coroutine, so `clickable`'s `onClick` has not run when the injection returns.
    // Settling runs it without moving the clock — `repaint: false` declines a paint, not the
    // click.
    test.waitForIdle()
    val advance = step.int("advance_millis", 0)
    if (advance > 0) advanceBy(advance.toLong())
    // The reference repaints at the time of the gesture. A frame of the test clock moved every
    // animation already running on by a frame the reference does not have — two with the frame the
    // count used to anchor at — so an exit a click interrupted, or a fade still running through a
    // later click, came out a frame or two early for each click it lived through
    // (`lean_vis_invisible_roundtrip`'s `vi8_ep` at 2300). Painted at the same time, the change is
    // composed and what it starts is handed its first frame at the gesture's own time.
    if (step.bool("repaint", true)) {
      paintAtSameTime(GESTURE_PAINT_FRAMES)
      referenceFrames.paintedAtSameTime()
    }
    // A gesture that moved the clock — a long press held past its timeout, a drag given time to
    // fling — starts the count again, from the time it was painted at.
    if (advance > 0 || step.kind !in SAME_TIME_GESTURES) {
      referenceFrames.anchor(painted = step.bool("repaint", true))
    }
  }

  /**
   * Runs [frames] frames at the test clock's current time, as the reference paints: its paints
   * after an advance or a gesture all draw at the time it has reached.
   *
   * `mainClock` cannot do that — every frame it runs moves the clock 16 ms, and with it every
   * Compose animation the player has running — so the frames are driven on the host's frame
   * recomposer directly, at the time the clock already reads. An animation reads no time passing on
   * them; a change they compose starts its animations at that time, on the second.
   */
  private fun paintAtSameTime(frames: Int) {
    val frameTimeNanos = test.mainClock.currentTime * NANOS_PER_MILLI
    repeat(frames) {
      test.waitForIdle()
      frameStamp += 1
      test.runOnUiThread { frameRecomposer.performFrame(frameTimeNanos) }
    }
    test.waitForIdle()
  }

  /**
   * The host's frame recomposer: what `SkikoComposeUiTest`'s render loop drives a frame through,
   * and the only way to run one without moving `mainClock`. Private to the test host, so read
   * reflectively — like [test]'s `scene`, acceptable in a harness pinned to one Compose version,
   * and a missing field fails the lane loudly rather than measuring something else.
   */
  private val frameRecomposer: FrameRecomposer by lazy {
    val field = SkikoComposeUiTest::class.java.getDeclaredField("frameRecomposer")
    field.isAccessible = true
    field.get(test) as FrameRecomposer
  }

  private fun press(point: Offset, release: Boolean) {
    touch {
      down(point)
      if (release) up()
    }
  }

  /**
   * Dispatches a touch sequence at the root.
   *
   * The root rather than a matched node: the corpus addresses gestures in viewport coordinates, and
   * the root's bounds are the viewport, so a position needs no translation. Pointer state survives
   * between calls, which is what lets `touch_down` / `touch_drag` / `touch_up` be three steps.
   */
  private fun touch(block: TouchInjectionScope.() -> Unit) {
    test.onRoot().performTouchInput(block)
  }

  /**
   * Discards the player and composes it again, restarting its animation origin.
   *
   * The frame after the bump is what the new player records as its origin, so it is rendered before
   * the clock moves again — otherwise the rebuild would start already advanced.
   */
  private fun rebuild() {
    generation += 1
    test.waitForIdle()
    elapsedMillis = 0L
    animationSeconds = 0.0
  }

  /**
   * Paints [frames] frames, advancing the clock by one frame each (§3). The paints after an advance
   * or a gesture do not come here: they draw at the time already reached ([paintAtSameTime]).
   */
  private fun paint(frames: Int, measure: Boolean = true) {
    if (!measure && frames == 0) return
    repeat(frames.coerceAtLeast(1)) {
      test.waitForIdle()
      advanceFrame()
    }
    test.waitForIdle()
  }

  private fun advanceFrame() {
    frameStamp += 1
    val before = test.mainClock.currentTime
    test.mainClock.advanceTimeByFrame()
    elapsedMillis += test.mainClock.currentTime - before
    animationSeconds += 1.0 / FRAMES_PER_SECOND
  }

  /** Runs [count] whole frames of the test clock, without painting a step's frames. */
  private fun advanceFrames(count: Int) {
    if (count <= 0) return
    frameStamp += 1
    test.mainClock.advanceTimeBy(count * FRAME_MILLIS)
    elapsedMillis += count * FRAME_MILLIS
  }

  /** Advances to [targetMillis] since this composition's first frame, if it is still ahead. */
  private fun advanceTo(targetMillis: Long) {
    advanceBy(targetMillis - elapsedMillis)
  }

  private fun advanceBy(millis: Long) {
    if (millis <= 0L) return
    frameStamp += 1
    test.mainClock.advanceTimeBy(millis)
    elapsedMillis += millis
    animationSeconds += millis / MILLIS_PER_SECOND
  }

  // ------------------------------------------------------------------ probes

  override fun observe(check: Check): Observation =
    when (check.key) {
      "tree" -> Observation.Value(tree())
      "raster" -> raster()
      "float" -> scalar(check) { id -> readFloat(id) }
      "int" -> scalar(check) { id -> state()?.integer(id)?.let(::JsonPrimitive) }
      // §4.2: ARGB as an *unsigned* 32-bit integer, so 0xFFFF0000 reports as 4294901760 rather than
      // as the negative Int the same bits mean on the JVM.
      "color" ->
        scalar(check) { id -> state()?.color(id)?.let { JsonPrimitive(it.toUInt().toLong()) } }
      "text" -> scalar(check) { id -> state()?.text(id)?.let(::JsonPrimitive) }
      // A constant matrix is asserted at its **declared** size — 9 for a 3x3, 16 for a 4x4 (§4.2) —
      // and the declaration is the only place that size survives: the runtime stores every matrix
      // in
      // a 4x4 slot, so reading it back reports sixteen numbers for a 3x3 that never had them.
      "matrix" ->
        scalar(check) { id ->
          document.operations
            .filterIsInstance<RcMatrixConstant>()
            .firstOrNull { it.id == id }
            ?.values
            ?.map { it.value }
            ?.toFloatArray()
            ?.toJsonArray() ?: state()?.matrixValues(id)?.toJsonArray()
        }
      // A bare `float_array` is the list's current contents, the same as `:dynamic`.
      "float_array",
      "float_array:dynamic" -> scalar(check) { id -> state()?.floatValues(id)?.toJsonArray() }
      // The *stored* list, as written, against `float_array:dynamic`'s *computed* one (§4.2).
      "float_array:data" ->
        scalar(check) { id ->
          document.operations
            .filterIsInstance<RcFloatList>()
            .firstOrNull { it.id == id }
            ?.values
            ?.map { it.value }
            ?.toFloatArray()
            ?.toJsonArray()
            // A `DynamicFloatList` stores nothing on the wire; its storage is what the document's
            // `UpdateDynamicFloatList` writes left in it.
            ?: document.operations
              .filterIsInstance<RcDynamicFloatList>()
              .firstOrNull { it.id == id }
              ?.let { state()?.floatValues(id)?.toJsonArray() }
        }
      "particles" -> particles(check)
      // The header is `HEADER`, opcode 0 — an operation on the wire like any other. This player's
      // model hoists it into `RcDocument.header` and leaves `operations` to the rest, so the
      // decoded
      // list is always one short of the count AndroidX reports. Adding it back is a difference in
      // where the header is *kept*, not in what was read.
      // Top-level operations, header included. A container holds its children rather than sitting
      // beside them, which is why this counts linked nodes and not the flat decoded list.
      // Top-level operations, header included. Linking supplies the nesting — a container holds its
      // children rather than sitting beside them — and the expansion it performs is what the corpus
      // counts. A macro *definition* is not part of that result: it is consumed by the expansion it
      // drives, so the reference counts the call sites and not the template.
      "ops:count" ->
        Observation.Value(
          JsonPrimitive(
            (linked?.operations?.count { !it.isMacroDefinition() } ?: document.operations.size) +
              declarationsExpansionConsumes() +
              1,
          ),
        )
      "ops:present",
      "ops:absent" -> Observation.Value(classNames().distinct().toJsonArray())
      // "Exact per-class counts" (CONFORMANCE_FORMAT.md): a class the document does not contain
      // has a count of 0, as the format's own `"DrawCircle": 0` example says. The census only
      // names classes that occur, so each class the gold asks about and the census lacks is 0.
      "ops:counts" -> {
        val counts = classNames().groupingBy { it }.eachCount()
        val asked = (check.expect as? JsonObject)?.keys.orEmpty()
        Observation.Value(
          buildJsonObject {
            counts.forEach { (n, c) -> put(n, JsonPrimitive(c)) }
            asked.filter { it !in counts }.forEach { put(it, JsonPrimitive(0)) }
          },
        )
      }
      // The document root is the container, not one of the components in it: the reference counts
      // `loom_id_remapping_tiers`' four macro-expanded boxes and not the `RootLayoutComponent` they
      // sit in, while the tree probe does report the root.
      "ops:component_count" ->
        Observation.Value(JsonPrimitive(components().count { it.kind != ROOT_COMPONENT_KIND }))
      "ops:distinct_ids" -> {
        val ids = components().map { it.id }
        Observation.Value(JsonPrimitive(ids.distinct().size == ids.size))
      }
      // Component *class names* (§4.2) — the drawing operations, not every operation in the
      // document. Returning the whole census made a document with four draws report eight entries.
      "records:components" -> Observation.Value(drawnComponents().toJsonArray())
      "draw_log:commands" -> Observation.Value(drawLog().toJsonArray())
      // The guide files these among the long tail, and describes them accurately: they are
      // decoded-operation field reads, not observations of a running player. Nothing here needs the
      // renderer, so nothing here needs a hook in it.
      // A path reaches the cache three ways on the wire: as a `DATA_PATH` resource, and as the
      // `PATH_CREATE` / `PATH_APPEND` pair `path_create_and_append` declares its path with. The
      // probe is a decoded-document read, so it has to know all three carriers; reading only
      // `RcPathData` reported an empty cache for a document that plainly declares path 10.
      "records:paths" ->
        Observation.Value(
          presenceObject(
            buildSet {
              document.operations.filterIsInstance<RcPathData>().forEach { add(it.id) }
              document.operations.filterIsInstance<RcPathCreate>().forEach { add(it.id) }
              document.operations.filterIsInstance<RcPathAppend>().forEach { add(it.id) }
            },
          ),
        )
      "records:tweens" -> Observation.Value(presenceMap<RcPathTween> { it.outId })
      "trace:handled" ->
        handled[check.at]?.let { Observation.Value(JsonPrimitive(it)) }
          ?: Observation.NotImplemented
      "trace:host_actions" -> Observation.Value(JsonArray(hostActions.toList()))
      "records:anchor_runs",
      "relation:anchor_runs" -> Observation.Value(anchorRuns())
      "records:glyph_runs" -> Observation.Value(glyphRuns())
      "ops:total_glyphs" ->
        Observation.Value(JsonPrimitive(latestTextRuns().sumOf { it.glyphCount }))
      "trace:branches" -> branches()?.let(Observation::Value) ?: Observation.NotImplemented
      "records:animation_specs" ->
        Observation.Value(
          buildJsonArray {
            document.operations.filterIsInstance<RcAnimationSpec>().forEach { add(it.toRecord()) }
          },
        )
      "records:component_bindings" -> Observation.Value(componentBindings())
      "records:impulses" ->
        Observation.Value(
          buildJsonArray {
            document.operations.filterIsInstance<RcImpulseStart>().forEach { impulse ->
              add(
                buildJsonObject {
                  put("duration", JsonPrimitive(impulse.duration.value))
                  put("startAt", JsonPrimitive(impulse.startAt.value))
                },
              )
            }
          },
        )
      // Names only — the bound values live in the compiled program, which is what the corpus says
      // it asserts (§4.2).
      "records:uniforms" ->
        Observation.Value(
          buildJsonObject {
            document.operations.filterIsInstance<RcShaderData>().forEach { shader ->
              put(
                shader.shaderId.toString(),
                buildJsonObject {
                  (shader.floatUniforms.keys + shader.intUniforms.keys + shader.bitmapUniforms.keys)
                    .forEach { put(it, JsonPrimitive(true)) }
                },
              )
            }
          },
        )
      "records:semantics" ->
        Observation.Value(
          buildJsonArray {
            document.operations.filterIsInstance<RcAccessibilitySemantics>().forEach { semantics ->
              add(
                buildJsonObject {
                  put("contentDescriptionId", JsonPrimitive(semantics.contentDescriptionId))
                  put("role", JsonPrimitive(semantics.role))
                  put("textId", JsonPrimitive(semantics.textId))
                  put("stateDescriptionId", JsonPrimitive(semantics.stateDescriptionId))
                  put("mode", JsonPrimitive(semantics.mode))
                  put("enabled", JsonPrimitive(semantics.enabled))
                  put("clickable", JsonPrimitive(semantics.clickable))
                },
              )
            }
          },
        )
      else -> Observation.NotImplemented
    }

  /**
   * The unmerged semantics root, or null before the first frame.
   *
   * Unmerged because the merged tree folds a subtree's properties into its nearest merging
   * ancestor, which would collapse several of the player's components into one node.
   */
  private fun semanticsRoot(): SemanticsNode? = runCatching {
    test.onRoot(useUnmergedTree = true).fetchSemanticsNode()
  }
    .getOrNull()

  /**
   * Every component the player published, with its nesting depth.
   *
   * Read from the **unmerged** tree: the merged one folds a subtree's properties into its nearest
   * merging ancestor, which would collapse several components into one entry. Depth counts only
   * nodes that carry a component id, so the intermediate layout nodes a manager builds for its own
   * measuring — and the player's `Content` wrappers, which AndroidX's tree has no entry for — do
   * not inflate it.
   */
  private fun components(): List<Component> {
    val out = mutableListOf<Component>()

    fun walk(node: SemanticsNode, depth: Int, parent: Offset?) {
      val id = node.config.getOrElseNullable(RcComponentIdKey) { null }
      if (id != null) {
        val kind = node.config.getOrElseNullable(RcComponentKindKey) { "" } ?: ""
        out += Component(node, id, kind, depth, parent ?: Offset.Zero)
      }
      val childDepth = if (id == null) depth else depth + 1
      // Children are reported relative to their parent's *content* origin, not its outer box.
      // §2.7: `x`/`y` carry only the layout manager's assignment, so a padded child reports 0 and
      // the padding shows up as the parent being larger — which it already is, because the
      // component's semantics node sits outside the padding.
      // A scrolled container draws its children under a translation, and §2.7 keeps that out of
      // `x`/`y` — the offset is reported as `scroll_x`/`scroll_y` instead. Adding it to the parent
      // origin is what takes it back out of every descendant's position.
      val childParent =
        if (id == null) parent
        else
          node.positionInRoot +
            (node.config.getOrElseNullable(RcContentInsetKey) { null } ?: Offset.Zero) +
            (node.config.getOrElseNullable(RcScrollOffsetKey) { null } ?: Offset.Zero)
      node.children.forEach { walk(it, childDepth, childParent) }
    }

    semanticsRoot()?.let { walk(it, 0, null) }

    // One component can appear twice. `FitBox` measures through a `SubcomposeLayout` with an
    // intrinsics *probe* slot and a content slot, and both compose the same child — so the child
    // publishes two semantics nodes under one component id, and the probe's is never placed. Taking
    // whichever came last reported the probe's zeroes as the component's geometry, which reads as a
    // layout collapse rather than as the measurement artefact it is.
    //
    // `isPlaced` is the discriminator, and it is the right one: a measurement that was never placed
    // is not where the component is.
    return out
      .groupBy { it.id }
      .values
      .map { candidates ->
        candidates.firstOrNull { it.node.layoutInfo.isPlaced } ?: candidates.first()
      }
  }

  /**
   * One published component: the semantics node, its id, its kind, its depth, and its parent's
   * origin.
   */
  private class Component(
    val node: SemanticsNode,
    val id: Int,
    val kind: String,
    val depth: Int,
    val parentOrigin: Offset,
  )

  /**
   * The live document state, published once on the player's root.
   *
   * Found by walking rather than assuming the root semantics node carries it: the player's root
   * component sits under whatever the host wrapped it in.
   */
  private fun state(): RcPlayerState? {
    fun find(node: SemanticsNode): RcPlayerState? =
      node.config.getOrElseNullable(RcDocumentStateKey) { null }
        ?: node.children.firstNotNullOfOrNull(::find)
    return semanticsRoot()?.let(::find)
  }

  /**
   * Reads float slot [id], or null when the document has no such slot.
   *
   * A slot reference on the wire is a NaN-encoded word rather than a plain index, so this builds
   * one the way the decoder would. `integer` is the presence test: the state stores a float and its
   * truncation together, so a slot that holds nothing answers null there — whereas `resolve` would
   * return the word's own NaN payload, which is a number, and would compare as a real observation
   * of a slot that does not exist.
   */
  private fun readFloat(id: Int): JsonElement? {
    val state = state() ?: return null
    if (state.integer(id) == null) return null
    return JsonPrimitive(state.resolve(RcFloatWord(NAN_SLOT_REFERENCE or id)))
  }

  /**
   * The tree in the corpus's encoding: ids ascending, positions **parent-relative**.
   *
   * Semantics reports position in root coordinates, which is the unambiguous form — several of this
   * player's layout managers wrap a child in an intermediate measuring node, so a child sits at
   * (0, 0) of its wrapper however far across the screen the wrapper was placed. Parent-relative is
   * recovered against the nearest enclosing *component*, which is what the corpus means by parent.
   */
  private fun tree(): JsonArray = buildJsonArray {
    components().sortedBy { it.id }.forEach { add(it.toJson()) }
  }

  private fun Component.toJson(): JsonObject = buildJsonObject {
    val position = node.positionInRoot
    // A component the layout never placed is gone, whatever its own visibility modifier says. That
    // is how a collapsible layout expresses "this child did not fit": it measures every child and
    // places only the ones it kept, so the dropped ones carry no visibility of their own and are
    // simply never positioned. Their pixels are already correct — the rasters on these golds pass —
    // so this reports what the player did rather than papering over it.
    //
    // It does not hide #198. There the *container* is placed and still paints its background, so
    // its
    // node keeps reporting VISIBLE and the gold keeps failing on exactly the node whose pixels are
    // wrong.
    val declared = node.config.getOrElseNullable(RcComponentVisibilityKey) { 1 } ?: 1
    val visibility = if (!node.layoutInfo.isPlaced) 0 else declared
    // §4.3: emitted only when non-zero, which is how the corpus encodes an unscrolled container.
    node.config
      .getOrElseNullable(RcScrollOffsetKey) { null }
      ?.let { offset ->
        if (offset.x != 0f) put("scroll_x", JsonPrimitive(offset.x))
        if (offset.y != 0f) put("scroll_y", JsonPrimitive(offset.y))
      }
    put("id", JsonPrimitive(id))
    put("kind", JsonPrimitive(node.config.getOrElseNullable(RcComponentKindKey) { "" }))
    put("depth", JsonPrimitive(depth))
    put("x", JsonPrimitive(position.x - parentOrigin.x))
    put("y", JsonPrimitive(position.y - parentOrigin.y))
    put("width", JsonPrimitive(node.size.width.toFloat()))
    put("height", JsonPrimitive(node.size.height.toFloat()))
    put("isGone", JsonPrimitive(visibility == 0))
    put(
      "visibility",
      JsonPrimitive(
        when (visibility) {
          0 -> "GONE"
          2 -> "INVISIBLE"
          else -> "VISIBLE"
        },
      ),
    )
  }

  /**
   * Reads a scalar slot addressed either by numeric id or by variable name (§4).
   *
   * Name resolution goes through the document's own `NamedVariable` table rather than a lookup this
   * runner maintains, so a name the document does not declare reports as unresolved instead of
   * quietly reading slot 0 — which exists, holds a plausible number, and would compare as a real
   * observation.
   */
  private fun scalar(check: Check, read: (Int) -> JsonElement?): Observation {
    val target = check.target ?: return Observation.NotImplemented
    val numeric = target.toIntOrNull()
    val id = numeric ?: state()?.namedVariable(target)?.id
    // A *named* target this document never declared is genuinely unobservable: there is no slot to
    // address. A *numeric* one is different — the slot was addressed and the document simply has
    // nothing there, which is an observation, and reporting it as "not implemented" would file a
    // player gap under the runner's. That conflation has already produced one wrong bug report in
    // this lane's history, so the two are kept apart here.
    if (id == null) return Observation.NotImplemented
    val value = read(id)
    return when {
      value != null -> Observation.Value(value)
      numeric != null -> Observation.Value(JsonNull)
      else -> Observation.NotImplemented
    }
  }

  /**
   * One simulation frame of a particle system.
   *
   * The corpus's `particles` checks carry **no target**: a gold that exercises particles defines
   * one system, so naming it would be redundant. The id therefore comes from the document — the
   * `ParticlesCreate` operation's own id, which is what the runtime keys its systems by. Falling
   * back to "not implemented" when a document defines none is right; guessing an id and reading the
   * empty list that comes back would report "no particles" as a real observation.
   */
  private fun particles(check: Check): Observation {
    val id =
      check.target?.toIntOrNull()
        ?: document.operations.filterIsInstance<RcParticleDefine>().singleOrNull()?.id
        ?: return Observation.NotImplemented
    val snapshot = state()?.particleSnapshot(id) ?: return Observation.NotImplemented
    return Observation.Value(
      buildJsonArray {
        snapshot.forEach { particle -> add(particle.toFloatArray().toJsonArray()) }
      },
    )
  }

  /**
   * The drawing stream in the corpus's portable vocabulary.
   *
   * Derived from the decoded document rather than from a recorder inside the renderer, which is
   * possible because of how the check is matched: `draw_log:commands` is an **ordered
   * subsequence**, not an exact list (§4.2), precisely so the recorded stream may carry scaffolding
   * the gold does not name. A document's canvas operations already appear in draw order, so the
   * sequence the gold asserts is a subsequence of them.
   *
   * What this does *not* capture is anything the renderer decides at paint time — an operation
   * skipped by a conditional still appears here. The corpus's `draw_log` golds are straight-line
   * canvas documents, so that distinction does not arise in them; a gold where it did would need a
   * real recorder, and would be wrong to answer from here.
   */
  private fun drawLog(): List<String> =
    names().mapNotNull { name ->
      when {
        // `applyPaint` -> `paint` and `matrixSave` -> `save`: the vocabulary drops the subsystem
        // prefix the wire name carries (guide §6).
        name == "PaintValues" -> "paint"
        name.startsWith("Matrix") -> name.removePrefix("Matrix").replaceFirstChar(Char::lowercase)
        name.startsWith("Draw") || name.startsWith("Clip") -> name.replaceFirstChar(Char::lowercase)
        else -> null
      }
    }

  /**
   * `{"<id>": {"present": true}}` — the shape the corpus uses where a cache exposes presence only.
   */
  private inline fun <reified T : Any> presenceMap(id: (T) -> Int): JsonObject = buildJsonObject {
    document.operations.filterIsInstance<T>().forEach { operation ->
      put(id(operation).toString(), buildJsonObject { put("present", JsonPrimitive(true)) })
    }
  }

  /**
   * The same `{"<id>": {"present": true}}` shape for a set of ids gathered from several carriers.
   */
  private fun presenceObject(ids: Set<Int>): JsonObject = buildJsonObject {
    ids.forEach { id ->
      put(id.toString(), buildJsonObject { put("present", JsonPrimitive(true)) })
    }
  }

  /**
   * Declarations that survive upstream but not this linker's expansion.
   *
   * The mirror of the macro case: a macro definition is consumed by the expansion it drives and is
   * *not* counted, while a referenced-operations block is inlined at its call sites and still is.
   * Counted by stable name rather than by class so the inventory stays the single place that
   * decides what an opcode is.
   */
  private fun declarationsExpansionConsumes(): Int =
    document.operations.count {
      RcOperationInventory.byOpcode[it.opcode]?.stableName == "ReferencedOperations"
    }

  private fun RcLinkedNode.isMacroDefinition(): Boolean =
    this is RcLinkedNode.Container && operation is RcMacroDefine

  /** Drawing operations in draw order, walking the expanded tree. */
  private fun drawnComponents(): List<String> {
    val out = mutableListOf<String>()
    fun walk(nodes: List<RcLinkedNode>) {
      nodes.forEach { node ->
        when (node) {
          is RcLinkedNode.Operation ->
            className(node.operation.opcode)?.takeIf { it.startsWith("Draw") }?.let(out::add)
          is RcLinkedNode.Container -> walk(node.children)
        }
      }
    }
    linked?.operations?.let(::walk)
    return out
  }

  /** The document's operations by this library's wire-derived names — `draw_log`'s input. */
  private fun names(): List<String> =
    document.operations.mapNotNull { RcOperationInventory.byOpcode[it.opcode]?.stableName }

  /**
   * Every name each operation answers to in the census, one list per operation.
   *
   * The corpus never says which vocabulary `ops:*` asserts in, and it uses two of AndroidX's own:
   * mostly the class an opcode is read into — `ShaderData` for `DATA_SHADER`, `TimeAttribute` for
   * `ATTRIBUTE_TIME` — but the semantics golds name `AccessibilitySemantics`, the constant's name,
   * where the class is `CoreSemantics`. Reporting either one alone fails whichever golds use the
   * other, and more than half the opcodes differ between them, so an operation answers to both.
   * Names only the TypeScript player uses (`TouchDownModifier`, `CanvasOperationsOp`) are neither,
   * and are left to fail.
   */
  private fun censusNames(): List<List<String>> =
    // The header is opcode 0 on the wire, like any other operation; this model keeps it in
    // `RcDocument.header` instead of the operation list, which is also why `ops:count` adds one.
    listOf(listOf(HEADER_CLASS_NAME)) +
      document.operations.mapNotNull { operation ->
        RcOperationInventory.byOpcode[operation.opcode]?.let {
          listOfNotNull(it.androidxClassName, it.stableName).distinct()
        }
      }

  /**
   * Each conditional's verdict, in the corpus's branch-trace shape (§4.4).
   *
   * Operands and verdicts are the ones the player reported as it evaluated each conditional
   * ([RcDrawObserver.onConditional]), because a branch's children can write to the very ids it
   * compares — read after painting, a branch that ran could look as if it had not. `path` numbers
   * the conditionals among their own nesting, so the second conditional inside the first is `0.1`.
   * One inside a branch that did not run was never evaluated: it is listed, not executed, with its
   * operands as they stand. A `CHANGED` conditional the player never evaluated has no verdict a
   * read after the fact could know, so a document with one is reported unobservable.
   */
  private fun branches(): JsonArray? {
    val entries = mutableListOf<JsonObject>()
    var observable = true
    fun walk(nodes: List<RcLinkedNode>, prefix: String, parentRan: Boolean) {
      var index = 0
      nodes.forEach { node ->
        if (node !is RcLinkedNode.Container) return@forEach
        val conditional = node.operation as? RcConditionalOperations
        if (conditional == null) {
          walk(node.children, prefix, parentRan)
          return@forEach
        }
        val path = if (prefix.isEmpty()) "$index" else "$prefix.$index"
        index += 1
        val evaluated = branchEvaluations[conditional]
        val a = evaluated?.left ?: resolveWord(conditional.left)
        val b = evaluated?.right ?: resolveWord(conditional.right)
        val holds =
          if (evaluated != null) evaluated.holds
          else
            when (conditional.type) {
              RcConditionalOperations.EQUAL -> a == b
              RcConditionalOperations.NOT_EQUAL -> a != b
              RcConditionalOperations.LESS_THAN -> a < b
              RcConditionalOperations.LESS_THAN_OR_EQUAL -> a <= b
              RcConditionalOperations.GREATER_THAN -> a > b
              RcConditionalOperations.GREATER_THAN_OR_EQUAL -> a >= b
              else -> {
                observable = false
                false
              }
            }
        val ran = parentRan && holds
        entries += buildJsonObject {
          put("path", JsonPrimitive(path))
          put("type", JsonPrimitive(BRANCH_TYPES.getOrElse(conditional.type) { "changed" }))
          put("a", JsonPrimitive(a))
          put("b", JsonPrimitive(b))
          put("executed", JsonPrimitive(ran))
          put("executedChildOps", JsonPrimitive(if (ran) node.children.size else 0))
        }
        walk(node.children, path, ran)
      }
    }
    linked?.operations?.let { walk(it, "", parentRan = true) }
    return if (observable) JsonArray(entries) else null
  }

  private fun latestTextRuns(): List<RcTextRun> {
    val latest = maxOf(textRuns.maxOfOrNull { it.first } ?: -1, drawnFrame)
    return textRuns.filter { it.first == latest }.map { it.second }
  }

  /** Each anchored run's resolved baseline origin, in draw order (§6). */
  private fun anchorRuns(): JsonArray = buildJsonArray {
    latestTextRuns()
      .filter { it.glyphs.isEmpty() }
      .forEach { run ->
        add(
          buildJsonObject {
            put("text", JsonPrimitive(run.text))
            put("x", JsonPrimitive(run.originX))
            put("y", JsonPrimitive(run.originY))
          },
        )
      }
  }

  /**
   * Each glyph-by-glyph run summarised the way the corpus asserts it (§4.2): a value shared by
   * every glyph is reported as `all…`, and the direction the glyphs advance in as `…Order`. Only
   * what holds is reported, so a run whose glyphs are not all on one line has no `allDeviceY`.
   */
  private fun glyphRuns(): JsonArray = buildJsonArray {
    latestTextRuns()
      .filter { it.glyphs.isNotEmpty() }
      .forEach { run ->
        fun shared(values: List<Float>): Float? =
          values.first().takeIf { first -> values.all { abs(it - first) <= GLYPH_EPSILON } }
        fun order(values: List<Float>): String {
          val steps = values.zipWithNext { a, b -> b - a }
          return when {
            steps.all { it > GLYPH_EPSILON } -> "increasing"
            steps.all { it < -GLYPH_EPSILON } -> "decreasing"
            steps.all { abs(it) <= GLYPH_EPSILON } -> "constant"
            else -> "mixed"
          }
        }
        val xs = run.glyphs.map { it.x }
        val ys = run.glyphs.map { it.y }
        add(
          buildJsonObject {
            put("text", JsonPrimitive(run.text))
            put("glyphCount", JsonPrimitive(run.glyphCount))
            shared(run.glyphs.map { it.rotationDegrees })?.let {
              put("allRotationsDeg", JsonPrimitive(it))
            }
            shared(xs)?.let { put("allDeviceX", JsonPrimitive(it)) }
            shared(ys)?.let { put("allDeviceY", JsonPrimitive(it)) }
            put("firstDeviceX", JsonPrimitive(xs.first()))
            put("firstDeviceY", JsonPrimitive(ys.first()))
            put("deviceXOrder", JsonPrimitive(order(xs)))
            put("deviceYOrder", JsonPrimitive(order(ys)))
          },
        )
      }
  }

  /** An [RcAnimationSpec] in the corpus's record shape (§4.2). */
  private fun RcAnimationSpec.toRecord(): JsonObject = buildJsonObject {
    put("animationId", JsonPrimitive(animationId))
    put("animationEnabled", JsonPrimitive(isEnabled))
    put("motionDuration", JsonPrimitive(resolveWord(motionDurationMillis)))
    put("motionEasingType", JsonPrimitive(motionEasingType))
    put("visibilityDuration", JsonPrimitive(resolveWord(visibilityDurationMillis)))
    put("visibilityEasingType", JsonPrimitive(visibilityEasingType))
    put("enterAnimation", JsonPrimitive(enterAnimation.androidXValue))
    put("exitAnimation", JsonPrimitive(exitAnimation.androidXValue))
  }

  private fun resolveWord(word: RcFloatWord): Float = state()?.resolve(word) ?: word.value

  /**
   * Each layout component joined to the animation spec it adopts (§4.2).
   *
   * A component adopts the `AnimationSpec` in its own operation run — a direct child of its
   * container, which is where `RcLayoutTree` looks — and one without falls back to AndroidX's
   * default: id −1, 300 ms, `CUBIC_STANDARD`, fade in and out. Only the leaves are listed: the
   * corpus's bindings name the boxes in a column and not the column that holds them.
   */
  private fun componentBindings(): JsonArray {
    val bindings = mutableListOf<JsonObject>()
    fun isComponent(node: RcLinkedNode): Boolean =
      node is RcLinkedNode.Container && node.operation.opcode in COMPONENT_OPCODES
    fun hasComponentBelow(node: RcLinkedNode.Container): Boolean =
      node.children.any {
        isComponent(it) || (it is RcLinkedNode.Container && hasComponentBelow(it))
      }
    fun walk(nodes: List<RcLinkedNode>) {
      nodes.forEach { node ->
        if (node !is RcLinkedNode.Container) return@forEach
        if (isComponent(node) && !hasComponentBelow(node)) {
          val spec =
            node.children
              .filterIsInstance<RcLinkedNode.Operation>()
              .map { it.operation }
              .filterIsInstance<RcAnimationSpec>()
              .lastOrNull()
          bindings += buildJsonObject {
            put("componentIndex", JsonPrimitive(bindings.size))
            put("componentType", JsonPrimitive(className(node.operation.opcode)))
            put("usesDefaultSpec", JsonPrimitive(spec == null))
            if (spec == null) {
              put("animationId", JsonPrimitive(-1))
              put("animationEnabled", JsonPrimitive(true))
              put("motionDuration", JsonPrimitive(DEFAULT_ANIMATION_MILLIS))
              put("motionEasingType", JsonPrimitive(CUBIC_STANDARD))
              put("visibilityDuration", JsonPrimitive(DEFAULT_ANIMATION_MILLIS))
              put("visibilityEasingType", JsonPrimitive(CUBIC_STANDARD))
              put("enterAnimation", JsonPrimitive(RcLayoutAnimation.FadeIn.wireValue))
              put("exitAnimation", JsonPrimitive(RcLayoutAnimation.FadeOut.wireValue))
            } else {
              spec.toRecord().forEach { (key, value) -> put(key, value) }
              put("componentAnimationId", JsonPrimitive(spec.animationId))
            }
          }
        }
        walk(node.children)
      }
    }
    linked?.operations?.let(::walk)
    return JsonArray(bindings)
  }

  private fun classNames(): List<String> = censusNames().flatten()

  /** AndroidX's class name, or this library's where AndroidX registers no reader for the opcode. */
  private fun className(opcode: Int): String? =
    RcOperationInventory.byOpcode[opcode]?.let { it.androidxClassName ?: it.stableName }

  /**
   * The current frame, cropped from the surface to the current viewport.
   *
   * The surface is the largest viewport the timeline asks for and never changes; `scene.size` is
   * what a `resize` moves. Content is laid out from the origin, so the frame is the top-left corner
   * of the snapshot — and the crop is what makes a resized gold's raster comparable at the
   * reference image's own dimensions.
   */
  private fun raster(): Observation {
    val png =
      Image.makeFromBitmap(test.captureToImage().asSkiaBitmap())
        .encodeToData(EncodedImageFormat.PNG)
        ?.bytes ?: error("skiko declined to encode the ${gold.name} frame")
    val surface: BufferedImage =
      ImageIO.read(ByteArrayInputStream(png)) ?: error("could not decode the re-encoded frame")
    val decoded =
      if (surface.width == width && surface.height == height) surface
      else
        surface.getSubimage(
          0,
          0,
          width.coerceAtMost(surface.width),
          height.coerceAtMost(surface.height),
        )
    val rgba = decoded.toRgba()
    return Observation.Raster(rgba.width, rgba.height, rgba.rgba)
  }

  private companion object {
    const val MILLIS_PER_SECOND = 1_000.0
    /**
     * The reference harness's frame rate: its animation time moves one sixtieth of a second a
     * frame.
     */
    const val FRAMES_PER_SECOND = 60.0
    /** One frame of the test clock, which advances in whole 16 ms frames. */
    const val FRAME_MILLIS = 16L
    const val NANOS_PER_MILLI = 1_000_000L
    /**
     * The frames a gesture is painted with: one composes the change, the next hands what it starts
     * its first frame. Both at the gesture's time, so neither moves anything already running.
     */
    const val GESTURE_PAINT_FRAMES = 2
    /** Gestures the reference repaints at its current time, which therefore do not anchor. */
    val SAME_TIME_GESTURES = setOf("click", "doubleClick", "touch_down", "touch_drag", "touch_up")
    /** The reference harness's wall clock through the warm-up paints: a second before its base. */
    const val WARM_UP_MILLIS = 9_000L
    const val HEADER_CLASS_NAME = "Header"
    /** Device pixels within which two glyph coordinates count as the same. */
    const val GLYPH_EPSILON = 0.01f
    /** The corpus's names for `ConditionalOperations` types 0..5, in wire order. */
    val BRANCH_TYPES = listOf("eq", "neq", "lt", "lte", "gt", "gte")
    const val DEFAULT_ANIMATION_MILLIS = 300
    /** AndroidX `Easing.CUBIC_STANDARD`, the easing of the default animation spec. */
    const val CUBIC_STANDARD = 1

    /** Opcodes of the layout components a document lays out — not the root or content slots. */
    val COMPONENT_OPCODES =
      setOf(
        RcOpcodes.LAYOUT_BOX,
        RcOpcodes.LAYOUT_TEXT_INPUT,
        RcOpcodes.LAYOUT_ROW,
        RcOpcodes.LAYOUT_COLUMN,
        RcOpcodes.LAYOUT_CANVAS,
        RcOpcodes.LAYOUT_TEXT,
        RcOpcodes.LAYOUT_STATE,
        RcOpcodes.LAYOUT_FLOW,
        RcOpcodes.LAYOUT_FIT_BOX,
        RcOpcodes.LAYOUT_COLLAPSIBLE_ROW,
        RcOpcodes.LAYOUT_COLLAPSIBLE_COLUMN,
        RcOpcodes.LAYOUT_IMAGE,
        RcOpcodes.LAYOUT_CUSTOM,
        RcOpcodes.CORE_TEXT,
      )
    const val LIGHT_THEME = -3
    const val ROOT_COMPONENT_KIND = "RootLayoutComponent"

    /** The NaN payload that marks a float word as a reference to a slot rather than a literal. */
    const val NAN_SLOT_REFERENCE = 0x7fc00000
    const val DARK_THEME = -2
  }
}

private fun List<String>.toJsonArray(): JsonArray = buildJsonArray {
  forEach { add(JsonPrimitive(it)) }
}

private fun FloatArray.toJsonArray(): JsonArray = buildJsonArray {
  forEach { add(JsonPrimitive(it)) }
}

private fun JsonObject.intOr(key: String, fallback: Int): Int =
  (this[key] as? JsonPrimitive)?.content?.toDoubleOrNull()?.toInt() ?: fallback

private fun JsonObject.floatOr(key: String, fallback: Float): Float =
  (this[key] as? JsonPrimitive)?.content?.toFloatOrNull() ?: fallback

/** A wall clock stopped at [epochMillis], read in UTC. */
private class FrozenUtcClock(private val epochMillis: Long) : RcTimeSource {
  override fun currentTimeMillis(): Long = epochMillis

  override fun snapshot(epochMillis: Long): RcTimeSnapshot {
    val local = Instant.ofEpochMilli(epochMillis).atZone(ZoneOffset.UTC)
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

/**
 * Forwards to the session's current clock, so a `clock_snapshot` changes what the next rebuilt
 * document reads without re-providing the composition local.
 */
/** The harness's timeline as a wall clock, read in the machine's zone as the reference reads it. */
private class HarnessClock(private val millis: () -> Long) : RcTimeSource {
  override fun currentTimeMillis(): Long = millis()

  override fun snapshot(epochMillis: Long): RcTimeSnapshot =
    RcTimeSource.System.snapshot(epochMillis)
}

private class FrozenOrSystem(private val current: () -> RcTimeSource) : RcTimeSource {
  override fun currentTimeMillis(): Long = current().currentTimeMillis()

  override fun snapshot(epochMillis: Long): RcTimeSnapshot = current().snapshot(epochMillis)
}

/**
 * The corpus typeface. Upstream renamed it from Ahem to RcTestBlock in patch set 3 of Gerrit
 * 4302372 — same metrics (1000 units/em, ascent 800, descent 200, 1em advance), so the `"ahem"`
 * text-metrics harness value still applies. The older name is kept so a pre-rename corpus still
 * scores.
 */
internal fun corpusFont(specDir: File): File =
  listOf("fonts/RcTestBlock.ttf", "fonts/Ahem.ttf")
    .map { File(specDir, it) }
    .firstOrNull { it.isFile }
    ?: error("no corpus font (fonts/RcTestBlock.ttf or fonts/Ahem.ttf) under $specDir")

/**
 * Plays the test clock's frames as the reference's sixtieths of a second.
 *
 * `SkikoComposeUiTest`'s frame clock ticks in whole 16 ms frames, and the reference harness draws a
 * frame every 1/60 s (16.67 ms). Compose animations — every layout bounds animation the player runs
 * on its frame clock — therefore saw 96 ms where the reference saw 100 ms by frame 6, which put a
 * 300 ms `CUBIC_STANDARD` resize 7 px behind the gold (`animation_measure_transition`). Compose
 * scales an animation's play time by the [MotionDurationScale] in its context — the hook Android's
 * animator duration scale uses — so a scale of 16 / (1000 / 60) makes one test frame advance an
 * animation by exactly one reference frame. The frame clock itself, and with it every timeout the
 * player reads from it, is unchanged.
 */
private object SixtyHertzFrames : MotionDurationScale {
  override val scaleFactor: Float = (16.0 * 60.0 / 1_000.0).toFloat()
}

/**
 * Where a component's handler for [action] takes presses, in root coordinates, for `handlesAt`.
 *
 * A click or long click answers in the click handlers' own box where the player publishes one
 * ([pressBounds], `RcPressBoundsKey`: a padding written before the handlers is outside it, though
 * inside the component's node). The player maps it to the root itself, through ancestor transforms
 * and clips, since only it holds the handlers' coordinates. Any other action, a scroll's included,
 * keeps the node's bounds: `scroll -> padding -> onClick` scrolls from the whole viewport.
 */
internal fun handlerHitBounds(
  action: SemanticsPropertyKey<*>,
  pressBounds: Rect?,
  nodeBounds: Rect,
): Rect {
  val clickAction = action == SemanticsActions.OnClick || action == SemanticsActions.OnLongClick
  return if (clickAction && pressBounds != null) pressBounds else nodeBounds
}
