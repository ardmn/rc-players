package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcColorAttribute
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcDataMapEntry
import ee.schimke.composeai.rcplayer.protocol.RcDataMapLookup
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcIdMap
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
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

    state.setNamedValue(
      hostName = CopiedInput.OUTPUT_NAME,
      value = RcNamedValue.FloatValue(HOST_VALUE),
    )
    state.writeInputAndEvaluate(CopiedInput.NEXT_INPUT)

    assertEquals(expected = HOST_VALUE, actual = state.float(CopiedInput.OUTPUT_ID))
  }

  @Test
  fun aHostWriteEqualToTheExpressionsValueLeavesItDriven() {
    val state = CopiedInput.state()
    val nextInput = CopiedInput.NEXT_INPUT

    state.setNamedValue(
      hostName = CopiedInput.OUTPUT_NAME,
      value = RcNamedValue.FloatValue(CopiedInput.OUTPUT_DEFAULT),
    )
    state.writeInputAndEvaluate(nextInput)

    assertEquals(expected = nextInput, actual = state.float(CopiedInput.OUTPUT_ID))
  }

  @Test
  fun clearingTheHostsValueLetsTheExpressionDriveTheIdAgain() {
    val state = CopiedInput.state()
    val nextInput = CopiedInput.NEXT_INPUT
    state.setNamedValue(
      hostName = CopiedInput.OUTPUT_NAME,
      value = RcNamedValue.FloatValue(HOST_VALUE),
    )

    state.clearNamedValue(CopiedInput.OUTPUT_NAME)
    state.writeInputAndEvaluate(nextInput)

    assertEquals(expected = nextInput, actual = state.float(CopiedInput.OUTPUT_ID))
    assertFalse(state.isFloatOverridden(CopiedInput.OUTPUT_ID))
  }

  @Test
  fun aHostValueSeededAtConstructionPinsTheIdAsALaterWriteDoes() {
    val state =
      RcPlayerState(
        document = CopiedInput.document(),
        namedValues = mapOf(CopiedInput.OUTPUT_NAME to RcNamedValue.FloatValue(HOST_VALUE)),
      )

    state.writeInputAndEvaluate(CopiedInput.NEXT_INPUT)

    assertEquals(expected = HOST_VALUE, actual = state.float(CopiedInput.OUTPUT_ID))
  }

  /** An unset id holds 0 (AndroidX `IntFloatMap.get`), so a host's 0 there is no write. */
  @Test
  fun aHostValueOfZeroSeededBeforeTheFirstFrameLeavesTheIdDriven() {
    val state =
      RcPlayerState(
        document = CopiedInput.document(),
        namedValues = mapOf(CopiedInput.OUTPUT_NAME to RcNamedValue.FloatValue(0f)),
      )

    state.applyFloatExpression(CopiedInput.copyExpression)

    assertEquals(expected = CopiedInput.OUTPUT_DEFAULT, actual = state.float(CopiedInput.OUTPUT_ID))
    assertFalse(state.isFloatOverridden(CopiedInput.OUTPUT_ID))
  }

  /** A component value's placeholder holds 0, so a host's 0 there is no write either. */
  @Test
  fun aHostValueOfZeroSeededAtAComponentValuesPlaceholderLeavesItDriven() {
    val state =
      RcPlayerState(
        document = ComponentWidth.document(),
        namedValues = mapOf(ComponentWidth.WIDTH_NAME to RcNamedValue.FloatValue(0f)),
      )

    state.publishComponentGeometry(
      componentId = ComponentWidth.COMPONENT_ID,
      geometry = ComponentWidth.laidOut,
    )

    assertEquals(
      expected = ComponentWidth.LAID_OUT_WIDTH,
      actual = state.float(ComponentWidth.WIDTH_ID),
    )
  }

  /** The rule compares with the value held, whoever wrote it: here a document constant. */
  @Test
  fun aHostWriteEqualToADocumentConstantDoesNotPinIt() {
    val state = CopiedInput.state()

    state.setNamedValue(
      hostName = CopiedInput.INPUT_NAME,
      value = RcNamedValue.FloatValue(CopiedInput.INPUT_DEFAULT),
    )

    assertFalse(state.isFloatOverridden(CopiedInput.INPUT_ID))
  }

  /** A gesture adopts an override and owns the id again (TouchExpression.java:438-449). */
  @Test
  fun aGestureWriteTakesAPinnedIdBack() {
    val state = CopiedInput.state()
    state.setNamedValue(
      hostName = CopiedInput.OUTPUT_NAME,
      value = RcNamedValue.FloatValue(HOST_VALUE),
    )

    state.adoptFloat(id = CopiedInput.OUTPUT_ID, value = HOST_VALUE + 1f)
    state.writeInputAndEvaluate(CopiedInput.NEXT_INPUT)

    assertEquals(expected = CopiedInput.NEXT_INPUT, actual = state.float(CopiedInput.OUTPUT_ID))
  }

  /** A host rolling a refused clear back restores the pin an equal write would not set. */
  @Test
  fun restoringAPinKeepsTheHostsValueAfterAnEqualWrite() {
    val state = CopiedInput.state()
    state.setNamedValue(
      hostName = CopiedInput.OUTPUT_NAME,
      value = RcNamedValue.FloatValue(HOST_VALUE),
    )
    state.clearNamedValue(CopiedInput.OUTPUT_NAME)
    val heldValue = requireNotNull(state.float(CopiedInput.OUTPUT_ID))
    state.setNamedValue(
      hostName = CopiedInput.OUTPUT_NAME,
      value = RcNamedValue.FloatValue(heldValue),
    )

    state.restoreFloatOverride(id = CopiedInput.OUTPUT_ID, pinned = true)
    state.writeInputAndEvaluate(CopiedInput.NEXT_INPUT)

    assertEquals(expected = heldValue, actual = state.float(CopiedInput.OUTPUT_ID))
  }

  @Test
  fun aPinnedDataMapLookupKeepsTheHostsValue() {
    val state = MapLookup.state()

    state.setNamedValue(
      hostName = MapLookup.OUTPUT_NAME,
      value = RcNamedValue.FloatValue(HOST_VALUE),
    )
    state.applyDataOperation(MapLookup.lookupOperation)

    assertEquals(expected = HOST_VALUE, actual = state.float(MapLookup.OUTPUT_ID))
  }

  /** The host's value is not the clock, so a draw reading it no longer redraws with the clock. */
  @Test
  fun aPinnedClockExpressionNoLongerCountsAsAClockRead() {
    val state = ClockCopy.state()
    state.beginFrame(timeSeconds = FIRST_FRAME_SECONDS)
    state.applyFloatExpression(ClockCopy.copyExpression)

    state.setNamedValue(
      hostName = ClockCopy.OUTPUT_NAME,
      value = RcNamedValue.FloatValue(HOST_VALUE),
    )
    state.forgetRecentClockReads()
    state.beginFrame(timeSeconds = SECOND_FRAME_SECONDS)
    state.applyFloatExpression(ClockCopy.copyExpression)
    val drawn = state.resolve(floatReference(ClockCopy.OUTPUT_ID))

    assertEquals(expected = HOST_VALUE, actual = drawn)
    assertFalse(state.readContinuousClockRecently)
  }

  @Test
  fun aDifferentHostWriteToAColourAttributeKeepsTheHostsValue() {
    val state = ColourBrightness.state()

    state.setNamedValue(
      hostName = ColourBrightness.OUTPUT_NAME,
      value = RcNamedValue.FloatValue(HOST_VALUE),
    )
    state.setNamedValue(
      hostName = ColourBrightness.COLOUR_NAME,
      value = RcNamedValue.Color(ColourBrightness.BLACK),
    )
    state.applyColorAttribute(ColourBrightness.brightnessAttribute)

    assertEquals(expected = HOST_VALUE, actual = state.float(ColourBrightness.OUTPUT_ID))
  }

  /** A loop writes its index through `loadFloat` (LoopOperation.java:134), which a pin stops. */
  @Test
  fun aPinnedLoopIndexKeepsTheHostsValueInTheLoopBody() {
    val state = CountingLoop.state()
    val indicesSeen = mutableListOf<Float?>()

    state.setNamedValue(
      hostName = CountingLoop.INDEX_NAME,
      value = RcNamedValue.FloatValue(HOST_VALUE),
    )
    state.forEachLoopValue(operation = CountingLoop.countingLoop, bodyOperations = 0) {
      indicesSeen += state.float(CountingLoop.INDEX_ID)
    }

    assertEquals(expected = List<Float?>(CountingLoop.PASSES) { HOST_VALUE }, actual = indicesSeen)
  }

  @Test
  fun aPinnedComponentValueIgnoresTheComponentsNewGeometry() {
    val state = ComponentWidth.state()

    state.setNamedValue(
      hostName = ComponentWidth.WIDTH_NAME,
      value = RcNamedValue.FloatValue(HOST_VALUE),
    )
    state.publishComponentGeometry(
      componentId = ComponentWidth.COMPONENT_ID,
      geometry = ComponentWidth.laidOut,
    )

    assertEquals(expected = HOST_VALUE, actual = state.float(ComponentWidth.WIDTH_ID))
  }

  /** AndroidX `updateInteger` checks only the integer pin, so an integer write still lands. */
  @Test
  fun anIntegerWriteStillLandsOnAFloatPinnedId() {
    val state = CopiedInput.state()
    // Unlike the host value's integer view, so the write is not skipped as unchanged.
    val integerWritten = HOST_VALUE.toInt() - 1

    state.setNamedValue(
      hostName = CopiedInput.OUTPUT_NAME,
      value = RcNamedValue.FloatValue(HOST_VALUE),
    )
    state.setInteger(id = CopiedInput.OUTPUT_ID, value = integerWritten)

    assertEquals(expected = integerWritten.toFloat(), actual = state.float(CopiedInput.OUTPUT_ID))
  }

  /** A pin covers the document's other writers too: here a `TextLength`. */
  @Test
  fun aDifferentHostWriteToATextLengthKeepsTheHostsValue() {
    val state = TextLengthOfText.state()
    val hostLength = TextLengthOfText.INITIAL_TEXT.length - 1f

    state.setNamedValue(
      hostName = TextLengthOfText.LENGTH_NAME,
      value = RcNamedValue.FloatValue(hostLength),
    )
    state.writeTextAndMeasure(TextLengthOfText.LONGER_TEXT)

    assertEquals(expected = hostLength, actual = state.float(TextLengthOfText.LENGTH_ID))
  }

  @Test
  fun aHostWriteEqualToATextLengthLeavesItDriven() {
    val state = TextLengthOfText.state()
    val initialLength = TextLengthOfText.INITIAL_TEXT.length.toFloat()

    state.setNamedValue(
      hostName = TextLengthOfText.LENGTH_NAME,
      value = RcNamedValue.FloatValue(initialLength),
    )
    state.writeTextAndMeasure(TextLengthOfText.LONGER_TEXT)

    assertEquals(
      expected = TextLengthOfText.LONGER_TEXT.length.toFloat(),
      actual = state.float(TextLengthOfText.LENGTH_ID),
    )
  }

  /** A pinned spring is not evaluated, so it must not keep asking for frames it will never use. */
  @Test
  fun aSpringThePinnedHostValueStoppedAsksForNoFrames() {
    val state = SpringToInput.state()
    state.beginFrame(timeSeconds = FIRST_FRAME_SECONDS)
    state.applyFloatExpression(SpringToInput.springExpression)
    state.setNamedValue(
      hostName = SpringToInput.INPUT_NAME,
      value = RcNamedValue.FloatValue(SpringToInput.FAR_TARGET),
    )
    state.beginFrame(timeSeconds = FIRST_FRAME_SECONDS + SpringToInput.EARLY_FLIGHT_SECONDS)
    state.applyFloatExpression(SpringToInput.springExpression)

    assertTrue(
      actual = state.hasActiveFloatAnimations,
      message = "the spring is in flight before the host pins it",
    )

    state.setNamedValue(
      hostName = SpringToInput.OUTPUT_NAME,
      value = RcNamedValue.FloatValue(HOST_VALUE),
    )

    assertFalse(state.hasActiveFloatAnimations)
  }

  /** An equal write is no write: it claims no system id, so the clock keeps moving it. */
  @Test
  fun aHostWriteEqualToANamedClockValueLeavesTheClockDrivingIt() {
    val state = NamedClock.state()
    state.beginFrame(timeSeconds = FIRST_FRAME_SECONDS)
    val clockNow = requireNotNull(state.float(NamedClock.SECONDS_ID))

    state.setNamedValue(
      hostName = NamedClock.SECONDS_NAME,
      value = RcNamedValue.FloatValue(clockNow),
    )
    state.beginFrame(timeSeconds = SECOND_FRAME_SECONDS)

    assertEquals(
      expected = SECOND_FRAME_SECONDS,
      actual = state.float(NamedClock.SECONDS_ID),
    )
  }

  @Test
  fun aDifferentHostWriteToANamedClockValueHoldsItUntilCleared() {
    val state = NamedClock.state()
    state.beginFrame(timeSeconds = FIRST_FRAME_SECONDS)

    state.setNamedValue(
      hostName = NamedClock.SECONDS_NAME,
      value = RcNamedValue.FloatValue(HOST_VALUE),
    )
    state.beginFrame(timeSeconds = SECOND_FRAME_SECONDS)
    val whilePinned = state.float(NamedClock.SECONDS_ID)
    state.clearNamedValue(NamedClock.SECONDS_NAME)
    state.beginFrame(timeSeconds = THIRD_FRAME_SECONDS)

    assertEquals(expected = HOST_VALUE, actual = whilePinned)
    assertFalse(state.isFloatOverridden(NamedClock.SECONDS_ID))
    assertEquals(
      expected = THIRD_FRAME_SECONDS,
      actual = state.float(NamedClock.SECONDS_ID),
    )
  }

  /**
   * Adapted from AndroidX RemoteComposeStateTest.testBoundsChecking (java:31-37): ids here are not
   * bounded, and a host reaches `overrideFloat` only through a declared name.
   */
  @Test
  fun aHostWriteToAnUndeclaredNameChangesNothing() {
    val state = CopiedInput.state()

    state.setNamedValue(hostName = UNDECLARED_NAME, value = RcNamedValue.FloatValue(HOST_VALUE))

    assertEquals(expected = CopiedInput.OUTPUT_DEFAULT, actual = state.float(CopiedInput.OUTPUT_ID))
    assertFalse(state.isFloatOverridden(CopiedInput.OUTPUT_ID))
  }

  /**
   * Ported from AndroidX RemoteComposeStateTest.testBoundsChecking (java:74-76); its
   * `MAX_STATE_DATA` case has no counterpart, as pins here are a set with no upper bound.
   */
  @Test
  fun clearingAPinOnAnIdNeverPinnedChangesNothing() {
    val state = CopiedInput.state()

    state.clearFloatOverride(CopiedInput.OUTPUT_ID)
    state.clearFloatOverride(NEGATIVE_ID)

    assertEquals(expected = CopiedInput.OUTPUT_DEFAULT, actual = state.float(CopiedInput.OUTPUT_ID))
    assertFalse(state.isFloatOverridden(CopiedInput.OUTPUT_ID))
    assertFalse(state.isFloatOverridden(NEGATIVE_ID))
  }

  /**
   * Ported from AndroidX RemoteComposeStateTest.testBoundsChecking (java:56-57); its
   * `MAX_STATE_DATA` case (java:53-54) has no counterpart, as ids here are not bounded.
   */
  @Test
  fun aDocumentWriteToANegativeIdIsIgnored() {
    val state = CopiedInput.state()

    state.updateFloat(id = NEGATIVE_ID, value = HOST_VALUE)

    assertEquals(expected = null, actual = state.float(NEGATIVE_ID))
  }

  /** Ported from AndroidX RemoteComposeStateTest.testBoundsChecking (java:36-37). */
  @Test
  fun aHostWriteToANegativeIdIsIgnored() {
    val state =
      RcPlayerState(
        document =
          RcDocument(
            header = header(),
            operations =
              listOf(
                RcNamedVariable(
                  id = NEGATIVE_ID,
                  type = RcNamedVariable.FLOAT_TYPE,
                  name = NEGATIVE_ID_NAME,
                ),
              ),
          ),
      )

    state.setNamedValue(hostName = NEGATIVE_ID_NAME, value = RcNamedValue.FloatValue(HOST_VALUE))

    assertEquals(expected = null, actual = state.float(NEGATIVE_ID))
    assertFalse(state.isFloatOverridden(NEGATIVE_ID))
  }

  /** A component laid out at the placeholder's 0 has computed 0, so a host write of 0 is equal. */
  @Test
  fun aHostWriteEqualToAComponentValueOfZeroLeavesItDriven() {
    val state = ComponentWidth.state()
    state.publishComponentGeometry(
      componentId = ComponentWidth.COMPONENT_ID,
      geometry = ComponentWidth.collapsed,
    )

    state.setNamedValue(hostName = ComponentWidth.WIDTH_NAME, value = RcNamedValue.FloatValue(0f))
    state.publishComponentGeometry(
      componentId = ComponentWidth.COMPONENT_ID,
      geometry = ComponentWidth.laidOut,
    )

    assertEquals(
      expected = ComponentWidth.LAID_OUT_WIDTH,
      actual = state.float(ComponentWidth.WIDTH_ID),
    )
  }

  private fun RcPlayerState.writeInputAndEvaluate(input: Float) {
    setNamedValue(hostName = CopiedInput.INPUT_NAME, value = RcNamedValue.FloatValue(input))
    applyFloatExpression(CopiedInput.copyExpression)
  }

  private fun RcPlayerState.writeTextAndMeasure(text: String) {
    setNamedValue(hostName = TextLengthOfText.TEXT_NAME, value = RcNamedValue.Text(text))
    applyTextOperation(TextLengthOfText.lengthOperation)
  }

  private companion object {
    /** A host value no fixture's document computes. */
    const val HOST_VALUE = 7.5f

    /** Frame times a second apart, none of them [HOST_VALUE] or an unset id's 0. */
    const val FIRST_FRAME_SECONDS = 1f
    const val SECOND_FRAME_SECONDS = 2f
    const val THIRD_FRAME_SECONDS = 3f

    /** Past the ids the player reserves (AndroidX `RemoteComposeState.START_ID` is 42). */
    const val FIRST_DOCUMENT_ID = 60

    /** A name no fixture declares. */
    val UNDECLARED_NAME = RcHostNames.userName("undeclared")

    /** Below every id, as AndroidX's bounds test writes -1. */
    const val NEGATIVE_ID = -1

    /** A name a document declares for [NEGATIVE_ID]. */
    val NEGATIVE_ID_NAME = RcHostNames.userName("negative")

    fun header() = RcHeader(version = RcVersion(major = 1, minor = 0, patch = 0))

    /** An expression copying `input` to `output`, both named so the host can write either. */
    object CopiedInput {
      const val INPUT_ID = FIRST_DOCUMENT_ID
      const val OUTPUT_ID = FIRST_DOCUMENT_ID + 1
      val INPUT_NAME = RcHostNames.userName("input")
      val OUTPUT_NAME = RcHostNames.userName("output")
      const val INPUT_DEFAULT = 2f
      const val OUTPUT_DEFAULT = INPUT_DEFAULT

      /** An input after the first frame's: the copy moves with it unless pinned. */
      const val NEXT_INPUT = INPUT_DEFAULT + 1f

      val copyExpression =
        RcFloatExpression(
          id = OUTPUT_ID,
          expression = listOf(floatReference(INPUT_ID)),
          animation = null,
        )

      fun document() =
        RcDocument(
          header = header(),
          operations =
            listOf(
              RcFloatConstant(id = INPUT_ID, value = RcFloatWord.literal(INPUT_DEFAULT)),
              RcNamedVariable(id = INPUT_ID, type = RcNamedVariable.FLOAT_TYPE, name = INPUT_NAME),
              copyExpression,
              RcNamedVariable(
                id = OUTPUT_ID,
                type = RcNamedVariable.FLOAT_TYPE,
                name = OUTPUT_NAME,
              ),
            ),
        )

      /** A state whose first frame has computed [OUTPUT_DEFAULT], as a host sees it. */
      fun state() =
        RcPlayerState(document = document()).also { it.applyFloatExpression(copyExpression) }
    }

    /** A `TextLength` of a host-writable text, its output named. */
    object TextLengthOfText {
      const val TEXT_ID = FIRST_DOCUMENT_ID
      const val LENGTH_ID = FIRST_DOCUMENT_ID + 1
      val TEXT_NAME = RcHostNames.userName("text")
      val LENGTH_NAME = RcHostNames.userName("length")
      const val INITIAL_TEXT = "Wednesday"
      const val LONGER_TEXT = INITIAL_TEXT + INITIAL_TEXT

      val lengthOperation = RcTextLength(outId = LENGTH_ID, textId = TEXT_ID)

      fun state() =
        RcPlayerState(
            document =
              RcDocument(
                header = header(),
                operations =
                  listOf(
                    RcTextData(id = TEXT_ID, text = INITIAL_TEXT),
                    RcNamedVariable(
                      id = TEXT_ID,
                      type = RcNamedVariable.STRING_TYPE,
                      name = TEXT_NAME,
                    ),
                    lengthOperation,
                    RcNamedVariable(
                      id = LENGTH_ID,
                      type = RcNamedVariable.FLOAT_TYPE,
                      name = LENGTH_NAME,
                    ),
                  ),
              ),
          )
          .also { it.applyTextOperation(lengthOperation) }
    }

    /** A spring from a named input to a named output (`remote-m3`'s selection spring). */
    object SpringToInput {
      const val INPUT_ID = FIRST_DOCUMENT_ID
      const val OUTPUT_ID = FIRST_DOCUMENT_ID + 1
      val INPUT_NAME = RcHostNames.userName("target")
      val OUTPUT_NAME = RcHostNames.userName("progress")
      const val FAR_TARGET = 100f

      /** Early in a spring that settles in about a quarter of a second. */
      const val EARLY_FLIGHT_SECONDS = 0.02f

      /** `remote-m3`'s selection spring: stiff, critically damped, stopping within 0.001. */
      private const val STIFFNESS = 1400f
      private val CRITICAL_DAMPING = 2f * sqrt(STIFFNESS)
      private const val STOP_THRESHOLD = 0.001f

      /** A spring's first word must be 0 (SpringStopEngine.java:96). */
      private const val SPRING_TYPE = 0f

      /** Boundary mode 0: neither end clamps or bounces (SpringStopEngine.java:247). */
      private const val NO_BOUNDARY = 0f

      private val SPRING_WORDS =
        listOf(SPRING_TYPE, STIFFNESS, CRITICAL_DAMPING, STOP_THRESHOLD, NO_BOUNDARY)
          .map(RcFloatWord::literal)

      val springExpression =
        RcFloatExpression(
          id = OUTPUT_ID,
          expression = listOf(floatReference(INPUT_ID)),
          animation = SPRING_WORDS,
        )

      fun state() =
        RcPlayerState(
          document =
            RcDocument(
              header = header(),
              operations =
                listOf(
                  RcFloatConstant(id = INPUT_ID, value = RcFloatWord.literal(0f)),
                  RcNamedVariable(
                    id = INPUT_ID,
                    type = RcNamedVariable.FLOAT_TYPE,
                    name = INPUT_NAME,
                  ),
                  springExpression,
                  RcNamedVariable(
                    id = OUTPUT_ID,
                    type = RcNamedVariable.FLOAT_TYPE,
                    name = OUTPUT_NAME,
                  ),
                ),
            ),
        )
    }

    /** An expression copying the animation clock to a named output. */
    object ClockCopy {
      const val OUTPUT_ID = FIRST_DOCUMENT_ID
      val OUTPUT_NAME = RcHostNames.userName("elapsed")

      val copyExpression =
        RcFloatExpression(
          id = OUTPUT_ID,
          expression = listOf(floatReference(RcSystemVariables.ANIMATION_TIME)),
          animation = null,
        )

      fun state() =
        RcPlayerState(
          document =
            RcDocument(
              header = header(),
              operations =
                listOf(
                  copyExpression,
                  RcNamedVariable(
                    id = OUTPUT_ID,
                    type = RcNamedVariable.FLOAT_TYPE,
                    name = OUTPUT_NAME,
                  ),
                ),
            ),
        )
    }

    /** A colour attribute (brightness) of a named colour, its output named. */
    object ColourBrightness {
      const val COLOUR_ID = FIRST_DOCUMENT_ID
      const val OUTPUT_ID = FIRST_DOCUMENT_ID + 1
      val COLOUR_NAME = RcHostNames.userName("colour")
      val OUTPUT_NAME = RcHostNames.userName("brightness")
      const val WHITE = 0xffffffff.toInt()
      const val BLACK = 0xff000000.toInt()

      val brightnessAttribute =
        RcColorAttribute(
          outId = OUTPUT_ID,
          colorId = COLOUR_ID,
          type = RcColorAttribute.COLOR_BRIGHTNESS,
        )

      fun state() =
        RcPlayerState(
            document =
              RcDocument(
                header = header(),
                operations =
                  listOf(
                    RcColorConstant(id = COLOUR_ID, argb = WHITE),
                    RcNamedVariable(
                      id = COLOUR_ID,
                      type = RcNamedVariable.COLOR_TYPE,
                      name = COLOUR_NAME,
                    ),
                    brightnessAttribute,
                    RcNamedVariable(
                      id = OUTPUT_ID,
                      type = RcNamedVariable.FLOAT_TYPE,
                      name = OUTPUT_NAME,
                    ),
                  ),
              ),
          )
          .also { it.applyColorAttribute(brightnessAttribute) }
    }

    /** A loop of [PASSES] passes whose index variable is named. */
    object CountingLoop {
      const val INDEX_ID = FIRST_DOCUMENT_ID
      val INDEX_NAME = RcHostNames.userName("index")
      const val PASSES = 3

      val countingLoop =
        RcLoopOperation(
          indexVariableId = INDEX_ID,
          from = RcFloatWord.literal(0f),
          step = RcFloatWord.literal(1f),
          until = RcFloatWord.literal(PASSES.toFloat()),
        )

      fun state() =
        RcPlayerState(
          document =
            RcDocument(
              header = header(),
              operations =
                listOf(
                  RcFloatConstant(id = INDEX_ID, value = RcFloatWord.literal(0f)),
                  RcNamedVariable(
                    id = INDEX_ID,
                    type = RcNamedVariable.FLOAT_TYPE,
                    name = INDEX_NAME,
                  ),
                  countingLoop,
                ),
            ),
        )
    }

    /** A component's width published to a named variable. */
    object ComponentWidth {
      const val COMPONENT_ID = FIRST_DOCUMENT_ID
      const val WIDTH_ID = FIRST_DOCUMENT_ID + 1
      val WIDTH_NAME = RcHostNames.userName("width")
      const val LAID_OUT_WIDTH = 120f

      val laidOut =
        RcComponentGeometry(
          width = LAID_OUT_WIDTH,
          height = LAID_OUT_WIDTH,
          localX = 0f,
          localY = 0f,
          rootX = 0f,
          rootY = 0f,
        )

      /** Laid out with no size: its width is the placeholder's 0. */
      val collapsed =
        RcComponentGeometry(
          width = 0f,
          height = 0f,
          localX = 0f,
          localY = 0f,
          rootX = 0f,
          rootY = 0f,
        )

      fun document() =
        RcDocument(
          header = header(),
          operations =
            listOf(
              RcComponentValue(
                type = RcComponentValue.WIDTH,
                componentId = COMPONENT_ID,
                valueId = WIDTH_ID,
              ),
              RcNamedVariable(id = WIDTH_ID, type = RcNamedVariable.FLOAT_TYPE, name = WIDTH_NAME),
            ),
        )

      fun state() = RcPlayerState(document = document())
    }

    /** A data map lookup copying one float entry to a named output. */
    object MapLookup {
      const val ENTRY_ID = FIRST_DOCUMENT_ID
      const val KEY_TEXT_ID = FIRST_DOCUMENT_ID + 1
      const val MAP_ID = FIRST_DOCUMENT_ID + 2
      const val OUTPUT_ID = FIRST_DOCUMENT_ID + 3
      val OUTPUT_NAME = RcHostNames.userName("looked-up")
      const val KEY = "size"
      const val ENTRY_VALUE = 2f

      val lookupOperation =
        RcDataMapLookup(outId = OUTPUT_ID, mapId = MAP_ID, keyTextId = KEY_TEXT_ID)

      fun state() =
        RcPlayerState(
            document =
              RcDocument(
                header = header(),
                operations =
                  listOf(
                    RcFloatConstant(id = ENTRY_ID, value = RcFloatWord.literal(ENTRY_VALUE)),
                    RcTextData(id = KEY_TEXT_ID, text = KEY),
                    RcIdMap(
                      id = MAP_ID,
                      entries =
                        listOf(
                          RcDataMapEntry(name = KEY, type = RcIdMap.TYPE_FLOAT, id = ENTRY_ID),
                        ),
                    ),
                    lookupOperation,
                    RcNamedVariable(
                      id = OUTPUT_ID,
                      type = RcNamedVariable.FLOAT_TYPE,
                      name = OUTPUT_NAME,
                    ),
                  ),
              ),
          )
          .also { it.applyDataOperation(lookupOperation) }
    }

    /** The animation clock (the frame time), named so a host can write it. */
    object NamedClock {
      const val SECONDS_ID = RcSystemVariables.ANIMATION_TIME
      val SECONDS_NAME = RcHostNames.userName("seconds")

      fun state() =
        RcPlayerState(
          document =
            RcDocument(
              header = header(),
              operations =
                listOf(
                  RcNamedVariable(
                    id = SECONDS_ID,
                    type = RcNamedVariable.FLOAT_TYPE,
                    name = SECONDS_NAME,
                  ),
                ),
            ),
        )
    }
  }
}
