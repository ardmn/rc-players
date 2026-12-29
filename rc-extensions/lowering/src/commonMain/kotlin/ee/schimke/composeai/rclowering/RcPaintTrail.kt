package ee.schimke.composeai.rclowering

import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIdRemapper
import ee.schimke.composeai.rcplayer.protocol.RcIncludeReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcMacroArgument
import ee.schimke.composeai.rcplayer.protocol.RcMacroBlock
import ee.schimke.composeai.rcplayer.protocol.RcMacroCall
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcMacroForEach
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import ee.schimke.composeai.rcplayer.protocol.startsContainer

/**
 * Applies the paint of [operations] to [settings] in the order that a player gets to it: that of a
 * definition where it is used, and not where it is written.
 */
internal class RcPaintTrail(
  private val operations: List<RcOperation>,
  private val settings: RcPaintSettings,
  /** The float that a word always is, or null when it isn't always the same. */
  private val constant: (RcFloatWord) -> Float?,
) {
  /** Whether some of the paint is only set at times, which only a player can tell. */
  var isUncertain: Boolean = false
    private set

  /** The definitions being followed, which one that uses itself is not again. */
  private val active = HashSet<Int>()
  private var steps = 0

  /**
   * Follows the operations from [start] to [until]. In a macro's body, [ids] are what it was called
   * with, by its own names for them, and [blocks] follow the content it was given.
   */
  fun follow(
    start: Int,
    until: Int,
    ids: Map<Int, Int> = emptyMap(),
    blocks: Map<Int, () -> Unit> = emptyMap(),
  ) {
    var at = start
    while (at < until) {
      require(++steps <= MAX_STEPS) { "The document's macros run more than $MAX_STEPS operations" }
      val operation = operations[at]
      when {
        operation.opensDefinition -> at = endOf(at)
        operation is RcPaintData -> settings.apply(operation.withIds(ids).words)
        operation is RcMacroArgument -> blocks[operation.parameterIndex]?.invoke()
        operation is RcIncludeReferencedOperations ->
          define({ it is RcReferencedOperations && it.id == operation.id }) { body, end ->
            follow(body, end, ids, blocks)
          }
        // One that what is looked for is in hasn't run its macro yet.
        operation is RcMacroCall && endOf(at) < until -> {
          val end = endOf(at)
          val given = blocksIn(at, end, ids, blocks)
          define({ it is RcMacroDefine && it.id == operation.id }) { body, bodyEnd ->
            val names = (operations[body - 1] as RcMacroDefine).parameterIds
            val values = operation.argumentIds.map { ids[it] ?: it }
            follow(body, bodyEnd, names.zip(values).toMap(), given)
          }
          at = end
        }
        (operation is RcLoopOperation || operation is RcConditionalOperations) &&
          endOf(at) < until -> {
          val end = endOf(at)
          val runs = runs(operation)
          if (runs != false) {
            val before = settings.copy()
            follow(at + 1, end, ids, blocks)
            if (runs == null && settings != before) isUncertain = true
          }
          at = end
        }
        operation is RcMacroForEach && endOf(at) < until -> {
          val end = endOf(at)
          val collection = ids[operation.collectionId] ?: operation.collectionId
          val items = operations.firstNotNullOfOrNull {
            (it as? RcIdList)?.takeIf { it.id == collection }?.ids
          }
          for (item in items.orEmpty()) {
            follow(at + 1, end, ids + (operation.localItemId to item), blocks)
          }
          at = end
        }
      }
      at++
    }
  }

  /** Whether the content of a loop or a condition runs at all, or null when that can change. */
  private fun runs(operation: RcOperation): Boolean? {
    val (left, right) =
      when (operation) {
        is RcLoopOperation -> operation.from to operation.until
        is RcConditionalOperations -> operation.left to operation.right
        else -> return true
      }
    val first = constant(left) ?: return null
    val second = constant(right) ?: return null
    if (operation !is RcConditionalOperations) return first < second
    return when (operation.type) {
      RcConditionalOperations.EQUAL -> first == second
      RcConditionalOperations.NOT_EQUAL -> first != second
      RcConditionalOperations.LESS_THAN -> first < second
      RcConditionalOperations.LESS_THAN_OR_EQUAL -> first <= second
      RcConditionalOperations.GREATER_THAN -> first > second
      RcConditionalOperations.GREATER_THAN_OR_EQUAL -> first >= second
      else -> null
    }
  }

  private fun define(isIt: (RcOperation) -> Boolean, follow: (Int, Int) -> Unit) {
    val start = operations.indexOfFirst(isIt)
    if (start < 0 || !active.add(start)) return
    follow(start + 1, endOf(start))
    active -= start
  }

  /** The content that the call from [start] to [end] gives its macro. */
  private fun blocksIn(
    start: Int,
    end: Int,
    ids: Map<Int, Int>,
    blocks: Map<Int, () -> Unit>,
  ): Map<Int, () -> Unit> = buildMap {
    var at = start + 1
    while (at < end) {
      val operation = operations[at]
      if (operation is RcMacroBlock) {
        val first = at + 1
        val last = endOf(at)
        put(operation.parameterIndex) { follow(first, last, ids, blocks) }
      }
      at = if (operation.startsContainer || operation.opensMacro) endOf(at) + 1 else at + 1
    }
  }

  /** Where the container or macro that starts at [start] ends. */
  private fun endOf(start: Int): Int {
    var open = 0
    for (at in start until operations.size) {
      val operation = operations[at]
      if (operation.opcode == RcOpcodes.CONTAINER_END) {
        if (--open == 0) return at
      } else if (operation.startsContainer || operation.opensMacro) open++
    }
    return operations.size
  }

  private fun RcPaintData.withIds(ids: Map<Int, Int>): RcPaintData {
    if (ids.isEmpty()) return this
    val output = RcWireWriter()
    RcDocumentCodec.encodeOperation(output, this)
    val mapped = RcIdRemapper.allocating(ids) { it }
    return RcDocumentCodec.decodeOperations(output.toByteArray(), idRemapper = mapped).single()
      as RcPaintData
  }

  private companion object {
    /** No player runs a document of more, as one with macros that call each other can be. */
    const val MAX_STEPS = 100_000
  }
}
