package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.edit.definedIds
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.protocol.RcBooleanConstant
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcLongConstant
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcMacroForEach
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import kotlinx.serialization.json.JsonObject

/**
 * A document as numbered lines, the way every tool counts them: line 1 is the header and each
 * operation is one after it. [document] was read from [source].
 */
internal class Listing(val document: RcDocument, source: ByteArray? = null) {
  /**
   * The document's bytes, one operation at a time. A `Skip` is a guard for players older than what
   * it skips, which a decoded document has already resolved, so a document with one is re-encoded.
   */
  private val index: RcWireIndex by lazy {
    source?.let(RcWireIndex::of)?.takeIf { it.operationCount == document.operations.size + 1 }
      ?: RcWireIndex.of(RcDocumentCodec.encode(document))
  }

  val lines: List<JsonObject> by lazy {
    listOf(writeHeader(document.header)) + document.operations.map { it.json }
  }

  val count: Int
    get() = document.operations.size + 1

  fun offset(line: Int): Int = index.start(line - 1)

  fun size(line: Int): Int = index.end(line - 1) - index.start(line - 1)

  /** The ids line [line] mentions, its own included, in the order it holds them. */
  fun ids(line: Int): List<Int> =
    (0 until index.idFieldCount(line - 1))
      .map { index.idFieldValue(line - 1, it) }
      .filter { it !in OPERATOR_IDS }
      .distinct()

  /** How many containers each line is inside, a `ContainerEnd` as deep as what it ends. */
  val depths: IntArray by lazy {
    var depth = 0
    IntArray(count) { at ->
      if (at == 0) return@IntArray 0
      val operation = document.operations[at - 1]
      if (operation.opcode == RcOpcodes.CONTAINER_END) depth = (depth - 1).coerceAtLeast(0)
      depth.also { if (opens(at + 1)) depth++ }
    }
  }

  fun opens(line: Int): Boolean = document.operations.getOrNull(line - 2)?.opens == true

  /** The last line of what line [line] opens, or [line] itself when it opens nothing. */
  fun end(line: Int): Int {
    if (!opens(line)) return line
    for (next in line + 1..count) {
      if (
        depths[next - 1] == depths[line - 1] &&
          document.operations[next - 2].opcode == RcOpcodes.CONTAINER_END
      )
        return next
    }
    return line
  }

  /** The lines that give each id its value, names not counted. */
  val definitions: Map<Int, List<Int>> by lazy {
    val found = LinkedHashMap<Int, MutableList<Int>>()
    document.operations.forEachIndexed { at, operation ->
      if (operation is RcNamedVariable) return@forEachIndexed
      for (id in operation.definedIds().orEmpty() + operation.outputs()) found.getOrPut(id) {
        ArrayList()
      } += at + 2
    }
    found
  }

  val names: Map<Int, RcNamedVariable> by lazy {
    document.operations.filterIsInstance<RcNamedVariable>().associateBy { it.id }
  }

  /** Ids an operation gives a value to while it plays, though it does not declare them. */
  private fun RcOperation.outputs(): List<Int> =
    when (this) {
      is RcScrollModifier ->
        listOf(max, notchMax).filter { it.isNaNEncoded }.map { it.bits and 0x3fffff }
      is RcMacroDefine -> parameterIds + id
      is RcMacroForEach -> listOf(localItemId)
      else -> emptyList()
    }

  /** What [id] holds, for a constant: its value as `rccat` shows it. */
  fun value(id: Int): String? {
    val line = definitions[id]?.last() ?: return null
    return when (val operation = document.operations[line - 2]) {
      is RcTextData -> quoted(operation.text)
      is RcFloatConstant -> wordJson(operation.value).content
      is RcColorConstant -> colorJson(operation.argb).content
      is RcIntegerConstant -> operation.value.toString()
      is RcLongConstant -> operation.value.toString()
      is RcBooleanConstant -> operation.value.toString()
      else -> null
    }
  }

  /** The values line [line] reads by id, for the end of a listing's line. */
  fun notes(line: Int): String {
    val own = document.operations.getOrNull(line - 2)?.definedIds().orEmpty()
    return ids(line)
      .mapNotNull { id ->
        val name = names[id]?.name
        val value = if (id in own) null else value(id)
        val says = listOfNotNull(name, value).joinToString("=")
        if (says.isEmpty()) null else "$id: $says"
      }
      .joinToString(", ")
  }
}

internal fun Io.listing(path: String): Listing {
  val bytes = input(path)
  return Listing(decode(path, bytes), bytes)
}
