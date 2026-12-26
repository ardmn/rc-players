package ee.schimke.composeai.rcplayer.compose

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals

val RcComposeWindowTest by testSuite {
  test("invalid document reports error without opening window") {
    val errors = mutableListOf<String>()

    RcComposeWindow(byteArrayOf(), onError = errors::add)

    assertEquals(1, errors.size)
  }
}
