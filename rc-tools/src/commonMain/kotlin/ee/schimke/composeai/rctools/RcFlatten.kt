@file:OptIn(ExperimentalRcStructuredData::class, ExperimentalRcWireExtension::class)

package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcdata.ExperimentalRcStructuredData
import ee.schimke.composeai.rcdata.RcDataException
import ee.schimke.composeai.rcdata.RcDataExpansion
import ee.schimke.composeai.rcdata.RcDataHostAction
import ee.schimke.composeai.rcdata.RcDataNode
import ee.schimke.composeai.rcdata.RcDataNumberEncoding
import ee.schimke.composeai.rcdata.RcDataOperation
import ee.schimke.composeai.rcdata.RcDataPart
import ee.schimke.composeai.rcdata.RcDataParts
import ee.schimke.composeai.rcdata.RcDataRef
import ee.schimke.composeai.rcdata.RcDataScalar
import ee.schimke.composeai.rcdata.RcDataSource
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.RcDataType
import ee.schimke.composeai.rcdata.RcDataValue
import ee.schimke.composeai.rcdata.RcDataWrite
import ee.schimke.composeai.rcdata.RcJson
import ee.schimke.composeai.rcdata.RcProtobuf
import ee.schimke.composeai.rcdata.RcStructuredData
import ee.schimke.composeai.rcdata.RcXml
import ee.schimke.composeai.rcdata.readOr
import ee.schimke.composeai.rcexpansion.RcDocumentExpander
import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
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
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireIdField
import ee.schimke.composeai.rcplayer.protocol.RcWireScanSink
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter

/** The extensions that `rcedit` can write out, or leave as they are while it does another. */
private val extensions = RcWireExtensions(listOf(RcStructuredData) + LOWERED)
private val formats = listOf(RcJson, RcProtobuf, RcXml).associateBy { it.id }

/** The document [bytes], which may have the operations of the extensions here. */
internal fun extended(path: String, bytes: ByteArray): RcDocument = decode(path, bytes, extensions)

/** The names of the sources of structured data that [bytes] declares; none if it has no such. */
internal fun dataSources(path: String, bytes: ByteArray): Set<String> =
  decode(path, bytes, extensions)
    .operations
    .filterIsInstance<RcDataSource>()
    .map { it.name }
    .toSet()

/**
 * The document [bytes] with its data in it, as a plain one that any player plays: [data] holds the
 * sources, by name, and one that is not there has the value the document came with. Its loops are
 * written out, each value is a constant, and an action on the data is an ordinary named host
 * action: `do ` and its name with the part's place as its value, or for one that wrote to the data
 * `set ` and the place, with the value. `setb ` sets a boolean, with 1 or 0.
 */
internal fun flattened(
  path: String,
  bytes: ByteArray,
  data: Map<String, ByteArray>,
  note: (String) -> Unit,
): RcDocument {
  val document = decode(path, bytes, extensions)
  if (document.operations.none { it is RcDataOperation }) return document
  val nodes = HashMap<String, RcDataNode?>()

  fun parse(source: RcDataSource): RcDataNode? {
    val value = data[source.name] ?: source.initial
    if (value.isEmpty()) {
      note("there is no data for ${source.name}, which -s can give: what it says is left empty")
      return null
    }
    val format = formats[source.format] ?: fail("$path: ${source.name} is in ${source.format}")
    try {
      return format.parse(value)
    } catch (e: RcDataException) {
      fail("${source.name} is not ${source.format}: ${e.message}")
    }
  }

  fun node(source: RcDataSource): RcDataNode? {
    if (source.name !in nodes) nodes[source.name] = parse(source)
    return nodes[source.name]
  }

  val expanded =
    try {
      RcDocumentExpander(document, extensions = extensions)
        .expand(mapOf(RcStructuredData.id to RcDataExpansion(::node)))
    } catch (e: IllegalArgumentException) {
      fail("$path: ${e.message}")
    }
  val parts = RcDataParts()
  val used = usedIds(expanded.operations).toHashSet()
  var next = FIRST_ID
  val output = ArrayList<RcOperation>()

  fun part(id: Int): RcDataPart = parts[id] ?: fail("$path: nothing declares the data @$id")

  // A text belongs beside the action, in its handler, as the name of any host action does.
  fun text(text: String): Int {
    if (text.encodeToByteArray().size > MAX_TEXT_BYTES) {
      fail("$path: an action's place is longer than a document's text may be")
    }
    while (!used.add(next)) next++
    output += RcTextData(next, text)
    return next
  }

  for (operation in expanded.operations) {
    when (operation) {
      is RcDataSource,
      is RcDataRef -> parts.add(operation)
      is RcDataValue -> {
        val part = part(operation.refId)
        val value = part.node(node(part.declaration)).readOr(operation.fallback, operation.type)
        val size = (value as? RcDataScalar.Text)?.value?.encodeToByteArray()?.size ?: 0
        if (size > MAX_TEXT_BYTES) {
          fail(
            "${part.place} is a text of $size bytes, and a document may have $MAX_TEXT_BYTES in one",
          )
        }
        output += constant(operation.id, operation.type, value)
      }
      is RcDataHostAction -> {
        val part = part(operation.refId)
        val name = text("do ${operation.name}")
        val value = RcHostNamedActionValue.TextValue(text(part.place))
        output += RcHostNamedAction(name, value)
      }
      is RcDataWrite -> {
        val part = part(operation.refId)
        val value =
          when (operation.type) {
            RcDataType.Text -> RcHostNamedActionValue.TextValue(operation.valueId)
            RcDataType.Float -> RcHostNamedActionValue.FloatValue(operation.valueId)
            else -> RcHostNamedActionValue.IntegerValue(operation.valueId)
          }
        val set = if (operation.type == RcDataType.Boolean) "setb" else "set"
        output += RcHostNamedAction(text("$set ${part.place}"), value)
      }
      is RcDataOperation -> fail("$path: a loop over data in a macro cannot be written out")
      else -> output += operation
    }
  }
  val actions = expanded.operations.count { it is RcDataHostAction }
  if (actions > 0) {
    note("${plural(actions, "action")} on the data tell the app where in it, not what is there")
  }
  val writes = expanded.operations.count { it is RcDataWrite }
  if (writes > 0) {
    note(
      "${plural(writes, "action")} that changed the data only tell the app now, as \"set …\": " +
        "the document stays as it is",
    )
  }
  val vendors = output.any { it is RcExtensionOperation }
  return RcDocument(expanded.header.let { if (vendors) it else it.withoutVendors() }, output)
}

/** The path to this part from its source's name. */
private val RcDataPart.place: String
  get() = (listOf(RcDataStep.Field(source)) + path).asText().removePrefix(".")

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

/** This path as `rcDataPath` reads it, but nothing for the whole value. */
internal fun List<RcDataStep>.asText(): String =
  joinToString("") { step ->
    when (step) {
      is RcDataStep.Index -> "[${step.index}]"
      is RcDataStep.Key -> {
        val plain = step.value.isNotEmpty() && step.value.none { it in "]\"" }
        "[${name(step.by)}=${if (plain) step.value else "\"${step.value}\""}]"
      }
      is RcDataStep.Field ->
        if (step.name.isNotEmpty() && step.name[0] !in "@#" && step.name.none { it in ".[]=\"" }) {
          ".${step.name}"
        } else {
          "[\"${step.name}\"]"
        }
      else -> ".${name(step)}"
    }
  }

private fun name(step: RcDataStep): String =
  when (step) {
    is RcDataStep.Field -> step.name
    is RcDataStep.Attribute -> "@${step.name}"
    is RcDataStep.Number ->
      "#${step.number}" +
        when (step.encoding) {
          RcDataNumberEncoding.AsFound -> ""
          RcDataNumberEncoding.ZigZag -> "z"
          RcDataNumberEncoding.Fixed32 -> "f"
          RcDataNumberEncoding.Fixed64 -> "F"
          RcDataNumberEncoding.Double -> "d"
        }
    is RcDataStep.Index,
    is RcDataStep.Key -> error("An element's key is a field")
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

private fun usedIds(operations: List<RcOperation>): Set<Int> {
  val bytes = encodeOperations(operations)
  val used = HashSet<Int>()
  RcDocumentCodec.scan(
    bytes,
    object : RcWireScanSink {
      override fun idField(offset: Int, kind: Int) {
        used += RcWireIdField.read(bytes, offset, kind)
      }

      override fun operation(start: Int, end: Int, operation: RcOperation) = Unit
    },
    extensions,
  )
  return used
}

private fun encodeOperations(operations: List<RcOperation>): ByteArray {
  val output = RcWireWriter()
  operations.forEach { RcDocumentCodec.encodeOperation(output, it, extensions) }
  return output.toByteArray()
}

/** The first id a document may give out; below it are the player's own variables. */
private const val FIRST_ID = 42

/** The most bytes a player reads in one text. */
private const val MAX_TEXT_BYTES = 4_000
