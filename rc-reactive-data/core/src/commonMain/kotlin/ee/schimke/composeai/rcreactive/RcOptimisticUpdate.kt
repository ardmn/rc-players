package ee.schimke.composeai.rcreactive

import ee.schimke.composeai.rcdata.RcDataType
import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperationSpec
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter

/**
 * An action, for a click or any other handler: calls the host's action [name] with the part
 * [refId], as `RcDataHostAction` does, and shows [changes] to the same source from that moment
 * until its outcome is here. When the host refuses the action, or fails, all of them are undone,
 * and then [unwind] is made, which stays as any write of the document's own does.
 *
 * `reactive-data.json` beside this module's build file is its schema for AndroidX's generator.
 */
@ExperimentalRcReactiveData
public data class RcOptimisticUpdate(
  val name: String,
  val refId: Int,
  val changes: List<Change>,
  val unwind: List<Change> = emptyList(),
) : RcExtensionOperation {
  /**
   * The part [refId] is to show the value [valueId] has, of the type [type], when it runs. With no
   * type [valueId] is another part, and [refId] shows all that is in it: an object or a list. With
   * no [valueId], which only [unwind] can have, it is why the action was refused, as text.
   */
  public data class Change(val refId: Int, val type: RcDataType?, val valueId: Int?) {
    init {
      require(valueId != null || type == RcDataType.Text) { "A reason is text, not $type" }
      require(type != RcDataType.Count && type != RcDataType.Presence) { "$type cannot be written" }
    }
  }

  init {
    require(changes.all { it.valueId != null }) { "There is no reason before there is an answer" }
  }

  override val extensionId: String
    get() = RcReactiveData.id

  override val codec: RcOperationCodec<RcOptimisticUpdate>
    get() = OptimisticUpdateCodec

  override val opcode: Int
    get() = codec.spec.opcode
}

internal object OptimisticUpdateCodec : RcOperationCodec<RcOptimisticUpdate> {
  override val spec =
    RcOperationSpec(RcExtendedOpcode.of(RcReactiveData.VENDOR_ID, 16), "OptimisticUpdate")

  override fun decode(input: RcWireReader) =
    RcOptimisticUpdate(
      input.readUtf8("actionName", MAX_NAME_BYTES),
      input.readId("refId"),
      List(input.readU16("changes")) { change(input, unwinds = false) },
      List(input.readU16("unwind")) { change(input, unwinds = true) },
    )

  private fun change(input: RcWireReader, unwinds: Boolean): RcOptimisticUpdate.Change {
    val refId = input.readId("refId")
    val wire = input.readU8("valueType")
    if (wire == REASON && unwinds) {
      input.readInt("valueId")
      return RcOptimisticUpdate.Change(refId, RcDataType.Text, valueId = null)
    }
    val type = WRITTEN.firstOrNull { it.wire == wire }
    if (type == null && wire != PART) input.fail("valueType", "No type $wire that can be written")
    return RcOptimisticUpdate.Change(refId, type, input.readId("valueId"))
  }

  override fun encode(output: RcWireWriter, value: RcOptimisticUpdate) {
    output.writeUtf8(value.name)
    output.writeInt(value.refId)
    for (changes in listOf(value.changes, value.unwind)) {
      output.writeU16(changes.size)
      for (change in changes) {
        output.writeInt(change.refId)
        output.writeU8(if (change.valueId == null) REASON else change.type?.wire ?: PART)
        output.writeInt(change.valueId ?: 0)
      }
    }
  }
}

private const val MAX_NAME_BYTES = 4_000

/** What is written in the place of a type when a change is a whole part. */
private const val PART = 255

/** As [PART], when it is why the action was refused. */
private const val REASON = 254

private val WRITTEN =
  listOf(RcDataType.Text, RcDataType.Integer, RcDataType.Float, RcDataType.Boolean)
