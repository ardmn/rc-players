package ee.schimke.composeai.rcplayer.compat

import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * The Swift writer's shapes, played by AndroidX. `RemoteShapesFixtureTests.swift` keeps the fixture
 * equal to what the writer produces.
 */
class RccreationShapesTest {

  /**
   * A rectangle, a rounded rectangle and a circle framed 30x20, then a 40x16 capsule. The values
   * are SwiftUI's geometry: the largest centred circle, and half circles on a capsule's short
   * sides.
   */
  @Test
  fun eachShapeDrawsItsOutline() {
    val drawn = paint(resource = "/rccreation-shapes.rc").frame()

    assertEquals(
      expected =
        listOf(
          Drawn.Rect(left = 0f, top = 0f, right = WIDTH, bottom = HEIGHT),
          Drawn.RoundRect(
            left = 0f,
            top = 0f,
            right = WIDTH,
            bottom = HEIGHT,
            radiusX = CORNER_RADIUS,
            radiusY = CORNER_RADIUS,
          ),
          Drawn.Circle(centerX = WIDTH / 2, centerY = HEIGHT / 2, radius = HEIGHT / 2),
          Drawn.RoundRect(
            left = 0f,
            top = 0f,
            right = CAPSULE_WIDTH,
            bottom = CAPSULE_HEIGHT,
            radiusX = CAPSULE_HEIGHT / 2,
            radiusY = CAPSULE_HEIGHT / 2,
          ),
        ),
      actual = drawn,
    )
  }

  private companion object {
    const val WIDTH = 30f
    const val HEIGHT = 20f
    const val CORNER_RADIUS = 6f
    const val CAPSULE_WIDTH = 40f
    const val CAPSULE_HEIGHT = 16f
  }
}
