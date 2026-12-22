package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTextLookup
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueStringChangeAction
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * An expression read by its id in a tap sees the last frame's value (IntegerExpression.java:86-98),
 * and a text copy takes the text as last drawn (AndroidRemoteContext.java:560-562).
 */
class RcPlayerSameTapReadTest {
  private fun playerAfterAFrame(
    events: MutableList<RcPlayerEvent> = mutableListOf(),
  ): RcPlayerState {
    val state =
      RcPlayerState(
        valueDocument(
          RcIntegerConstant(COUNT, INITIAL_COUNT),
          RcIntegerConstant(OTHER, 0),
          RcTextData(HOST_ACTION_NAME, "n"),
          COUNT_PLUS_ONE,
          COUNT_TIMES_TWO,
          INCREMENT_COUNT,
          LEVEL_READS_COUNT_PLUS_ONE,
          INTEGER_READS_COUNT_PLUS_ONE,
          INTEGER_READS_COUNT_TIMES_TWO,
          RcTextData(STATUS, INITIAL_STATUS),
          RcTextData(STATE_TEXT, INITIAL_STATE_TEXT),
          RcTextData(WRITTEN_TEXT, WRITTEN_TEXT_VALUE),
          RcTextData(COPIED_TEXT, INITIAL_STATUS),
          RcTextData(OFF_TEXT, OFF),
          RcTextData(ON_TEXT, ON),
          RcIdList(OFF_ON_LIST, listOf(OFF_TEXT, ON_TEXT)),
          RcIntegerConstant(FLAG, FLAG_OFF),
          FLAG_AS_INDEX,
          TOGGLE_FLAG,
          COUNT_PLUS_ONE_AS_TEXT,
          FLAG_SELECT,
        ),
        eventSink = events::add,
      )
    state.applyIntegerExpression(COUNT_PLUS_ONE)
    state.applyFloatExpression(COUNT_TIMES_TWO)
    state.applyIntegerExpression(FLAG_AS_INDEX)
    state.applyTextOperation(COUNT_PLUS_ONE_AS_TEXT)
    state.applyTextOperation(FLAG_SELECT)
    return state
  }

  private fun incrementCount(): RcLinkedNode =
    RcLinkedNode.Operation(
      RcValueIntegerExpressionChangeAction(COUNT.toLong(), INCREMENT_COUNT_ID.toLong()),
    )

  private fun copyText(target: Int, source: Int): RcLinkedNode =
    RcLinkedNode.Operation(RcValueStringChangeAction(target, source))

  @Test
  fun aBareTextCopiedAfterItsWriteShowsTheWrittenText() {
    val state = playerAfterAFrame()

    state.executeClick(
      RcClickActionBlock(
        listOf(copyText(COPIED_TEXT, WRITTEN_TEXT), copyText(STATUS, COPIED_TEXT)),
      ),
    )

    assertEquals(WRITTEN_TEXT_VALUE, state.text(STATUS))
  }

  @Test
  fun aTextOfAnExpressionIdCopiedAfterTheIncrementShowsTheValueFromTheLastFrame() {
    val state = playerAfterAFrame()

    state.executeClick(
      RcClickActionBlock(listOf(incrementCount(), copyText(STATUS, COUNT_PLUS_ONE_TEXT))),
    )

    assertEquals(INITIAL_COUNT + ADDEND, state.integer(COUNT))
    assertEquals((INITIAL_COUNT + ADDEND).toString(), state.text(STATUS))
  }

  /**
   * A `@RemoteState` String is declared as a TextData of its own id, as the variable text is, so
   * the write must land in that id (ValueStringChangeActionOperation.java:90-91).
   */
  @Test
  fun aTextOfAnExpressionIdCopiedIntoAStateTextShowsTheValueFromTheLastFrame() {
    val state = playerAfterAFrame()

    state.executeClick(
      RcClickActionBlock(
        listOf(incrementCount(), copyText(STATE_TEXT, COUNT_PLUS_ONE_TEXT)),
      ),
    )

    assertEquals((INITIAL_COUNT + ADDEND).toString(), state.text(STATE_TEXT))
  }

  @Test
  fun aSelectOnAToggledFlagCopiedAfterTheToggleShowsTheTextFromTheLastFrame() {
    val state = playerAfterAFrame()

    state.executeClick(
      RcClickActionBlock(
        listOf(
          RcLinkedNode.Operation(
            RcValueIntegerExpressionChangeAction(FLAG.toLong(), TOGGLE_FLAG_ID.toLong()),
          ),
          copyText(STATUS, SELECTED_TEXT),
        ),
      ),
    )

    assertEquals(FLAG_ON, state.integer(FLAG))
    assertEquals(OFF, state.text(STATUS))
  }

  @Test
  fun aHostFloatOfAnExpressionIdSendsTheValueFromTheLastFrame() {
    val events = mutableListOf<RcPlayerEvent>()
    val state = playerAfterAFrame(events)

    state.executeClick(
      RcClickActionBlock(
        listOf(
          incrementCount(),
          RcLinkedNode.Operation(
            RcHostNamedAction(HOST_ACTION_NAME, RcHostNamedActionValue.FloatValue(TIMES_TWO)),
          ),
        ),
      ),
    )

    assertEquals(INITIAL_COUNT + ADDEND, state.integer(COUNT))
    assertEquals(
      listOf<RcPlayerEvent>(
        RcPlayerEvent.HostNamedAction("n", RcHostActionValue.FloatValue(INITIAL_COUNT * FACTOR)),
      ),
      events,
    )
  }

  @Test
  fun aFloatReadingAnIntegerExpressionIdSeesTheValueFromTheLastFrame() {
    val state = playerAfterAFrame()

    state.executeClick(
      RcClickActionBlock(
        listOf(
          incrementCount(),
          RcLinkedNode.Operation(
            RcValueFloatExpressionChangeAction(LEVEL, LEVEL_READS_COUNT_PLUS_ONE_ID),
          ),
        ),
      ),
    )

    assertEquals(INITIAL_COUNT + ADDEND, state.integer(COUNT))
    assertEquals((INITIAL_COUNT + ADDEND).toFloat(), state.resolve(floatReference(LEVEL)))
  }

  @Test
  fun anIntegerReadingAnIntegerExpressionIdSeesTheValueFromTheLastFrame() {
    val state = playerAfterAFrame()

    state.executeClick(
      RcClickActionBlock(
        listOf(
          incrementCount(),
          RcLinkedNode.Operation(
            RcValueIntegerExpressionChangeAction(
              OTHER.toLong(),
              INTEGER_READS_COUNT_PLUS_ONE_ID.toLong(),
            ),
          ),
        ),
      ),
    )

    assertEquals(INITIAL_COUNT + ADDEND, state.integer(COUNT))
    assertEquals(INITIAL_COUNT + ADDEND, state.integer(OTHER))
  }

  @Test
  fun anIntegerReadingAFloatExpressionIdSeesTheValueFromTheLastFrame() {
    val state = playerAfterAFrame()

    state.executeClick(
      RcClickActionBlock(
        listOf(
          incrementCount(),
          RcLinkedNode.Operation(
            RcValueIntegerExpressionChangeAction(
              OTHER.toLong(),
              INTEGER_READS_COUNT_TIMES_TWO_ID.toLong(),
            ),
          ),
        ),
      ),
    )

    assertEquals(INITIAL_COUNT + ADDEND, state.integer(COUNT))
    assertEquals(INITIAL_COUNT * FACTOR.toInt(), state.integer(OTHER))
  }

  private companion object {
    const val COUNT = 10
    const val OTHER = 11
    const val HOST_ACTION_NAME = 12
    const val LEVEL = 13
    const val STATUS = 14
    const val WRITTEN_TEXT = 15
    const val COPIED_TEXT = 16
    const val OFF_TEXT = 17
    const val ON_TEXT = 18
    const val OFF_ON_LIST = 19
    const val FLAG = 30
    const val FLAG_AS_INDEX_ID = 31
    const val TOGGLE_FLAG_ID = 32
    const val COUNT_PLUS_ONE_TEXT = 33
    const val SELECTED_TEXT = 34
    const val STATE_TEXT = 35
    const val INITIAL_STATUS = "idle"
    const val INITIAL_STATE_TEXT = "Home"
    const val WRITTEN_TEXT_VALUE = "x"
    const val OFF = "Off"
    const val ON = "On"
    /** Integer digits a count needs. */
    const val WHOLE_NUMBER_DIGITS = 1
    const val FLAG_OFF = 0
    const val FLAG_ON = 1
    const val TIMES_TWO = 20
    const val LEVEL_READS_COUNT_PLUS_ONE_ID = 21
    const val INTEGER_READS_COUNT_PLUS_ONE_ID = 22
    const val INTEGER_READS_COUNT_TIMES_TWO_ID = 23
    const val INCREMENT_COUNT_ID = 24
    const val COUNT_PLUS_ONE_ID = 25
    const val INITIAL_COUNT = 3
    const val ADDEND = 1
    const val FACTOR = 2f

    /** `count + 1`, stored by the last frame; the others read this id. */
    val COUNT_PLUS_ONE = integerSum(COUNT_PLUS_ONE_ID, COUNT, ADDEND)

    /** `count + 1` computed when the tap runs: the action that writes `count`. */
    val INCREMENT_COUNT = integerSum(INCREMENT_COUNT_ID, COUNT, ADDEND)

    val LEVEL_READS_COUNT_PLUS_ONE =
      RcFloatExpression(
        LEVEL_READS_COUNT_PLUS_ONE_ID,
        listOf(floatReference(COUNT_PLUS_ONE_ID)),
        null,
      )

    /** The flag as a lookup index, stored by the last frame. */
    val FLAG_AS_INDEX = integerCopy(FLAG_AS_INDEX_ID, FLAG)

    /** `flag xor 1`, the write a toggle makes. */
    val TOGGLE_FLAG = integerXor(TOGGLE_FLAG_ID, FLAG, FLAG_ON)

    /** `"\(count + 1)"`: a text formatted from the stored `count + 1` expression. */
    val COUNT_PLUS_ONE_AS_TEXT =
      RcTextFromFloat(
        outId = COUNT_PLUS_ONE_TEXT,
        value = floatReference(COUNT_PLUS_ONE_ID),
        digitsBefore = WHOLE_NUMBER_DIGITS,
        digitsAfter = 0,
        flags = 0,
      )

    /** `flag.select("On", "Off")`, picked by the stored flag index. */
    val FLAG_SELECT = RcTextLookup(SELECTED_TEXT, OFF_ON_LIST, floatReference(FLAG_AS_INDEX_ID))

    val INTEGER_READS_COUNT_PLUS_ONE =
      integerCopy(INTEGER_READS_COUNT_PLUS_ONE_ID, COUNT_PLUS_ONE_ID)

    val INTEGER_READS_COUNT_TIMES_TWO = integerCopy(INTEGER_READS_COUNT_TIMES_TWO_ID, TIMES_TWO)

    /** `count * 2`, a float expression stored by the last frame. */
    val COUNT_TIMES_TWO =
      floatProduct(TIMES_TWO, floatReference(COUNT), RcFloatWord.literal(FACTOR))
  }
}
