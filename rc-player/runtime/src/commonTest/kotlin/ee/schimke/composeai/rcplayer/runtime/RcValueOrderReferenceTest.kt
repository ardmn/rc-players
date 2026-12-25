package ee.schimke.composeai.rcplayer.runtime

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcColorExpression
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLength
import ee.schimke.composeai.rcplayer.protocol.RcTextLookupInt
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerExpressionChangeAction
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Kotlin's answers for the Swift `NativeSwiftValueOrderTests` and `Native*ResolutionTests` suites'
 * cases no other Kotlin test pins.
 */
val RcValueOrderReferenceTest by testSuite {
  test("a cycle through both views advances once per pass") {
    val counter = integerSum(COUNTER_ID, sourceId = FOLLOWER_ID, addend = 1)
    val follower = floatSum(FOLLOWER_ID, floatReference(COUNTER_ID), RcFloatWord.literal(1f))
    val state = RcPlayerState(valueDocument(counter, follower))

    val viewsAfterEachPass =
      List(2) {
        state.runPass(counter, follower)
        state.integer(COUNTER_ID) to state.float(FOLLOWER_ID)
      }

    // Each pass adds one in the integer step, then one in the float step.
    val expected =
      List(2) { pass ->
        val counterValue = 1 + 2 * pass
        counterValue to counterValue + 1f
      }
    assertEquals(expected, viewsAfterEachPass)
  }

  test("a forward chain through both views resolves in one pass") {
    val links = 0 until CHAIN_LINKS
    val operations = buildList {
      add(floatExpressionOf(chainFloatId(0), CHAIN_START))
      for (link in links) {
        add(integerSum(chainIntegerId(link), sourceId = chainFloatId(link), addend = 1))
        add(
          floatSum(
            chainFloatId(link + 1),
            floatReference(chainIntegerId(link)),
            RcFloatWord.literal(CHAIN_FLOAT_STEP),
          ),
        )
      }
    }
    val state = RcPlayerState(valueDocument(*operations.toTypedArray()))

    state.runPass(*operations.toTypedArray())

    // Each float is its integer plus a half, so each integer view is one more than the last.
    val expectedIntegers = links.map { CHAIN_START.toInt() + 1 + it }
    val expectedFloats = expectedIntegers.map { it + CHAIN_FLOAT_STEP }
    assertEquals(expectedIntegers, links.map { state.integer(chainIntegerId(it)) })
    assertEquals(expectedFloats, links.map { state.float(chainFloatId(it + 1)) })
  }

  test("integer and float expression at one id") {
    val floatExpression = floatExpressionOf(SHARED_ID, FRACTIONAL_VALUE)
    val integerExpression = integerCopy(SHARED_ID, sourceId = INTEGER_SOURCE_ID)
    val source = RcIntegerConstant(INTEGER_SOURCE_ID, INTEGER_SOURCE_VALUE)

    val floatFirst = stateAfterOnePass(listOf(source), floatExpression, integerExpression)
    val integerFirst = stateAfterOnePass(listOf(source), integerExpression, floatExpression)

    assertEquals(INTEGER_SOURCE_VALUE, floatFirst.integer(SHARED_ID))
    assertEquals(INTEGER_SOURCE_VALUE.toFloat(), floatFirst.float(SHARED_ID))
    assertEquals(FRACTIONAL_VALUE.toInt(), integerFirst.integer(SHARED_ID))
    assertEquals(FRACTIONAL_VALUE, integerFirst.float(SHARED_ID))
  }

  test("float constant and integer expression at one id") {
    val source = RcIntegerConstant(INTEGER_SOURCE_ID, INTEGER_SOURCE_VALUE)
    val integerExpression = integerCopy(SHARED_ID, sourceId = INTEGER_SOURCE_ID)
    val constant = RcFloatConstant(SHARED_ID, RcFloatWord.literal(FRACTIONAL_VALUE))
    val wireOrders =
      mapOf(
        "constant first" to listOf(source, constant, integerExpression),
        "constant last" to listOf(source, integerExpression, constant),
      )

    for ((order, operations) in wireOrders) {
      val state = RcPlayerState(valueDocument(*operations.toTypedArray()))
      state.runPass(integerExpression)

      assertEquals(INTEGER_SOURCE_VALUE, state.integer(SHARED_ID), order)
      assertEquals(INTEGER_SOURCE_VALUE.toFloat(), state.float(SHARED_ID), order)
    }
  }

  test("constants replay in wire order") {
    fun floatConstant(constant: Float) = RcFloatConstant(SHARED_ID, RcFloatWord.literal(constant))
    fun integerConstant(constant: Int) = RcIntegerConstant(SHARED_ID, constant)
    val integerPart = FRACTIONAL_CONSTANT.toInt()
    val replays =
      listOf(
        ReplayCase(
          "two floats",
          listOf(floatConstant(FIRST_FLOAT), floatConstant(LATER_FLOAT)),
          expectedInteger = LATER_FLOAT.toInt(),
          expectedFloat = LATER_FLOAT,
        ),
        ReplayCase(
          "two integers",
          listOf(integerConstant(FIRST_INTEGER), integerConstant(LATER_INTEGER)),
          expectedInteger = LATER_INTEGER,
          expectedFloat = LATER_INTEGER.toFloat(),
        ),
        ReplayCase(
          "an integer after a float with another integer part",
          listOf(
            integerConstant(FIRST_INTEGER),
            floatConstant(FRACTIONAL_CONSTANT),
            integerConstant(FIRST_INTEGER),
          ),
          expectedInteger = FIRST_INTEGER,
          expectedFloat = FIRST_INTEGER.toFloat(),
        ),
        ReplayCase(
          "an integer equal to the float's integer part keeps the float",
          listOf(floatConstant(FRACTIONAL_CONSTANT), integerConstant(integerPart)),
          expectedInteger = integerPart,
          expectedFloat = FRACTIONAL_CONSTANT,
        ),
        ReplayCase(
          "a float after that",
          listOf(
            floatConstant(FRACTIONAL_CONSTANT),
            integerConstant(integerPart),
            floatConstant(LATER_FRACTIONAL_CONSTANT),
          ),
          expectedInteger = LATER_FRACTIONAL_CONSTANT.toInt(),
          expectedFloat = LATER_FRACTIONAL_CONSTANT,
        ),
        ReplayCase(
          "a different integer after that",
          listOf(
            integerConstant(integerPart),
            floatConstant(FRACTIONAL_CONSTANT),
            integerConstant(integerPart),
            integerConstant(FINAL_INTEGER),
          ),
          expectedInteger = FINAL_INTEGER,
          expectedFloat = FINAL_INTEGER.toFloat(),
        ),
      )
    val reader = integerCopy(READER_ID, sourceId = SHARED_ID)

    for (replay in replays) {
      val state = stateAfterOnePass(replay.constants, reader)

      assertEquals(replay.expectedInteger, state.integer(SHARED_ID), replay.name)
      assertEquals(replay.expectedFloat, state.float(SHARED_ID), replay.name)
      assertEquals(replay.expectedInteger, state.integer(READER_ID), replay.name)
    }
  }

  test("division by an integer view of a float") {
    val divisorAsFloat = floatExpressionOf(FLOAT_SOURCE_ID, DIVISOR)
    val divisorAsInteger = integerCopy(INTEGER_VIEW_ID, sourceId = FLOAT_SOURCE_ID)
    val quotient =
      floatQuotient(QUOTIENT_ID, RcFloatWord.literal(DIVIDEND), floatReference(INTEGER_VIEW_ID))
    val operations = arrayOf<RcOperation>(divisorAsFloat, divisorAsInteger, quotient)
    val state = RcPlayerState(valueDocument(*operations))

    state.runPass(*operations)

    assertEquals(DIVIDEND / DIVISOR.toInt(), state.float(QUOTIENT_ID))
  }

  /** A float expression, then a float constant at its id: the expression wins both views. */
  test("float constant after a float expression at one id") {
    val expression = floatExpressionOf(SHARED_ID, FRACTIONAL_VALUE)
    val laterConstant = RcFloatConstant(SHARED_ID, RcFloatWord.literal(FRACTIONAL_CONSTANT))
    val reader = integerCopy(READER_ID, sourceId = SHARED_ID)
    val state = RcPlayerState(valueDocument(expression, laterConstant, reader))

    state.runPass(expression, reader)

    assertEquals(FRACTIONAL_VALUE, state.float(SHARED_ID))
    assertEquals(FRACTIONAL_VALUE.toInt(), state.integer(SHARED_ID))
    assertEquals(FRACTIONAL_VALUE.toInt(), state.integer(READER_ID))
  }

  test("host integer write onto an integer expression is replaced") {
    val expression = integerCopy(SHARED_ID, sourceId = INTEGER_SOURCE_ID)
    val state =
      RcPlayerState(
        valueDocument(
          RcIntegerConstant(INTEGER_SOURCE_ID, INTEGER_SOURCE_VALUE),
          expression,
          RcNamedVariable(SHARED_ID, RcNamedVariable.INT_TYPE, HOST_NAME),
        ),
      )

    state.setNamedValue(HOST_NAME, RcNamedValue.Integer(HOST_INTEGER))
    state.runPass(expression)

    assertEquals(INTEGER_SOURCE_VALUE, state.integer(SHARED_ID))
  }

  /** AndroidX `IntegerExpressionEvaluatorTest.divisionByZero_doesNotThrow`. */
  test("integer division by zero is zero") {
    val divide = integerOfLiterals(QUOTIENT_ID, INTEGER_DIVIDEND, 0, RcIntegerExpression.DIV)
    val remainder = integerOfLiterals(REMAINDER_ID, INTEGER_DIVIDEND, 0, RcIntegerExpression.MOD)
    val state = RcPlayerState(valueDocument(divide, remainder))

    state.runPass(divide, remainder)

    assertEquals(0, state.integer(QUOTIENT_ID))
    assertEquals(0, state.integer(REMAINDER_ID))
  }

  /** AndroidX `ValueFloatExpressionChangeActionOperationTest`. */
  test("a float expression action reads the value the last click wrote") {
    val increment =
      floatSum(INCREMENT_ID, floatReference(TARGET_ID), RcFloatWord.literal(ACTION_FLOAT_STEP))
    val state =
      RcPlayerState(
        valueDocument(
          RcFloatConstant(TARGET_ID, RcFloatWord.literal(ACTION_FLOAT_START)),
          increment,
        ),
      )
    val click = clickRunning(RcValueFloatExpressionChangeAction(TARGET_ID, INCREMENT_ID))

    repeat(FLOAT_ACTION_CLICKS) {
      state.runPass(increment)
      state.executeClick(click)
    }

    assertEquals(
      ACTION_FLOAT_START + FLOAT_ACTION_CLICKS * ACTION_FLOAT_STEP,
      state.float(TARGET_ID),
    )
  }

  /** AndroidX `ValueIntegerExpressionChangeActionOperationTest.testIncrementMultipleTimes`. */
  test("an integer expression action increments on each click") {
    val increment = integerSum(INCREMENT_ID, sourceId = TARGET_ID, addend = 1)
    val state = RcPlayerState(valueDocument(RcIntegerConstant(TARGET_ID, 0), increment))
    val click =
      clickRunning(
        RcValueIntegerExpressionChangeAction(TARGET_ID.toLong(), INCREMENT_ID.toLong()),
      )

    val targetAfterEachClick =
      List(INTEGER_ACTION_CLICKS) {
        state.runPass(increment)
        state.executeClick(click)
        state.integer(TARGET_ID)
      }

    assertEquals((1..INTEGER_ACTION_CLICKS).toList(), targetAfterEachClick)
  }

  /** AndroidX `RcPlayerDerivedDataTest.textLookupFollowsItsIndex`. */
  test("a length follows the text a lookup picks") {
    val operations =
      arrayOf<RcOperation>(
        RcTextLookupInt(PICKED_TEXT_ID, TEXT_LIST_ID, TEXT_INDEX_ID),
        RcTextLength(LENGTH_ID, PICKED_TEXT_ID),
        floatProduct(
          SCALED_LENGTH_ID,
          floatReference(LENGTH_ID),
          RcFloatWord.literal(LENGTH_SCALE),
        ),
      )
    val textIds = LOOKUP_TEXTS.indices.map { FIRST_TEXT_ID + it }
    val state =
      RcPlayerState(
        valueDocument(
          *LOOKUP_TEXTS.zip(textIds) { text, textId -> RcTextData(textId, text) }.toTypedArray(),
          RcIdList(TEXT_LIST_ID, textIds),
          RcIntegerConstant(TEXT_INDEX_ID, 0),
          RcNamedVariable(TEXT_INDEX_ID, RcNamedVariable.INT_TYPE, HOST_NAME),
          *operations,
        ),
      )
    val lastIndex = LOOKUP_TEXTS.lastIndex

    state.runPass(*operations)
    val scaledFirstLength = state.float(SCALED_LENGTH_ID)
    state.setNamedValue(HOST_NAME, RcNamedValue.Integer(lastIndex))
    state.runPass(*operations)
    val scaledLastLength = state.float(SCALED_LENGTH_ID)

    assertEquals(LOOKUP_TEXTS.first().length * LENGTH_SCALE, scaledFirstLength)
    assertEquals(LOOKUP_TEXTS[lastIndex].length * LENGTH_SCALE, scaledLastLength)
  }

  /** AndroidX `RcPlayerImperativeExpressionTest.loopAccumulator_readsTheValueAfterTheLoop`. */
  test("a loop accumulator reads the value after the loop") {
    val accumulate =
      floatSum(ACCUMULATOR_ID, floatReference(ACCUMULATOR_ID), RcFloatWord.literal(LOOP_FLOAT_STEP))
    val loop =
      RcLoopOperation(
        indexVariableId = 0,
        from = RcFloatWord.literal(0f),
        step = RcFloatWord.literal(1f),
        until = RcFloatWord.literal(LOOP_PASSES.toFloat()),
      )
    val state =
      RcPlayerState(valueDocument(RcFloatConstant(ACCUMULATOR_ID, RcFloatWord.literal(0f))))

    state.beginFrame()
    state.forEachLoopValue(loop) { state.applyFloatExpression(accumulate) }

    assertEquals(LOOP_PASSES * LOOP_FLOAT_STEP, state.float(ACCUMULATOR_ID))
  }

  /** The View's float override takes precedence over the layout's ordinary float output. */
  test("a component value is pinned until the host clears its write") {
    val state =
      RcPlayerState(
        valueDocument(
          RcComponentValue(RcComponentValue.WIDTH, MEASURED_COMPONENT_ID, COMPONENT_WIDTH_ID),
          RcNamedVariable(COMPONENT_WIDTH_ID, RcNamedVariable.FLOAT_TYPE, HOST_NAME),
        ),
      )
    val geometry =
      RcComponentGeometry(
        width = COMPONENT_SIDE,
        height = COMPONENT_SIDE,
        localX = 0f,
        localY = 0f,
        rootX = 0f,
        rootY = 0f,
      )

    state.publishComponentGeometry(MEASURED_COMPONENT_ID, geometry)
    state.setNamedValue(HOST_NAME, RcNamedValue.FloatValue(HOST_FLOAT))
    state.publishComponentGeometry(MEASURED_COMPONENT_ID, geometry)
    assertEquals(HOST_FLOAT, state.float(COMPONENT_WIDTH_ID))

    state.clearNamedValue(HOST_NAME)
    state.publishComponentGeometry(MEASURED_COMPONENT_ID, geometry)
    assertEquals(COMPONENT_SIDE, state.float(COMPONENT_WIDTH_ID))
  }

  test("a conditional reads a computed float") {
    val sum = floatSum(SUM_ID, RcFloatWord.literal(1f), RcFloatWord.literal(1f))
    val state = RcPlayerState(valueDocument(sum))

    state.runPass(sum)

    assertTrue(
      state.evaluateConditional(
        RcConditionalOperations(
          RcConditionalOperations.EQUAL,
          floatReference(SUM_ID),
          RcFloatWord.literal(2f),
        ),
      ),
    )
  }

  test("a named write pins the expressions output") {
    val sum = floatSum(SUM_ID, RcFloatWord.literal(LEFT_ADDEND), RcFloatWord.literal(RIGHT_ADDEND))
    val state =
      RcPlayerState(
        valueDocument(sum, RcNamedVariable(SUM_ID, RcNamedVariable.FLOAT_TYPE, HOST_NAME)),
      )

    state.runPass(sum)
    state.setNamedValue(HOST_NAME, RcNamedValue.FloatValue(HOST_FLOAT))
    state.runPass(sum)

    assertEquals(HOST_FLOAT, state.float(SUM_ID))
  }

  test("a merge onto its own output appends once per frame") {
    val merge = RcTextMerge(MERGED_TEXT_ID, MERGED_TEXT_ID, SUFFIX_TEXT_ID)
    val state =
      RcPlayerState(
        valueDocument(
          RcTextData(SUFFIX_TEXT_ID, MERGE_SUFFIX),
          RcTextData(MERGED_TEXT_ID, MERGE_PREFIX),
          merge,
        ),
      )

    val textEachFrame =
      List(2) {
        state.runPass(merge)
        state.text(MERGED_TEXT_ID)
      }

    assertEquals(List(2) { MERGE_PREFIX + MERGE_SUFFIX }, textEachFrame)
  }

  /** AndroidX `Utils.interpolateColor` truncates each channel instead of rounding it. */
  test("a colour interpolation truncates each channel") {
    val interpolation =
      RcColorExpression(
        INTERPOLATED_COLOR_ID,
        RcColorExpression.ID_ID_INTERPOLATE,
        FIRST_COLOR_ID,
        LATER_COLOR_ID,
        RcFloatWord.literal(INTERPOLATION_FRACTION).bits,
      )
    val state =
      RcPlayerState(
        valueDocument(
          RcColorConstant(FIRST_COLOR_ID, HALF_ALPHA_BLACK),
          RcColorConstant(LATER_COLOR_ID, OPAQUE_WHITE),
          interpolation,
        ),
      )

    state.runPass(interpolation)

    assertEquals(QUARTER_TOWARD_WHITE_TRUNCATED, state.color(INTERPOLATED_COLOR_ID))
  }
}

/** Constants at one id, loaded in this order, and both views a reader then sees. */
private class ReplayCase(
  val name: String,
  val constants: List<RcOperation>,
  val expectedInteger: Int,
  val expectedFloat: Float,
)

/** Value ids, named by role; the numbers only need to differ within a test. */
private const val SHARED_ID = 60

private const val READER_ID = 61

private const val INTEGER_SOURCE_ID = 52

private const val FLOAT_SOURCE_ID = 50

private const val INTEGER_VIEW_ID = 60

private const val QUOTIENT_ID = 52

private const val REMAINDER_ID = 61

private const val TARGET_ID = 42

private const val INCREMENT_ID = 60

private const val COUNTER_ID = 60

private const val FOLLOWER_ID = 70

private const val CHAIN_FIRST_ID = 100

private const val FIRST_TEXT_ID = 1

private const val TEXT_LIST_ID = 10

private const val TEXT_INDEX_ID = 11

private const val PICKED_TEXT_ID = 20

private const val LENGTH_ID = 21

private const val SCALED_LENGTH_ID = 22

private const val ACCUMULATOR_ID = 70

private const val MEASURED_COMPONENT_ID = 5

private const val COMPONENT_WIDTH_ID = 90

private const val SUM_ID = 43

private const val SUFFIX_TEXT_ID = 3

private const val MERGED_TEXT_ID = 5

private const val FIRST_COLOR_ID = 7

private const val LATER_COLOR_ID = 8

private const val INTERPOLATED_COLOR_ID = 30

private const val HOST_NAME = "hostWritable"

/** Long enough that one pass resolving it shows forward order, not repeated passes. */
private const val CHAIN_LINKS = 5

private const val CHAIN_START = 1.5f

private const val CHAIN_FLOAT_STEP = 0.5f

/** Has a fraction, so its integer view differs from it. */
private const val FRACTIONAL_VALUE = 7.5f

private const val INTEGER_SOURCE_VALUE = 4

/** Constants for the wire-order replay: each pair differs so the later one shows. */
private const val FIRST_FLOAT = 1.5f

private const val LATER_FLOAT = 2.5f

private const val FIRST_INTEGER = 7

private const val LATER_INTEGER = 9

private const val FINAL_INTEGER = 5

private const val FRACTIONAL_CONSTANT = 2.75f

private const val LATER_FRACTIONAL_CONSTANT = 3.25f

private const val DIVISOR = 4f

private const val DIVIDEND = 8f

private const val INTEGER_DIVIDEND = 5

/** A value the host writes, different from anything the document computes. */
private const val HOST_INTEGER = 9

private const val HOST_FLOAT = 999f

private const val ACTION_FLOAT_START = 4f

private const val ACTION_FLOAT_STEP = 2.5f

/** AndroidX clicks twice: 4 + 2 * 2.5 = 9. */
private const val FLOAT_ACTION_CLICKS = 2

/** AndroidX `testIncrementMultipleTimes` clicks three times. */
private const val INTEGER_ACTION_CLICKS = 3

/** Texts of distinct lengths, so the length shows which one the lookup picked. */
private val LOOKUP_TEXTS = listOf("a", "bb", "ccc")

private const val LENGTH_SCALE = 10f

private const val LOOP_PASSES = 4

private const val LOOP_FLOAT_STEP = 20f

private const val COMPONENT_SIDE = 100f

private const val LEFT_ADDEND = 2f

private const val RIGHT_ADDEND = 3f

private const val MERGE_PREFIX = "a"

private const val MERGE_SUFFIX = "b"

private const val INTERPOLATION_FRACTION = 0.25f

private const val HALF_ALPHA_BLACK = 0x80000000.toInt()

private const val OPAQUE_WHITE = 0xffffffff.toInt()

/** `Utils.interpolateColor` at a quarter: alpha 159.75 and each colour 135.79, truncated. */
private const val QUARTER_TOWARD_WHITE_TRUNCATED = 0x9f878787.toInt()

/** A player over [declarations] then [operations], after one pass of [operations]. */
private fun stateAfterOnePass(
  declarations: List<RcOperation>,
  vararg operations: RcOperation,
): RcPlayerState {
  val state = RcPlayerState(valueDocument(*(declarations + operations).toTypedArray()))
  state.runPass(*operations)
  return state
}

private fun clickRunning(action: RcOperation) =
  RcClickActionBlock(listOf(RcLinkedNode.Operation(action)))

/** The float id at [link] of the chain; its integer view's id follows it. */
private fun chainFloatId(link: Int) = CHAIN_FIRST_ID + link * 2

private fun chainIntegerId(link: Int) = chainFloatId(link) + 1
