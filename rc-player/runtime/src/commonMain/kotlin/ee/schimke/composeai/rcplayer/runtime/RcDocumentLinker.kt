package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcComponentStart
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtensionBody
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIdRemapper
import ee.schimke.composeai.rcplayer.protocol.RcIncludeReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcMacroArgument
import ee.schimke.composeai.rcplayer.protocol.RcMacroBlock
import ee.schimke.composeai.rcplayer.protocol.RcMacroCall
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcMacroForEach
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationBudget
import ee.schimke.composeai.rcplayer.protocol.RcReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import ee.schimke.composeai.rcplayer.protocol.startsContainer
import ee.schimke.composeai.rcplayer.trace.RcTraceCategory
import ee.schimke.composeai.rcplayer.trace.rcTrace

public sealed interface RcLinkedNode {
  public data class Operation(val operation: RcOperation) : RcLinkedNode

  public data class Container(val operation: RcOperation, val children: List<RcLinkedNode>) :
    RcLinkedNode
}

public data class RcLinkedDocument(val source: RcDocument, val operations: List<RcLinkedNode>)

public class RcLinkException(message: String) : IllegalArgumentException(message)

/**
 * Links AndroidX's flat stream and safely materializes its structural reference/macro operations.
 */
public object RcDocumentLinker {
  private const val MAX_NESTING_DEPTH = 256
  private const val MAX_EXPANSION_DEPTH = 64
  private const val MAX_EXPANDED_NODES = 100_000

  public fun link(document: RcDocument): RcLinkedDocument = link(document, RcWireLimits())

  public fun link(document: RcDocument, limits: RcWireLimits): RcLinkedDocument =
    rcTrace(RcTraceCategory.DOCUMENT, "rc:link") { linkUnchecked(document, limits) }

  private fun linkUnchecked(document: RcDocument, limits: RcWireLimits): RcLinkedDocument {
    if (document.operations.size > limits.maxOperations) {
      throw RcLinkException("Document exceeds ${limits.maxOperations} operations before expansion")
    }
    val linked = linkNodes(document.operations)
    val references = mutableMapOf<Int, RcLinkedNode.Container>()
    val macros = mutableMapOf<Int, RcMacroDefine>()
    val arrays = mutableMapOf<Int, List<Int>>()
    collectDefinitions(linked, references, macros, arrays)
    val expansion =
      ExpansionState(
        references,
        macros,
        arrays,
        // Only a macro or a loop allocates ids, and reserving them re-encodes every operation:
        // a document with neither (every canvas document) never pays for it.
        newIdRemapper = {
          RcIdRemapper.expanding(reservedIds = reservedIds(document.operations))
        },
        limits = limits,
        operationBudget = RcOperationBudget(limits.maxOperations - document.operations.size),
      )
    return RcLinkedDocument(
      document,
      expand(linked, expansion, depth = 0, activeDefinitions = emptySet(), blocks = emptyMap()),
    )
  }

  /**
   * Folds a wire-form macro definition into the in-memory form, so nothing downstream sees two.
   *
   * AndroidX writes a definition both ways. The wire form emits an **empty** `body` blob and then
   * the body's operations themselves, closed by a `CONTAINER_END`; the in-memory form carries the
   * body as bytes and is closed by nothing. Everything after this point — registration, parameter
   * substitution through `idRemapper.fork`, expansion — is written against the second, so this
   * re-encodes the first into it rather than teaching each of those about the difference.
   *
   * Re-encoding is what keeps the substitution working. Parameter ids are remapped while the body
   * is *decoded*, so a definition whose body were handed on as already-decoded nodes would expand
   * every call site with the definition's own ids — exactly what `loom_id_remapping_tiers` exists
   * to catch.
   *
   * The scan tracks nesting, because a macro body may contain containers of its own.
   */
  private fun foldMacroBodies(rawOperations: List<RcOperation>): List<RcOperation> {
    val operations = dropMacroBodyTerminators(rawOperations)
    if (operations.none { it is RcMacroDefine && it.body.isEmpty() }) return operations
    val out = mutableListOf<RcOperation>()
    var index = 0
    while (index < operations.size) {
      val operation = operations[index]
      if (operation !is RcMacroDefine || operation.body.isNotEmpty()) {
        out += operation
        index++
        continue
      }
      val body = mutableListOf<RcOperation>()
      var depth = 0
      var cursor = index + 1
      while (cursor < operations.size) {
        val candidate = operations[cursor]
        if (candidate.opcode == RcOpcodes.CONTAINER_END) {
          if (depth == 0) break
          depth--
        } else if (candidate.startsContainer) {
          depth++
        }
        body += candidate
        cursor++
      }
      if (cursor >= operations.size) {
        throw RcLinkException("Unclosed RcMacroDefine container at end of document")
      }
      val writer = RcWireWriter()
      body.forEach { RcDocumentCodec.encodeOperation(writer, it) }
      out +=
        RcMacroDefine(operation.id, operation.parameterIds, writer.toByteArray())
          .with(RcWireExtensions.of(body))
      index = cursor + 1
    }
    return out
  }

  /**
   * Drops the `CONTAINER_END` AndroidX's writer puts after a definition whose body it wrote as a
   * length and bytes (`RemoteComposeBuffer.endPatternDefine`: `PatternDefine.applyEnd` fills in the
   * length, then `addContainerEnd`). `PatternDefine` is a container to AndroidX's reader, so that
   * end closes it; here a definition with its body is closed by nothing.
   *
   * A document built in memory has no such end, and a definition that is the last thing in a
   * container is followed by that container's own. The two are told apart by the count: only when
   * the document has exactly one end too many for each definition followed by one are they the
   * definitions' own.
   *
   * What walks a document's containers itself, as an [RcDocumentRewriter] may, drops them first, so
   * that every end left closes the container it is in.
   */
  public fun dropMacroBodyTerminators(operations: List<RcOperation>): List<RcOperation> {
    val terminated =
      operations.indices.filter { index ->
        val operation = operations[index]
        operation is RcMacroDefine &&
          operation.body.isNotEmpty() &&
          operations.getOrNull(index + 1)?.opcode == RcOpcodes.CONTAINER_END
      }
    if (terminated.isEmpty()) return operations
    val starts = operations.count {
      it.startsContainer || (it is RcMacroDefine && it.body.isEmpty())
    }
    val ends = operations.count { it.opcode == RcOpcodes.CONTAINER_END }
    if (ends - starts != terminated.size) return operations
    val dropped = terminated.mapTo(mutableSetOf()) { it + 1 }
    return operations.filterIndexed { index, _ -> index !in dropped }
  }

  private fun linkNodes(rawOperations: List<RcOperation>): List<RcLinkedNode> {
    val operations = foldMacroBodies(rawOperations)
    val root = mutableListOf<RcLinkedNode>()
    val stack = mutableListOf<Frame>()
    var destination = root
    operations.forEachIndexed { index, operation ->
      when {
        operation.startsContainer -> {
          if (stack.size >= MAX_NESTING_DEPTH) {
            throw RcLinkException(
              "Container nesting exceeds $MAX_NESTING_DEPTH at operation $index",
            )
          }
          val frame = Frame(operation, destination, mutableListOf())
          stack += frame
          destination = frame.children
        }
        operation.opcode == RcOpcodes.CONTAINER_END -> {
          val frame =
            stack.removeLastOrNull()
              ?: throw RcLinkException("Unmatched ContainerEnd at operation $index")
          frame.parent += RcLinkedNode.Container(frame.operation, frame.children.toList())
          destination = frame.parent
        }
        else -> destination += RcLinkedNode.Operation(operation)
      }
    }
    // A container still open at the end of the stream is closed there. AndroidX's
    // `CoreDocument.nestContainers` adds a container to its parent when it *opens* and only
    // redirects later operations into it, so one its `ContainerEnd` never reaches is still in the
    // tree with everything after it as its body: a trailing `MacroCall` with no end still expands.
    while (stack.isNotEmpty()) {
      val frame = stack.removeAt(stack.lastIndex)
      frame.parent += RcLinkedNode.Container(frame.operation, frame.children.toList())
    }
    return root
  }

  private fun collectDefinitions(
    nodes: List<RcLinkedNode>,
    references: MutableMap<Int, RcLinkedNode.Container>,
    macros: MutableMap<Int, RcMacroDefine>,
    arrays: MutableMap<Int, List<Int>>,
  ) {
    nodes.forEach { node ->
      val operation = node.operation()
      if (operation is RcMacroDefine && macros.put(operation.id, operation) != null) {
        throw RcLinkException("Duplicate MacroDefine id ${operation.id}")
      }
      if (operation is RcIdList && arrays.put(operation.id, operation.ids) != null) {
        throw RcLinkException("Duplicate IdList id ${operation.id}")
      }
      if (node is RcLinkedNode.Container) {
        val definition = node.operation as? RcReferencedOperations
        if (definition != null && references.put(definition.id, node) != null) {
          throw RcLinkException("Duplicate ReferencedOperations id ${definition.id}")
        }
        collectDefinitions(node.children, references, macros, arrays)
      }
    }
  }

  private fun expand(
    nodes: List<RcLinkedNode>,
    state: ExpansionState,
    depth: Int,
    activeDefinitions: Set<DefinitionKey>,
    blocks: Map<Int, List<RcLinkedNode>>,
  ): List<RcLinkedNode> {
    if (depth > MAX_EXPANSION_DEPTH) {
      throw RcLinkException("Structural expansion exceeds $MAX_EXPANSION_DEPTH levels")
    }
    val result = mutableListOf<RcLinkedNode>()
    nodes.forEach { node ->
      when {
        node is RcLinkedNode.Container && node.operation is RcReferencedOperations -> Unit
        node is RcLinkedNode.Operation && node.operation is RcMacroDefine -> Unit
        node is RcLinkedNode.Container && node.operation is RcComponentStart ->
          result += expand(node.children, state, depth, activeDefinitions, blocks)
        node is RcLinkedNode.Operation && node.operation is RcIncludeReferencedOperations -> {
          val id = node.operation.id
          val key = DefinitionKey.Reference(id)
          if (key in activeDefinitions) {
            throw RcLinkException("Cyclic ReferencedOperations include for id $id")
          }
          val definition =
            state.references[id] ?: throw RcLinkException("Missing ReferencedOperations id $id")
          result += expand(definition.children, state, depth + 1, activeDefinitions + key, blocks)
        }
        node is RcLinkedNode.Container && node.operation is RcMacroCall -> {
          val call = node.operation
          val key = DefinitionKey.Macro(call.id)
          if (key in activeDefinitions) throw RcLinkException("Recursive MacroCall id ${call.id}")
          val definition =
            state.macros[call.id] ?: throw RcLinkException("Missing MacroDefine id ${call.id}")
          if (definition.parameterIds.size != call.argumentIds.size) {
            throw RcLinkException(
              "Macro ${call.id} expects ${definition.parameterIds.size} arguments, got ${call.argumentIds.size}",
            )
          }
          val callBlocks = mutableMapOf<Int, List<RcLinkedNode>>()
          node.children.forEach { child ->
            val block = child as? RcLinkedNode.Container
            val blockOp = block?.operation as? RcMacroBlock ?: return@forEach
            if (callBlocks.put(blockOp.parameterIndex, block.children) != null) {
              throw RcLinkException("Duplicate MacroBlock index ${blockOp.parameterIndex}")
            }
          }
          val mappings = definition.parameterIds.zip(call.argumentIds).toMap()
          val body =
            RcDocumentCodec.decodeOperations(
              definition.body,
              extensions = definition.extensions,
              limits = state.limits,
              idRemapper = state.idRemapper.fork(mappings),
              operationBudget = state.operationBudget,
            )
          val linkedBody = linkNodes(body)
          collectDefinitions(linkedBody, state.references, state.macros, state.arrays)
          result += expand(linkedBody, state, depth + 1, activeDefinitions + key, callBlocks)
        }
        node is RcLinkedNode.Operation && node.operation is RcMacroArgument -> {
          val argument = node.operation
          val body =
            blocks[argument.parameterIndex]
              ?: throw RcLinkException("Missing MacroBlock index ${argument.parameterIndex}")
          result += expand(body, state, depth + 1, activeDefinitions, blocks)
        }
        node is RcLinkedNode.Container && node.operation is RcMacroForEach -> {
          val loop = node.operation
          val ids =
            state.arrays[loop.collectionId]
              ?: throw RcLinkException("Missing IdList ${loop.collectionId} for MacroForEach")
          ids.forEach { id ->
            val remapped =
              remap(
                node.children,
                state.idRemapper.fork(mapOf(loop.localItemId to id)),
                state.limits,
                state.operationBudget,
              )
            collectDefinitions(remapped, state.references, state.macros, state.arrays)
            result += expand(remapped, state, depth + 1, activeDefinitions, blocks)
          }
        }
        node is RcLinkedNode.Container && node.operation is RcExtensionOperation -> {
          // The vendor's own operation says what its body becomes; it stays, for the extension to
          // draw or evaluate, as an operation with no body.
          result += RcLinkedNode.Operation(node.operation)
          var played = false
          node.operation.expand(
            object : RcExtensionBody {
              override fun play() {
                if (played) {
                  throw RcLinkException(
                    "Extension ${node.operation.extensionId} placed one body, with its own ids, twice",
                  )
                }
                played = true
                result += expand(node.children, state, depth + 1, activeDefinitions, blocks)
              }

              override fun repeat(ids: Map<Int, Int>) {
                val remapper = state.idRemapper.fork(ids)
                // Once to declare the copy's ids, then again: a body may name one ahead of its
                // declaration, as an action does the state it sets.
                val probe = RcOperationBudget(state.limits.maxOperations)
                remap(node.children, remapper, state.limits, probe)
                val remapped = remap(node.children, remapper, state.limits, state.operationBudget)
                collectDefinitions(remapped, state.references, state.macros, state.arrays)
                result += expand(remapped, state, depth + 1, activeDefinitions, blocks)
              }
            },
          )
        }
        // A block only means something as a `MacroCall`'s argument, which the call reads from its
        // own children above. Anywhere else AndroidX's `PatternBlock.materialize` emits nothing,
        // so the block and its body are dropped rather than refused.
        node is RcLinkedNode.Container && node.operation is RcMacroBlock -> Unit
        node is RcLinkedNode.Container ->
          result +=
            RcLinkedNode.Container(
              node.operation,
              expand(node.children, state, depth, activeDefinitions, blocks),
            )
        else -> result += node
      }
      state.expandedNodes += 1
      if (state.expandedNodes > MAX_EXPANDED_NODES) {
        throw RcLinkException("Expanded document exceeds $MAX_EXPANDED_NODES nodes")
      }
    }
    return result
  }

  private data class ExpansionState(
    val references: MutableMap<Int, RcLinkedNode.Container>,
    val macros: MutableMap<Int, RcMacroDefine>,
    val arrays: MutableMap<Int, List<Int>>,
    private val newIdRemapper: () -> RcIdRemapper,
    val limits: RcWireLimits,
    val operationBudget: RcOperationBudget,
    var expandedNodes: Int = 0,
  ) {
    val idRemapper: RcIdRemapper by lazy(LazyThreadSafetyMode.NONE, newIdRemapper)
  }

  private sealed interface DefinitionKey {
    data class Reference(val id: Int) : DefinitionKey

    data class Macro(val id: Int) : DefinitionKey
  }

  private fun remap(
    nodes: List<RcLinkedNode>,
    remapper: RcIdRemapper,
    limits: RcWireLimits,
    operationBudget: RcOperationBudget,
  ): List<RcLinkedNode> {
    val output = RcWireWriter()
    val written = ArrayList<RcOperation>()
    fun write(node: RcLinkedNode) {
      RcDocumentCodec.encodeOperation(output, node.operation())
      written += node.operation()
      if (node is RcLinkedNode.Container) {
        node.children.forEach(::write)
        RcDocumentCodec.encodeOperation(output, RcNoArg(RcOpcodes.CONTAINER_END))
      }
    }
    nodes.forEach(::write)
    return linkNodes(
      RcDocumentCodec.decodeOperations(
        output.toByteArray(),
        extensions = RcWireExtensions.of(written),
        limits = limits,
        idRemapper = remapper,
        operationBudget = operationBudget,
      ),
    )
  }

  /**
   * Conservatively reserves every four-byte word that could be an id. Scanning at every byte offset
   * may reserve harmless literals too, but cannot miss a real encoded id and therefore keeps
   * generated macro-local ids collision-free without duplicating every codec's schema.
   */
  private fun reservedIds(operations: List<RcOperation>): Set<Int> {
    return buildSet {
      operations.forEach { operation ->
        // Support reporting links documents that may already contain an invalid operation. An
        // encoder-level validation failure must remain that operation's support issue rather than
        // being duplicated as an unrelated ContainerStructure failure. Such a document cannot be
        // executed, so omitting only its unencodable words from collision reservation is safe.
        val bytes =
          runCatching {
            RcWireWriter().also { RcDocumentCodec.encodeOperation(it, operation) }.toByteArray()
          }
            .getOrNull() ?: return@forEach
        for (offset in 0..bytes.size - 4) {
          val value =
            ((bytes[offset].toInt() and 0xff) shl 24) or
              ((bytes[offset + 1].toInt() and 0xff) shl 16) or
              ((bytes[offset + 2].toInt() and 0xff) shl 8) or
              (bytes[offset + 3].toInt() and 0xff)
          if (value in 42..0x3fffff) add(value)
        }
      }
    }
  }

  private fun RcLinkedNode.operation(): RcOperation =
    when (this) {
      is RcLinkedNode.Operation -> operation
      is RcLinkedNode.Container -> operation
    }

  private data class Frame(
    val operation: RcOperation,
    val parent: MutableList<RcLinkedNode>,
    val children: MutableList<RcLinkedNode>,
  )
}
