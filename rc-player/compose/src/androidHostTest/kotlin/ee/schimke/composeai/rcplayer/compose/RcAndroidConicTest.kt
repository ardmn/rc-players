package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.asAndroidPath
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.RobolectricTestSuiteContent
import de.infix.testBalloon.integration.robolectric.robolectric
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import kotlin.math.abs
import kotlin.math.sqrt
import kotlin.test.assertTrue

/**
 * A conic on Android: Skia's exact primitive from API 34, where `android.graphics.Path` exposes it,
 * and the quad approximation before.
 *
 * A weight-√½ conic from (0, 20) through (0, 0) to (20, 0) is the exact quarter circle of radius 20
 * about (20, 20), so how far its points stray from that circle is how far the path is from exact.
 * `PathMeasure.length` is no use here: it measures to its own coarse tolerance either way.
 */
val RcAndroidConicTest by testSuite {
  robolectricTestSuite<RcAndroidConicTestContent>(
    "API 34",
    testConfig = TestConfig.robolectric { sdk = 34 },
  )
  robolectricTestSuite<RcAndroidConicTestContent2>(
    "API 33",
    testConfig = TestConfig.robolectric { sdk = 33 },
  )
}

internal class RcAndroidConicTestContent :
  RobolectricTestSuiteContent({
    test("api34 draws the exact conic") {
      val error = radialError(quarterCircle())
      assertTrue(error < 1e-4f, "the conic is exact, strayed $error px")
    }
  })

internal class RcAndroidConicTestContent2 :
  RobolectricTestSuiteContent({
    test("older releases stay within the quad tolerance") {
      val error = radialError(quarterCircle())
      assertTrue(error < 0.25f, "the quads stay within the chop tolerance, strayed $error px")
    }
  })

private fun quarterCircle(): android.graphics.Path =
  Path()
    .apply {
      moveTo(0f, 20f)
      rcConicTo(0f, 20f, 0f, 0f, 20f, 0f, sqrt(0.5f))
    }
    .asAndroidPath()

/** The furthest any point of [path] strays from the circle of radius 20 about (20, 20). */
private fun radialError(path: android.graphics.Path): Float {
  val points = path.approximate(0.0001f)
  var worst = 0f
  for (i in points.indices step 3) {
    val dx = points[i + 1] - 20f
    val dy = points[i + 2] - 20f
    worst = maxOf(worst, abs(sqrt(dx * dx + dy * dy) - 20f))
  }
  return worst
}
