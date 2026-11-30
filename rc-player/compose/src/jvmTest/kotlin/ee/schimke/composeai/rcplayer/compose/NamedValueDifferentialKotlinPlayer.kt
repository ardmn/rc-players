package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.runtime.RcClickActionBlock
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcLayoutNode
import ee.schimke.composeai.rcplayer.runtime.RcLayoutTree
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.RcTimeSnapshot
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import ee.schimke.composeai.rcplayer.runtime.fitsWireType
import java.time.Instant
import java.time.ZoneOffset

/**
 * The Kotlin player as the host drives it: `RcComposePlayerController.set`'s rule (iosMain, so
 * restated in [set]), then the player's own [applyHostValueChanges]. A reopen (the native scene
 * coming back) is a no-op: the Kotlin player keeps its state then.
 */
internal class DifferentialKotlinPlayer(documentBytes: ByteArray) {
  private val document = RcDocumentCodec.decode(documentBytes)
  private val state = RcPlayerState(document, timeSource = DifferentialClock)
  private val clickActionsByComponent: Map<Int, List<RcClickActionBlock>> = buildMap {
    fun visit(node: RcLayoutNode) {
      if (node.modifiers.clicks.isNotEmpty()) put(node.componentId, node.modifiers.clicks)
      when (node) {
        is RcLayoutNode.Root -> node.children.forEach(::visit)
        is RcLayoutNode.Content -> node.children.forEach(::visit)
        is RcLayoutNode.Box -> node.content?.let(::visit)
        else -> error("Unexpected node in the differential document: $node")
      }
    }
    visit(requireNotNull(RcLayoutTree.build(RcDocumentLinker.link(document))))
  }

  /** What the controller holds, by declared name. */
  private val controllerValues = mutableMapOf<String, RcNamedValue>()

  /** What the player last applied to the state. */
  private var appliedValues = emptyMap<String, RcNamedValue>()

  /** The index into [DifferentialDocument.VARIABLES] that [hostName] resolves to, if any. */
  fun variableIndexOf(hostName: String): Int? =
    state.namedVariable(hostName)?.let { declared ->
      DifferentialDocument.VARIABLES.indexOfFirst { it.name == declared.name }.takeIf { it >= 0 }
    }

  /** Runs [op]; the controller's answer for a host write, null for any other step. */
  fun apply(op: DifferentialOp): Boolean? =
    when (op) {
      is DifferentialOp.SetFloat -> set(op.name, RcNamedValue.FloatValue(op.hostValue))
      is DifferentialOp.SetInteger -> set(op.name, RcNamedValue.Integer(op.hostValue))
      is DifferentialOp.SetBoolean -> set(op.name, RcNamedValue.BooleanValue(op.hostValue))
      is DifferentialOp.SetString -> set(op.name, RcNamedValue.Text(op.hostValue))
      is DifferentialOp.SetColor -> set(op.name, RcNamedValue.Color(op.hostValue))
      is DifferentialOp.Click -> {
        clickActionsByComponent.getValue(op.component).forEach(state::executeClick)
        null
      }
      DifferentialOp.Reopen -> null
      DifferentialOp.Frame -> {
        state.beginFrame(FRAME_TIME_SECONDS, DifferentialClock.EPOCH_MILLIS)
        null
      }
    }

  /** Each variable of [DifferentialDocument.VARIABLES], as [DifferentialSpelling] writes it. */
  fun observedValues(): List<String> =
    DifferentialDocument.VARIABLES.map { variable ->
      val variableId = variable.variableId
      when (variable.wireType) {
        RcNamedVariable.INT_TYPE ->
          DifferentialSpelling.integer(state.integer(variableId), state.float(variableId))
        RcNamedVariable.FLOAT_TYPE -> DifferentialSpelling.float(state.float(variableId))
        RcNamedVariable.STRING_TYPE -> DifferentialSpelling.text(state.text(variableId))
        RcNamedVariable.COLOR_TYPE -> DifferentialSpelling.color(state.color(variableId))
        else -> error("No spelling for ${variable.name}'s type ${variable.wireType}")
      }
    }

  /** Accepted when the resolved name is declared and the value fits its type. */
  private fun set(name: String, value: RcNamedValue): Boolean {
    val variable = state.namedVariable(name)
    val accepted = variable != null && value.fitsWireType(variable.type)
    if (accepted) {
      controllerValues[variable.name] = value
      state.applyHostValueChanges(appliedValues, controllerValues)
      appliedValues = controllerValues.toMap()
    }
    return accepted
  }

  private companion object {
    /** The animation time of every frame, as the Swift side's `fixedTimeSeconds`. */
    const val FRAME_TIME_SECONDS = 0f
  }
}

/** How both suites spell an observed value as text; the Swift `DifferentialSpelling` agrees. */
internal object DifferentialSpelling {
  const val NONE = "-"
  const val NAN = "nan"
  const val STRING_INDEX_PREFIX = "#"
  const val UNKNOWN_STRING_PREFIX = "?"
  private const val HEX_RADIX = 16

  /** Its bits in hex, `nan` for any NaN. */
  fun float(value: Float?): String =
    when {
      value == null -> NONE
      value.isNaN() -> NAN
      else -> value.toRawBits().toUInt().toString(HEX_RADIX)
    }

  fun integer(value: Int?, floatView: Float?): String = "${value ?: NONE}/${float(floatView)}"

  /** Its index into [DifferentialStrings.ALL]. */
  fun text(value: String?): String {
    if (value == null) return NONE

    val index = DifferentialStrings.ALL.indexOf(value)
    return if (index >= 0) "$STRING_INDEX_PREFIX$index" else "$UNKNOWN_STRING_PREFIX$value"
  }

  /** Unsigned hex. */
  fun color(argb: Int): String = argb.toUInt().toString(HEX_RADIX)
}

/** A clock stopped at 2026-01-01T00:00Z, so a frame reads the same time every run. */
internal object DifferentialClock : RcTimeSource {
  const val EPOCH_MILLIS = 1_767_225_600_000L

  override fun currentTimeMillis(): Long = EPOCH_MILLIS

  override fun snapshot(epochMillis: Long): RcTimeSnapshot {
    val utc = Instant.ofEpochMilli(epochMillis).atZone(ZoneOffset.UTC)
    return RcTimeSnapshot(
      epochMillis = epochMillis,
      year = utc.year,
      month = utc.monthValue,
      dayOfMonth = utc.dayOfMonth,
      dayOfYear = utc.dayOfYear,
      hour = utc.hour,
      minute = utc.minute,
      second = utc.second,
      isoDayOfWeek = utc.dayOfWeek.value,
    )
  }
}
