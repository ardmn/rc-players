package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueStringChangeAction
import java.util.Base64

/** A variable a step changed, by its index into the variables, and its new spelled value. */
internal class DifferentialVariableChange(val variableIndex: Int, val newValue: String)

/** One step as the Kotlin player ran it: its answer, and each variable it changed. */
internal class DifferentialStep(
  val op: DifferentialOp,
  val kotlinAccepted: Boolean?,
  val changes: List<DifferentialVariableChange>,
)

/** One sequence's steps, as the fixture records them. */
internal class DifferentialSequence(val sequenceNumber: Long, val steps: List<DifferentialStep>)

/**
 * What a click action writes, as the fixture spells it; the Swift suite's `DifferentialClickKind`
 * reads the same labels.
 */
internal enum class DifferentialClickKind(val label: String) {
  INT("int"),
  INT_EXPRESSION("intExpression"),
  FLOAT("float"),
  FLOAT_EXPRESSION("floatExpression"),
  TEXT("text"),
}

/** What a click action writes: its kind and the id of the variable it targets. */
internal class DifferentialClickWrite(val kind: DifferentialClickKind, val targetId: Int) {
  companion object {
    fun of(action: RcOperation): DifferentialClickWrite =
      when (action) {
        is RcValueIntegerChangeAction ->
          DifferentialClickWrite(kind = DifferentialClickKind.INT, targetId = action.targetValueId)
        is RcValueIntegerExpressionChangeAction ->
          DifferentialClickWrite(
            kind = DifferentialClickKind.INT_EXPRESSION,
            targetId = action.targetValueId.toInt(),
          )
        is RcValueFloatChangeAction ->
          DifferentialClickWrite(
            kind = DifferentialClickKind.FLOAT,
            targetId = action.targetValueId,
          )
        is RcValueFloatExpressionChangeAction ->
          DifferentialClickWrite(
            kind = DifferentialClickKind.FLOAT_EXPRESSION,
            targetId = action.targetValueId,
          )
        is RcValueStringChangeAction ->
          DifferentialClickWrite(kind = DifferentialClickKind.TEXT, targetId = action.targetValueId)
        else -> error("No click write for $action")
      }
  }
}

/**
 * Writes the fixture the Swift suite replays. Hand-written rather than through a JSON library so
 * each step is one line, and a stale fixture reports the first step that changed.
 */
internal object DifferentialFixtureWriter {
  /** The fixture's layout; the Swift suite's `DifferentialFixture.formatVersion` must match. */
  const val FORMAT_VERSION = 7

  /** The fixture's field names; the Swift suite's `DifferentialFixture.CodingKeys`. */
  private object FixtureFieldName {
    const val FORMAT = "format"
    const val STRING_LIMIT_BYTES = "stringLimitBytes"
    const val DOCUMENT = "document"
    const val VARIABLES = "variables"
    const val CLICKS = "clicks"
    const val STRINGS = "strings"
    const val INITIAL_VALUES = "initialValues"
    const val SEQUENCES = "sequences"
    const val SEQUENCE_NUMBER = "sequenceNumber"
    const val STEPS = "steps"
  }

  /** Every sequence through a fresh Kotlin player, and the fixture that records them. */
  fun write(document: ByteArray, sequences: List<DifferentialOpSequence>): String = buildString {
    appendLine("{")
    appendField(key = FixtureFieldName.FORMAT, value = "$FORMAT_VERSION")
    appendField(
      key = FixtureFieldName.STRING_LIMIT_BYTES,
      value = "${DifferentialStrings.STRING_LIMIT_BYTES}",
    )
    appendField(
      key = FixtureFieldName.DOCUMENT,
      value = jsonString(Base64.getEncoder().encodeToString(document)),
    )
    appendField(
      key = FixtureFieldName.VARIABLES,
      value = jsonList(DifferentialDocument.VARIABLES) { variableJson(it) },
    )
    appendField(
      key = FixtureFieldName.CLICKS,
      value = jsonList(DifferentialDocument.CLICKS.keys) { clickJson(it) },
    )
    appendField(
      key = FixtureFieldName.STRINGS,
      value = jsonList(DifferentialStrings.ALL) { jsonString(it) },
    )
    appendField(
      key = FixtureFieldName.INITIAL_VALUES,
      value = jsonList(DifferentialKotlinPlayer(document).observedValues()) { jsonString(it) },
    )
    appendLine("  ${jsonString(FixtureFieldName.SEQUENCES)}: [")
    appendLine(
      sequences
        .map { replay(document = document, sequence = it) }
        .joinToString(",\n") { sequenceJson(it) },
    )
    appendLine("  ]")
    appendLine("}")
  }

  /** Runs [sequence] and records, per step, the answer and the variables that changed. */
  private fun replay(document: ByteArray, sequence: DifferentialOpSequence): DifferentialSequence {
    val player = DifferentialKotlinPlayer(document)
    val initialValues = player.observedValues()
    val answers = sequence.ops.map { op -> player.perform(op) to player.observedValues() }
    val valuesBeforeEachStep = listOf(initialValues) + answers.map { (_, values) -> values }
    val steps =
      sequence.ops.indices.map { index ->
        val (accepted, after) = answers[index]
        DifferentialStep(
          op = sequence.ops[index],
          kotlinAccepted = accepted,
          changes = changes(before = valuesBeforeEachStep[index], after = after),
        )
      }
    return DifferentialSequence(sequenceNumber = sequence.sequenceNumber, steps = steps)
  }

  private fun changes(before: List<String>, after: List<String>): List<DifferentialVariableChange> =
    after.indices
      .filter { after[it] != before[it] }
      .map { DifferentialVariableChange(variableIndex = it, newValue = after[it]) }

  private fun StringBuilder.appendField(key: String, value: String) {
    appendLine("  ${jsonString(key)}: $value,")
  }

  private fun sequenceJson(sequence: DifferentialSequence): String {
    val steps = sequence.steps.joinToString(",\n") { "      ${stepJson(it)}" }
    val number = "${jsonString(FixtureFieldName.SEQUENCE_NUMBER)}: ${sequence.sequenceNumber}"
    return "    {$number, ${jsonString(FixtureFieldName.STEPS)}: [\n$steps\n    ]}"
  }

  /** `[op, accepted or null, [[variable index, new value], ...]]`. */
  private fun stepJson(step: DifferentialStep): String {
    val changes = jsonList(step.changes) { "[${it.variableIndex}, ${jsonString(it.newValue)}]" }
    return "[${opJson(step.op)}, ${step.kotlinAccepted ?: "null"}, $changes]"
  }

  /**
   * `[letter, arguments...]`: a float as its bits so NaN and -0 survive, a colour unsigned, a long
   * as a string so no decoder rounds it through a double.
   */
  private fun opJson(op: DifferentialOp): String {
    val arguments =
      when (op) {
        is DifferentialOp.SetFloat ->
          listOf(jsonString(op.name), "${op.hostValue.toRawBits().toUInt()}")
        is DifferentialOp.SetInteger -> listOf(jsonString(op.name), "${op.hostValue}")
        is DifferentialOp.SetBoolean -> listOf(jsonString(op.name), "${op.hostValue}")
        is DifferentialOp.SetString ->
          listOf(jsonString(op.name), "${DifferentialStrings.indexOf(op.hostValue)}")
        is DifferentialOp.SetColor -> listOf(jsonString(op.name), "${op.hostValue.toUInt()}")
        is DifferentialOp.SetLong -> listOf(jsonString(op.name), jsonString("${op.hostValue}"))
        is DifferentialOp.SetFloatArray ->
          listOf(jsonString(op.name), jsonList(op.hostValue) { "${it.toRawBits().toUInt()}" })
        is DifferentialOp.Clear -> listOf(jsonString(op.name))
        is DifferentialOp.Click -> listOf("${op.componentId}")
        DifferentialOp.Reopen,
        DifferentialOp.Frame -> emptyList()
      }
    return jsonList(listOf(jsonString(op.kind.letter)) + arguments) { it }
  }

  /** `[name, id, wireType]`. */
  private fun variableJson(variable: DifferentialVariable): String =
    "[${jsonString(variable.name)}, ${variable.variableId}, ${variable.wireType}]"

  /** `[component, kind, target variable index]`. */
  private fun clickJson(component: Int): String {
    val kind = DifferentialClickWrite.of(DifferentialDocument.CLICKS.getValue(component)).kind
    val target = DifferentialDocument.variableIndexWrittenBy(component)
    return "[$component, ${jsonString(kind.label)}, $target]"
  }

  private fun <T> jsonList(items: Iterable<T>, element: (T) -> String): String =
    items.joinToString(separator = ", ", prefix = "[", postfix = "]", transform = element)

  /** A JSON string, ASCII only, so any decoder reads the same text. */
  private fun jsonString(text: String): String = buildString {
    append('"')
    for (char in text) {
      when (char) {
        '"' -> append("\\\"")
        '\\' -> append("\\\\")
        in PRINTABLE_ASCII -> append(char)
        else -> append("\\u%04x".format(char.code))
      }
    }
    append('"')
  }

  private val PRINTABLE_ASCII = ' '..'~'
}
