package ee.schimke.composeai.rcplayer.compat

import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * The Swift writer's rounded backgrounds, played by AndroidX.
 * `RemoteRoundedBackgroundSizeFixtureTests.swift` keeps the fixture equal to what the writer
 * produces.
 */
class RccreationRoundedBackgroundTest {

  /** A row of a 24x40 frame, the same with 3 of padding, and 3 of padding inside the frame. */
  @Test
  fun aRoundedBackgroundCoversTheViewItIsAppliedTo() {
    val drawn = paint(resource = "/rccreation-rounded-background.rc")

    assertEquals(
      expected =
        listOf(
          background(width = FRAME_WIDTH, height = FRAME_HEIGHT),
          background(width = PADDED_WIDTH, height = PADDED_HEIGHT),
          background(width = FRAME_WIDTH, height = FRAME_HEIGHT),
        ),
      actual = drawn.filterIsInstance<Drawn.RoundRect>(),
    )
  }

  private fun background(width: Float, height: Float): Drawn.RoundRect =
    Drawn.RoundRect(
      left = 0f,
      top = 0f,
      right = width,
      bottom = height,
      radiusX = CORNER_RADIUS,
      radiusY = CORNER_RADIUS,
    )

  private companion object {
    const val FRAME_WIDTH = 24f
    const val FRAME_HEIGHT = 40f
    const val PADDING = 3f
    const val PADDED_WIDTH = FRAME_WIDTH + 2 * PADDING
    const val PADDED_HEIGHT = FRAME_HEIGHT + 2 * PADDING
    const val CORNER_RADIUS = 5f
  }
}
