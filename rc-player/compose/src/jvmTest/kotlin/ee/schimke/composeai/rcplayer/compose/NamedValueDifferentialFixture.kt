package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueStringChangeAction
import java.util.Base64

/** One step as the Kotlin player ran it: its answer, and each variable it changed by index. */
internal class DifferentialStep(
  val op: DifferentialOp,
  val accepted: Boolean?,
  val changes: List<Pair<Int, String>>,
)

/** One sequence's steps, as the fixture records them. */
internal class DifferentialSequence(val seed: Long, val steps: List<DifferentialStep>)

/**
 * What a click action writes, as the fixture spells it; the Swift suite's `DifferentialClickKind`
 * reads the same labels.
 */
internal enum class DifferentialClickKind(val label: String) {
  INT("int"),
  INT_EXPRESSION("intExpression"),
  FLOAT("float"),
  FLOAT_EXPRESSION("floatExpression"),
  TEXT("text");

  companion object {
    fun of(action: RcOperation): DifferentialClickKind =
      when (action) {
        is RcValueIntegerChangeAction -> INT
        is RcValueIntegerExpressionChangeAction -> INT_EXPRESSION
        is RcValueFloatChangeAction -> FLOAT
        is RcValueFloatExpressionChangeAction -> FLOAT_EXPRESSION
        is RcValueStringChangeAction -> TEXT
        else -> error("No click kind for $action")
      }
  }
}

/**
 * Writes the fixture the Swift suite replays. Hand-written rather than through a JSON library so
 * each step is one line, and a stale fixture reports the first step that changed.
 */
internal object DifferentialFixtureWriter {
  /** The fixture's layout; the Swift suite's `DifferentialFixture.format` must be the same. */
  const val FORMAT = 4

  /** The fixture's field names; the Swift suite's `DifferentialFixture.CodingKeys`. */
  private object Key {
    const val FORMAT = "format"
    const val STRING_LIMIT_BYTES = "stringLimitBytes"
    const val DOCUMENT = "document"
    const val VARIABLES = "variables"
    const val CLICKS = "clicks"
    const val STRINGS = "strings"
    const val INITIAL = "initial"
    const val SEQUENCES = "sequences"
    const val SEED = "seed"
    const val STEPS = "steps"
  }

  /** Every sequence through a fresh Kotlin player, and the fixture that records them. */
  fun write(document: ByteArray, sequences: List<DifferentialSeedOps>): String = buildString {
    appendLine("{")
    appendField(Key.FORMAT, "$FORMAT")
    appendField(Key.STRING_LIMIT_BYTES, "${DifferentialStrings.STRING_LIMIT_BYTES}")
    appendField(Key.DOCUMENT, json(Base64.getEncoder().encodeToString(document)))
    appendField(Key.VARIABLES, jsonList(DifferentialDocument.VARIABLES) { variableJson(it) })
    appendField(Key.CLICKS, jsonList(DifferentialDocument.CLICKS.keys) { clickJson(it) })
    appendField(Key.STRINGS, jsonList(DifferentialStrings.ALL) { json(it) })
    appendField(
      Key.INITIAL,
      jsonList(DifferentialKotlinPlayer(document).observedValues()) { json(it) },
    )
    appendLine("  ${json(Key.SEQUENCES)}: [")
    appendLine(sequences.map { run(document, it) }.joinToString(",\n") { sequenceJson(it) })
    appendLine("  ]")
    appendLine("}")
  }

  /** Runs [sequence] and records, per step, the answer and the variables that changed. */
  private fun run(document: ByteArray, sequence: DifferentialSeedOps): DifferentialSequence {
    val player = DifferentialKotlinPlayer(document)
    var previous = player.observedValues()
    val steps =
      sequence.ops.map { op ->
        val accepted = player.apply(op)
        val now = player.observedValues()
        val changes = now.indices.filter { now[it] != previous[it] }.map { it to now[it] }
        previous = now
        DifferentialStep(op, accepted, changes)
      }
    return DifferentialSequence(sequence.seed, steps)
  }

  private fun StringBuilder.appendField(key: String, value: String) {
    appendLine("  ${json(key)}: $value,")
  }

  private fun sequenceJson(sequence: DifferentialSequence): String {
    val steps = sequence.steps.joinToString(",\n") { "      ${stepJson(it)}" }
    return "    {${json(Key.SEED)}: ${sequence.seed}, ${json(Key.STEPS)}: [\n$steps\n    ]}"
  }

  /** `[op, accepted or null, [[variable, value], ...]]`. */
  private fun stepJson(step: DifferentialStep): String {
    val changes = jsonList(step.changes) { (variable, value) -> "[$variable, ${json(value)}]" }
    return "[${opJson(step.op)}, ${step.accepted ?: "null"}, $changes]"
  }

  /** `[letter, arguments...]`: a float as its bits so NaN and -0 survive, a colour unsigned. */
  private fun opJson(op: DifferentialOp): String {
    val arguments =
      when (op) {
        is DifferentialOp.SetFloat -> listOf(json(op.name), "${op.hostValue.toRawBits().toUInt()}")
        is DifferentialOp.SetInteger -> listOf(json(op.name), "${op.hostValue}")
        is DifferentialOp.SetBoolean -> listOf(json(op.name), "${op.hostValue}")
        is DifferentialOp.SetString ->
          listOf(json(op.name), "${DifferentialStrings.indexOf(op.hostValue)}")
        is DifferentialOp.SetColor -> listOf(json(op.name), "${op.hostValue.toUInt()}")
        is DifferentialOp.Click -> listOf("${op.component}")
        DifferentialOp.Reopen,
        DifferentialOp.Frame -> emptyList()
      }
    return jsonList(listOf(json(op.kind.letter)) + arguments) { it }
  }

  /** `[name, id, wireType]`. */
  private fun variableJson(variable: DifferentialVariable): String =
    "[${json(variable.name)}, ${variable.variableId}, ${variable.wireType}]"

  /** `[component, kind, target variable index]`. */
  private fun clickJson(component: Int): String {
    val kind = DifferentialClickKind.of(DifferentialDocument.CLICKS.getValue(component))
    return "[$component, ${json(kind.label)}, ${DifferentialDocument.clickTarget(component)}]"
  }

  private fun <T> jsonList(items: Iterable<T>, element: (T) -> String): String =
    items.joinToString(", ", "[", "]", transform = element)

  /** A JSON string, ASCII only, so any decoder reads the same text. */
  private fun json(value: String): String = buildString {
    append('"')
    for (char in value) {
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
