package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatList
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * AndroidX bounds a host's overrides and their clears to the state-data ids
 * (`RemoteComposeState.overrideData` and `clearDataOverride`, RemoteComposeState.java:266 and :455
 * at androidx-main 66ea9cc4). Swift twin: `NativeSwiftStateDataBoundTests`.
 */
class RcStateDataBoundTest {
  /** `clearDataOverride` returns before it touches an id past the bound. */
  @Test
  fun clearingATextPastTheBoundLeavesTheDocumentsOwnWrite() {
    val state =
      RcPlayerState(
        document(
          RcTextData(id = FIRST_ID_PAST_THE_BOUND, text = RECORDED_TEXT),
          RcNamedVariable(
            id = FIRST_ID_PAST_THE_BOUND,
            type = RcNamedVariable.STRING_TYPE,
            name = HOST_NAME,
          ),
        ),
      )
    state.setText(id = FIRST_ID_PAST_THE_BOUND, value = WRITTEN_TEXT)

    state.clearNamedValue(HOST_NAME)
    state.beginFrame()

    assertEquals(WRITTEN_TEXT, state.text(FIRST_ID_PAST_THE_BOUND))
  }

  /** `clearFloatOverride` returns before it touches an id past the bound. */
  @Test
  fun clearingAFloatPastTheBoundLeavesTheDocumentsOwnWrite() {
    val state =
      RcPlayerState(
        document(
          RcFloatConstant(
            id = FIRST_ID_PAST_THE_BOUND,
            value = RcFloatWord.literal(RECORDED_FLOAT),
          ),
          RcNamedVariable(
            id = FIRST_ID_PAST_THE_BOUND,
            type = RcNamedVariable.FLOAT_TYPE,
            name = HOST_NAME,
          ),
        ),
      )
    state.setFloat(id = FIRST_ID_PAST_THE_BOUND, value = WRITTEN_FLOAT)

    state.clearNamedValue(HOST_NAME)

    assertEquals(WRITTEN_FLOAT, state.float(FIRST_ID_PAST_THE_BOUND))
  }

  /**
   * The rule a host answers with before it writes: what `setNamedValue` applies, which ignores a
   * float array no float list holds. AndroidX drops a float past the bound (`overrideFloat`,
   * RemoteComposeState.java:314) and keeps a colour at any id (`overrideColor`, :439).
   */
  @Test
  fun aHostValueIsAcceptedOnlyWhereSetNamedValueAppliesIt() {
    val lastFloatInBound =
      RcNamedVariable(
        id = RcStateData.MAX_STATE_DATA - 1,
        type = RcNamedVariable.FLOAT_TYPE,
        name = HOST_NAME,
      )
    val floatPastTheBound = lastFloatInBound.copy(id = FIRST_ID_PAST_THE_BOUND)
    val colorPastTheBound = floatPastTheBound.copy(type = RcNamedVariable.COLOR_TYPE)
    val seriesInBound = lastFloatInBound.copy(type = RcNamedVariable.FLOAT_ARRAY_TYPE)
    val float = RcNamedValue.FloatValue(WRITTEN_FLOAT)

    val accepted =
      listOf(
        RcStateData.acceptsHostValue(variable = null, value = float),
        RcStateData.acceptsHostValue(
          variable = lastFloatInBound,
          value = RcNamedValue.Text(WRITTEN_TEXT),
        ),
        RcStateData.acceptsHostValue(variable = lastFloatInBound, value = float),
        RcStateData.acceptsHostValue(variable = floatPastTheBound, value = float),
        RcStateData.acceptsHostValue(
          variable = colorPastTheBound,
          value = RcNamedValue.Color(argb = 0),
        ),
        RcStateData.acceptsHostValue(
          variable = seriesInBound,
          value = RcNamedValue.FloatArrayValue(List(RcFloatList.MAX_VALUES + 1) { WRITTEN_FLOAT }),
        ),
      )

    assertEquals(listOf(false, false, true, false, true, false), accepted)
  }

  private fun document(vararg operations: RcOperation) =
    RcDocument(
      header = RcHeader(version = RcVersion(major = 0, minor = 1, patch = 0)),
      operations = operations.toList(),
    )

  private companion object {
    /** The first id past AndroidX's `Limits.MAX_STATE_DATA`, where a host override is dropped. */
    const val FIRST_ID_PAST_THE_BOUND = RcStateData.MAX_STATE_DATA
    val HOST_NAME = RcHostNames.userName("label")
    const val RECORDED_TEXT = "recorded"
    /** What a document action wrote, standing in for any write that is not a host override. */
    const val WRITTEN_TEXT = "written"
    const val RECORDED_FLOAT = 1f
    const val WRITTEN_FLOAT = 7f
  }
}
