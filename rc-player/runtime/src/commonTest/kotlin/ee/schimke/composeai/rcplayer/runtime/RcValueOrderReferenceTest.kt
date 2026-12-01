package ee.schimke.composeai.rcplayer.runtime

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
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Kotlin's answers for the Swift `NativeSwiftValueOrderTests` and `Native*ResolutionTests` suites'
 * cases no other Kotlin test pins.
 */
class RcValueOrderReferenceTest {
  @Test
  fun aCycleThroughBothViewsAdvancesOncePerPass() {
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

  @Test
  fun aForwardChainThroughBothViewsResolvesInOnePass() {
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

  @Test
  fun integerAndFloatExpressionAtOneId() {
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

  @Test
  fun floatConstantAndIntegerExpressionAtOneId() {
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

  @Test
  fun constantsReplayInWireOrder() {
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

  @Test
  fun divisionByAnIntegerViewOfAFloat() {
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
  @Test
  fun floatConstantAfterAFloatExpressionAtOneId() {
    val expression = floatExpressionOf(SHARED_ID, FRACTIONAL_VALUE)
    val laterConstant = RcFloatConstant(SHARED_ID, RcFloatWord.literal(FRACTIONAL_CONSTANT))
    val reader = integerCopy(READER_ID, sourceId = SHARED_ID)
    val state = RcPlayerState(valueDocument(expression, laterConstant, reader))

    state.runPass(expression, reader)

    assertEquals(FRACTIONAL_VALUE, state.float(SHARED_ID))
    assertEquals(FRACTIONAL_VALUE.toInt(), state.integer(SHARED_ID))
    assertEquals(FRACTIONAL_VALUE.toInt(), state.integer(READER_ID))
  }

  @Test
  fun hostIntegerWriteOntoAnIntegerExpressionIsReplaced() {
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
  @Test
  fun integerDivisionByZeroIsZero() {
    val divide = integerOfLiterals(QUOTIENT_ID, INTEGER_DIVIDEND, 0, RcIntegerExpression.DIV)
    val remainder = integerOfLiterals(REMAINDER_ID, INTEGER_DIVIDEND, 0, RcIntegerExpression.MOD)
    val state = RcPlayerState(valueDocument(divide, remainder))

    state.runPass(divide, remainder)

    assertEquals(0, state.integer(QUOTIENT_ID))
    assertEquals(0, state.integer(REMAINDER_ID))
  }

  /** AndroidX `ValueFloatExpressionChangeActionOperationTest`. */
  @Test
  fun aFloatExpressionActionReadsTheValueTheLastClickWrote() {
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
  @Test
  fun anIntegerExpressionActionIncrementsOnEachClick() {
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
  @Test
  fun aLengthFollowsTheTextALookupPicks() {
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
  @Test
  fun aLoopAccumulatorReadsTheValueAfterTheLoop() {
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

  /**
   * AndroidX's player loads a measurement with `updateFloat` (ComposeRemoteContext.kt:275), which
   * skips an id the host overrode (RemoteComposeState.java:294-306). AndroidX's embedded
   * `GraphContext.getFloat` lets the measurement win
   * (`GraphContextComponentValueTest.componentValueTakesPrecedenceOverStoreFloatOverride`); we
   * follow the main player.
   */
  @Test
  fun aComponentValueLeavesAHostWriteToItsIdAlone() {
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
  }

  @Test
  fun aConditionalReadsAComputedFloat() {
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

  /**
   * AndroidX `overrideFloat` pins the id (RemoteComposeState.java:318-324), so it stays the host's.
   */
  @Test
  fun aNamedWriteToAnExpressionsOutputHoldsOverItsEvaluation() {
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

  @Test
  fun aMergeOntoItsOwnOutputAppendsOncePerFrame() {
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
  @Test
  fun aColourInterpolationTruncatesEachChannel() {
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

  /** Constants at one id, loaded in this order, and both views a reader then sees. */
  private class ReplayCase(
    val name: String,
    val constants: List<RcOperation>,
    val expectedInteger: Int,
    val expectedFloat: Float,
  )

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

  private companion object {
    /** Value ids, named by role; the numbers only need to differ within a test. */
    const val SHARED_ID = 60
    const val READER_ID = 61
    const val INTEGER_SOURCE_ID = 52
    const val FLOAT_SOURCE_ID = 50
    const val INTEGER_VIEW_ID = 60
    const val QUOTIENT_ID = 52
    const val REMAINDER_ID = 61
    const val TARGET_ID = 42
    const val INCREMENT_ID = 60
    const val COUNTER_ID = 60
    const val FOLLOWER_ID = 70
    const val CHAIN_FIRST_ID = 100
    const val FIRST_TEXT_ID = 1
    const val TEXT_LIST_ID = 10
    const val TEXT_INDEX_ID = 11
    const val PICKED_TEXT_ID = 20
    const val LENGTH_ID = 21
    const val SCALED_LENGTH_ID = 22
    const val ACCUMULATOR_ID = 70
    const val MEASURED_COMPONENT_ID = 5
    const val COMPONENT_WIDTH_ID = 90
    const val SUM_ID = 43
    const val SUFFIX_TEXT_ID = 3
    const val MERGED_TEXT_ID = 5
    const val FIRST_COLOR_ID = 7
    const val LATER_COLOR_ID = 8
    const val INTERPOLATED_COLOR_ID = 30
    const val HOST_NAME = "hostWritable"

    /** Long enough that one pass resolving it shows forward order, not repeated passes. */
    const val CHAIN_LINKS = 5
    const val CHAIN_START = 1.5f
    const val CHAIN_FLOAT_STEP = 0.5f

    /** Has a fraction, so its integer view differs from it. */
    const val FRACTIONAL_VALUE = 7.5f
    const val INTEGER_SOURCE_VALUE = 4

    /** Constants for the wire-order replay: each pair differs so the later one shows. */
    const val FIRST_FLOAT = 1.5f
    const val LATER_FLOAT = 2.5f
    const val FIRST_INTEGER = 7
    const val LATER_INTEGER = 9
    const val FINAL_INTEGER = 5
    const val FRACTIONAL_CONSTANT = 2.75f
    const val LATER_FRACTIONAL_CONSTANT = 3.25f

    const val DIVISOR = 4f
    const val DIVIDEND = 8f
    const val INTEGER_DIVIDEND = 5

    /** A value the host writes, different from anything the document computes. */
    const val HOST_INTEGER = 9
    const val HOST_FLOAT = 999f

    const val ACTION_FLOAT_START = 4f
    const val ACTION_FLOAT_STEP = 2.5f

    /** AndroidX clicks twice: 4 + 2 * 2.5 = 9. */
    const val FLOAT_ACTION_CLICKS = 2

    /** AndroidX `testIncrementMultipleTimes` clicks three times. */
    const val INTEGER_ACTION_CLICKS = 3

    /** Texts of distinct lengths, so the length shows which one the lookup picked. */
    val LOOKUP_TEXTS = listOf("a", "bb", "ccc")
    const val LENGTH_SCALE = 10f

    const val LOOP_PASSES = 4
    const val LOOP_FLOAT_STEP = 20f
    const val COMPONENT_SIDE = 100f
    const val LEFT_ADDEND = 2f
    const val RIGHT_ADDEND = 3f
    const val MERGE_PREFIX = "a"
    const val MERGE_SUFFIX = "b"

    const val INTERPOLATION_FRACTION = 0.25f
    const val HALF_ALPHA_BLACK = 0x80000000.toInt()
    const val OPAQUE_WHITE = 0xffffffff.toInt()

    /** `Utils.interpolateColor` at a quarter: alpha 159.75 and each colour 135.79, truncated. */
    const val QUARTER_TOWARD_WHITE_TRUNCATED = 0x9f878787.toInt()
  }
}
