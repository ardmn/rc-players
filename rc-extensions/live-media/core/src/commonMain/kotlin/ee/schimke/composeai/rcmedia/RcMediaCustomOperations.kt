package ee.schimke.composeai.rcmedia

import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter

/** What an app's own state, or an argument of its own command, is in a document. */
@ExperimentalRcLiveMedia
public enum class RcMediaCustomType(public val wireValue: Int) {
  Boolean(0),
  Integer(1),
  Float(2),
  Text(3),
}

/**
 * Declares the boolean [enabledId]: whether [mediaId]'s player takes the app's own command now
 * whose name is the text [actionId].
 */
@ExperimentalRcLiveMedia
public data class RcMediaCustomCommandEnabled(
  val enabledId: Int,
  val mediaId: Int,
  val actionId: Int,
) : RcMediaOperation {
  override val codec: RcOperationCodec<RcMediaCustomCommandEnabled>
    get() = MediaCustomCommandEnabledCodec

  override val declaredIds: Set<Int>
    get() = setOf(enabledId)
}

/** One argument of an [RcMediaCustomCommandAction]: the text [keyId], and a value of [type]. */
@ExperimentalRcLiveMedia
public data class RcMediaArgument(
  val keyId: Int,
  val type: RcMediaCustomType,
  val valueId: Int,
)

/**
 * An action: gives [mediaId]'s player the app's own command whose name is the text [actionId], with
 * [arguments] as they are when it runs. It does nothing while the command isn't available.
 */
@ExperimentalRcLiveMedia
public data class RcMediaCustomCommandAction(
  val mediaId: Int,
  val actionId: Int,
  val arguments: List<RcMediaArgument> = emptyList(),
) : RcMediaOperation {
  init {
    require(arguments.size <= MAX_ARGUMENTS) {
      "A command takes $MAX_ARGUMENTS arguments at most, not ${arguments.size}"
    }
  }

  override val codec: RcOperationCodec<RcMediaCustomCommandAction>
    get() = MediaCustomCommandActionCodec

  public companion object {
    public const val MAX_ARGUMENTS: Int = 32
  }
}

/**
 * Declares [valueId], of [type]: what the app says of [mediaId] by the name that is the text
 * [keyId]. It is 0, false or empty while the app says nothing by that name, or something that is no
 * [type]: a number is read as any of the types but text, and text only as text.
 */
@ExperimentalRcLiveMedia
public data class RcMediaCustomState(
  val valueId: Int,
  val mediaId: Int,
  val keyId: Int,
  val type: RcMediaCustomType,
) : RcMediaOperation {
  override val codec: RcOperationCodec<RcMediaCustomState>
    get() = MediaCustomStateCodec

  override val declaredIds: Set<Int>
    get() = setOf(valueId)
}

private fun RcWireReader.readType(): RcMediaCustomType {
  val type = readInt("type")
  return RcMediaCustomType.entries.find { it.wireValue == type }
    ?: fail("type", "$type is no type of value")
}

internal object MediaCustomCommandEnabledCodec : RcOperationCodec<RcMediaCustomCommandEnabled> {
  override val spec = mediaSpec(0x56, "MediaCustomCommandEnabled")

  override fun decode(input: RcWireReader) =
    RcMediaCustomCommandEnabled(
      input.readDeclaredId("enabledId"),
      input.readId("mediaId"),
      input.readId("actionId"),
    )

  override fun encode(output: RcWireWriter, value: RcMediaCustomCommandEnabled) {
    output.writeInt(value.enabledId)
    output.writeInt(value.mediaId)
    output.writeInt(value.actionId)
  }
}

internal object MediaCustomCommandActionCodec : RcOperationCodec<RcMediaCustomCommandAction> {
  override val spec = mediaSpec(0x57, "MediaCustomCommandAction")

  override fun decode(input: RcWireReader): RcMediaCustomCommandAction {
    val mediaId = input.readId("mediaId")
    val actionId = input.readId("actionId")
    val count = input.readInt("argumentCount")
    if (count !in 0..RcMediaCustomCommandAction.MAX_ARGUMENTS) {
      input.fail("argumentCount", "$count is no number of arguments")
    }
    val arguments =
      List(count) {
        RcMediaArgument(input.readId("keyId"), input.readType(), input.readId("valueId"))
      }
    return RcMediaCustomCommandAction(mediaId, actionId, arguments)
  }

  override fun encode(output: RcWireWriter, value: RcMediaCustomCommandAction) {
    output.writeInt(value.mediaId)
    output.writeInt(value.actionId)
    output.writeInt(value.arguments.size)
    for (argument in value.arguments) {
      output.writeInt(argument.keyId)
      output.writeInt(argument.type.wireValue)
      output.writeInt(argument.valueId)
    }
  }
}

internal object MediaCustomStateCodec : RcOperationCodec<RcMediaCustomState> {
  override val spec = mediaSpec(0x58, "MediaCustomState")

  override fun decode(input: RcWireReader) =
    RcMediaCustomState(
      input.readDeclaredId("valueId"),
      input.readId("mediaId"),
      input.readId("keyId"),
      input.readType(),
    )

  override fun encode(output: RcWireWriter, value: RcMediaCustomState) {
    output.writeInt(value.valueId)
    output.writeInt(value.mediaId)
    output.writeInt(value.keyId)
    output.writeInt(value.type.wireValue)
  }
}
