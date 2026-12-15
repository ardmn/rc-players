// Writes Tests/RcNativePlayerUIKitTests/Fixtures/size-animation (see its README.md). It sits in
// remote-core's package to use the package-private CustomVisibilityAnimationTest.TestRemoteContext.
package androidx.compose.remote.core

import androidx.compose.remote.core.operations.FloatConstant
import androidx.compose.remote.core.operations.Header
import androidx.compose.remote.core.operations.NamedVariable
import androidx.compose.remote.core.operations.Utils
import androidx.compose.remote.core.operations.layout.ContainerEnd
import androidx.compose.remote.core.operations.layout.LayoutComponentContent
import androidx.compose.remote.core.operations.layout.RootLayoutComponent
import androidx.compose.remote.core.operations.layout.managers.LayoutManager
import androidx.compose.remote.core.operations.layout.animation.AnimationSpec
import androidx.compose.remote.core.operations.layout.managers.BoxLayout
import androidx.compose.remote.core.operations.layout.managers.ColumnLayout
import androidx.compose.remote.core.operations.layout.managers.RowLayout
import androidx.compose.remote.core.operations.layout.modifiers.DimensionModifierOperation
import androidx.compose.remote.core.operations.layout.modifiers.HeightModifierOperation
import androidx.compose.remote.core.operations.layout.modifiers.WidthModifierOperation
import androidx.compose.remote.core.operations.utilities.easing.GeneralEasing
import java.io.ByteArrayInputStream
import java.io.File
import java.util.Locale

/** Document size, in px at density 1. */
private const val DOCUMENT_SIZE = 100

/** Id of the host-written float `USER:v` that drives the box. */
private const val HOST_VALUE_ID = 80
private const val HOST_VALUE_NAME = "USER:v"
private const val ROOT_ID = 1
private const val CONTAINER_ID = 3
private const val CONTAINER_CONTENT_ID = 4

/** The box whose bounds every case records. */
private const val BOX_ID = 10

/** The fixed box after [BOX_ID] in the `row-shift` row. */
private const val NEIGHBOUR_BOX_ID = 11

/** Each box's content id is its own id plus this. */
private const val CONTENT_ID_OFFSET = 100

/** No `AnimationSpec` of its own: the component gets AndroidX's default (300 ms CUBIC_STANDARD). */
private const val DEFAULT_ANIMATION = -1

/** `AnimationSpec` id 0 is AndroidX's `AnimationSpec.DISABLED`; the other fields are ignored. */
private const val DISABLED_ANIMATION_ID = 0
private const val DISABLED_SPEC_DURATION_MS = 300f
private const val DISABLED_SPEC_ENTER_ANIMATION = 0
private const val DISABLED_SPEC_EXIT_ANIMATION = 1

private const val FRAMES = 12
private const val STEP_MS = 100L

/** Any fixed instant works, only clock differences matter; this is the one the fixtures used. */
private const val CLOCK_ORIGIN_MS = 1_787_243_445_000L

/** How far the clock jumps forward in the `clock-jump-*` cases. */
private const val CLOCK_JUMP_MS = 10_000L

/** The file-name suffix of a case that runs on its own clock schedule. */
private const val CLOCK_SUFFIX = "clock"
private const val TABLE_PREFIX = "androidx-compositional"

/** The frame the host swaps documents before, in `new-doc-mid` and `reopen-mid`. */
private const val SWAP_FRAME = 4

/** Box 10's height in the width cases. */
private const val WIDTH_CASE_BOX_HEIGHT = 5f

/** The width of a box whose width the host does not write. */
private const val FIXED_BOX_WIDTH = 20f

/** The height of both boxes in the `row-shift` row. */
private const val ROW_BOX_HEIGHT = 10f

/** Box 10's size before the first write, where it does not start at 0. */
private const val INITIAL_SIZE = 10f

/** Box 10's width in the document `new-doc-mid` swaps in. */
private const val NEXT_DOCUMENT_INITIAL_WIDTH = 50f

/** The frame of a case's first `USER:v` write; frame 1 lays out the initial value. */
private const val FIRST_WRITE_FRAME = 2

/** A frame while the first write animates: a retarget, density change or animation switch. */
private const val MID_ANIMATION_FRAME = 4

/** A frame after the first write's 300 ms motion has ended. */
private const val AFTER_THE_MOTION_FRAME = 8

/** The width cases' first target. */
private const val FIRST_TARGET_WIDTH = 16f

/** The width cases' second target: the whole document. */
private const val SECOND_TARGET_WIDTH = 100f

/** The `height` case's target. */
private const val TARGET_HEIGHT = 40f

/** The `row-shift` case's target width, which moves the neighbour box. */
private const val ROW_SHIFT_TARGET_WIDTH = 50f

/** The `density-mid` case's target width, in dp. */
private const val DENSITY_MID_TARGET_WIDTH = 30f

/** The density the `density-*` cases change to. */
private const val CHANGED_DENSITY = 2f

/** One clock schedule and host animation switch a case runs with. */
private enum class Variant(val suffix: String, val stepMs: Long, val animationEnabled: Boolean) {
  STEP_100(suffix = "step100", stepMs = STEP_MS, animationEnabled = true),
  /** The clock never moves. */
  FROZEN_CLOCK(suffix = "step0", stepMs = 0L, animationEnabled = true),
  /** The host calls `RemoteContext.setAnimationEnabled(false)` for the whole run. */
  CONTEXT_ANIM_OFF(
    suffix = "step100-contextAnimOff",
    stepMs = STEP_MS,
    animationEnabled = false,
  ),
}

/** What the host does before each frame (1-based) of one document. */
private class Case(
  val name: String,
  val document: ByteArray,
  /** `USER:v` writes, frame to value. */
  val writes: Map<Int, Float>,
  val componentIds: List<Int> = listOf(BOX_ID),
  /** The clock on each frame, in ms; null steps it by the variant's step. */
  val clockMs: List<Long>? = null,
  /** Host density changes, frame to density; 1 before the first. */
  val density: Map<Int, Float> = emptyMap(),
  /** The host turns animation off before this frame and keeps it off. */
  val animationOffFrom: Int? = null,
  /** Before [SWAP_FRAME] the host opens this document (name to bytes) in a new CoreDocument. */
  val swapTo: Pair<String, ByteArray>? = null,
  /** The first five cases were recorded before density changes, so their header has no density. */
  val headerHasDensity: Boolean = true,
  val variants: List<Variant> = listOf(Variant.STEP_100, Variant.CONTEXT_ANIM_OFF),
)

private object Documents {
  private val hostValue = Utils.asNan(HOST_VALUE_ID)

  /** A column holding box 10 (width from `USER:v`, [WIDTH_CASE_BOX_HEIGHT] high). */
  fun width(initialWidth: Float, disabled: Boolean = false, widthInDp: Boolean = false) =
    build(initialValue = initialWidth) { buffer ->
      ColumnLayout.apply(
        buffer.buffer,
        CONTAINER_ID,
        DEFAULT_ANIMATION,
        ColumnLayout.START,
        ColumnLayout.TOP,
        0f,
      )
      container(buffer) {
        box(
          buffer = buffer,
          id = BOX_ID,
          width = hostValue,
          height = WIDTH_CASE_BOX_HEIGHT,
          disabled = disabled,
          widthInDp = widthInDp,
        )
      }
    }

  /** A column holding box 10 ([FIXED_BOX_WIDTH] wide, height from `USER:v`). */
  fun height(initialHeight: Float) =
    build(initialValue = initialHeight) { buffer ->
      ColumnLayout.apply(
        buffer.buffer,
        CONTAINER_ID,
        DEFAULT_ANIMATION,
        ColumnLayout.START,
        ColumnLayout.TOP,
        0f,
      )
      container(buffer) {
        box(buffer = buffer, id = BOX_ID, width = FIXED_BOX_WIDTH, height = hostValue)
      }
    }

  /** A row of two [ROW_BOX_HEIGHT]-high boxes: 10 (width from `USER:v`), then 11 (fixed width). */
  fun rowShift(initialWidth: Float) =
    build(initialValue = initialWidth) { buffer ->
      RowLayout.apply(
        buffer.buffer,
        CONTAINER_ID,
        DEFAULT_ANIMATION,
        RowLayout.START,
        RowLayout.TOP,
        0f,
      )
      container(buffer) {
        box(buffer = buffer, id = BOX_ID, width = hostValue, height = ROW_BOX_HEIGHT)
        box(
          buffer = buffer,
          id = NEIGHBOUR_BOX_ID,
          width = FIXED_BOX_WIDTH,
          height = ROW_BOX_HEIGHT,
        )
      }
    }

  private fun build(initialValue: Float, body: (RemoteComposeBuffer) -> Unit): ByteArray {
    val buffer = RemoteComposeBuffer()
    buffer.addHeader(
      shortArrayOf(Header.DOC_WIDTH, Header.DOC_HEIGHT, Header.FEATURE_MEASURE_VERSION),
      arrayOf<Any>(DOCUMENT_SIZE, DOCUMENT_SIZE, LayoutManager.COMPOSITIONAL_MEASURE),
    )
    FloatConstant.apply(buffer.buffer, HOST_VALUE_ID, initialValue)
    NamedVariable.apply(buffer.buffer, HOST_VALUE_ID, NamedVariable.FLOAT_TYPE, HOST_VALUE_NAME)
    // The container sits directly under the root, as AndroidX's writer does; under a content
    // wrapper the children are never measured.
    RootLayoutComponent.apply(buffer.buffer, ROOT_ID)
    body(buffer)
    ContainerEnd.apply(buffer.buffer) // root
    return buffer.buffer.buffer.copyOf(buffer.buffer.size)
  }

  /** Fills the document, then closes the container's content and the container. */
  private fun container(buffer: RemoteComposeBuffer, children: () -> Unit) {
    WidthModifierOperation.apply(buffer.buffer, DimensionModifierOperation.Type.FILL.ordinal, 1f)
    HeightModifierOperation.apply(buffer.buffer, DimensionModifierOperation.Type.FILL.ordinal, 1f)
    LayoutComponentContent.apply(buffer.buffer, CONTAINER_CONTENT_ID)
    children()
    ContainerEnd.apply(buffer.buffer)
    ContainerEnd.apply(buffer.buffer)
  }

  private fun box(
    buffer: RemoteComposeBuffer,
    id: Int,
    width: Float,
    height: Float,
    disabled: Boolean = false,
    widthInDp: Boolean = false,
  ) {
    BoxLayout.apply(buffer.buffer, id, DEFAULT_ANIMATION, BoxLayout.START, BoxLayout.TOP)
    if (disabled) {
      AnimationSpec.apply(
        buffer.buffer,
        DISABLED_ANIMATION_ID,
        DISABLED_SPEC_DURATION_MS,
        GeneralEasing.CUBIC_STANDARD,
        DISABLED_SPEC_DURATION_MS,
        GeneralEasing.CUBIC_STANDARD,
        DISABLED_SPEC_ENTER_ANIMATION,
        DISABLED_SPEC_EXIT_ANIMATION,
      )
    }
    val widthType =
      if (widthInDp) DimensionModifierOperation.Type.EXACT_DP
      else DimensionModifierOperation.Type.EXACT
    WidthModifierOperation.apply(buffer.buffer, widthType.ordinal, width)
    HeightModifierOperation.apply(
      buffer.buffer,
      DimensionModifierOperation.Type.EXACT.ordinal,
      height,
    )
    LayoutComponentContent.apply(buffer.buffer, id + CONTENT_ID_OFFSET)
    ContainerEnd.apply(buffer.buffer)
    ContainerEnd.apply(buffer.buffer)
  }
}

private fun cases(): List<Case> {
  val width = Documents.width(initialWidth = 0f)
  val widthInDp = Documents.width(initialWidth = INITIAL_SIZE, widthInDp = true)
  val basic = listOf(Variant.STEP_100, Variant.FROZEN_CLOCK, Variant.CONTEXT_ANIM_OFF)
  val firstWrite = mapOf(FIRST_WRITE_FRAME to FIRST_TARGET_WIDTH)
  val writeThenWriteAfterTheMotion =
    mapOf(FIRST_WRITE_FRAME to FIRST_TARGET_WIDTH, AFTER_THE_MOTION_FRAME to SECOND_TARGET_WIDTH)
  // Clock +10 s on frame 5 (mid-animation) or frame 7 (idle).
  val jumpMid = clockAtSteps(0..3) + clockAtSteps(3..10).map { it + CLOCK_JUMP_MS }
  val jumpIdle = clockAtSteps(0..5) + clockAtSteps(5..10).map { it + CLOCK_JUMP_MS }
  val reopenMid = "reopen-mid"
  return listOf(
    Case(
      name = "width",
      document = width,
      writes = writeThenWriteAfterTheMotion,
      headerHasDensity = false,
      variants = basic,
    ),
    Case(
      name = "height",
      document = Documents.height(initialHeight = INITIAL_SIZE),
      writes = mapOf(FIRST_WRITE_FRAME to TARGET_HEIGHT),
      headerHasDensity = false,
      variants = basic,
    ),
    Case(
      name = "row-shift",
      document = Documents.rowShift(initialWidth = INITIAL_SIZE),
      writes = mapOf(FIRST_WRITE_FRAME to ROW_SHIFT_TARGET_WIDTH),
      componentIds = listOf(BOX_ID, NEIGHBOUR_BOX_ID),
      headerHasDensity = false,
      variants = basic,
    ),
    Case(
      name = "width-disabled",
      document = Documents.width(initialWidth = 0f, disabled = true),
      writes = writeThenWriteAfterTheMotion,
      headerHasDensity = false,
      variants = basic,
    ),
    Case(
      name = "width-retarget",
      document = width,
      writes =
        mapOf(FIRST_WRITE_FRAME to FIRST_TARGET_WIDTH, MID_ANIMATION_FRAME to SECOND_TARGET_WIDTH),
      headerHasDensity = false,
      variants = basic,
    ),
    Case(
      name = "clock-back-mid",
      document = width,
      writes = firstWrite,
      clockMs = clockAtSteps(0..3) + clockAtSteps(1..8),
    ),
    Case(
      name = "clock-back-after-end",
      document = width,
      writes = writeThenWriteAfterTheMotion,
      clockMs = clockAtSteps(0..5) + clockAtSteps(0..5),
    ),
    Case(
      name = "density-between",
      document = widthInDp,
      writes = emptyMap(),
      density = mapOf(FIRST_WRITE_FRAME to CHANGED_DENSITY),
    ),
    Case(
      name = "density-mid",
      document = widthInDp,
      writes = mapOf(FIRST_WRITE_FRAME to DENSITY_MID_TARGET_WIDTH),
      density = mapOf(MID_ANIMATION_FRAME to CHANGED_DENSITY),
    ),
    Case(name = "clock-jump-mid", document = width, writes = firstWrite, clockMs = jumpMid),
    Case(
      name = "clock-jump-idle",
      document = width,
      writes = writeThenWriteAfterTheMotion,
      clockMs = jumpIdle,
    ),
    Case(
      name = "anim-off-mid",
      document = width,
      writes = writeThenWriteAfterTheMotion,
      animationOffFrom = MID_ANIMATION_FRAME,
    ),
    Case(
      name = "new-doc-mid",
      document = width,
      writes = writeThenWriteAfterTheMotion,
      swapTo = "new-doc-mid-next" to Documents.width(initialWidth = NEXT_DOCUMENT_INITIAL_WIDTH),
    ),
    Case(
      name = reopenMid,
      document = width,
      writes = writeThenWriteAfterTheMotion,
      swapTo = reopenMid to width,
    ),
  )
}

/** The clock, in ms, at each of [steps] [STEP_MS] apart. */
private fun clockAtSteps(steps: IntRange): List<Long> = steps.map { it * STEP_MS }

private fun open(bytes: ByteArray) =
  CoreDocument().apply {
    initFromBuffer(RemoteComposeBuffer.fromInputStream(ByteArrayInputStream(bytes)))
  }

/** Whole numbers print bare, the rest with two decimals: `0`, `7.32`. */
private fun format(value: Float): String =
  if (value == Math.round(value).toFloat()) Math.round(value).toString()
  else String.format(Locale.ROOT, "%.2f", value)

/** One row per frame: frame, clock, paints, then `x,y,w,h` per component. */
private fun run(oracleCase: Case, variant: Variant): List<String> {
  var document = open(oracleCase.document)
  val context = CustomVisibilityAnimationTest.TestRemoteContext()
  context.mWidth = DOCUMENT_SIZE.toFloat()
  context.mHeight = DOCUMENT_SIZE.toFloat()
  // Density before initializeContext, as the AndroidX players do; set after it, an EXACT_DP
  // change loses its one-frame lag.
  context.setDensity(1f)
  document.initializeContext(context)
  context.setAnimationEnabled(variant.animationEnabled)
  return (1..FRAMES).map { frame ->
    val clockMs = oracleCase.clockMs?.get(frame - 1) ?: ((frame - 1) * variant.stepMs)
    oracleCase.swapTo
      ?.takeIf { frame == SWAP_FRAME }
      ?.let { (_, bytes) ->
        document = open(bytes)
        document.initializeContext(context)
      }
    context.currentTime = CLOCK_ORIGIN_MS + clockMs
    oracleCase.density[frame]?.let { context.setDensity(it) }
    if (oracleCase.animationOffFrom != null && frame >= oracleCase.animationOffFrom) {
      context.setAnimationEnabled(false)
    }
    // loadFloat is what a host's named-value override does to the value and its listeners.
    oracleCase.writes[frame]?.let { context.loadFloat(HOST_VALUE_ID, it) }
    document.paint(context, 0)
    val bounds =
      oracleCase.componentIds.joinToString("\t") { id ->
        val component = document.getComponent(id)
        if (component == null) "-"
        else
          listOf(component.x, component.y, component.width, component.height).joinToString(",") {
            format(it)
          }
      }
    "$frame\t$clockMs\t1\t$bounds"
  }
}

private fun table(oracleCase: Case, variant: Variant): String {
  val schedule = oracleCase.clockMs?.let { "clockMs=$it" } ?: "step=${variant.stepMs}ms"
  val density = if (oracleCase.headerHasDensity) " density=${oracleCase.density}" else ""
  val header =
    "# $TABLE_PREFIX ${oracleCase.name} $schedule " +
      "animationEnabled=${variant.animationEnabled} writes=${oracleCase.writes}$density"
  val columns =
    "frame\tclockMs\tpaints\t" + oracleCase.componentIds.joinToString("\t") { "c$it x,y,w,h" }
  val rows = run(oracleCase = oracleCase, variant = variant)
  return (listOf(header, columns) + rows).joinToString("\n") + "\n"
}

/** Writes every fixture into the directory named by the first argument. */
fun main(args: Array<String>) {
  val outputDir = File(requireNotNull(args.firstOrNull()) { "usage: <output directory>" })
  outputDir.mkdirs()
  for (oracleCase in cases()) {
    File(outputDir, "${oracleCase.name}.rc").writeBytes(oracleCase.document)
    oracleCase.swapTo?.let { (name, bytes) -> File(outputDir, "$name.rc").writeBytes(bytes) }
    for (variant in oracleCase.variants) {
      val suffix =
        if (oracleCase.clockMs != null)
          variant.suffix.replace(Variant.STEP_100.suffix, CLOCK_SUFFIX)
        else variant.suffix
      File(outputDir, "$TABLE_PREFIX-${oracleCase.name}-$suffix.tsv")
        .writeText(table(oracleCase = oracleCase, variant = variant))
    }
  }
}
