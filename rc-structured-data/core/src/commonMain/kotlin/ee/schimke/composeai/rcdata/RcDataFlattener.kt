package ee.schimke.composeai.rcdata

import ee.schimke.composeai.rcexpansion.RcDocumentExpander
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireIdField
import ee.schimke.composeai.rcplayer.protocol.RcWireScanSink
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter

/**
 * Writes the data a document reads into it, as a plain document any player plays: its loops are
 * written out and each value is a constant.
 *
 * An action on the data is a named host action, `do ` and its name, with the part's place as its
 * value: a path ([asText]) whose first name is the source, without the dot ahead of it. One that
 * wrote to the data is the action `set ` and the place, with the value, or `setb ` and the place
 * for a boolean, whose value is 1 or 0. The document itself does not change until it is flattened
 * again. [RcDataMessage] is what either says ([rcDataMessage]).
 *
 * A text longer than a plain document may have in one is put together from several. A player puts
 * together at most 16,384 characters, so a longer value is cut there, and an action whose place is
 * longer is left out: a part of its place would name another.
 *
 * One flattener makes the versions of one document: a row keeps its ids by its key from one to the
 * next, so a player keeps what it holds. [data] is a source's value at the time. [extensions] are
 * those of other vendors' operations that have no codec of their own. Not thread-safe.
 */
@ExperimentalRcStructuredData
public class RcDataFlattener(
  private val extensions: RcWireExtensions = RcWireExtensions(RcStructuredData),
  private val data: (source: RcDataSource) -> RcDataNode?,
) {
  private var document: RcDocument? = null
  private var expander: RcDocumentExpander? = null
  private var used = emptySet<Int>()

  /**
   * The ids of the names and places of actions, and of the parts of long texts, taken from the top
   * of those a value may have.
   */
  private var texts = LinkedHashMap<String, Int>()

  /** The ids of what each two of those are together, in the order they are put together. */
  private var joined = LinkedHashMap<Pair<Int, Int>, Int>()
  private var nextText = LAST_ID

  /** The last version's operations made here, so an equal one is the same instance in the next. */
  private var made = HashMap<RcOperation, RcOperation>()

  /**
   * What each id of the last version is in the newest, where that is another: only a new document
   * moves any.
   */
  public var movedIds: Map<Int, Int> = emptyMap()
    private set

  /**
   * [document] with the data in it. [moved] is what each id of the document before is in this one;
   * null when this one is not a version of that. Throws [IllegalArgumentException] for one with a
   * loop inside a macro, which only its calls could write out.
   */
  public fun flatten(document: RcDocument, moved: ((Int) -> Int)? = { it }): RcDocument {
    val expander = expander(document, moved)
    val expanded = expander.expand(mapOf(RcStructuredData.id to RcDataExpansion(data)))
    val parts = RcDataParts()
    val names = LinkedHashMap<String, Int>()
    val now = HashMap<RcOperation, RcOperation>()
    fun same(operation: RcOperation) = (made[operation] ?: operation).also { now[operation] = it }
    val joins = LinkedHashMap<Pair<Int, Int>, Int>()
    fun name(text: String) = names.getOrPut(text) { texts[text] ?: textId() }
    fun join(parts: List<String>): Int =
      parts.drop(1).fold(name(parts.first())) { left, part ->
        val both = left to name(part)
        joins.getOrPut(both) { joined[both] ?: textId() }
      }
    fun text(text: String) = join(text.parts())
    // A part that nothing declares is that of a loop which was not written out.
    fun part(id: Int) =
      requireNotNull(parts[id]) { "A loop over data in a macro cannot be written out" }

    val body = ArrayList<RcOperation>(expanded.operations.size)
    for (operation in expanded.operations) {
      when (operation) {
        !is RcExtensionOperation -> body += operation
        is RcDataSource,
        is RcDataRef -> parts.add(operation)
        is RcDataValue -> {
          val part = part(operation.refId)
          val value = part.node(data(part.declaration)).readOr(operation.fallback, operation.type)
          val parts = (value as? RcDataScalar.Text)?.value?.cut()?.parts().orEmpty()
          body +=
            same(
              if (operation.type == RcDataType.Text && parts.size > 1)
                RcTextMerge(operation.id, join(parts.dropLast(1)), name(parts.last()))
              else constant(operation.id, operation.type, value),
            )
        }
        is RcDataHostAction -> {
          val place = part(operation.refId).place
          if (place.length <= MAX_TEXT) {
            val at = RcHostNamedActionValue.TextValue(text(place))
            body += same(RcHostNamedAction(text(DO + operation.name), at))
          }
        }
        is RcDataWrite -> {
          val value =
            when (operation.type) {
              RcDataType.Text -> RcHostNamedActionValue.TextValue(operation.valueId)
              RcDataType.Float -> RcHostNamedActionValue.FloatValue(operation.valueId)
              else -> RcHostNamedActionValue.IntegerValue(operation.valueId)
            }
          val set = if (operation.type == RcDataType.Boolean) SET_BOOLEAN else SET
          val name = set + part(operation.refId).place
          if (name.length <= MAX_TEXT) body += same(RcHostNamedAction(text(name), value))
        }
        is RcDataForEach ->
          throw IllegalArgumentException("A loop over data in a macro cannot be written out")
        else -> body += operation
      }
    }
    // By id, so a row that moves leaves them as they are.
    val declared =
      names.entries
        .sortedByDescending { it.value }
        .map { (text, id) ->
          same(RcTextData(id, text))
        } + joins.map { (both, id) -> same(RcTextMerge(id, both.first, both.second)) }
    texts = names
    joined = joins
    made = now
    val vendors = body.any { it is RcExtensionOperation }
    return RcDocument(
      if (vendors) expanded.header else expanded.header.withoutVendors(),
      declared + body,
    )
  }

  private fun expander(document: RcDocument, moved: ((Int) -> Int)?): RcDocumentExpander {
    val before = expander
    if (before != null && moved != null && document === this.document) {
      movedIds = emptyMap()
      return before
    }
    val next =
      if (before == null || moved == null) RcDocumentExpander(document, extensions = extensions)
      else before.next(document, moved)
    movedIds = next.movedIds.filter { (from, to) -> from != to }
    used = usedIds(document)
    texts.values.removeAll(used)
    joined.values.removeAll(used)
    this.document = document
    expander = next
    return next
  }

  private fun textId(): Int {
    do {
      nextText = if (nextText <= LAST_ID - TEXT_IDS) LAST_ID else nextText - 1
    } while (nextText in used || nextText in texts.values || nextText in joined.values)
    return nextText
  }

  private fun usedIds(document: RcDocument): Set<Int> {
    val wire = RcWireExtensions.of(document.operations, extensions)
    val output = RcWireWriter()
    document.operations.forEach { RcDocumentCodec.encodeOperation(output, it, wire) }
    val bytes = output.toByteArray()
    val ids = HashSet<Int>()
    RcDocumentCodec.scan(
      bytes,
      object : RcWireScanSink {
        override fun idField(offset: Int, kind: Int) {
          ids += RcWireIdField.read(bytes, offset, kind)
        }

        override fun operation(start: Int, end: Int, operation: RcOperation) = Unit
      },
      wire,
    )
    return ids
  }

  private companion object {
    /** The last id of a plain value; those above it are of arrays and the like. */
    const val LAST_ID = 0xFFFFF

    /** How far down from [LAST_ID] texts go before ids that are free again are used again. */
    const val TEXT_IDS = 0x80000
  }
}

/** The characters a player puts together at most in one text, as `RcTextMerge` does in AndroidX. */
private const val MAX_TEXT = 16 * 1024

/** As much of this as a player can put together, not ending within a character. */
private fun String.cut(): String =
  when {
    length <= MAX_TEXT -> this
    this[MAX_TEXT - 1].isHighSurrogate() && this[MAX_TEXT].isLowSurrogate() -> take(MAX_TEXT - 1)
    else -> take(MAX_TEXT)
  }

/** This in parts that each fit in a document's text, none of which ends within a character. */
private fun String.parts(): List<String> {
  // No character takes more than three bytes, or four as a pair.
  if (length <= MaxDataTextBytes / 3) return listOf(this)
  val parts = ArrayList<String>()
  var start = 0
  var bytes = 0
  var at = 0
  while (at < length) {
    val pair = this[at].isHighSurrogate() && at + 1 < length && this[at + 1].isLowSurrogate()
    val size =
      when {
        pair -> 4
        this[at].code < 0x80 -> 1
        this[at].code < 0x800 -> 2
        else -> 3
      }
    if (bytes + size > MaxDataTextBytes) {
      parts += substring(start, at)
      start = at
      bytes = 0
    }
    bytes += size
    at += if (pair) 2 else 1
  }
  return parts + substring(start)
}

private const val SET = "set "
private const val SET_BOOLEAN = "setb "
private const val DO = "do "

private val RcDataPart.place: String
  get() = textOf(listOf(RcDataStep.Field(source)) + path).removePrefix(".")

/**
 * What the named host action [name] of a flattened document says, with its [value]: null for one
 * that is not one of [RcDataFlattener]'s, or not about [sources], whose names these are.
 */
@ExperimentalRcStructuredData
public fun rcDataMessage(
  name: String,
  value: RcDataScalar,
  sources: Collection<String>,
): RcDataMessage? {
  val kind = listOf(SET, SET_BOOLEAN, DO).firstOrNull { name.startsWith(it) } ?: return null
  val rest = name.substring(kind.length)
  val place = if (kind == DO) (value as? RcDataScalar.Text)?.value ?: return null else rest
  val steps =
    try {
      rcDataPath(if (place.startsWith('[')) place else ".$place")
    } catch (_: IllegalArgumentException) {
      return null
    }
  val source = (steps.firstOrNull() as? RcDataStep.Field)?.name?.takeIf { it in sources }
  if (source == null) return null
  val path = steps.drop(1)
  return when (kind) {
    DO -> RcDataMessage.Action(rest, source, path)
    SET -> RcDataMessage.Write(source, path, value)
    else -> {
      val set = (value as? RcDataScalar.Integer)?.value ?: return null
      RcDataMessage.Write(source, path, RcDataScalar.Boolean(set != 0))
    }
  }
}

private fun constant(id: Int, type: RcDataType, value: RcDataScalar?): RcOperation =
  when (type) {
    RcDataType.Text -> RcTextData(id, (value as? RcDataScalar.Text)?.value.orEmpty())
    RcDataType.Float ->
      RcFloatConstant(id, RcFloatWord.literal((value as? RcDataScalar.Float)?.value ?: 0f))
    else ->
      RcIntegerConstant(
        id,
        when (value) {
          is RcDataScalar.Integer -> value.value
          is RcDataScalar.Boolean -> if (value.value) 1 else 0
          else -> 0
        },
      )
  }

/** This header no longer saying that the document may have a vendor's operations. */
private fun RcHeader.withoutVendors(): RcHeader =
  copy(
    properties =
      properties.map { property ->
        val value = property.value
        if (property.key != RcHeader.DOC_PROFILES || value !is RcHeaderValue.IntValue) property
        else
          property.copy(
            value = RcHeaderValue.IntValue(value.value and RcExtendedOpcode.PROFILE_OEM.inv()),
          )
      },
  )
