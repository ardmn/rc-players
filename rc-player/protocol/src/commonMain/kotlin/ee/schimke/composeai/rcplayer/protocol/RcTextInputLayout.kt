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

  /** Where content sits across: AndroidX builds its box with START (TextInputLayout.java:191). */
  public val horizontalPositioning: Int
    get() = RcBoxLayout.START

  /** Where content sits down: AndroidX builds its box with TOP (TextInputLayout.java:191). */
  public val verticalPositioning: Int
    get() = RcBoxLayout.TOP

  /**
   * The last value wins when an attribute occurs more than once. Missing values default to zero.
   */
  public fun attribute(parameterId: Int): Int =
    attributes.lastOrNull { it.parameterId == parameterId }?.parameterValue ?: 0

  /** One sparse wire attribute: an AndroidX parameter id (`P_*`) and its value. */
  public data class Attribute(val parameterId: Int, val parameterValue: Int)

  /**
   * Every parameter id AndroidX defines, as the protocol lists every known value; this player reads
   * only [HINT_ID] (TextInputLayout.java:143-149 at eea249910d72,
   * https://cs.android.com/androidx/platform/frameworks/support/+/eea249910d72:compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/managers/TextInputLayout.java;l=143-149).
   */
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
  override val spec = RcOperationSpec(RcOpcodes.LAYOUT_TEXT_INPUT, "TextInputLayout")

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
        val attributeIdField = "attributes[$index].parameterId"
        val attributeId = input.readU8(attributeIdField)
        if (attributeId !in RcTextInputLayout.KEYBOARD_TYPE..RcTextInputLayout.CONTENT_TYPE) {
          input.fail(attributeIdField, "Unknown text input attribute $attributeId")
        }
        val attributeValueField = "attributes[$index].parameterValue"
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
      require(
        attribute.parameterId in RcTextInputLayout.KEYBOARD_TYPE..RcTextInputLayout.CONTENT_TYPE,
      )
      output.writeU8(attribute.parameterId)
      output.writeInt(attribute.parameterValue)
    }
  }
}
