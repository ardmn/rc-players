package ee.schimke.composeai.rcdata

import ee.schimke.composeai.rcplayer.protocol.RcDocument

/**
 * A part of the source [source] that a document names, whichever elements of a list it is in:
 * [steps] has a null for each of those.
 */
@ExperimentalRcStructuredData
public data class RcDataPlace(val source: String, val steps: List<RcDataStep?>) {
  /** `agenda.talks[].name`: as a path is written, after the source's name. */
  override fun toString(): String = source + path

  /** [toString] without the source: nothing for the whole value. */
  public val path: String
    get() = steps.joinToString("") { if (it == null) "[]" else textOf(listOf(it)) }
}

/**
 * What a document does with structured data, for a tool that checks it against what a host has: a
 * schema, or a contract. [rcDataUse] finds it. It says what the document may do, whatever data it
 * is given.
 */
@ExperimentalRcStructuredData
public class RcDataUse
internal constructor(
  /** The sources it declares, in order. */
  public val sources: List<RcDataSource>,
  /** The parts it reads a value from, and as what types. */
  public val reads: Map<RcDataPlace, Set<RcDataType>>,
  /** The lists it repeats its content for, and where in an element each one's keys are. */
  public val lists: Map<RcDataPlace, Set<RcDataStep>>,
  /** The parts it writes to, and as what types. */
  public val writes: Map<RcDataPlace, Set<RcDataType>>,
  /** The host's actions it may call, by name, and the parts it hands them. */
  public val actions: Map<String, Set<RcDataPlace>>,
  /** The ids it uses as parts that nothing before declares: a player finds nothing there. */
  public val undeclared: Set<Int>,
)

/**
 * What this document does with structured data. It has to be decoded with [RcStructuredData], and
 * only that extension's operations are looked at: another that uses its parts is for its own module
 * to look into.
 */
@ExperimentalRcStructuredData
public fun RcDocument.rcDataUse(): RcDataUse {
  val places = HashMap<Int, RcDataPlace>()
  val sources = ArrayList<RcDataSource>()
  val reads = LinkedHashMap<RcDataPlace, MutableSet<RcDataType>>()
  val lists = LinkedHashMap<RcDataPlace, MutableSet<RcDataStep>>()
  val writes = LinkedHashMap<RcDataPlace, MutableSet<RcDataType>>()
  val actions = LinkedHashMap<String, MutableSet<RcDataPlace>>()
  val undeclared = LinkedHashSet<Int>()
  fun place(id: Int): RcDataPlace? = places[id].also { if (it == null) undeclared += id }

  for (operation in operations) {
    when (operation) {
      is RcDataSource -> {
        sources += operation
        places[operation.id] = RcDataPlace(operation.name, emptyList())
      }
      is RcDataRef ->
        place(operation.parentId)?.let { parent ->
          val steps =
            operation.steps.map { step ->
              step.takeUnless { it is RcDataStep.Index || it is RcDataStep.Key }
            }
          places[operation.id] = parent.copy(steps = parent.steps + steps)
        }
      is RcDataForEach ->
        place(operation.listId)?.let { list ->
          places[operation.itemId] = list.copy(steps = list.steps + null)
          lists.getOrPut(list, ::LinkedHashSet) += operation.key
        }
      is RcDataValue ->
        place(operation.refId)?.let { reads.getOrPut(it, ::LinkedHashSet) += operation.type }
      is RcDataWrite ->
        place(operation.refId)?.let { writes.getOrPut(it, ::LinkedHashSet) += operation.type }
      is RcDataHostAction ->
        place(operation.refId)?.let { actions.getOrPut(operation.name, ::LinkedHashSet) += it }
      else -> Unit
    }
  }
  return RcDataUse(sources, reads, lists, writes, actions, undeclared)
}
