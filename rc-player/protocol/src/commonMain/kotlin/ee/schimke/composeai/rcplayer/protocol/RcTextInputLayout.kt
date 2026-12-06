package ee.schimke.composeai.rcplayer.protocol

/**
 * AndroidX's standard text input container. Its content lays out as a top-start box; these sparse
 * attributes describe the platform editor and the optional painted hint.
 */
public data class RcTextInputLayout(
  val componentId: Int,
  val animationId: Int,
  val textId: Int,
  val attributes: List<Attribute>,
) : RcOperation {
  override val opcode: Int = RcOpcodes.LAYOUT_TEXT_INPUT

  /**
   * The last value wins when an attribute occurs more than once. Missing values default to zero.
   */
  public fun attribute(id: Int): Int = attributes.lastOrNull { it.id == id }?.value ?: 0

  public data class Attribute(
    val id: Int, // lint-ok: public attribute key used in named arguments
    val value: Int, // lint-ok: public attribute payload used in named arguments
  )

  public companion object {
    public const val KEYBOARD_TYPE: Int = 1
    public const val IME_ACTION: Int = 2
    public const val INPUT_FLAGS: Int = 3
    public const val MAX_LENGTH: Int = 4
    public const val FILTER: Int = 5
    public const val HINT_ID: Int = 6
    public const val CONTENT_TYPE: Int = 7
  }
}

internal object TextInputLayoutCodec : RcOperationCodec<RcTextInputLayout> {
  private const val ATTRIBUTES_COUNT_FIELD =
    "attributes.count" // lint-ok: sparse text attribute count
  private const val OPERATION_NAME =
    "TextInputLayout" // lint-ok: AndroidX wire name also used by Compose
  override val spec = RcOperationSpec(RcOpcodes.LAYOUT_TEXT_INPUT, OPERATION_NAME)

  override fun decode(input: RcWireReader): RcTextInputLayout {
    val componentId = input.readDeclaredId("componentId")
    val animationId = input.readDeclaredId("animationId")
    val textId = input.readId("textId")
    val count = input.readU16(ATTRIBUTES_COUNT_FIELD)
    if (count > input.limits.maxCollectionEntries) {
      input.fail(ATTRIBUTES_COUNT_FIELD, "Invalid text input attribute count $count")
    }
    val attributes =
      List(count) { index ->
        val attributeIdField = "attributes[$index].id"
        val attributeId = input.readU8(attributeIdField)
        if (attributeId !in RcTextInputLayout.KEYBOARD_TYPE..RcTextInputLayout.CONTENT_TYPE) {
          input.fail(attributeIdField, "Unknown text input attribute $attributeId")
        }
        val attributeValueField = "attributes[$index].value"
        val attributeValue =
          if (attributeId == RcTextInputLayout.HINT_ID) input.readId(attributeValueField)
          else input.readInt(attributeValueField)
        RcTextInputLayout.Attribute(attributeId, attributeValue)
      }
    return RcTextInputLayout(componentId, animationId, textId, attributes)
  }

  override fun encode(output: RcWireWriter, value: RcTextInputLayout) {
    require(value.attributes.size <= 0xffff)
    output.writeInt(value.componentId)
    output.writeInt(value.animationId)
    output.writeInt(value.textId)
    output.writeU16(value.attributes.size)
    value.attributes.forEach { attribute ->
      require(attribute.id in RcTextInputLayout.KEYBOARD_TYPE..RcTextInputLayout.CONTENT_TYPE)
      output.writeU8(attribute.id)
      output.writeInt(attribute.value)
    }
  }
}
