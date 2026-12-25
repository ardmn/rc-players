package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.geometry.Offset
import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals

val RcPathTextTest by testSuite {
  test("places glyph center on path and uses tangent angle") {
    val placement =
      computePathTextPlacement(
        position = Offset(40f, 60f),
        tangent = Offset(0f, 1f),
        advance = 12f,
        verticalOffset = -3f,
        firstBaseline = 8f,
      )

    assertEquals(Offset(34f, 49f), placement.topLeft)
    assertEquals(90f, placement.angleDegrees, 0.0001f)
  }
}
