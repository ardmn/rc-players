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
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * AndroidX bounds a host's overrides and their clears to the state-data ids
 * (`RemoteComposeState.overrideData` and `clearDataOverride`, RemoteComposeState.java:266 and :455
 * at androidx-main 66ea9cc4). Unlike AndroidX's `update*`, the player keeps a document's own write
 * past the bound; the clear tests pin only that a clear leaves it.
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

  @Test
  fun anUndeclaredNameIsNotAccepted() {
    assertFalse(RcStateData.acceptsHostValue(variable = null, value = HOST_FLOAT))
  }

  @Test
  fun aValueOfAnotherTypeIsNotAccepted() {
    assertFalse(
      RcStateData.acceptsHostValue(variable = LAST_FLOAT_IN_BOUND, value = HOST_TEXT),
    )
  }

  /** `overrideFloat` keeps an id below `Limits.MAX_STATE_DATA` (RemoteComposeState.java:315). */
  @Test
  fun aFloatAtTheLastIdInTheBoundIsAccepted() {
    assertTrue(RcStateData.acceptsHostValue(variable = LAST_FLOAT_IN_BOUND, value = HOST_FLOAT))
  }

  /** `overrideFloat` drops an id past the bound (RemoteComposeState.java:315). */
  @Test
  fun aFloatPastTheBoundIsNotAccepted() {
    assertFalse(
      RcStateData.acceptsHostValue(
        variable = LAST_FLOAT_IN_BOUND.copy(id = FIRST_ID_PAST_THE_BOUND),
        value = HOST_FLOAT,
      ),
    )
  }

  /** `overrideColor` keeps a colour at any id (RemoteComposeState.java:439). */
  @Test
  fun aColourPastTheBoundIsAccepted() {
    val colourPastTheBound =
      RcNamedVariable(
        id = FIRST_ID_PAST_THE_BOUND,
        type = RcNamedVariable.COLOR_TYPE,
        name = HOST_NAME,
      )

    assertTrue(
      RcStateData.acceptsHostValue(variable = colourPastTheBound, value = RcNamedValue.Color(0)),
    )
  }

  /** `DataListFloat.read` caps a float list at 2000 values (DataListFloat.java:115). */
  @Test
  fun anArrayPastTheListCapIsNotAccepted() {
    val seriesInBound = LAST_FLOAT_IN_BOUND.copy(type = RcNamedVariable.FLOAT_ARRAY_TYPE)
    val pastTheCap =
      RcNamedValue.FloatArrayValue(List(RcFloatList.MAX_VALUES + 1) { WRITTEN_FLOAT })

    assertFalse(RcStateData.acceptsHostValue(variable = seriesInBound, value = pastTheCap))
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

    /** A host float variable at the last id AndroidX keeps an override at. */
    val LAST_FLOAT_IN_BOUND =
      RcNamedVariable(
        id = RcStateData.MAX_STATE_DATA - 1,
        type = RcNamedVariable.FLOAT_TYPE,
        name = HOST_NAME,
      )
    val HOST_FLOAT = RcNamedValue.FloatValue(WRITTEN_FLOAT)
    val HOST_TEXT = RcNamedValue.Text(WRITTEN_TEXT)
  }
}
