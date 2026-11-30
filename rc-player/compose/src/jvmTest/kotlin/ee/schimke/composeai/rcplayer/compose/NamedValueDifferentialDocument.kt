package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueStringChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import ee.schimke.composeai.rcplayer.runtime.RcFloatExpressionEvaluator

/** A variable the differential document declares under [name], with its declaring operation. */
internal class DifferentialVariable(
  val name: String,
  val variableId: Int,
  val wireType: Int,
  val declaration: RcOperation,
) {
  companion object {
    fun of(name: String, declaration: RcOperation): DifferentialVariable =
      when (declaration) {
        is RcIntegerConstant -> DifferentialVariable(name, declaration.id, INT, declaration)
        is RcFloatConstant -> DifferentialVariable(name, declaration.id, FLOAT, declaration)
        is RcTextData -> DifferentialVariable(name, declaration.id, STRING, declaration)
        is RcColorConstant -> DifferentialVariable(name, declaration.id, COLOR, declaration)
        else -> error("No named-variable type for $declaration")
      }

    private const val INT = RcNamedVariable.INT_TYPE
    private const val FLOAT = RcNamedVariable.FLOAT_TYPE
    private const val STRING = RcNamedVariable.STRING_TYPE
    private const val COLOR = RcNamedVariable.COLOR_TYPE
  }
}

/**
 * The strings host writes and click actions use. The last two sit exactly at the document string
 * limit and one byte past it, which the native player refuses for a host write.
 */
internal object DifferentialStrings {
  val STRING_LIMIT_BYTES = RcWireLimits().maxStringBytes

  const val EMPTY = ""
  const val HELLO = "Hello"
  const val PLAIN = "plain"
  const val FROM_DOCUMENT = "from-doc"
  const val READY = "Ready"
  const val ACCENTED = "naïve ✓"
  const val EMOJI = "😀"
  val AT_LIMIT = "x".repeat(STRING_LIMIT_BYTES)
  val PAST_LIMIT = "x".repeat(STRING_LIMIT_BYTES + 1)

  /** Every string, in the order the fixture indexes them. */
  val ALL = listOf(EMPTY, HELLO, PLAIN, FROM_DOCUMENT, READY, ACCENTED, EMOJI, AT_LIMIT, PAST_LIMIT)

  fun indexOf(text: String): Int = ALL.indexOf(text).also { require(it >= 0) { "unknown string" } }
}

/**
 * The document both players run: integer, float, string and colour variables under `USER:` and bare
 * names, and one clickable box per entry of [CLICKS].
 */
internal object DifferentialDocument {
  const val USER_COUNT_ID = 60
  const val COUNT_ID = 61
  const val USER_FLAG_ID = 62
  const val STEPS_ID = 63
  const val USER_LEVEL_ID = 70
  const val RATIO_ID = 71
  const val USER_TITLE_ID = 80
  const val LABEL_ID = 81
  const val USER_ACCENT_ID = 90
  const val TINT_ID = 91

  private const val TEXT_FROM_DOCUMENT_ID = 300
  private const val TEXT_EMPTY_ID = 301
  private const val LEVEL_PLUS_ONE_ID = 200
  private const val COUNT_PLUS_ONE_ID = 201

  /**
   * Every host-writable type, under `USER:` and bare, at arbitrary distinct initial values. `count`
   * is declared both ways, so a host's `count` reaches `USER:count` and only a click the bare one.
   */
  val VARIABLES =
    listOf(
      DifferentialVariable.of("USER:count", RcIntegerConstant(USER_COUNT_ID, value = 3)),
      DifferentialVariable.of("count", RcIntegerConstant(COUNT_ID, value = 100)),
      DifferentialVariable.of("USER:flag", RcIntegerConstant(USER_FLAG_ID, value = 0)),
      DifferentialVariable.of("steps", RcIntegerConstant(STEPS_ID, value = 7)),
      DifferentialVariable.of("USER:level", RcFloatConstant(USER_LEVEL_ID, value = literal(0.5f))),
      DifferentialVariable.of("ratio", RcFloatConstant(RATIO_ID, value = literal(1.25f))),
      DifferentialVariable.of("USER:title", RcTextData(USER_TITLE_ID, DifferentialStrings.HELLO)),
      DifferentialVariable.of("label", RcTextData(LABEL_ID, DifferentialStrings.PLAIN)),
      DifferentialVariable.of(
        "USER:accent",
        RcColorConstant(USER_ACCENT_ID, argb = 0xFF112233.toInt()),
      ),
      DifferentialVariable.of("tint", RcColorConstant(TINT_ID, argb = 0xFF00FF00.toInt())),
    )

  // Clickable components, each named for the one write a click on it performs.
  const val INT_9_ON_USER_COUNT = 1001
  const val FLOAT_2_5_ON_USER_COUNT = 1002
  const val FLOAT_9_75_ON_USER_COUNT = 1003
  const val FLOAT_0_25_ON_USER_LEVEL = 1004
  const val LEVEL_PLUS_ONE_ON_USER_LEVEL = 1005
  const val COUNT_PLUS_ONE_ON_USER_COUNT = 1006
  const val TEXT_FROM_DOCUMENT_ON_USER_TITLE = 1007
  const val INT_42_ON_COUNT = 1008
  const val INT_1_ON_USER_FLAG = 1009
  const val MINUS_ZERO_ON_RATIO = 1010
  const val INT_2_ON_USER_COUNT = 1011
  const val TEXT_EMPTY_ON_LABEL = 1012
  const val INT_4_ON_RATIO = 1013
  const val FLOAT_7_5_ON_STEPS = 1014
  const val INT_7_ON_STEPS = 1015
  const val INT_0_ON_USER_FLAG = 1016

  /** What a click on each component writes. Floats onto integers and back cross the two views. */
  val CLICKS: Map<Int, RcOperation> =
    linkedMapOf(
      INT_9_ON_USER_COUNT to RcValueIntegerChangeAction(USER_COUNT_ID, 9),
      FLOAT_2_5_ON_USER_COUNT to RcValueFloatChangeAction(USER_COUNT_ID, literal(2.5f)),
      FLOAT_9_75_ON_USER_COUNT to RcValueFloatChangeAction(USER_COUNT_ID, literal(9.75f)),
      FLOAT_0_25_ON_USER_LEVEL to RcValueFloatChangeAction(USER_LEVEL_ID, literal(0.25f)),
      LEVEL_PLUS_ONE_ON_USER_LEVEL to
        RcValueFloatExpressionChangeAction(USER_LEVEL_ID, LEVEL_PLUS_ONE_ID),
      COUNT_PLUS_ONE_ON_USER_COUNT to
        RcValueIntegerExpressionChangeAction(USER_COUNT_ID.toLong(), COUNT_PLUS_ONE_ID.toLong()),
      TEXT_FROM_DOCUMENT_ON_USER_TITLE to
        RcValueStringChangeAction(USER_TITLE_ID, TEXT_FROM_DOCUMENT_ID),
      INT_42_ON_COUNT to RcValueIntegerChangeAction(COUNT_ID, 42),
      INT_1_ON_USER_FLAG to RcValueIntegerChangeAction(USER_FLAG_ID, 1),
      MINUS_ZERO_ON_RATIO to RcValueFloatChangeAction(RATIO_ID, literal(-0f)),
      // The integer that a float write of 2.5 leaves behind.
      INT_2_ON_USER_COUNT to RcValueIntegerChangeAction(USER_COUNT_ID, 2),
      TEXT_EMPTY_ON_LABEL to RcValueStringChangeAction(LABEL_ID, TEXT_EMPTY_ID),
      INT_4_ON_RATIO to RcValueIntegerChangeAction(RATIO_ID, 4),
      FLOAT_7_5_ON_STEPS to RcValueFloatChangeAction(STEPS_ID, literal(7.5f)),
      INT_7_ON_STEPS to RcValueIntegerChangeAction(STEPS_ID, 7),
      INT_0_ON_USER_FLAG to RcValueIntegerChangeAction(USER_FLAG_ID, 0),
    )

  /** The index into [VARIABLES] of the variable a click on [component] writes. */
  fun clickTarget(component: Int): Int {
    val targetId =
      when (val action = CLICKS.getValue(component)) {
        is RcValueIntegerChangeAction -> action.targetValueId
        is RcValueIntegerExpressionChangeAction -> action.targetValueId.toInt()
        is RcValueFloatChangeAction -> action.targetValueId
        is RcValueFloatExpressionChangeAction -> action.targetValueId
        is RcValueStringChangeAction -> action.targetValueId
        else -> error("No click target for $action")
      }
    return VARIABLES.indexOfFirst { it.variableId == targetId }.also { check(it >= 0) }
  }

  fun encode(): ByteArray = RcDocumentCodec.encode(document())

  private fun document(): RcDocument {
    val expressions =
      listOf(
        RcTextData(TEXT_FROM_DOCUMENT_ID, DifferentialStrings.FROM_DOCUMENT),
        RcTextData(TEXT_EMPTY_ID, DifferentialStrings.EMPTY),
        RcFloatExpression(
          LEVEL_PLUS_ONE_ID,
          listOf(reference(USER_LEVEL_ID), literal(1f), operator(FLOAT_ADD)),
          animation = null,
        ),
        RcIntegerExpression(
          COUNT_PLUS_ONE_ID,
          COUNT_PLUS_ONE_REFERENCES,
          listOf(USER_COUNT_ID, 1, RcIntegerExpression.ADD),
        ),
      )
    val names = VARIABLES.map { RcNamedVariable(it.variableId, it.wireType, it.name) }
    val boxes = CLICKS.flatMap { (component, action) -> clickableBox(component, action) }
    return RcDocument(
      RcHeader(RcVersion(1, 1, 0), legacyWidth = SIZE, legacyHeight = SIZE, modern = false),
      VARIABLES.map { it.declaration } +
        expressions +
        names +
        listOf(
          RcRootLayout(ROOT_ID),
          RcLayoutContent(ROOT_CONTENT_ID),
          RcBoxLayout(OUTER_BOX_ID, NO_ANIMATION, START, START),
          RcLayoutContent(OUTER_BOX_CONTENT_ID),
        ) +
        boxes +
        List(OUTER_CONTAINERS) { CONTAINER_END },
    )
  }

  /** A box that runs [action] on a click: its modifiers, then an empty content. */
  private fun clickableBox(component: Int, action: RcOperation): List<RcOperation> =
    listOf(
      RcBoxLayout(component, NO_ANIMATION, START, START),
      RcClickModifier,
      action,
      CONTAINER_END,
      RcLayoutContent(component + CONTENT_ID_OFFSET),
      CONTAINER_END,
      CONTAINER_END,
    )

  private fun literal(value: Float) = RcFloatWord.literal(value)

  /** A float word that reads the variable at [id]: a NaN carrying the id. */
  private fun reference(id: Int) =
    RcFloatWord(Float.NaN.toRawBits() or id).also { check(it.referencedId == id) }

  private fun operator(code: Int) = RcFloatExpressionEvaluator.operatorWord(code)

  /** AndroidX `AnimatedFloatExpression.ADD`. */
  private const val FLOAT_ADD = RcFloatExpressionEvaluator.OFFSET + 1

  /** `count + 1`: the first and third values are references (the variable, the operator). */
  private const val COUNT_PLUS_ONE_REFERENCES = 0b101

  private val CONTAINER_END = RcNoArg(RcOpcodes.CONTAINER_END)

  /** The root, its content, the outer box and the outer box's content each close once. */
  private const val OUTER_CONTAINERS = 4
  private const val ROOT_ID = 1
  private const val ROOT_CONTENT_ID = 2
  private const val OUTER_BOX_ID = 10
  private const val OUTER_BOX_CONTENT_ID = 11

  /** A clickable box's content is its component id plus this, clear of every other id. */
  private const val CONTENT_ID_OFFSET = 1000
  private const val SIZE = 100

  /** AndroidX `BoxLayout.START`, and no animation id. */
  private const val START = 1
  private const val NO_ANIMATION = -1
}
