package ee.schimke.composeai.rcdata

import ee.schimke.composeai.rcexpansion.RcExpansionBody
import ee.schimke.composeai.rcexpansion.RcExtensionExpansion
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcOperation

/** What a document's action did with structured data. */
@ExperimentalRcStructuredData
public sealed interface RcDataEvent {
  /** The source's name. */
  public val source: String

  /** Where in the source, with each loop's element named by its key. */
  public val path: List<RcDataStep>

  /**
   * The document wrote [value] at [path]. The player already shows the result, [data]; a host that
   * keeps the data itself takes it from here.
   */
  public data class Write(
    override val source: String,
    override val path: List<RcDataStep>,
    val value: RcDataScalar,
    val data: RcDataNode,
  ) : RcDataEvent

  /** The document called the host's action [name] with the part at [path]; null if it is gone. */
  public data class Action(
    val name: String,
    override val source: String,
    override val path: List<RcDataStep>,
    val data: RcDataNode?,
  ) : RcDataEvent
}

/** A part of the host's data that a document declares: where it is, and what is there. */
@ExperimentalRcStructuredData
public class RcDataPart
internal constructor(
  /** The source it is in, as the document declares it. */
  public val declaration: RcDataSource,
  private val parent: RcDataPart?,
  private val steps: List<RcDataStep>,
) {
  public val source: String
    get() = declaration.name

  public val path: List<RcDataStep> = parent?.path.orEmpty() + steps

  // What was last found, and under which value of the source: a player asks for the same value of
  // the same data several times a frame.
  private var root: RcDataNode? = null
  private var node: RcDataNode? = null
  private var byKey: Pair<RcDataStep, Map<String, RcDataNode>>? = null

  /** The part, in the source's current value [root]. */
  public fun node(root: RcDataNode?): RcDataNode? {
    if (root !== this.root) {
      this.root = root
      byKey = null
      val step = steps.singleOrNull()
      node =
        when {
          root == null -> null
          parent == null -> root.get(steps)
          step is RcDataStep.Key -> parent.element(root, step)
          else -> parent.node(root)?.get(steps)
        }
    }
    return node
  }

  /** The element [step] names. Each row of a list asks for its own, so they are found together. */
  private fun element(root: RcDataNode, step: RcDataStep.Key): RcDataNode? {
    val list = node(root) ?: return null
    val held = byKey?.takeIf { it.first == step.by }?.second
    val elements =
      held
        ?: HashMap<String, RcDataNode>().also { found ->
          for (element in list.elements) {
            val key = element.keyAt(step.by) ?: continue
            if (key !in found) found[key] = element
          }
          byKey = step.by to found
        }
    return elements[step.value]
  }
}

/** The parts a document's operations declare, by id. */
@ExperimentalRcStructuredData
public class RcDataParts {
  private val parts = HashMap<Int, RcDataPart>()

  /** Notes what [operation] declares. A part of one that nothing declared is not there. */
  public fun add(operation: RcOperation) {
    when (operation) {
      is RcDataSource -> parts[operation.id] = RcDataPart(operation, null, emptyList())
      is RcDataRef ->
        parts[operation.parentId]?.let {
          parts[operation.id] = RcDataPart(it.declaration, it, operation.steps)
        }
      else -> Unit
    }
  }

  public operator fun get(id: Int): RcDataPart? = parts[id]
}

/**
 * Repeats the body of each [RcDataForEach] for the elements its list has now. [data] is a source's
 * current value. In a copy the item is an [RcDataRef], to the element by its key where it has one,
 * so nothing else has to know of loops.
 */
@ExperimentalRcStructuredData
public class RcDataExpansion(private val data: (source: RcDataSource) -> RcDataNode?) :
  RcExtensionExpansion {
  private val parts = RcDataParts()

  override fun visit(operation: RcExtensionOperation) {
    parts.add(operation)
  }

  override fun expand(operation: RcExtensionOperation, body: RcExpansionBody) {
    val loop = operation as? RcDataForEach ?: return body.play()
    val list = parts[loop.listId] ?: return
    val by = loop.key.firstOrNull()
    val keys = HashSet<String>()
    list.node(data(list.declaration))?.elements.orEmpty().forEachIndexed { index, element ->
      val key = by?.let(element::keyAt)
      // An element without a key, or with one an earlier element has, has only its position.
      val step =
        if (key != null && keys.add(key)) RcDataStep.Key(by, key) else RcDataStep.Index(index)
      body.repeat(
        declarations =
          listOfNotNull(
            RcDataRef(loop.itemId, loop.listId, listOf(step)),
            if (loop.indexId == RcDataForEach.NoIndex) null
            else RcIntegerConstant(loop.indexId, index),
          ),
        key = step,
      )
    }
  }
}

/** This value of a part read as [type], or [fallback] read as it; null when that is not one. */
@ExperimentalRcStructuredData
public fun RcDataNode?.readOr(fallback: String, type: RcDataType): RcDataScalar? =
  this?.read(emptyList(), type)
    ?: textScalar(
      fallback,
      if (type == RcDataType.Count || type == RcDataType.Presence) RcDataType.Integer else type,
    )
