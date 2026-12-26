package ee.schimke.composeai.rccreation.bridge

import androidx.compose.ui.graphics.vector.PathParser
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.state.RemoteBoolean
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.vector.parseRemotePathNodes
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

/** The creation module's own path parser reads what Compose UI's does. */
val RemotePathParserTest by testSuite {
  val paths =
    listOf(
      "",
      "  M10,20 L30 40z",
      "m1 2 3 4 5 6 M1 2 3 4 5 6",
      "M0 0h5H-6v.5V-.25",
      "M0,0c1,2,3,4,5,6 7 8 9 10 11 12C1-2-3-4.5.5.5",
      "M0 0s1 2 3 4S5 6 7 8q1 2 3 4Q5 6 7 8t1 2T3 4",
      "M0 0a1 2 30 0 1 5 6A1 2 30 1 0 5 6",
      "M0 0a1 1 0 011 1a1 1 0 00.5.5",
      "M0 0a1 1 0 011 1 1 1 0 011 1",
      "M1e2 2.5E-1L-1e-3+4 7",
      "M 1 , 2 ,, L 3,4,",
      "M1 2 3 L4",
      "12 M3 4 % L5 6",
      "Mx L1 2".replace("x", "1."),
      "M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm-2 15l-5-5 1.41-1.41z",
    )
  for (path in paths) {
    test("reads \"$path\" as Compose UI does") {
      assertEquals(
        PathParser().parsePathString(path).toNodes().map(Any::description),
        parseRemotePathNodes(path).map(Any::description),
      )
    }
  }

  test("an unknown command is an error, as in Compose UI") {
    assertFailsWith<IllegalArgumentException> { PathParser().parsePathString("M0 0 b1") }
    assertFailsWith<IllegalArgumentException> { parseRemotePathNodes("M0 0 b1") }
  }
}

/** A node's command and its arguments, whichever library's it is. */
private fun Any.description(): String =
  this::class.simpleName +
    this::class
      .java
      .declaredFields
      .filterNot { it.isSynthetic || java.lang.reflect.Modifier.isStatic(it.modifiers) }
      .map { field ->
        field.isAccessible = true
        when (val value = field.get(this)) {
          is RemoteFloat -> value.constantValueOrNull
          is RemoteBoolean -> value.constantValueOrNull
          else -> value
        }
      }
