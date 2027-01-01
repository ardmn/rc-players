@file:Suppress("RestrictedApi")

package ee.schimke.composeai.rccreation.coexistence

import androidx.compose.remote.core.RcPlatformServices
import androidx.compose.remote.core.operations.Utils as AndroidxUtils
import androidx.compose.remote.creation.RemoteComposeWriter
import de.infix.testBalloon.framework.core.TestSuiteScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.common.RemoteDocumentWriter
import ee.schimke.composeai.rccreation.common.Utils
import kotlin.test.assertEquals

/**
 * rc-players' writer against AndroidX's `RemoteComposeWriter` for arrays, and for paths a loop
 * builds: what follows each one's header is the same, byte for byte, ids included.
 */
val PathWriterParityTest by testSuite {
  parity(
    "lists and arrays",
    {
      addList(intArrayOf(50, 51))
      val points = addDynamicFloatArray(8f)
      setArrayValue(AndroidxUtils.idFromNan(points), 1f, 2f)
      addFloatArray(floatArrayOf(1f, 2f, 3f))
      addText("after")
    },
    {
      addList(intArrayOf(50, 51))
      val points = addDynamicFloatArray(8f)
      setArrayValue(Utils.idFromNan(points), 1f, 2f)
      addFloatArray(floatArrayOf(1f, 2f, 3f))
      addText("after")
    },
  )
  parity(
    "a path built in a loop",
    {
      val path = pathCreate(1f, 2f)
      val index = startLoop(4f)
      pathAppendMoveTo(path, index, 1f)
      pathAppendLineTo(path, index, 2f)
      pathAppendQuadTo(path, index, 3f, 4f, 5f)
      pathAppendClose(path)
      endLoop()
      drawPath(path)
      startLoopVar(1f, 2f, 9f)
      endLoop()
    },
    {
      val path = pathCreate(1f, 2f)
      val index = startLoop(4f)
      pathAppendMoveTo(path, index, 1f)
      pathAppendLineTo(path, index, 2f)
      pathAppendQuadTo(path, index, 3f, 4f, 5f)
      pathAppendClose(path)
      endLoop()
      drawPath(path)
      startLoopVar(1f, 2f, 9f)
      endLoop()
    },
  )
  parity(
    "paint",
    {
      rcPaint
        .setAntiAlias(true)
        .setColorId(60)
        .setBlendMode(5)
        .setLinearGradient(0f, 1f, 2f, 3f, intArrayOf(-1, -2), floatArrayOf(0f, 1f), 0)
        .commit()
    },
    {
      rcPaint
        .setAntiAlias(true)
        .setColorId(60)
        .setBlendMode(5)
        .setLinearGradient(0f, 1f, 2f, 3f, intArrayOf(-1, -2), floatArrayOf(0f, 1f), 0)
        .commit()
    },
  )
}

private fun TestSuiteScope.parity(
  name: String,
  androidx: RemoteComposeWriter.() -> Unit,
  rcPlayers: RemoteDocumentWriter.() -> Unit,
) =
  test("$name is written as androidx writes it") {
    fun androidx() = RemoteComposeWriter(100, 100, null, RcPlatformServices.None)
    fun rcPlayers() = RemoteDocumentWriter(100, 100)
    val expected = androidx().apply(androidx).encodeToByteArray()
    val actual = rcPlayers().apply(rcPlayers).encodeToByteArray()
    assertEquals(
      expected.drop(androidx().encodeToByteArray().size),
      actual.drop(rcPlayers().encodeToByteArray().size),
    )
  }
