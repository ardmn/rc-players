package ee.schimke.composeai.rcvisibility

import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperationSpec
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter

/**
 * The extension that lets a document name the parts of it whose visibility the app wants to know:
 * its one operation is [RcReportVisibility].
 */
@ExperimentalRcPartVisibility
public object RcPartVisibilityExtension : RcWireExtension {
  override val id: String = "ee.schimke.composeai.rcvisibility"

  override val codecs: List<RcOperationCodec<out RcExtensionOperation>> =
    listOf(ReportVisibilityCodec)
}

/**
 * A modifier of a component: it is part [name], and the player tells the app once [share] of it has
 * been visible for [afterMillis] without a break, and again when it no longer is. [valueId] is a
 * text that says which one it is of several with the name, such as a session's id; null for none. A
 * [share] of 0 is any of it.
 *
 * `part-visibility.json` beside this module's build file is its schema for AndroidX's generator.
 */
@ExperimentalRcPartVisibility
public data class RcReportVisibility(
  val name: String,
  val valueId: Int?,
  val share: Float,
  val afterMillis: Int,
) : RcExtensionOperation {
  init {
    require(name.isNotEmpty()) { "A part needs a name" }
    require(share in 0f..1f) { "A share is 0 to 1, not $share" }
    require(afterMillis >= 0) { "A time can't be $afterMillis ms" }
  }

  override val extensionId: String
    get() = RcPartVisibilityExtension.id

  override val codec: RcOperationCodec<RcReportVisibility>
    get() = ReportVisibilityCodec

  override val opcode: Int
    get() = codec.spec.opcode
}

internal object ReportVisibilityCodec : RcOperationCodec<RcReportVisibility> {
  /** The vendor of `RcStructuredData`, of whose numbers this extension has 0x40 to 0x4F. */
  private const val VENDOR_ID = 0x5953
  private const val MAX_NAME_BYTES = 4_000

  override val spec = RcOperationSpec(RcExtendedOpcode.of(VENDOR_ID, 0x40), "ReportVisibility")

  override fun decode(input: RcWireReader): RcReportVisibility {
    val name = input.readUtf8("partName", MAX_NAME_BYTES)
    if (name.isEmpty()) input.fail("partName", "A part needs a name")
    val valueId = input.readId("valueId").takeIf { it != 0 }
    val share = input.readFloatWord("share").value
    if (share !in 0f..1f) input.fail("share", "A share is 0 to 1, not $share")
    val afterMillis = input.readInt("afterMillis")
    if (afterMillis < 0) input.fail("afterMillis", "A time can't be $afterMillis ms")
    return RcReportVisibility(name, valueId, share, afterMillis)
  }

  override fun encode(output: RcWireWriter, value: RcReportVisibility) {
    output.writeUtf8(value.name)
    output.writeInt(value.valueId ?: 0)
    output.writeFloatWord(RcFloatWord.literal(value.share))
    output.writeInt(value.afterMillis)
  }
}
