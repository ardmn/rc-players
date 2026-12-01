package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.compose.DifferentialNames.ACCENT
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.COUNT
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.FLAG
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.LABEL
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.LEVEL
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.RATIO
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.SAMPLES
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.SINCE
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.STEPS
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.TINT
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.TITLE
import ee.schimke.composeai.rcplayer.compose.DifferentialNames.user
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatList
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcLongConstant
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable.Companion.COLOR_TYPE
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable.Companion.FLOAT_ARRAY_TYPE
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable.Companion.FLOAT_TYPE
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable.Companion.INT_TYPE
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable.Companion.LONG_TYPE
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable.Companion.STRING_TYPE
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
        is RcIntegerConstant ->
          DifferentialVariable(
            name = name,
            variableId = declaration.id,
            wireType = INT_TYPE,
            declaration = declaration,
          )
        is RcFloatConstant ->
          DifferentialVariable(
            name = name,
            variableId = declaration.id,
            wireType = FLOAT_TYPE,
            declaration = declaration,
          )
        is RcTextData ->
          DifferentialVariable(
            name = name,
            variableId = declaration.id,
            wireType = STRING_TYPE,
            declaration = declaration,
          )
        is RcColorConstant ->
          DifferentialVariable(
            name = name,
            variableId = declaration.id,
            wireType = COLOR_TYPE,
            declaration = declaration,
          )
        is RcLongConstant ->
          DifferentialVariable(
            name = name,
            variableId = declaration.id,
            wireType = LONG_TYPE,
            declaration = declaration,
          )
        is RcFloatList ->
          DifferentialVariable(
            name = name,
            variableId = declaration.id,
            wireType = FLOAT_ARRAY_TYPE,
            declaration = declaration,
          )
        else -> error("No named-variable type for $declaration")
      }
  }
}

/**
 * The names the document declares and a host writes. `count` is declared both bare and under
 * [RcHostNames.USER_NAMESPACE], so a host's `count` reaches `USER:count` and only a click the bare
 * one.
 */
internal object DifferentialNames {
  const val COUNT = "count"
  const val FLAG = "flag"
  const val STEPS = "steps"
  const val LEVEL = "level"
  const val RATIO = "ratio"
  const val TITLE = "title"
  const val LABEL = "label"
  const val ACCENT = "accent"
  const val TINT = "tint"
  const val SINCE = "since"
  const val SAMPLES = "samples"

  /** A name no variable answers to, bare or under [RcHostNames.USER_NAMESPACE]. */
  const val MISSING = "missing"

  fun user(name: String): String = RcHostNames.userName(name)
}

/**
 * The strings host writes and click actions use: ordinary ones, one exactly at the document string
 * limit and one byte past it (a limit of the wire only: a host may write more, as in AndroidX), and
 * one text in its composed and decomposed Unicode forms.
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

  /** U+00E9, and U+0065 U+0301: one text to Unicode, different code units to Kotlin's `equals`. */
  const val COMPOSED_E_ACUTE = "\u00E9"
  const val DECOMPOSED_E_ACUTE = "e\u0301"

  /** What a seeded sequence writes besides [PAST_LIMIT]; the Unicode pair has a directed case. */
  val SEEDED_WITHIN_LIMIT =
    listOf(EMPTY, HELLO, PLAIN, FROM_DOCUMENT, READY, ACCENTED, EMOJI, AT_LIMIT)

  /** Every string, in the order the fixture indexes them. */
  val ALL = SEEDED_WITHIN_LIMIT + PAST_LIMIT + COMPOSED_E_ACUTE + DECOMPOSED_E_ACUTE

  fun indexOf(text: String): Int = ALL.indexOf(text).also { require(it >= 0) { "unknown string" } }
}

/**
 * The document both players run: integer, float, string, colour, long and float-array variables
 * under `USER:` and bare names, and one clickable box per entry of [CLICKS].
 */
internal object DifferentialDocument {
  // Arbitrary distinct ids, grouped by type: integers, floats, strings, colours, longs, arrays.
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
  const val USER_SINCE_ID = 100
  const val SAMPLES_ID = 110

  // Arbitrary ids for the expressions and texts the clicks read.
  private const val TEXT_FROM_DOCUMENT_ID = 300
  private const val TEXT_EMPTY_ID = 301
  private const val LEVEL_PLUS_ONE_ID = 200
  private const val COUNT_PLUS_ONE_ID = 201

  // Arbitrary initial values. `steps` and `USER:flag` start at what a click writes, so that click
  // is an equal write.
  const val INITIAL_USER_COUNT = 3
  private const val INITIAL_COUNT = 100
  const val INITIAL_LEVEL = 0.5f
  private const val INITIAL_RATIO = 1.25f

  /** Opaque, with distinct channels. */
  const val INITIAL_ACCENT_ARGB = 0xFF112233.toInt()

  /** Opaque green. */
  const val INITIAL_TINT_ARGB = 0xFF00FF00.toInt()

  /** Red at half alpha, so a write that drops the alpha shows. */
  const val HALF_ALPHA_RED_ARGB = 0x80FF0000.toInt()

  /** An epoch-millisecond instant past `Int.MAX_VALUE`, so a write truncated to 32 bits shows. */
  const val INITIAL_SINCE = 1_700_000_000_000L

  /** Two distinct values, so a write that drops or reorders one shows. */
  val INITIAL_SAMPLES = listOf(1f, 2f)

  val VARIABLES =
    listOf(
      integer(name = user(COUNT), id = USER_COUNT_ID, initial = INITIAL_USER_COUNT),
      integer(name = COUNT, id = COUNT_ID, initial = INITIAL_COUNT),
      integer(name = user(FLAG), id = USER_FLAG_ID, initial = FLAG_OFF),
      integer(name = STEPS, id = STEPS_ID, initial = INITIAL_STEPS),
      float(name = user(LEVEL), id = USER_LEVEL_ID, initial = INITIAL_LEVEL),
      float(name = RATIO, id = RATIO_ID, initial = INITIAL_RATIO),
      text(name = user(TITLE), id = USER_TITLE_ID, initial = DifferentialStrings.HELLO),
      text(name = LABEL, id = LABEL_ID, initial = DifferentialStrings.PLAIN),
      color(name = user(ACCENT), id = USER_ACCENT_ID, initialArgb = INITIAL_ACCENT_ARGB),
      color(name = TINT, id = TINT_ID, initialArgb = INITIAL_TINT_ARGB),
      long(name = user(SINCE), id = USER_SINCE_ID, initial = INITIAL_SINCE),
      floatArray(name = SAMPLES, id = SAMPLES_ID, initial = INITIAL_SAMPLES),
    )

  // What the clicks write. A fraction onto an integer and an integer onto a float cross the two
  // views a variable keeps.
  const val USER_COUNT_INTEGER = 9
  const val USER_COUNT_FRACTION = 2.5f
  const val USER_COUNT_LARGER_FRACTION = 9.75f

  /** The integer view [USER_COUNT_FRACTION] leaves, which AndroidX truncates to. */
  const val USER_COUNT_FRACTION_INTEGER_VIEW = 2
  const val USER_LEVEL_VALUE = 0.25f
  const val COUNT_INTEGER = 42
  const val FLAG_ON = 1
  const val FLAG_OFF = 0
  const val RATIO_MINUS_ZERO = -0f
  const val RATIO_INTEGER = 4
  const val STEPS_FRACTION = 7.5f
  const val STEPS_INTEGER = 7
  private const val INITIAL_STEPS = STEPS_INTEGER
  private const val EXPRESSION_INCREMENT = 1

  // Clickable components, each named for the one write a click on it performs.
  const val SET_USER_COUNT_INTEGER = 1001
  const val SET_USER_COUNT_FRACTION = 1002
  const val SET_USER_COUNT_LARGER_FRACTION = 1003
  const val SET_USER_LEVEL = 1004
  const val ADD_ONE_TO_USER_LEVEL = 1005
  const val ADD_ONE_TO_USER_COUNT = 1006
  const val SET_USER_TITLE_FROM_DOCUMENT = 1007
  const val SET_COUNT_INTEGER = 1008
  const val SET_USER_FLAG_ON = 1009
  const val SET_RATIO_MINUS_ZERO = 1010
  const val SET_USER_COUNT_FRACTION_INTEGER_VIEW = 1011
  const val SET_LABEL_EMPTY = 1012
  const val SET_RATIO_INTEGER = 1013
  const val SET_STEPS_FRACTION = 1014
  const val SET_STEPS_INTEGER = 1015
  const val SET_USER_FLAG_OFF = 1016

  val CLICKS: Map<Int, RcOperation> =
    linkedMapOf(
      SET_USER_COUNT_INTEGER to
        RcValueIntegerChangeAction(targetValueId = USER_COUNT_ID, value = USER_COUNT_INTEGER),
      SET_USER_COUNT_FRACTION to
        RcValueFloatChangeAction(
          targetValueId = USER_COUNT_ID,
          value = literal(USER_COUNT_FRACTION),
        ),
      SET_USER_COUNT_LARGER_FRACTION to
        RcValueFloatChangeAction(
          targetValueId = USER_COUNT_ID,
          value = literal(USER_COUNT_LARGER_FRACTION),
        ),
      SET_USER_LEVEL to
        RcValueFloatChangeAction(targetValueId = USER_LEVEL_ID, value = literal(USER_LEVEL_VALUE)),
      ADD_ONE_TO_USER_LEVEL to
        RcValueFloatExpressionChangeAction(
          targetValueId = USER_LEVEL_ID,
          expressionId = LEVEL_PLUS_ONE_ID,
        ),
      ADD_ONE_TO_USER_COUNT to
        RcValueIntegerExpressionChangeAction(
          targetValueId = USER_COUNT_ID.toLong(),
          expressionId = COUNT_PLUS_ONE_ID.toLong(),
        ),
      SET_USER_TITLE_FROM_DOCUMENT to
        RcValueStringChangeAction(targetValueId = USER_TITLE_ID, valueId = TEXT_FROM_DOCUMENT_ID),
      SET_COUNT_INTEGER to
        RcValueIntegerChangeAction(targetValueId = COUNT_ID, value = COUNT_INTEGER),
      SET_USER_FLAG_ON to RcValueIntegerChangeAction(targetValueId = USER_FLAG_ID, value = FLAG_ON),
      SET_RATIO_MINUS_ZERO to
        RcValueFloatChangeAction(targetValueId = RATIO_ID, value = literal(RATIO_MINUS_ZERO)),
      SET_USER_COUNT_FRACTION_INTEGER_VIEW to
        RcValueIntegerChangeAction(
          targetValueId = USER_COUNT_ID,
          value = USER_COUNT_FRACTION_INTEGER_VIEW,
        ),
      SET_LABEL_EMPTY to
        RcValueStringChangeAction(targetValueId = LABEL_ID, valueId = TEXT_EMPTY_ID),
      SET_RATIO_INTEGER to
        RcValueIntegerChangeAction(targetValueId = RATIO_ID, value = RATIO_INTEGER),
      SET_STEPS_FRACTION to
        RcValueFloatChangeAction(targetValueId = STEPS_ID, value = literal(STEPS_FRACTION)),
      SET_STEPS_INTEGER to
        RcValueIntegerChangeAction(targetValueId = STEPS_ID, value = STEPS_INTEGER),
      SET_USER_FLAG_OFF to
        RcValueIntegerChangeAction(targetValueId = USER_FLAG_ID, value = FLAG_OFF),
    )

  /** The index into [VARIABLES] of the variable a click on [component] writes. */
  fun variableIndexWrittenBy(component: Int): Int {
    val targetId = DifferentialClickWrite.of(CLICKS.getValue(component)).targetId
    return VARIABLES.indexOfFirst { it.variableId == targetId }.also { check(it >= 0) }
  }

  fun encode(): ByteArray = RcDocumentCodec.encode(document())

  private fun document(): RcDocument {
    val expressions =
      listOf(
        RcTextData(id = TEXT_FROM_DOCUMENT_ID, text = DifferentialStrings.FROM_DOCUMENT),
        RcTextData(id = TEXT_EMPTY_ID, text = DifferentialStrings.EMPTY),
        RcFloatExpression(
          id = LEVEL_PLUS_ONE_ID,
          expression =
            listOf(
              reference(USER_LEVEL_ID),
              literal(EXPRESSION_INCREMENT.toFloat()),
              operator(FLOAT_ADD),
            ),
          animation = null,
        ),
        RcIntegerExpression(
          outId = COUNT_PLUS_ONE_ID,
          mask = COUNT_PLUS_ONE_REFERENCES,
          values = listOf(USER_COUNT_ID, EXPRESSION_INCREMENT, RcIntegerExpression.ADD),
        ),
      )
    val names = VARIABLES.map {
      RcNamedVariable(id = it.variableId, type = it.wireType, name = it.name)
    }
    val boxes = CLICKS.flatMap { (component, action) ->
      clickableBox(component = component, action = action)
    }
    val header =
      RcHeader(
        version = VERSION,
        legacyWidth = DOCUMENT_SIDE,
        legacyHeight = DOCUMENT_SIDE,
        modern = false,
      )
    return RcDocument(
      header = header,
      operations =
        VARIABLES.map { it.declaration } +
          expressions +
          names +
          listOf(
            RcRootLayout(ROOT_ID),
            RcLayoutContent(ROOT_CONTENT_ID),
            RcBoxLayout(
              componentId = OUTER_BOX_ID,
              animationId = NO_ANIMATION,
              horizontalPositioning = START,
              verticalPositioning = START,
            ),
            RcLayoutContent(OUTER_BOX_CONTENT_ID),
          ) +
          boxes +
          List(OUTER_CONTAINERS) { CONTAINER_END },
    )
  }

  /** A box that runs [action] on a click: its modifiers, then an empty content. */
  private fun clickableBox(component: Int, action: RcOperation): List<RcOperation> =
    listOf(
      RcBoxLayout(
        componentId = component,
        animationId = NO_ANIMATION,
        horizontalPositioning = START,
        verticalPositioning = START,
      ),
      RcClickModifier,
      action,
      CONTAINER_END,
      RcLayoutContent(component + CONTENT_ID_OFFSET),
      CONTAINER_END,
      CONTAINER_END,
    )

  private fun integer(name: String, id: Int, initial: Int) =
    DifferentialVariable.of(name = name, declaration = RcIntegerConstant(id = id, value = initial))

  private fun float(name: String, id: Int, initial: Float) =
    DifferentialVariable.of(
      name = name,
      declaration = RcFloatConstant(id = id, value = literal(initial)),
    )

  private fun text(name: String, id: Int, initial: String) =
    DifferentialVariable.of(name = name, declaration = RcTextData(id = id, text = initial))

  private fun color(name: String, id: Int, initialArgb: Int) =
    DifferentialVariable.of(name = name, declaration = RcColorConstant(id = id, argb = initialArgb))

  private fun long(name: String, id: Int, initial: Long) =
    DifferentialVariable.of(name = name, declaration = RcLongConstant(id = id, value = initial))

  private fun floatArray(name: String, id: Int, initial: List<Float>) =
    DifferentialVariable.of(
      name = name,
      declaration = RcFloatList(id = id, values = initial.map(::literal)),
    )

  private fun literal(value: Float) = RcFloatWord.literal(value)

  /** A float word that reads the variable at [variableId]: a NaN carrying the id. */
  private fun reference(variableId: Int) =
    RcFloatWord(Float.NaN.toRawBits() or variableId).also { check(it.referencedId == variableId) }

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

  /** The legacy header the document is written with: version 1.1.0, a square of any size. */
  private val VERSION = RcVersion(major = 1, minor = 1, patch = 0)
  private const val DOCUMENT_SIDE = 100

  /** `androidx.compose.remote.core.operations.layout.managers.BoxLayout.START`. */
  private const val START = 1

  /** The animation id of a layout that is not animated. */
  private const val NO_ANIMATION = -1
}
