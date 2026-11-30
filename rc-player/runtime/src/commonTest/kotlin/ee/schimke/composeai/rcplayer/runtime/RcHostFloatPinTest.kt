package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLength
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.math.sqrt
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * A host float write that differs from the held value pins the id; an equal one is no write
 * (AndroidX RemoteComposeState.java:294-324; Swift `aHostWriteEqualTo*`).
 */
class RcHostFloatPinTest {

  @Test
  fun aDifferentHostWriteKeepsTheHostsValueWhenTheExpressionsInputChanges() {
    val state = CopiedInput.state()

    state.setNamedValue(CopiedInput.OUTPUT_NAME, RcNamedValue.FloatValue(HOST_VALUE))
    state.writeInputAndEvaluate(CopiedInput.INPUT_DEFAULT + 1f)

    assertEquals(HOST_VALUE, state.float(CopiedInput.OUTPUT_ID))
  }

  @Test
  fun aHostWriteEqualToTheExpressionsValueLeavesItDriven() {
    val state = CopiedInput.state()
    val nextInput = CopiedInput.INPUT_DEFAULT + 1f

    state.setNamedValue(
      CopiedInput.OUTPUT_NAME,
      RcNamedValue.FloatValue(CopiedInput.OUTPUT_DEFAULT),
    )
    state.writeInputAndEvaluate(nextInput)

    assertEquals(nextInput, state.float(CopiedInput.OUTPUT_ID))
  }

  @Test
  fun clearingTheHostsValueLetsTheExpressionDriveTheIdAgain() {
    val state = CopiedInput.state()
    val nextInput = CopiedInput.INPUT_DEFAULT + 1f
    state.setNamedValue(CopiedInput.OUTPUT_NAME, RcNamedValue.FloatValue(HOST_VALUE))

    state.clearNamedValue(CopiedInput.OUTPUT_NAME)
    state.writeInputAndEvaluate(nextInput)

    assertEquals(nextInput, state.float(CopiedInput.OUTPUT_ID))
    assertFalse(state.isFloatOverridden(CopiedInput.OUTPUT_ID))
  }

  @Test
  fun aHostValueSeededAtConstructionPinsTheIdAsALaterWriteDoes() {
    val state =
      RcPlayerState(
        CopiedInput.document(),
        mapOf(CopiedInput.OUTPUT_NAME to RcNamedValue.FloatValue(HOST_VALUE)),
      )

    state.writeInputAndEvaluate(CopiedInput.INPUT_DEFAULT + 1f)

    assertEquals(HOST_VALUE, state.float(CopiedInput.OUTPUT_ID))
  }

  /** A pin covers every document writer, not only float expressions: here a `TextLength`. */
  @Test
  fun aDifferentHostWriteToATextLengthKeepsTheHostsValue() {
    val state = TextLengthOfText.state()
    val hostLength = TextLengthOfText.INITIAL_TEXT.length - 1f

    state.setNamedValue(TextLengthOfText.LENGTH_NAME, RcNamedValue.FloatValue(hostLength))
    state.writeTextAndMeasure(TextLengthOfText.LONGER_TEXT)

    assertEquals(hostLength, state.float(TextLengthOfText.LENGTH_ID))
  }

  @Test
  fun aHostWriteEqualToATextLengthLeavesItDriven() {
    val state = TextLengthOfText.state()
    val initialLength = TextLengthOfText.INITIAL_TEXT.length.toFloat()

    state.setNamedValue(TextLengthOfText.LENGTH_NAME, RcNamedValue.FloatValue(initialLength))
    state.writeTextAndMeasure(TextLengthOfText.LONGER_TEXT)

    assertEquals(
      TextLengthOfText.LONGER_TEXT.length.toFloat(),
      state.float(TextLengthOfText.LENGTH_ID),
    )
  }

  /** A pinned spring is not evaluated, so it must not keep asking for frames it will never use. */
  @Test
  fun aSpringThePinnedHostValueStoppedAsksForNoFrames() {
    val state = SpringToInput.state()
    state.beginFrame(timeSeconds = 0f)
    state.applyFloatExpression(SpringToInput.spring)
    state.setNamedValue(SpringToInput.INPUT_NAME, RcNamedValue.FloatValue(SpringToInput.FAR_TARGET))
    state.beginFrame(timeSeconds = SpringToInput.MID_FLIGHT_SECONDS)
    state.applyFloatExpression(SpringToInput.spring)
    assertTrue(state.hasActiveFloatAnimations, "the spring is in flight before the host pins it")

    state.setNamedValue(SpringToInput.OUTPUT_NAME, RcNamedValue.FloatValue(HOST_VALUE))

    assertFalse(state.hasActiveFloatAnimations)
  }

  /** An equal write is no write: it claims no system id, so the clock keeps moving it. */
  @Test
  fun aHostWriteEqualToANamedClockValueLeavesTheClockDrivingIt() {
    val state = NamedClock.state()
    state.beginFrame(timeSeconds = 0f)
    val clockNow = requireNotNull(state.float(NamedClock.ID))

    state.setNamedValue(NamedClock.NAME, RcNamedValue.FloatValue(clockNow))
    state.beginFrame(timeSeconds = 1f)

    assertEquals(1f, state.float(NamedClock.ID))
  }

  @Test
  fun aDifferentHostWriteToANamedClockValueHoldsItUntilCleared() {
    val state = NamedClock.state()
    state.beginFrame(timeSeconds = 0f)

    state.setNamedValue(NamedClock.NAME, RcNamedValue.FloatValue(HOST_VALUE))
    state.beginFrame(timeSeconds = 1f)
    val whilePinned = state.float(NamedClock.ID)
    state.clearNamedValue(NamedClock.NAME)
    state.beginFrame(timeSeconds = 2f)

    assertEquals(HOST_VALUE, whilePinned)
    assertFalse(state.isFloatOverridden(NamedClock.ID))
    assertEquals(2f, state.float(NamedClock.ID))
  }

  private fun RcPlayerState.writeInputAndEvaluate(input: Float) {
    setNamedValue(CopiedInput.INPUT_NAME, RcNamedValue.FloatValue(input))
    applyFloatExpression(CopiedInput.expression)
  }

  private fun RcPlayerState.writeTextAndMeasure(text: String) {
    setNamedValue(TextLengthOfText.TEXT_NAME, RcNamedValue.Text(text))
    applyTextOperation(TextLengthOfText.length)
  }

  private companion object {
    /** A host value no fixture's document computes. */
    const val HOST_VALUE = 42f

    /** Past the ids the player reserves (AndroidX `RemoteComposeState.START_ID` is 42). */
    const val FIRST_DOCUMENT_ID = 60

    fun header() = RcHeader(RcVersion(1, 0, 0))

    /** An expression copying `input` to `output`, both named so the host can write either. */
    object CopiedInput {
      const val INPUT_ID = FIRST_DOCUMENT_ID
      const val OUTPUT_ID = FIRST_DOCUMENT_ID + 1
      const val INPUT_NAME = "USER:input"
      const val OUTPUT_NAME = "USER:output"
      const val INPUT_DEFAULT = 2f
      const val OUTPUT_DEFAULT = INPUT_DEFAULT

      val expression =
        RcFloatExpression(OUTPUT_ID, listOf(variableReference(INPUT_ID)), animation = null)

      fun document() =
        RcDocument(
          header(),
          listOf(
            RcFloatConstant(INPUT_ID, RcFloatWord.literal(INPUT_DEFAULT)),
            RcNamedVariable(INPUT_ID, RcNamedVariable.FLOAT_TYPE, INPUT_NAME),
            expression,
            RcNamedVariable(OUTPUT_ID, RcNamedVariable.FLOAT_TYPE, OUTPUT_NAME),
          ),
        )

      /** A state whose first frame has computed [OUTPUT_DEFAULT], as a host sees it. */
      fun state() = RcPlayerState(document()).also { it.applyFloatExpression(expression) }
    }

    /** A `TextLength` of a host-writable text, its output named. */
    object TextLengthOfText {
      const val TEXT_ID = FIRST_DOCUMENT_ID
      const val LENGTH_ID = FIRST_DOCUMENT_ID + 1
      const val TEXT_NAME = "USER:text"
      const val LENGTH_NAME = "USER:length"
      const val INITIAL_TEXT = "Wednesday"
      const val LONGER_TEXT = INITIAL_TEXT + INITIAL_TEXT

      val length = RcTextLength(outId = LENGTH_ID, textId = TEXT_ID)

      fun state() =
        RcPlayerState(
            RcDocument(
              header(),
              listOf(
                RcTextData(TEXT_ID, INITIAL_TEXT),
                RcNamedVariable(TEXT_ID, RcNamedVariable.STRING_TYPE, TEXT_NAME),
                length,
                RcNamedVariable(LENGTH_ID, RcNamedVariable.FLOAT_TYPE, LENGTH_NAME),
              ),
            ),
          )
          .also { it.applyTextOperation(length) }
    }

    /** A spring from a named input to a named output (`remote-m3`'s selection spring). */
    object SpringToInput {
      const val INPUT_ID = FIRST_DOCUMENT_ID
      const val OUTPUT_ID = FIRST_DOCUMENT_ID + 1
      const val INPUT_NAME = "USER:target"
      const val OUTPUT_NAME = "USER:progress"
      const val FAR_TARGET = 100f

      /** Early in a spring that settles in about a quarter of a second. */
      const val MID_FLIGHT_SECONDS = 0.02f

      /** `remote-m3`'s selection spring: stiff, critically damped, stopping within 0.001. */
      private const val STIFFNESS = 1400f
      private val CRITICAL_DAMPING = 2f * sqrt(STIFFNESS)
      private const val STOP_THRESHOLD = 0.001f

      /** AndroidX's spring words: a leading 0 marks a spring; the last is the boundary mode. */
      private val SPRING_WORDS =
        listOf(0f, STIFFNESS, CRITICAL_DAMPING, STOP_THRESHOLD, 0f).map(RcFloatWord::literal)

      val spring = RcFloatExpression(OUTPUT_ID, listOf(variableReference(INPUT_ID)), SPRING_WORDS)

      fun state() =
        RcPlayerState(
          RcDocument(
            header(),
            listOf(
              RcFloatConstant(INPUT_ID, RcFloatWord.literal(0f)),
              RcNamedVariable(INPUT_ID, RcNamedVariable.FLOAT_TYPE, INPUT_NAME),
              spring,
              RcNamedVariable(OUTPUT_ID, RcNamedVariable.FLOAT_TYPE, OUTPUT_NAME),
            ),
          ),
        )
    }

    /** The animation clock (the frame time), named so a host can write it. */
    object NamedClock {
      const val ID = RcSystemVariables.ANIMATION_TIME
      const val NAME = "USER:seconds"

      fun state() =
        RcPlayerState(
          RcDocument(
            header(),
            listOf(
              RcNamedVariable(ID, RcNamedVariable.FLOAT_TYPE, NAME),
            ),
          ),
        )
    }
  }
}
