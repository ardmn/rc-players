package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * A float expression whose inputs did not move keeps its value without evaluating again, as
 * Compose's `derivedStateOf` does; one whose input moved is evaluated again. Either way its inputs
 * are read, so whatever evaluates it (a draw) still depends on them.
 */
class RcExpressionMemoTest {
  private val mul = RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 3)
  private val doubled =
    RcFloatExpression(OUT, listOf(reference(IN), RcFloatWord.literal(2f), mul), null)
  private val state =
    RcPlayerState(
      RcDocument(
        RcHeader(RcVersion(1, 0, 0)),
        listOf(
          RcFloatConstant(IN, RcFloatWord.literal(INITIAL_INPUT)),
          RcNamedVariable(OUT, RcNamedVariable.FLOAT_TYPE, OUTPUT_NAME),
          doubled,
        ),
      ),
    )

  @Test
  fun anInputThatMovedIsEvaluatedAgain() {
    state.applyFloatExpression(doubled)
    assertEquals(6f, state.resolve(reference(OUT)))
    state.setFloat(IN, 5f)
    state.applyFloatExpression(doubled)
    assertEquals(10f, state.resolve(reference(OUT)))
  }

  @Test
  fun anExpressionWhoseInputsStoodStillStillReadsThem() {
    state.applyFloatExpression(doubled)
    val reads = mutableListOf<Int>()
    state.valueReadObserver = reads::add
    state.applyFloatExpression(doubled)
    assertTrue(IN in reads, "a memoized evaluation did not read its input: $reads")
    assertEquals(6f, state.resolve(reference(OUT)))
  }

  @Test
  fun aWriteToTheOutputIsReplacedByTheNextEvaluationAsBefore() {
    state.applyFloatExpression(doubled)
    state.setFloat(OUT, 1f)
    state.applyFloatExpression(doubled)
    assertEquals(
      6f,
      state.resolve(reference(OUT)),
      "the memo kept a value the expression did not compute",
    )
  }

  @Test
  fun aNamedFloatOnlyPinsWhenItChangesAndClearingRestoresTheExpression() {
    // Opening the document computed the output, as AndroidX's load pass does.
    state.setNamedValue(OUTPUT_NAME, RcNamedValue.FloatValue(INITIAL_INPUT * 2))
    state.applyFloatExpression(doubled)
    assertEquals(INITIAL_INPUT * 2, state.float(OUT))
    state.setNamedValue(OUTPUT_NAME, RcNamedValue.FloatValue(INITIAL_INPUT * 2))
    state.setFloat(IN, MOVED_INPUT)
    state.applyFloatExpression(doubled)
    assertEquals(MOVED_INPUT * 2, state.float(OUT))

    state.setNamedValue(OUTPUT_NAME, RcNamedValue.FloatValue(HOST_OUTPUT))
    state.setNamedValue(OUTPUT_NAME, RcNamedValue.FloatValue(HOST_OUTPUT))
    state.setFloat(IN, INITIAL_INPUT)
    state.applyFloatExpression(doubled)
    assertEquals(HOST_OUTPUT, state.float(OUT))

    state.clearNamedValue(OUTPUT_NAME)
    state.applyFloatExpression(doubled)
    assertEquals(INITIAL_INPUT * 2, state.float(OUT))
  }

  @Test
  fun aGestureByIdLetsTheExpressionWriteAgain() {
    state.setNamedValue(OUTPUT_NAME, RcNamedValue.FloatValue(HOST_OUTPUT))
    state.adoptFloat(id = OUT, value = HOST_OUTPUT)
    state.applyFloatExpression(doubled)
    assertEquals(INITIAL_INPUT * 2, state.float(OUT))
  }

  private fun reference(id: Int) = RcFloatWord(0x7fc00000 or id)

  private companion object {
    const val IN = 42
    const val OUT = 43
    const val OUTPUT_NAME = "doubled"
    const val INITIAL_INPUT = 3f
    const val MOVED_INPUT = 5f
    const val HOST_OUTPUT = 22f
  }
}
