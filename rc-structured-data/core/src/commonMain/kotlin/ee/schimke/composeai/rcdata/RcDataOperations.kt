package ee.schimke.composeai.rcdata

import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcExtensionBody
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperationSpec
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter

/**
 * The structured data operations, as an extension of vendor [VENDOR_ID] in AndroidX's OEM format.
 * `structured-data.json` beside this module's build file is the same schema for AndroidX's
 * `remote-generator`, which makes readers and writers of it for its other languages.
 */
@ExperimentalRcStructuredData
public object RcStructuredData : RcWireExtension {
  public const val VENDOR_ID: Int = 0x5953

  override val id: String = "ee.schimke.composeai.rcdata"

  override val version: Int = 1

  override val codecs: List<RcOperationCodec<out RcDataOperation>> =
    listOf(
      DataSourceCodec,
      DataRefCodec,
      DataValueCodec,
      DataForEachCodec,
      DataWriteCodec,
      DataHostActionCodec,
    )
}

/** An operation of [RcStructuredData]. */
@ExperimentalRcStructuredData
public sealed interface RcDataOperation : RcExtensionOperation {
  override val extensionId: String
    get() = RcStructuredData.id

  override val codec: RcOperationCodec<out RcDataOperation>

  override val opcode: Int
    get() = codec.spec.opcode
}

private fun dataOpcode(localId: Int) = RcExtendedOpcode.of(RcStructuredData.VENDOR_ID, localId)

/**
 * Declares the structured value [name] the host supplies, whole, as [id]: the root every path
 * starts from. [initial] is its value until the host supplies one, and may be empty.
 */
@ExperimentalRcStructuredData
public class RcDataSource(
  public val id: Int,
  public val name: String,
  public val format: String,
  public val initial: ByteArray,
) : RcDataOperation {
  override val codec: RcOperationCodec<RcDataSource>
    get() = DataSourceCodec

  override val declaredIds: Set<Int>
    get() = setOf(id)

  override fun equals(other: Any?): Boolean =
    other is RcDataSource &&
      id == other.id &&
      name == other.name &&
      format == other.format &&
      initial.contentEquals(other.initial)

  override fun hashCode(): Int = (id * 31 + name.hashCode()) * 31 + initial.contentHashCode()

  override fun toString(): String =
    "RcDataSource(id=$id, name=$name, format=$format, initial=${initial.size} bytes)"
}

/**
 * Declares the part of [parentId] (a source, another part or a loop's item) at [steps], as [id].
 */
@ExperimentalRcStructuredData
public data class RcDataRef(val id: Int, val parentId: Int, val steps: List<RcDataStep>) :
  RcDataOperation {
  override val codec: RcOperationCodec<RcDataRef>
    get() = DataRefCodec

  override val declaredIds: Set<Int>
    get() = setOf(id)
}

/**
 * Reads the part [refId] as [type] into the ordinary value [id]: a text, a float, or an integer for
 * the rest. Any operation can use the value, and it changes when the data does. [fallback] is its
 * text where the data has no such value.
 */
@ExperimentalRcStructuredData
public data class RcDataValue(
  val id: Int,
  val refId: Int,
  val type: RcDataType,
  val fallback: String,
) : RcDataOperation {
  override val codec: RcOperationCodec<RcDataValue>
    get() = DataValueCodec

  override val declaredIds: Set<Int>
    get() = setOf(id)
}

/**
 * Repeats its content, the operations up to its `ContainerEnd`, for each element of the list
 * [listId]. In them [itemId] is the element, as a part, and [indexId] its position, as an integer
 * (or [NoIndex]). [key] is where an element's identity is (one step), so an element keeps its
 * component and its state when the list around it changes; empty when its position is all it has.
 */
@ExperimentalRcStructuredData
public data class RcDataForEach(
  val itemId: Int,
  val indexId: Int,
  val listId: Int,
  val key: List<RcDataStep>,
) : RcDataOperation {
  override val codec: RcOperationCodec<RcDataForEach>
    get() = DataForEachCodec

  override val declaredIds: Set<Int>
    get() = if (indexId == NoIndex) setOf(itemId) else setOf(itemId, indexId)

  override val opensContainer: Boolean
    get() = true

  /** Nothing: only the host's data says which elements there are ([RcDataExpansion]). */
  override fun expand(body: RcExtensionBody): Unit = Unit

  public companion object {
    /** The [indexId] of a loop whose operations never read an element's position. */
    public const val NoIndex: Int = -1
  }
}

/**
 * An action, for a click or any other handler: writes the value [valueId] into the part [refId].
 */
@ExperimentalRcStructuredData
public data class RcDataWrite(val refId: Int, val type: RcDataType, val valueId: Int) :
  RcDataOperation {
  override val codec: RcOperationCodec<RcDataWrite>
    get() = DataWriteCodec
}

/** An action: hands the part [refId], itself structured, to the host under [name]. */
@ExperimentalRcStructuredData
public data class RcDataHostAction(val name: String, val refId: Int) : RcDataOperation {
  override val codec: RcOperationCodec<RcDataHostAction>
    get() = DataHostActionCodec
}

private object DataSourceCodec : RcOperationCodec<RcDataSource> {
  override val spec = RcOperationSpec(dataOpcode(1), "DataSource")

  override fun decode(input: RcWireReader) =
    RcDataSource(
      input.readDeclaredId("id"),
      input.readUtf8("sourceName", MaxDataTextBytes),
      input.readUtf8("format", MaxDataTextBytes),
      input.readByteArray("initial", MaxDataBytes),
    )

  override fun encode(output: RcWireWriter, value: RcDataSource) {
    output.writeInt(value.id)
    output.writeUtf8(value.name)
    output.writeUtf8(value.format)
    output.writeByteArray(value.initial)
  }
}

private object DataRefCodec : RcOperationCodec<RcDataRef> {
  override val spec = RcOperationSpec(dataOpcode(2), "DataRef")

  // A row's key is the data's own, of any length, and a loop that is written out is read back.
  override fun decode(input: RcWireReader) =
    RcDataRef(
      input.readDeclaredId("id"),
      input.readId("parentId"),
      input.readSteps("steps", MaxDataBytes),
    )

  override fun encode(output: RcWireWriter, value: RcDataRef) {
    output.writeInt(value.id)
    output.writeInt(value.parentId)
    output.writeSteps(value.steps)
  }
}

private object DataValueCodec : RcOperationCodec<RcDataValue> {
  override val spec = RcOperationSpec(dataOpcode(3), "DataValue")

  override fun decode(input: RcWireReader) =
    RcDataValue(
      input.readDeclaredId("id"),
      input.readId("refId"),
      input.readType("valueType"),
      input.readUtf8("fallback", MaxDataTextBytes),
    )

  override fun encode(output: RcWireWriter, value: RcDataValue) {
    output.writeInt(value.id)
    output.writeInt(value.refId)
    output.writeU8(value.type.wire)
    output.writeUtf8(value.fallback)
  }
}

private object DataForEachCodec : RcOperationCodec<RcDataForEach> {
  override val spec = RcOperationSpec(dataOpcode(4), "DataForEach")

  override fun decode(input: RcWireReader) =
    RcDataForEach(
      input.readDeclaredId("itemId"),
      input.readDeclaredId("indexId"),
      input.readId("listId"),
      input.readSteps("key").also {
        if (it.size > 1) input.fail("key", "An element's key is one step, not ${it.size}")
      },
    )

  override fun encode(output: RcWireWriter, value: RcDataForEach) {
    output.writeInt(value.itemId)
    output.writeInt(value.indexId)
    output.writeInt(value.listId)
    output.writeSteps(value.key)
  }
}

private object DataWriteCodec : RcOperationCodec<RcDataWrite> {
  override val spec = RcOperationSpec(dataOpcode(6), "DataWrite")

  override fun decode(input: RcWireReader) =
    RcDataWrite(
      input.readId("refId"),
      input.readType("valueType").also {
        if (it == RcDataType.Count || it == RcDataType.Presence) {
          input.fail("valueType", "$it cannot be written")
        }
      },
      input.readId("valueId"),
    )

  override fun encode(output: RcWireWriter, value: RcDataWrite) {
    output.writeInt(value.refId)
    output.writeU8(value.type.wire)
    output.writeInt(value.valueId)
  }
}

private object DataHostActionCodec : RcOperationCodec<RcDataHostAction> {
  override val spec = RcOperationSpec(dataOpcode(7), "DataHostAction")

  override fun decode(input: RcWireReader) =
    RcDataHostAction(input.readUtf8("actionName", MaxDataTextBytes), input.readId("refId"))

  override fun encode(output: RcWireWriter, value: RcDataHostAction) {
    output.writeUtf8(value.name)
    output.writeInt(value.refId)
  }
}

internal const val MaxDataTextBytes = 4_000
internal const val MaxDataBytes = 4 * 1024 * 1024
private const val MaxSteps = 64

// `DataStep.kind`.
private const val STEP_NAME = 0
private const val STEP_NUMBER = 1
private const val STEP_INDEX = 2
private const val STEP_KEY = 3
private const val STEP_ATTRIBUTE = 4
private const val STEP_ATTRIBUTE_KEY = 5

internal fun RcWireReader.readType(field: String): RcDataType {
  val wire = readU8(field)
  return RcDataType.entries.firstOrNull { it.wire == wire } ?: fail(field, "Unknown type $wire")
}

/** A path, whose names and keys have up to [maxText] bytes: a loop's own is short. */
internal fun RcWireReader.readSteps(
  field: String,
  maxText: Int = MaxDataTextBytes,
): List<RcDataStep> {
  val count = readU16(field)
  if (count > MaxSteps) fail(field, "A path has 0 to $MaxSteps steps, not $count")
  return List(count) { readStep(field, maxText) }
}

private fun RcWireReader.readStep(field: String, maxText: Int): RcDataStep {
  val kind = readU8(field)
  val encodingWire = readU8(field)
  val encoding =
    RcDataNumberEncoding.entries.firstOrNull { it.wire == encodingWire }
      ?: fail(field, "Unknown number encoding $encodingWire")
  val number = readInt(field)
  val name = readUtf8(field, maxText)
  val value = readUtf8(field, maxText)
  return when (kind) {
    STEP_NAME -> RcDataStep.Field(name)
    STEP_NUMBER -> RcDataStep.Number(number, encoding)
    STEP_INDEX -> RcDataStep.Index(number)
    STEP_ATTRIBUTE -> RcDataStep.Attribute(name)
    STEP_KEY ->
      RcDataStep.Key(
        if (number != 0) RcDataStep.Number(number, encoding) else RcDataStep.Field(name),
        value,
      )
    STEP_ATTRIBUTE_KEY -> RcDataStep.Key(RcDataStep.Attribute(name), value)
    else -> fail(field, "Unknown step kind $kind")
  }
}

internal fun RcWireWriter.writeSteps(steps: List<RcDataStep>) {
  require(steps.size <= MaxSteps) { "A path has at most $MaxSteps steps, not ${steps.size}" }
  writeU16(steps.size)
  steps.forEach { step ->
    when (step) {
      is RcDataStep.Field -> writeStep(STEP_NAME, name = step.name)
      is RcDataStep.Number -> writeStep(STEP_NUMBER, step.encoding, step.number)
      is RcDataStep.Index -> writeStep(STEP_INDEX, number = step.index)
      is RcDataStep.Attribute -> writeStep(STEP_ATTRIBUTE, name = step.name)
      is RcDataStep.Key ->
        when (val by = step.by) {
          is RcDataStep.Number -> writeStep(STEP_KEY, by.encoding, by.number, value = step.value)
          is RcDataStep.Attribute ->
            writeStep(STEP_ATTRIBUTE_KEY, name = by.name, value = step.value)
          else -> writeStep(STEP_KEY, name = (by as RcDataStep.Field).name, value = step.value)
        }
    }
  }
}

private fun RcWireWriter.writeStep(
  kind: Int,
  encoding: RcDataNumberEncoding = RcDataNumberEncoding.AsFound,
  number: Int = 0,
  name: String = "",
  value: String = "",
) {
  writeU8(kind)
  writeU8(encoding.wire)
  writeInt(number)
  writeUtf8(name)
  writeUtf8(value)
}
