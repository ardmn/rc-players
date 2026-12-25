package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.mutableStateMapOf
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcMapRcDocVariables
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.test.assertEquals

val RcEmbeddedVariableSyncTest by testSuite {
  /**
   * AndroidX writes only a value `!=` the held one (RemoteComposeState.java:300): -0 is no write.
   */
  test("a childs negative zero over the hosts zero invalidates nothing") {
    val host =
      state(
        RcFloatConstant(id = HOST_FLOAT_ID, value = RcFloatWord.literal(0f)),
        RcTextData(id = CHILD_NAME_ID, text = CHILD_NAME),
      )
    val child =
      state(
        RcFloatConstant(id = CHILD_FLOAT_ID, value = RcFloatWord.literal(1f)),
        RcNamedVariable(id = CHILD_FLOAT_ID, type = RcNamedVariable.FLOAT_TYPE, name = CHILD_NAME),
      )
    child.setFloat(CHILD_FLOAT_ID, -0f)
    val sync =
      RcEmbeddedVariableSync(
        listOf(
          RcMapRcDocVariables(
            docId = CHILD_DOCUMENT_ID,
            mode = RcMapRcDocVariables.MAP_REVERSE,
            localId = HOST_FLOAT_ID,
            remoteTarget = CHILD_NAME_ID,
          ),
        ),
      )
    var invalidations = 0

    repeat(times = 2) {
      sync.syncReverse(
        hostState = host,
        childState = child,
        childNamedValues = mutableStateMapOf<String, RcNamedValue>(),
        invalidateHost = { invalidations++ },
      )
    }

    assertEquals(expected = 0, actual = invalidations)
  }
}

/** Distinct ids above the system variables. */
private const val HOST_FLOAT_ID = 42

private const val CHILD_NAME_ID = 43

private const val CHILD_FLOAT_ID = 44

private const val CHILD_DOCUMENT_ID = 45

private const val CHILD_NAME = "level"

private fun state(vararg operations: RcOperation) =
  RcPlayerState(RcDocument(RcHeader(RcVersion(0, 1, 0)), operations.toList()))
