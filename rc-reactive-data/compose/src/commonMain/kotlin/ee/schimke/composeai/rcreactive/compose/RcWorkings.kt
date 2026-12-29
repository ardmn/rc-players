package ee.schimke.composeai.rcreactive.compose

import ee.schimke.composeai.rcdata.RcDataNode
import ee.schimke.composeai.rcdata.RcDataParts
import ee.schimke.composeai.rcdata.RcDataScalar
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.RcDataType
import ee.schimke.composeai.rcdata.RcDataValue
import ee.schimke.composeai.rcdata.compose.dataScalar
import ee.schimke.composeai.rcdata.compose.setData
import ee.schimke.composeai.rcdata.get
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.runtime.RcExtensionHandler
import ee.schimke.composeai.rcplayer.runtime.RcExtensionValues
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState

/** How [document] works out its values, so that one can be worked out from other data later. */
internal class RcWorkings(private val document: RcDocument, private val parts: RcDataParts) {
  /** What declares each value; null for one that more than one operation does. */
  private val producers: Map<Int, RcOperation?> by lazy {
    buildMap {
      for (operation in document.operations) {
        val id = operation.output() ?: continue
        put(id, if (id in this) null else operation)
      }
    }
  }

  /**
   * How the value [id] of [type] follows from the data in [source], as [state] has it now. It keeps
   * nothing of the document's state: any other value it is worked out from is taken as it is now,
   * and so is a step that takes more than numbers and texts. Null when nothing of [source] is in
   * it, or when working it out again gives something else than [state] has.
   */
  fun of(
    id: Int,
    type: RcDataType,
    source: String,
    now: RcDataNode?,
    state: RcPlayerState,
    keyed: (List<RcDataStep>) -> List<RcDataStep>,
  ): ((RcDataNode) -> RcDataScalar)? {
    val collected = Collected(source, state, keyed)
    if (!collected.take(id, KINDS[type] ?: return null) || collected.paths.isEmpty()) return null
    val steps = RcDocument(document.header, collected.steps)
    val workOut = { data: RcDataNode -> workOut(steps, collected.paths, data).dataScalar(id, type) }
    return workOut.takeIf { now != null && it(now) == state.dataScalar(id, type) }
  }

  private fun workOut(
    steps: RcDocument,
    paths: Map<RcDataValue, List<RcDataStep>>,
    data: RcDataNode,
  ): RcPlayerState {
    val state = RcPlayerState(steps)
    state.extensionHandler =
      object : RcExtensionHandler {
        override fun evaluate(operation: RcExtensionOperation, values: RcExtensionValues) {
          if (operation is RcDataValue)
            values.setData(operation, data.get(paths.getValue(operation)))
        }

        override fun perform(operation: RcExtensionOperation, values: RcExtensionValues) = Unit
      }
    for (step in steps.operations) {
      when (step) {
        is RcExtensionOperation -> state.evaluateExtension(step)
        is RcIntegerExpression -> state.applyIntegerExpression(step)
        is RcFloatExpression -> state.applyFloatExpression(step)
        is RcTextMerge,
        is RcTextFromFloat -> state.applyTextOperation(step)
        // A constant, which the state starts with.
        else -> Unit
      }
    }
    return state
  }

  private enum class Kind {
    Integer,
    Float,
    Text,
  }

  /** The operations a value takes, each after those it takes itself. */
  private inner class Collected(
    private val source: String,
    private val state: RcPlayerState,
    private val keyed: (List<RcDataStep>) -> List<RcDataStep>,
  ) {
    val steps = ArrayList<RcOperation>()
    val paths = HashMap<RcDataValue, List<RcDataStep>>()
    private val taken = HashSet<Int>()
    private val constants = HashMap<Int, Kind>()

    fun take(id: Int, kind: Kind): Boolean {
      constants[id]?.let {
        return it == kind
      }
      if (!taken.add(id)) return true
      val producer = producers[id]
      val before = steps.size
      if (producer != null && takeInputs(producer)) {
        steps += producer
        return true
      }
      // As it is now, without what was taken for it.
      while (steps.size > before) {
        val step = steps.removeAt(steps.lastIndex)
        paths.remove(step)
        step.output()?.let {
          taken -= it
          constants -= it
        }
      }
      steps +=
        when (kind) {
          Kind.Integer -> RcIntegerConstant(id, state.integer(id) ?: return false)
          Kind.Float -> RcFloatConstant(id, RcFloatWord.literal(state.float(id) ?: return false))
          Kind.Text -> RcTextData(id, state.currentText(id) ?: return false)
        }
      constants[id] = kind
      return true
    }

    private fun takeInputs(operation: RcOperation): Boolean =
      when (operation) {
        is RcDataValue ->
          parts[operation.refId]
            ?.takeIf { it.source == source }
            ?.let { paths[operation] = keyed(it.path) } != null
        is RcIntegerExpression ->
          operation.values.withIndex().all { (at, value) ->
            !operation.isMarked(at) ||
              value >= RcIntegerExpression.OFFSET ||
              take(value, Kind.Integer)
          }
        // One that is animated has a value of its own at each moment.
        is RcFloatExpression -> operation.animation == null && operation.expression.all(::takeFloat)
        is RcTextMerge -> take(operation.leftId, Kind.Text) && take(operation.rightId, Kind.Text)
        is RcTextFromFloat -> takeFloat(operation.value)
        else -> false
      }

    private fun takeFloat(word: RcFloatWord): Boolean {
      val id = word.referencedId ?: return true
      return id >= FIRST_OPERATOR || id !in RcSystemVariables.ALL && take(id, Kind.Float)
    }
  }

  private companion object {
    val KINDS =
      mapOf(
        RcDataType.Text to Kind.Text,
        RcDataType.Float to Kind.Float,
        RcDataType.Integer to Kind.Integer,
        RcDataType.Boolean to Kind.Integer,
      )

    /** Where the operators of float expressions start among the ids of floats. */
    const val FIRST_OPERATOR = 0x300000
  }
}

/** The value this declares, if it is one that can be worked out alone. */
private fun RcOperation.output(): Int? =
  when (this) {
    is RcDataValue -> id
    is RcIntegerExpression -> outId
    is RcFloatExpression -> id
    is RcTextMerge -> outId
    is RcTextFromFloat -> outId
    is RcIntegerConstant -> id
    is RcFloatConstant -> id
    is RcTextData -> id
    else -> null
  }
