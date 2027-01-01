package ee.schimke.composeai.rcexpansion

import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtensionBody
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcIdRemapper
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationBudget
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireIdField
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import ee.schimke.composeai.rcplayer.protocol.RcWireScanSink
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import ee.schimke.composeai.rcplayer.protocol.startsContainer
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcLinkException

/**
 * What an extension makes of its containers when that depends on more than the document, such as a
 * list the host holds: one pass of an [RcDocumentExpander] over a document. Without one a
 * container's own [RcExtensionOperation.expand] decides, once, when the document is linked.
 */
@ExperimentalRcWireExtension
public interface RcExtensionExpansion {
  /**
   * Called for each of the extension's operations that opens no container, in document order and in
   * each copy of a body: what a later [expand] may need to know, such as what an id stands for.
   */
  public fun visit(operation: RcExtensionOperation) {}

  /** Says what becomes of [body], the content of the container [operation] opens. */
  public fun expand(operation: RcExtensionOperation, body: RcExpansionBody)
}

/** The content of a container, for an [RcExtensionExpansion] to place where the container was. */
@ExperimentalRcWireExtension
public interface RcExpansionBody : RcExtensionBody {
  /**
   * As [RcExtensionBody.repeat], for a copy that is made again as what it is a copy of changes.
   *
   * [declarations] are written ahead of the copy and are part of it: operations with codecs of
   * their own or the player's, in the body's ids, that say what the container's own ids are in this
   * copy where no id outside does.
   *
   * [key] says what the copy is of, among this container's copies. The copy with the same key has
   * the same ids the next time, so what it holds stays. Without one, a copy is known by its place.
   */
  public fun repeat(
    ids: Map<Int, Int> = emptyMap(),
    declarations: List<RcOperation> = emptyList(),
    key: Any? = null,
  )

  override fun repeat(ids: Map<Int, Int>): Unit = repeat(ids, emptyList(), null)
}

/**
 * Expands the containers of [document] that extensions repeat over what they, not the document,
 * hold. Each [expand] is a whole document with the containers gone and the copies in their place.
 *
 * An id keeps its meaning from one [expand] to the next: a copy has the ids it had under the same
 * key, and the ids of a copy that went are given out again only after the document that dropped it.
 * So a player that takes one as the next version of the last keeps what the others hold. When the
 * document itself changes, [next] carries that on.
 *
 * An operation with no codec of its own ([RcExtensionOperation.codec]) needs its extension's among
 * the `extensions` this is made with.
 *
 * A container inside a macro's definition is not expanded here. Not thread safe.
 */
@ExperimentalRcWireExtension
public class RcDocumentExpander
private constructor(
  private val document: RcDocument,
  private val limits: RcWireLimits,
  private val extensions: RcWireExtensions,
  previous: RcDocumentExpander?,
  mapId: (Int) -> Int,
) {
  public constructor(
    document: RcDocument,
    limits: RcWireLimits = RcWireLimits(),
    extensions: RcWireExtensions = RcWireExtensions.None,
  ) : this(document, limits, extensions, null, { id: Int -> id })

  private val documentIds: Set<Int> = usedIds(document.operations, extensions)
  private val ids: IdPool

  /**
   * Where each id of what the expander before [next] last made is now: moved as the document moved
   * it, or a copy's own, which stays unless the document now uses it. Empty without one before.
   */
  public val movedIds: Map<Int, Int>

  /** The ids the copies before [next] had, as they are now, until this one's first pass is done. */
  private var carried: Set<Int>

  init {
    val copied = previous?.root?.allIds().orEmpty()
    val moved = previous?.documentIds.orEmpty().associateWith(mapId)
    val taken = documentIds + moved.values
    // No id that meant something before is given to anything else.
    ids = IdPool(taken + moved.keys + copied)
    val kept = copied.associateWith { if (it in taken) ids.allocate() else it }
    movedIds = moved + kept
    carried = kept.values.toSet()
  }

  // An end that closes a definition would be taken for that of the container the definition is in.
  private val root: Copy =
    Copy(RcDocumentLinker.dropMacroBodyTerminators(document.operations), previous?.root)

  /** The operations of a body, or of the document, and the copies its own containers made. */
  private class Copy(
    var operations: List<RcOperation>,
    /** The same one in the expander before [next], until this one's first pass is done. */
    var before: Copy? = null,
  ) {
    var remapper: RcIdRemapper? = null
    var mappings: Map<Int, Int> = emptyMap()

    /** What is written ahead of the copy, and the ids that declares, of the body's. */
    var declarations: List<RcOperation> = emptyList()
    var declared: Set<Int> = emptySet()

    /** [declarations] in the copy's ids; null until they are written, and when either changed. */
    var written: List<RcOperation>? = null

    /** The copy's id for each one its body and declarations declare, or did. */
    val allocated = HashMap<Int, Int>()

    /**
     * What [before] had allocated, by the ids of the body now. One that is still declared moves to
     * [allocated] in the first pass.
     */
    var allocatedBefore: Map<Int, Int> = emptyMap()
    val containers = HashMap<Int, Map<Any, Copy>>()

    fun allIds(): Set<Int> = buildSet { addIds(this) }

    private fun addIds(ids: MutableSet<Int>) {
      ids += allocated.values
      containers.values.forEach { copies -> copies.values.forEach { it.addIds(ids) } }
    }

    /** Has the copy, and those in it, written again from the body of what it is in. */
    fun forgetOperations() {
      operations = emptyList()
      written = null
      containers.values.forEach { copies -> copies.values.forEach { it.forgetOperations() } }
    }

    fun forgetBefore() {
      before = null
      allocatedBefore = emptyMap()
      containers.values.forEach { copies -> copies.values.forEach { it.forgetBefore() } }
    }
  }

  /** A copy with no key is known by its place among its container's. */
  private data class Place(val index: Int)

  /**
   * The document as [expansions], by extension id, now make it. A container of an extension that is
   * not among them stays as it is.
   */
  public fun expand(expansions: Map<String, RcExtensionExpansion>): RcDocument {
    val pass = Pass(expansions)
    pass.write(root)
    root.forgetBefore()
    if (carried.isNotEmpty()) {
      // Of a copy that went with the last document, or of what its body no longer declares.
      (carried - root.allIds()).forEach(ids::free)
      carried = emptySet()
    }
    ids.release()
    return RcDocument(document.header, pass.output)
  }

  /**
   * An expander of [document], the next version of this one's, which [mapId] says how it
   * renumbered. A copy keeps the ids it had here under the same key, in the container that declares
   * the same ids ([RcExtensionOperation.declaredIds]), or that is in the same place among those
   * that declare none. This one is then done with.
   */
  public fun next(document: RcDocument, mapId: (Int) -> Int): RcDocumentExpander =
    RcDocumentExpander(document, limits, extensions, this, mapId)

  /** The copies made before [next] of the container at [start] in [copy], by key. */
  private fun copiesBefore(copy: Copy, start: Int): Map<Any, Copy> {
    val before = copy.before ?: return emptyMap()
    val operation = copy.operations[start] as RcExtensionOperation
    fun Copy.alike(declared: Set<Int>, map: (Int) -> Int) =
      operations.indices.filter { index ->
        val other = operations[index]
        other is RcExtensionOperation &&
          other.opcode == operation.opcode &&
          other.declaredIds.mapTo(HashSet(), map) == declared
      }
    val here = copy.alike(operation.declaredIds) { it }
    val there = before.alike(operation.declaredIds) { movedIds[it] ?: it }
    return there.getOrNull(here.indexOf(start))?.let(before.containers::get).orEmpty()
  }

  private inner class Pass(private val expansions: Map<String, RcExtensionExpansion>) {
    val output = ArrayList<RcOperation>(document.operations.size)
    private var copies = 0

    private fun spend(used: Int) {
      if (used > limits.maxOperations) {
        throw RcLinkException("Extensions expand the document past ${limits.maxOperations}")
      }
    }

    fun write(copy: Copy, from: Int = 0, until: Int = copy.operations.size) {
      var index = from
      while (index < until) {
        val operation = copy.operations[index]
        val expansion = (operation as? RcExtensionOperation)?.let { expansions[it.extensionId] }
        if (expansion != null && operation.opensContainer) {
          val end = containerEnd(copy.operations, index, until)
          expand(copy, index, end, operation, expansion)
          // A container the document never closes ends with what it is in.
          index = if (end < until) end + 1 else end
          continue
        }
        if (operation is RcMacroDefine && operation.body.isEmpty()) {
          // Its body follows it, up to a ContainerEnd, and reads arguments only a call gives it.
          val end = minOf(containerEnd(copy.operations, index, until) + 1, until)
          output += copy.operations.subList(index, end)
          spend(output.size)
          index = end
          continue
        }
        if (expansion != null) expansion.visit(operation)
        output += operation
        spend(output.size)
        index++
      }
    }

    private fun expand(
      copy: Copy,
      start: Int,
      end: Int,
      operation: RcExtensionOperation,
      expansion: RcExtensionExpansion,
    ) {
      val held = copy.containers[start].orEmpty()
      val before = if (held.isEmpty()) copiesBefore(copy, start) else emptyMap()
      val kept = LinkedHashMap<Any, Copy>()
      var played = false
      expansion.expand(
        operation,
        object : RcExpansionBody {
          override fun play() {
            if (played) {
              throw RcLinkException(
                "Extension ${operation.extensionId} placed one body, with its own ids, twice",
              )
            }
            played = true
            write(copy, start + 1, end)
          }

          override fun repeat(
            ids: Map<Int, Int>,
            declarations: List<RcOperation>,
            key: Any?,
          ) {
            spend(++copies)
            val name = key ?: Place(kept.size)
            if (name in kept) {
              throw RcLinkException("Extension ${operation.extensionId} repeats the key $name")
            }
            val next = held[name] ?: Copy(emptyList(), before[name])
            kept[name] = next
            val declared =
              if (declarations == next.declarations) next.declared
              else {
                next.declarations = declarations.toList()
                next.written = null
                declaredBy(declarations)
              }
            if (next.remapper == null || next.mappings != ids || next.declared != declared) {
              next.mapWith(ids, declared)
            }
            val body =
              if (next.operations.isEmpty()) copy.operations.subList(start + 1, end)
              else emptyList()
            // Once to declare the copy's ids, then again: an operation may name one ahead of its
            // declaration, as an action does the state it sets.
            // One that keeps its body has declared them all.
            if (next.operations.isEmpty()) next.remapped(next.declarations + body)
            val written =
              next.written ?: next.remapped(next.declarations).also { next.written = it }
            for (declaration in written) {
              if (declaration is RcExtensionOperation) {
                expansions[declaration.extensionId]?.visit(declaration)
              }
              output += declaration
              spend(output.size)
            }
            if (body.isNotEmpty()) next.operations = next.remapped(body)
            write(next)
          }
        },
      )
      for ((name, gone) in held) if (kept[name] !== gone) release(gone)
      if (!played) {
        // Only a body placed as it is has copies of its own here: those of the containers in it.
        for (inner in copy.containers.keys.filter { it in start + 1..<end }) {
          copy.containers.remove(inner)?.values?.forEach(::release)
        }
      }
      if (kept.isEmpty()) copy.containers.remove(start) else copy.containers[start] = kept
    }
  }

  /**
   * Has this copy read [ids] for its container's own, and [declared] for what is written ahead of
   * it. What it declared keeps its ids, and so do the copies its containers made, which are written
   * again from what it now reads.
   */
  private fun Copy.mapWith(ids: Map<Int, Int>, declared: Set<Int>) {
    if (remapper == null) {
      // An id that is gone moves as the one below it does, so it can end up where a later one that
      // is still there does: the later one has the place.
      allocatedBefore =
        before
          ?.allocated
          .orEmpty()
          .entries
          .sortedBy { it.key }
          .associate { (id, copied) -> (movedIds[id] ?: id) to movedIds.getValue(copied) }
    }
    mappings = ids
    this.declared = declared
    val pool = this@RcDocumentExpander.ids
    // Made anew, and with no id until something declares it: one that nothing declares any more is
    // the one outside again.
    remapper =
      RcIdRemapper.allocating(ids) { id ->
        allocated.getOrPut(id) { allocatedBefore[id] ?: pool.allocate() }
      }
    forgetOperations()
  }

  /** The ids [operations] declare. */
  private fun declaredBy(operations: List<RcOperation>): Set<Int> {
    val declared = HashSet<Int>()
    remapped(operations, RcIdRemapper.allocating { id -> id.also { declared += it } })
    return declared
  }

  private fun Copy.remapped(body: List<RcOperation>): List<RcOperation> =
    remapped(body, checkNotNull(remapper))

  private fun remapped(body: List<RcOperation>, remapper: RcIdRemapper): List<RcOperation> {
    if (body.isEmpty()) return emptyList()
    val output = RcWireWriter()
    val wire = RcWireExtensions.of(body, extensions)
    body.forEach { RcDocumentCodec.encodeOperation(output, it, wire) }
    return RcDocumentCodec.decodeOperations(
      output.toByteArray(),
      extensions = wire,
      limits = limits,
      idRemapper = remapper,
      operationBudget = RcOperationBudget(limits.maxOperations),
    )
  }

  private fun release(copy: Copy) {
    copy.allocated.values.forEach(ids::free)
    copy.containers.values.forEach { copies -> copies.values.forEach(::release) }
  }
}

/** Where the container [start] opens ends in [operations]: its `ContainerEnd`, or [until]. */
private fun containerEnd(operations: List<RcOperation>, start: Int, until: Int): Int {
  var depth = 0
  for (index in start until until) {
    val operation = operations[index]
    if (operation.opcode == RcOpcodes.CONTAINER_END) {
      if (--depth == 0) return index
    } else if (
      operation.startsContainer || operation is RcMacroDefine && operation.body.isEmpty()
    ) {
      depth++
    }
  }
  return until
}

/** Every id [operations] name. */
private fun usedIds(operations: List<RcOperation>, extensions: RcWireExtensions): Set<Int> {
  val wire = RcWireExtensions.of(operations, extensions)
  val output = RcWireWriter()
  operations.forEach { RcDocumentCodec.encodeOperation(output, it, wire) }
  val bytes = output.toByteArray()
  val used = HashSet<Int>()
  RcDocumentCodec.scan(
    bytes,
    object : RcWireScanSink {
      override fun idField(offset: Int, kind: Int) {
        used += RcWireIdField.read(bytes, offset, kind)
      }

      override fun operation(start: Int, end: Int, operation: RcOperation) = Unit
    },
    wire,
  )
  return used
}

/** Ids no operation of the document names; a freed one is given out again after the pass. */
private class IdPool(private val used: Set<Int>) {
  private var next = FIRST_ID
  private val free = ArrayDeque<Int>()
  private val freed = ArrayList<Int>()

  fun allocate(): Int {
    free.removeFirstOrNull()?.let {
      return it
    }
    while (next in used) next++
    if (next >= FIRST_OPERATOR) throw RcLinkException("Extensions expand past the id space")
    return next++
  }

  fun free(id: Int) {
    freed += id
  }

  fun release() {
    free += freed
    freed.clear()
  }
}

/** The first id a document may give out; below it are the player's own variables. */
private const val FIRST_ID = 42

/** From here up an id in a float reads as an expression's operator. */
private const val FIRST_OPERATOR = 0x300000
