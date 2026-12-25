@file:Suppress("RestrictedApiAndroidX")

package ee.schimke.composeai.rcplayer.compat

import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * The Swift writer's padded canvas, played by AndroidX. `RemoteCanvasSizeFixtureTests.swift` keeps
 * the fixture equal to what the writer produces.
 */
class RccreationPaddedCanvasTest {

  /** A 24x40 frame with 3 of padding leaves an 18x34 content box. */
  @Test
  fun aPaddedCanvasDrawsWithItsContentSize() {
    val drawn = paint(resource = "/rccreation-padded-canvas.rc")

    assertEquals(
      expected =
        listOf(
          Drawn.Rect(left = 0f, top = 0f, right = 18f, bottom = 34f),
          Drawn.Circle(centerX = 9f, centerY = 17f, radius = 4f),
        ),
      actual = drawn,
    )
  }
}
