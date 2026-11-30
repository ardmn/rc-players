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

/**
 * The Kotlin player as the host drives it: `RcComposePlayerController.set`'s rule (iosMain, so
 * restated in [set]), then the player's own [applyHostValueChanges]. A reopen is a no-op, because
 * the Kotlin player keeps one state per document.
 */
internal class DifferentialKotlinPlayer(bytes: ByteArray) {
  private val document = RcDocumentCodec.decode(bytes)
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
  fun targetOf(hostName: String): Int? =
    state.namedVariable(hostName)?.let { declared ->
      DifferentialDocument.VARIABLES.indexOfFirst { it.name == declared.name }.takeIf { it >= 0 }
    }

  /** Runs [op]; the controller's answer for a host write, null for any other step. */
  fun apply(op: DifferentialOp): Boolean? =
    when (op) {
      is DifferentialOp.SetFloat -> set(op.name, RcNamedValue.FloatValue(op.value))
      is DifferentialOp.SetInteger -> set(op.name, RcNamedValue.Integer(op.value))
      is DifferentialOp.SetBoolean -> set(op.name, RcNamedValue.BooleanValue(op.value))
      is DifferentialOp.SetString -> set(op.name, RcNamedValue.Text(op.value))
      is DifferentialOp.SetColor -> set(op.name, RcNamedValue.Color(op.value))
      is DifferentialOp.Click -> {
        clickActionsByComponent.getValue(op.component).forEach(state::executeClick)
        null
      }
      DifferentialOp.Reopen -> null
      DifferentialOp.Frame -> {
        state.beginFrame(0f, DifferentialClock.EPOCH_MILLIS)
        null
      }
    }

  /** Each variable of [DifferentialDocument.VARIABLES], as [DifferentialSpelling] writes it. */
  fun observedValues(): List<String> =
    DifferentialDocument.VARIABLES.map { variable ->
      val id = variable.id
      when (variable.wireType) {
        RcNamedVariable.INT_TYPE -> DifferentialSpelling.integer(state.integer(id), state.float(id))
        RcNamedVariable.FLOAT_TYPE -> DifferentialSpelling.float(state.float(id))
        RcNamedVariable.STRING_TYPE -> DifferentialSpelling.text(state.text(id))
        RcNamedVariable.COLOR_TYPE -> DifferentialSpelling.color(state.color(id))
        else -> error("No spelling for ${variable.name}'s type ${variable.wireType}")
      }
    }

  /** Accepted when the resolved name is declared and the value fits its type. */
  private fun set(name: String, value: RcNamedValue): Boolean {
    val variable = state.namedVariable(name)
    if (variable == null || !value.fitsWireType(variable.type)) return false

    controllerValues[variable.name] = value
    state.applyHostValueChanges(appliedValues, controllerValues)
    appliedValues = controllerValues.toMap()
    return true
  }
}

/**
 * How both suites spell an observed value, so a fixture line compares as text: a float as its bits
 * in hex (`nan` for any NaN), an integer as `value/floatView`, a string by its index into
 * [DifferentialStrings.ALL], a colour as unsigned hex, and `-` for none. The Swift suite's
 * `DifferentialSpelling` must agree.
 */
internal object DifferentialSpelling {
  const val NONE = "-"
  const val NAN = "nan"
  const val STRING_INDEX_PREFIX = "#"
  const val UNKNOWN_STRING_PREFIX = "?"
  private const val HEX = 16

  fun float(value: Float?): String =
    when {
      value == null -> NONE
      value.isNaN() -> NAN
      else -> value.toRawBits().toUInt().toString(HEX)
    }

  fun integer(value: Int?, floatView: Float?): String = "${value ?: NONE}/${float(floatView)}"

  fun text(value: String?): String {
    if (value == null) return NONE

    val index = DifferentialStrings.ALL.indexOf(value)
    return if (index >= 0) "$STRING_INDEX_PREFIX$index" else "$UNKNOWN_STRING_PREFIX$value"
  }

  fun color(argb: Int): String = argb.toUInt().toString(HEX)
}

/** A clock stopped at 2026-01-01T00:00Z, a Thursday, so a frame reads the same time every run. */
internal object DifferentialClock : RcTimeSource {
  const val EPOCH_MILLIS = 1_767_225_600_000L
  private const val THURSDAY = 4

  override fun currentTimeMillis(): Long = EPOCH_MILLIS

  override fun snapshot(epochMillis: Long): RcTimeSnapshot =
    RcTimeSnapshot(
      epochMillis = epochMillis,
      year = 2026,
      month = 1,
      dayOfMonth = 1,
      dayOfYear = 1,
      hour = 0,
      minute = 0,
      second = 0,
      isoDayOfWeek = THURSDAY,
    )
}
