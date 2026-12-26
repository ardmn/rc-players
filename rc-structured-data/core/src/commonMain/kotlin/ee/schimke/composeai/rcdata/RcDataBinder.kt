package ee.schimke.composeai.rcdata

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderProperty
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcIdRemapper
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireIdField
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import ee.schimke.composeai.rcplayer.protocol.RcWireScanSink
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter

/** What a document's action did with structured data. */
@ExperimentalRcStructuredData
public sealed interface RcDataEvent {
  /** The source's name. */
  public val source: String

  /** Where in the source, with each loop's element named by its key. */
  public val path: List<RcDataStep>

  /**
   * The document wrote [value] at [path]. The binder already holds the result, [data], and shows
   * it; a host that keeps the data itself takes it from here.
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

/**
 * A document that uses [RcStructuredData], with its data: it binds one to the other into a plain
 * document that any player draws.
 *
 * [bind] writes each `DataValue` as the constant the data gives it, a loop's operations once for
 * each element, and each data action as a named host action, whose name [event] understands. An id
 * keeps its meaning from one [bind] to the next, a loop's included, whose elements keep theirs by
 * key. So new values alone change nothing but constants, an added element adds only its own
 * operations, and a player that takes changes (`RcLiveDocument`) keeps the rest as it was.
 *
 * Not thread safe.
 */
@ExperimentalRcStructuredData
public class RcDataBinder(
  document: RcDocument,
  formats: List<RcDataFormat> = Formats,
  private val limits: RcWireLimits = RcWireLimits(),
) {
  private val header = document.header.withoutOemProfile()
  private val sources = LinkedHashMap<String, Source>()
  private val root: List<Template>
  private val ids: IdAllocator

  private class Source(val format: RcDataFormat, var data: RcDataNode?)

  init {
    val templates = TemplateReader(document.operations).read()
    root = templates.root
    ids = IdAllocator(templates.lowestId, templates.highestId)
    for (operation in document.operations) {
      if (operation !is RcDataSource) continue
      val format =
        formats.firstOrNull { it.id == operation.format }
          ?: throw RcDataException("No format \"${operation.format}\" for \"${operation.name}\"")
      val data = operation.initial.takeIf { it.isNotEmpty() }?.let(format::parse)
      if (sources.put(operation.name, Source(format, data)) != null) {
        throw RcDataException("The source \"${operation.name}\" is declared twice")
      }
    }
  }

  /** The sources the document declares: each one's name and its format's id. */
  public val sourceFormats: Map<String, String>
    get() = sources.mapValues { it.value.format.id }

  /** The current value of [source], with the document's writes; null when it has none yet. */
  public fun data(source: String): RcDataNode? = source(source).data

  /** Replaces the value of [source]. The next [bind] shows it. */
  public fun update(source: String, data: RcDataNode?) {
    source(source).data = data
  }

  /** Replaces the value of [source] by [bytes], in its own format. */
  public fun update(source: String, bytes: ByteArray) {
    val held = source(source)
    held.data = held.format.parse(bytes)
  }

  private fun source(name: String) =
    requireNotNull(sources[name]) { "The document has no source \"$name\"" }

  /** A part of the data in scope: where it is, and what is there now. */
  private class Part(val source: String, val path: List<RcDataStep>, val data: RcDataNode?)

  private class BoundAction(val operation: RcDataOperation, val part: Part)

  /** The ids and operations of one run of a loop's body (or of the document), kept by its key. */
  private class Instance(val parent: Instance?, val locals: Map<Int, Int>) {
    val operations = HashMap<Template, RcOperation>()
    val actionNames = HashMap<Template, Int>()
    val loops = HashMap<Template, Map<String, Instance>>()

    fun id(id: Int): Int = locals[id] ?: parent?.id(id) ?: id
  }

  private val document = Instance(null, emptyMap())
  private var actions = emptyMap<String, BoundAction>()

  /** The document with its data in it, as a plain document. */
  public fun bind(): RcDocument {
    val pass = BindPass()
    pass.write(root, document, HashMap())
    actions = pass.actions
    ids.release()
    return RcDocument(header, pass.output)
  }

  private inner class BindPass {
    val output = ArrayList<RcOperation>()
    val actions = HashMap<String, BoundAction>()
    private var elements = 0

    private fun emit(operation: RcOperation) {
      spend(output.size)
      output += operation
    }

    /** Fails if [used] operations, or elements even of an empty loop, are all there may be. */
    private fun spend(used: Int) {
      if (used >= limits.maxOperations) {
        throw RcDataException("The data makes more than ${limits.maxOperations} operations")
      }
    }

    fun write(templates: List<Template>, instance: Instance, parts: MutableMap<Int, Part>) {
      for (template in templates) {
        when (val operation = template.operation) {
          is RcDataOperation -> write(template, operation, instance, parts)
          else -> emit(instance.operations.getOrPut(template) { template.renamed(instance::id) })
        }
      }
    }

    private fun write(
      template: Template,
      operation: RcDataOperation,
      instance: Instance,
      parts: MutableMap<Int, Part>,
    ) {
      fun part(id: Int) = parts[id] ?: throw RcDataException("No part $id is in scope")
      when (operation) {
        is RcDataSource ->
          parts[operation.id] = Part(operation.name, emptyList(), source(operation.name).data)
        is RcDataRef -> {
          val parent = part(operation.parentId)
          val path = parent.path + operation.steps
          parts[operation.id] = Part(parent.source, path, parent.data?.get(operation.steps))
        }
        is RcDataValue -> {
          val type = operation.type
          val value =
            part(operation.refId).data?.read(emptyList(), type)
              ?: textScalar(operation.fallback, type.constant)
          emit(value.constant(instance.id(operation.id), type))
        }
        is RcDataForEach -> repeat(template, operation, part(operation.listId), instance, parts)
        is RcDataForEachEnd -> Unit
        is RcDataWrite ->
          bindAction(template, instance, BoundAction(operation, part(operation.refId))) {
            val valueId = instance.id(operation.valueId)
            when (operation.type) {
              RcDataType.Text -> RcHostNamedActionValue.TextValue(valueId)
              RcDataType.Float -> RcHostNamedActionValue.FloatValue(valueId)
              else -> RcHostNamedActionValue.IntegerValue(valueId)
            }
          }
        is RcDataHostAction ->
          bindAction(template, instance, BoundAction(operation, part(operation.refId))) {
            RcHostNamedActionValue.None
          }
      }
    }

    private fun repeat(
      template: Template,
      loop: RcDataForEach,
      list: Part,
      instance: Instance,
      parts: Map<Int, Part>,
    ) {
      val held = instance.loops[template].orEmpty()
      val kept = LinkedHashMap<String, Instance>()
      val by = loop.key.firstOrNull()
      list.data?.elements.orEmpty().forEachIndexed { index, element ->
        spend(elements++)
        val key = by?.let { element.keyAt(it) }
        // An element without a key, or with one an earlier element has, has only its position.
        val step =
          if (key != null && "k$key" !in kept) RcDataStep.Key(by, key) else RcDataStep.Index(index)
        val name = if (step is RcDataStep.Key) "k${step.value}" else "i$index"
        val item =
          held[name]
            ?: Instance(instance, template.localIds.associateWith { ids.allocate(like = it) })
        kept[name] = item
        if (loop.indexId != RcDataForEach.NoIndex) {
          emit(RcIntegerConstant(item.id(loop.indexId), index))
        }
        val scope = HashMap(parts)
        scope[loop.itemId] = Part(list.source, list.path + step, element)
        write(template.body, item, scope)
      }
      held.forEach { (name, item) -> if (name !in kept) release(item) }
      instance.loops[template] = kept
    }

    private fun release(instance: Instance) {
      instance.locals.values.forEach(ids::free)
      instance.actionNames.values.forEach(ids::free)
      instance.loops.values.forEach { loop -> loop.values.forEach(::release) }
    }

    private fun bindAction(
      template: Template,
      instance: Instance,
      action: BoundAction,
      value: () -> RcHostNamedActionValue,
    ) {
      val nameId = instance.actionNames.getOrPut(template) { ids.allocate(like = FirstDataId) }
      val name = "$ActionPrefix$nameId"
      actions[name] = action
      // Beside the action, inside its handler, as a host action's constant name is written.
      emit(RcTextData(nameId, name))
      emit(RcHostNamedAction(nameId, value()))
    }
  }

  /**
   * Handles the named host action [name], called with [value], of the document [bind] last made:
   * carries out a write, and says what the document did. Null when the action is not one of these
   * operations', so is the host's own.
   */
  public fun event(name: String, value: RcDataScalar?): RcDataEvent? {
    val action = actions[name] ?: return null
    val part = action.part
    val held = source(part.source)
    return when (val operation = action.operation) {
      is RcDataHostAction ->
        RcDataEvent.Action(operation.name, part.source, part.path, held.data?.get(part.path))
      is RcDataWrite -> {
        val scalar =
          if (operation.type == RcDataType.Boolean && value is RcDataScalar.Integer) {
            RcDataScalar.Boolean(value.value != 0)
          } else {
            value ?: return null
          }
        val next = held.data?.set(part.path, scalar) ?: return null
        held.data = next
        RcDataEvent.Write(part.source, part.path, scalar, next)
      }
      else -> null
    }
  }

  public companion object {
    /** The formats a binder reads unless it is given others. */
    public val Formats: List<RcDataFormat> = listOf(RcJson, RcProtobuf, RcXml)

    private const val ActionPrefix = "rcdata:"

    /** Decodes a document that may use [RcStructuredData]; a player's own decoder refuses one. */
    public fun decode(bytes: ByteArray, limits: RcWireLimits = RcWireLimits()): RcDocument =
      RcDocumentCodec.decode(bytes, RcWireExtensions(RcStructuredData), limits)

    /** Encodes a document that may use [RcStructuredData]. */
    public fun encode(document: RcDocument): ByteArray =
      RcDocumentCodec.encode(document, RcWireExtensions(RcStructuredData))
  }
}

/** The type of the constant a [RcDataType] is read into. */
private val RcDataType.constant: RcDataType
  get() = if (this == RcDataType.Count || this == RcDataType.Presence) RcDataType.Integer else this

private fun RcDataScalar?.constant(id: Int, type: RcDataType): RcOperation =
  when (type.constant) {
    RcDataType.Text -> RcTextData(id, this?.asText().orEmpty())
    RcDataType.Float ->
      RcFloatConstant(id, RcFloatWord.literal((this as? RcDataScalar.Float)?.value ?: 0f))
    else ->
      RcIntegerConstant(
        id,
        when (this) {
          is RcDataScalar.Integer -> value
          is RcDataScalar.Boolean -> if (value) 1 else 0
          else -> 0
        },
      )
  }

/** [this] saying, or not saying, that the document uses a vendor's operations. */
internal fun RcHeader.withOemProfile(): RcHeader = withProfiles {
  it or RcExtendedOpcode.PROFILE_OEM
}

private fun RcHeader.withoutOemProfile(): RcHeader = withProfiles {
  it and RcExtendedOpcode.PROFILE_OEM.inv()
}

private fun RcHeader.withProfiles(change: (Int) -> Int): RcHeader {
  if (!modern) return this
  val held = properties.firstOrNull { it.key == RcHeader.DOC_PROFILES }
  val profiles = (held?.value as? RcHeaderValue.IntValue)?.value ?: 0
  if (change(profiles) == profiles) return this
  val next = RcHeaderProperty(RcHeader.DOC_PROFILES, RcHeaderValue.IntValue(change(profiles)))
  return copy(properties = properties.filter { it !== held } + next)
}

/**
 * Data ids from 42 up, component ids from -2 down; a freed one is used again from the next bind.
 */
private class IdAllocator(private var lowest: Int, private var highest: Int) {
  private val free = ArrayDeque<Int>()
  private val freeComponents = ArrayDeque<Int>()
  private val freed = ArrayList<Int>()

  fun allocate(like: Int): Int =
    if (like < 0) freeComponents.removeFirstOrNull() ?: --lowest
    else {
      free.removeFirstOrNull()
        ?: (++highest).also {
          if (it >= FirstOperatorId) throw RcDataException("The data needs too many ids")
        }
    }

  fun free(id: Int) {
    freed += id
  }

  fun release() {
    freed.forEach { if (it < 0) freeComponents += it else free += it }
    freed.clear()
  }
}

/** `RemoteComposeState.START_ID`: ids below it are the player's own. */
internal const val FirstDataId = 42

/** Where the words that share an id's place but name an operator start. */
internal const val FirstOperatorId = 0x300000

/** Whether [id] names something in the document: a value it declares, or a component. */
internal fun isDocumentId(id: Int): Boolean = id in FirstDataId until FirstOperatorId || id < -1

/** An operation as the document has it, and for a loop its body. */
internal class Template(
  val operation: RcOperation,
  private val bytes: ByteArray,
  private val fields: IntArray,
) {
  var body: List<Template> = emptyList()

  /**
   * A loop's ids that each element has its own of: what the loop declares, as in a Loom macro, and
   * what nothing outside it names.
   */
  var localIds: List<Int> = emptyList()

  /** The document ids this operation declares or names, a nested body's not included. */
  val ids: Set<Int> =
    when (operation) {
      is RcDataSource -> setOf(operation.id)
      is RcDataRef -> setOf(operation.id, operation.parentId)
      is RcDataValue -> setOf(operation.id, operation.refId)
      is RcDataForEach ->
        setOf(operation.itemId, operation.indexId, operation.listId) - RcDataForEach.NoIndex
      is RcDataWrite -> setOf(operation.refId, operation.valueId)
      is RcDataHostAction -> setOf(operation.refId)
      else ->
        buildSet {
          for (i in fields.indices step 2) {
            val id = RcWireIdField.read(bytes, fields[i], fields[i + 1])
            if (isDocumentId(id)) add(id)
          }
        }
    }

  /** The ones of [ids] this operation declares: those a Loom macro would make its own. */
  fun declared(): Set<Int> =
    when (operation) {
      is RcDataSource -> setOf(operation.id)
      is RcDataRef -> setOf(operation.id)
      is RcDataValue -> setOf(operation.id)
      is RcDataForEach -> setOf(operation.itemId, operation.indexId) - RcDataForEach.NoIndex
      is RcDataOperation -> emptySet()
      else -> {
        val remapper = RcIdRemapper.expanding(reservedIds = ids)
        RcDocumentCodec.decodeOperations(bytes, idRemapper = remapper)
        ids.filterTo(HashSet()) { remapper.resolve(it) != it }
      }
    }

  /** The operation with each of its ids through [id]. */
  fun renamed(id: (Int) -> Int): RcOperation {
    var next: ByteArray? = null
    for (i in fields.indices step 2) {
      val from = RcWireIdField.read(bytes, fields[i], fields[i + 1])
      if (!isDocumentId(from)) continue
      val to = id(from)
      if (to == from) continue
      val copy = next ?: bytes.copyOf().also { next = it }
      RcWireIdField.write(copy, fields[i], fields[i + 1], to)
    }
    return next?.let { scanOperation(it).operation } ?: operation
  }

  companion object {
    fun of(operation: RcOperation): Template {
      if (operation is RcDataOperation) return Template(operation, NoBytes, NoFields)
      val output = RcWireWriter()
      RcDocumentCodec.encodeOperation(output, operation)
      val bytes = output.toByteArray()
      return Template(operation, bytes, scanOperation(bytes).fields.toIntArray())
    }
  }
}

private val NoBytes = ByteArray(0)
private val NoFields = IntArray(0)

private class ScannedOperation : RcWireScanSink {
  /** Each id field's offset, then its kind. */
  val fields = ArrayList<Int>()
  lateinit var operation: RcOperation

  override fun idField(offset: Int, kind: Int) {
    fields += offset
    fields += kind
  }

  override fun operation(start: Int, end: Int, operation: RcOperation) {
    this.operation = operation
  }
}

private fun scanOperation(bytes: ByteArray) =
  ScannedOperation().also { RcDocumentCodec.scan(bytes, it) }

/** Reads a document's operations into templates, loops with their bodies. */
private class TemplateReader(operations: List<RcOperation>) {
  private val templates = operations.map(Template::of)
  private var at = 0

  lateinit var root: List<Template>
    private set

  var lowestId = -1
    private set

  var highestId = FirstDataId - 1
    private set

  /** How many operations name each id. */
  private val uses = HashMap<Int, Int>()

  fun read(): TemplateReader {
    for (template in templates) {
      for (id in template.ids) {
        uses[id] = (uses[id] ?: 0) + 1
        if (id < lowestId) lowestId = id
        if (id > highestId) highestId = id
      }
    }
    root = body(null, HashMap())
    return this
  }

  /** The operations up to the end of [loop], or of the document, counting their ids in [used]. */
  private fun body(loop: Template?, used: MutableMap<Int, Int>): List<Template> = buildList {
    fun use(id: Int, count: Int) {
      used[id] = (used[id] ?: 0) + count
    }
    while (at < templates.size) {
      val template = templates[at++]
      if (template.operation is RcDataForEachEnd) {
        if (loop == null) throw RcDataException("DataForEachEnd without its DataForEach")
        return@buildList
      }
      add(template)
      template.ids.forEach { use(it, 1) }
      if (template.operation is RcDataForEach) {
        val inside = HashMap<Int, Int>()
        template.body = body(template, inside)
        inside.forEach { (id, count) -> use(id, count) }
        val declared = template.declared() + template.body.flatMap { it.declared() }
        template.localIds = (declared + inside.keys.filter { inside[it] == uses[it] }).sorted()
      }
    }
    if (loop != null) throw RcDataException("DataForEach without its DataForEachEnd")
  }
}
