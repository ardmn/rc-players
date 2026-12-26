package ee.schimke.composeai.rcdata

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData

/**
 * Records structured data while a document is written by a creation API that has never heard of it.
 *
 * The creation API is given ordinary named values and named host actions, under names this recorder
 * hands out, and one component for each loop's body. [finish] then rewrites the document that came
 * of it: those names become [RcStructuredData] operations, and what was computed from a loop's item
 * moves into the loop.
 */
@ExperimentalRcStructuredData
public class RcDataRecorder {
  /** A part of the data being recorded: what a source, a path from one, or a loop's item is. */
  public class Part
  internal constructor(internal val base: Base, internal val steps: List<RcDataStep>) {
    override fun equals(other: Any?): Boolean =
      other is Part && base === other.base && steps == other.steps

    override fun hashCode(): Int = steps.hashCode()

    /** The part of this one at [steps]. */
    public operator fun plus(steps: List<RcDataStep>): Part =
      if (steps.isEmpty()) this else Part(base, this.steps + steps)
  }

  internal sealed interface Base {
    /** The loop whose item it is, or null for a source. */
    val loop: Loop?
  }

  private class SourceBase(val name: String, val format: String, val initial: ByteArray) : Base {
    override val loop: Loop? = null
  }

  internal class Loop(val list: Part, val key: List<RcDataStep>, val componentId: Int) : Base {
    override val loop: Loop = this
  }

  private sealed interface Named {
    val part: Part
  }

  private data class Value(override val part: Part, val type: RcDataType, val fallback: String) :
    Named

  private data class Index(override val part: Part) : Named

  private data class Write(override val part: Part, val type: RcDataType) : Named

  private data class Action(override val part: Part, val name: String) : Named

  private val sources = LinkedHashMap<String, SourceBase>()
  private val loops = ArrayList<Loop>()
  private val names = LinkedHashMap<Named, String>()

  /** The document's own state that each element of a loop has one of. */
  private val owned = HashMap<Int, Loop>()

  /** The source [name], in [format]; [initial] is what it holds until a host supplies it. */
  public fun source(name: String, format: RcDataFormat, initial: ByteArray): Part {
    val held = sources.getOrPut(name) { SourceBase(name, format.id, initial) }
    require(held.format == format.id && held.initial.contentEquals(initial)) {
      "The source \"$name\" is already recorded with another format or initial value"
    }
    return Part(held, emptyList())
  }

  /** The whole name of a named value to stand for [part] read as [type]. */
  public fun value(part: Part, type: RcDataType, fallback: String): String =
    name(Value(part, type, fallback))

  /** The name of a named host action, called with a [type], to stand for writing [part]. */
  public fun write(part: Part, type: RcDataType): String = name(Write(part, type))

  /** The name of a named host action to stand for calling the host's [action] with [part]. */
  public fun hostAction(action: String, part: Part): String = name(Action(part, action))

  /**
   * The item of a loop over [list] whose body is the component [componentId], and everything in it.
   * [key] is where an element's identity is: one step, or none for its position.
   */
  public fun loop(list: Part, key: List<RcDataStep>, componentId: Int): Part {
    require(key.size <= 1) { "An element's key is one step" }
    val loop =
      loops.firstOrNull { it.componentId == componentId }
        ?: Loop(list, key, componentId).also { loops += it }
    require(loop.list == list && loop.key == key) { "Component $componentId is another loop's" }
    return Part(loop, emptyList())
  }

  /** The whole name of a named integer to stand for the position of a loop's [item]. */
  public fun index(item: Part): String {
    require(item.base is Loop && item.steps.isEmpty()) { "Only a loop's item has a position" }
    return name(Index(item))
  }

  /**
   * Makes the document's own value [id] one that each of a loop's items has, not one they share.
   * [item] says which loop.
   */
  public fun own(item: Part, id: Int) {
    require(item.base is Loop && item.steps.isEmpty()) { "Only a loop's item has state" }
    owned[id] = item.base
  }

  private fun name(named: Named) = names.getOrPut(named) { "$NamePrefix${names.size}" }

  /** [document], written with this recorder's names, with the operations they stand for. */
  public fun finish(document: RcDocument): RcDocument =
    if (sources.isEmpty()) document else Finish(document).document()

  /** What a scope (the document, or a loop's body) starts with. */
  private class Scope {
    val operations = ArrayList<RcOperation>()
    val moved = ArrayList<RcOperation>()
  }

  private inner class Finish(private val source: RcDocument) {
    private val templates = source.operations.map(Template::of)
    private val byName = names.entries.associate { (named, name) -> name to named }

    /** The recorded value each named variable, and each action's name text, stands for. */
    private val values = HashMap<Int, Named>()
    private val actionNames = HashMap<Int, Named>()
    private val scopes = HashMap<Loop?, Scope>()

    /** Where each loop's component is: what a loop is inside of, whatever its list is a part of. */
    private val bodies = loops.associateWith(::bodyOf)
    private val partIds = HashMap<Pair<Base, List<RcDataStep>>, Int>()
    private var nextId = maxOf(FirstDataId, 1 + (templates.maxOfOrNull { it.ids.max(0) } ?: 0))

    private fun Set<Int>.max(least: Int) = maxOfOrNull { maxOf(it, least) } ?: least

    init {
      for (operation in source.operations) {
        when (operation) {
          is RcNamedVariable -> byName[operation.name]?.let { values[operation.id] = it }
          is RcTextData ->
            byName[operation.text]
              ?.takeIf { it is Write || it is Action }
              ?.let { actionNames[operation.id] = it }
          else -> Unit
        }
      }
    }

    private val Loop.depth: Int
      get() = loops.count { isIn(it) }

    private fun Loop.isIn(other: Loop): Boolean {
      val body = bodies.getValue(this)
      val around = bodies.getValue(other)
      return body.first in around && body.last in around
    }

    private fun scope(loop: Loop?) = scopes.getOrPut(loop, ::Scope)

    /** The id of [part], declared at the start of its scope the first time it is asked for. */
    private fun id(part: Part): Int =
      partIds.getOrPut(part.base to part.steps) {
        val base = part.base
        when {
          part.steps.isNotEmpty() -> {
            val parent = id(Part(base, emptyList()))
            val id = nextId++
            scope(base.loop).operations += RcDataRef(id, parent, part.steps)
            return@getOrPut id
          }
          base is SourceBase -> {
            val id = nextId++
            scope(null).operations += RcDataSource(id, base.name, base.format, base.initial)
            return@getOrPut id
          }
          else -> nextId++
        }
      }

    fun document(): RcDocument {
      // Every source is declared, one that nothing reads yet too: a host may still supply it.
      sources.values.forEach { id(Part(it, emptyList())) }
      val indexIds = HashMap<Loop, Int>()
      val idLoops = HashMap<Int, Loop>(owned)
      values.forEach { (id, named) ->
        val loop = named.part.base.loop
        if (loop != null) idLoops[id] = loop
        when (named) {
          is Value ->
            id(named.part).let { ref ->
              scope(loop).operations += RcDataValue(id, ref, named.type, named.fallback)
            }
          is Index -> indexIds[loop!!] = id
          else -> error("${byName.size} names, and $id is an action's")
        }
      }
      for (loop in loops) {
        val around = loop.list.base.loop ?: continue
        check(loop !== around && loop.isIn(around)) {
          "The loop in component ${loop.componentId} is over a list of another loop's item, outside it"
        }
      }
      val body = ArrayList<RcOperation>()
      val open = ArrayList<Pair<Loop, Int>>()
      val placed = HashMap<Loop, Int>()
      val seen = HashSet<Int>()
      templates.forEachIndexed { index, template ->
        bodies.entries
          .filter { it.value.first == index }
          .forEach { (loop, range) ->
            open += loop to range.last
            // Where the loop's own operations go, once everything they are made of is known.
            placed[loop] = body.size
          }
        val inside = open.lastOrNull()?.first
        rewritten(template)?.let { operation ->
          val used = template.ids.mapNotNull { idLoops[it] }
          val needed = used.maxByOrNull { it.depth }
          check(used.all { needed!!.isIn(it) }) {
            "$operation uses the items of loops that are not one inside the other"
          }
          if (needed == null || inside?.isIn(needed) == true) {
            body += operation
          } else {
            // Computed from a loop's item, or its state, and written before the loop: it is each
            // element's own.
            val declared = template.ids.filter { it !in seen && (it !in idLoops || it in owned) }
            check(declared.isNotEmpty() && operation.opcode !in RcOpcodes.CONTAINER_STARTS) {
              "$operation uses a loop's item outside the loop"
            }
            scope(needed).moved += operation
            declared.forEach { idLoops[it] = needed }
          }
        }
        seen += template.ids
        while (open.lastOrNull()?.second == index) {
          open.removeAt(open.lastIndex)
          body += RcDataForEachEnd
        }
      }
      // A loop's list is a part of the scope around it: ask for each before any scope is written.
      val listIds = loops.associateWith { id(it.list) }
      val starts =
        placed.entries.groupBy({ it.value }, { it.key }).mapValues { (_, loops) ->
          loops.sortedBy { it.depth }
        }
      val operations = ArrayList<RcOperation>()
      operations += scope(null).operations
      check(scope(null).moved.isEmpty())
      for (index in 0..body.size) {
        starts[index]?.forEach { loop ->
          val item = id(Part(loop, emptyList()))
          operations +=
            RcDataForEach(
              item,
              indexIds[loop] ?: RcDataForEach.NoIndex,
              listIds.getValue(loop),
              loop.key,
            )
          operations += scope(loop).operations
          operations += scope(loop).moved
        }
        if (index < body.size) operations += body[index]
      }
      return RcDocument(source.header.withOemProfile(), operations)
    }

    /** The operation [template] becomes, or null when it only stood for a recorded one. */
    private fun rewritten(template: Template): RcOperation? {
      val operation = template.operation
      return when {
        operation is RcNamedVariable && operation.id in values -> null
        operation is RcTextData && operation.id in actionNames -> null
        operation is RcHostNamedAction && operation.nameTextId in actionNames -> {
          val named = actionNames.getValue(operation.nameTextId)
          val part = id(named.part)
          when (named) {
            is Write -> RcDataWrite(part, named.type, operation.value.valueId)
            is Action -> RcDataHostAction(named.name, part)
            else -> error("$named is not an action")
          }
        }
        // The value a named variable starts with: the data gives it one instead.
        template.ids.size == 1 && template.ids.single() in values && operation.isConstant() -> null
        else -> operation
      }
    }

    private fun RcOperation.isConstant() =
      opcode == RcOpcodes.DATA_TEXT ||
        opcode == RcOpcodes.DATA_INT ||
        opcode == RcOpcodes.DATA_FLOAT ||
        opcode == RcOpcodes.DATA_BOOLEAN

    /** The operations of [loop]'s component, its end included. */
    private fun bodyOf(loop: Loop): IntRange {
      val start = templates.indexOfFirst {
        loop.componentId in it.ids && it.operation.opcode in RcOpcodes.CONTAINER_STARTS
      }
      check(start >= 0) { "The loop's component ${loop.componentId} is not in the document" }
      var depth = 0
      for (index in start until templates.size) {
        val opcode = templates[index].operation.opcode
        if (opcode in RcOpcodes.CONTAINER_STARTS) depth++
        if (opcode == RcOpcodes.CONTAINER_END && --depth == 0) return start..index
      }
      error("The loop's component ${loop.componentId} has no end")
    }
  }

  private companion object {
    const val NamePrefix = "rcdata:"
  }
}
