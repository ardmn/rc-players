package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.runtime.RcClickActionBlock
import ee.schimke.composeai.rcplayer.runtime.RcDocumentCapabilities
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcLayoutNode
import ee.schimke.composeai.rcplayer.runtime.RcLayoutTree
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.RcTimeSnapshot
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import java.time.Instant
import java.time.ZoneOffset

/**
 * The Kotlin player as the host drives it: the Apple controller's store ([RcHostValueStore]), then
 * the player's own [applyHostValueChanges]. A reopen (the native scene coming back) is a no-op: the
 * Kotlin player keeps its state then.
 */
internal class DifferentialKotlinPlayer(documentBytes: ByteArray) {
  private val document = RcDocumentCodec.decode(documentBytes)
  private val state = RcPlayerState(document = document, timeSource = DifferentialClock)
  private val clickActionsByComponent: Map<Int, List<RcClickActionBlock>> = buildMap {
    fun visit(node: RcLayoutNode) {
      if (node.modifiers.clicks.isNotEmpty())
        put(key = node.componentId, value = node.modifiers.clicks)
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
  private val controllerStore =
    RcHostValueStore(mutableMapOf()).apply {
      attach(RcDocumentCapabilities.of(document).namedValues)
    }

  /** What the player last applied to the state. */
  private var appliedValues = emptyMap<String, RcNamedValue>()

  /** The index into [DifferentialDocument.VARIABLES] that [hostName] resolves to, if any. */
  fun variableIndexOf(hostName: String): Int? =
    state.namedVariable(hostName)?.let { declared ->
      DifferentialDocument.VARIABLES.indexOfFirst { it.name == declared.name }.takeIf { it >= 0 }
    }

  /** Runs [op]; the controller's answer for a host write, null for any other step. */
  fun perform(op: DifferentialOp): Boolean? =
    when (op) {
      is DifferentialOp.SetFloat ->
        set(name = op.name, value = RcNamedValue.FloatValue(op.hostValue))
      is DifferentialOp.SetInteger ->
        set(name = op.name, value = RcNamedValue.Integer(op.hostValue))
      is DifferentialOp.SetBoolean ->
        set(name = op.name, value = RcNamedValue.BooleanValue(op.hostValue))
      is DifferentialOp.SetString -> set(name = op.name, value = RcNamedValue.Text(op.hostValue))
      is DifferentialOp.SetColor -> set(name = op.name, value = RcNamedValue.Color(op.hostValue))
      is DifferentialOp.SetLong -> set(name = op.name, value = RcNamedValue.LongValue(op.hostValue))
      is DifferentialOp.SetFloatArray ->
        set(name = op.name, value = RcNamedValue.FloatArrayValue(op.hostValue))
      is DifferentialOp.Clear -> clear(op.name)
      is DifferentialOp.Click -> {
        clickActionsByComponent.getValue(op.componentId).forEach(state::executeClick)
        null
      }
      DifferentialOp.Reopen -> null
      DifferentialOp.Frame -> {
        state.beginFrame(
          timeSeconds = FRAME_TIME_SECONDS,
          epochMillis = DifferentialClock.EPOCH_MILLIS,
        )
        null
      }
    }

  /** Each variable of [DifferentialDocument.VARIABLES], as [DifferentialSpelling] writes it. */
  fun observedValues(): List<String> =
    DifferentialDocument.VARIABLES.map { variable ->
      val variableId = variable.variableId
      when (variable.wireType) {
        RcNamedVariable.INT_TYPE ->
          DifferentialSpelling.integer(
            observed = state.integer(variableId),
            floatView = state.float(variableId),
          )
        RcNamedVariable.FLOAT_TYPE -> DifferentialSpelling.float(state.float(variableId))
        RcNamedVariable.STRING_TYPE -> DifferentialSpelling.string(state.text(variableId))
        RcNamedVariable.COLOR_TYPE -> DifferentialSpelling.color(state.color(variableId))
        RcNamedVariable.LONG_TYPE -> DifferentialSpelling.long(state.long(variableId))
        RcNamedVariable.FLOAT_ARRAY_TYPE ->
          DifferentialSpelling.floatArray(floatArrayNamed(name = variable.name))
        else -> error("No spelling for ${variable.name}'s type ${variable.wireType}")
      }
    }

  /** Stores the write in the controller's store, then lets the player apply what changed. */
  private fun set(name: String, value: RcNamedValue): Boolean =
    applyIfAccepted(controllerStore.set(name = name, value = value))

  /** Removes the value from the controller's store, then lets the player apply what changed. */
  private fun clear(name: String): Boolean = applyIfAccepted(controllerStore.clear(name))

  /** Lets the player apply what the store's change did, when the store [accepted] it. */
  private fun applyIfAccepted(accepted: Boolean): Boolean {
    if (accepted) {
      state.applyHostValueChanges(
        applied = appliedValues,
        current = controllerStore.valuesByDeclaredName,
      )
      appliedValues = controllerStore.valuesByDeclaredName.toMap()
    }
    return accepted
  }

  /** The float array [name] holds; the document declares it as one, so any other type is a bug. */
  private fun floatArrayNamed(name: String): List<Float> =
    when (val namedValue = state.namedValue(name)) {
      is RcNamedValue.FloatArrayValue -> namedValue.values
      else -> error("$name holds $namedValue, not a float array")
    }

  private companion object {
    /** The animation time of every frame, as the Swift side's `fixedTimeSeconds`. */
    const val FRAME_TIME_SECONDS = 0f
  }
}

/** A clock stopped at one instant, so a frame reads the same time every run. */
internal object DifferentialClock : RcTimeSource {
  /** Any instant would do: the differential document reads no time. */
  private const val FIXED_INSTANT = "2026-01-01T00:00:00Z"
  val EPOCH_MILLIS = Instant.parse(FIXED_INSTANT).toEpochMilli()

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
