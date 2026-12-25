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
    val drawn = paint(resource = "/rccreation-rounded-background.rc").frame()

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

  /** A 2-wide border is stroked inset by half its width (BorderModifierOperation.java:372-385). */
  @Test
  fun aBorderIsPaintedOverTheRoundedBackground() =
    assertBorderedBackground(resource = "/rccreation-rounded-background-border.rc")

  /** The button's role, grouping and tap stand between its style's background and the border. */
  @Test
  fun aBorderOnAButtonIsPaintedOverItsRoundedBackground() =
    assertBorderedBackground(resource = "/rccreation-rounded-background-button.rc")

  private fun assertBorderedBackground(resource: String) {
    val drawn = paint(resource = resource).frame()

    assertEquals(
      expected =
        listOf(
          background(width = FRAME_WIDTH, height = FRAME_HEIGHT),
          Drawn.RoundRect(
            left = BORDER_INSET,
            top = BORDER_INSET,
            right = FRAME_WIDTH - BORDER_INSET,
            bottom = FRAME_HEIGHT - BORDER_INSET,
            radiusX = CORNER_RADIUS - BORDER_INSET,
            radiusY = CORNER_RADIUS - BORDER_INSET,
          ),
        ),
      actual = drawn.filterIsInstance<Drawn.RoundRect>(),
    )
  }

  @Test
  fun aRoundedBackgroundFollowsAWidthTheHostWrites() {
    val session = paint(resource = "/rccreation-rounded-background-host-width.rc")
    assertEquals(
      expected = listOf(background(width = FRAME_WIDTH, height = FRAME_HEIGHT)),
      actual = session.frame().filterIsInstance<Drawn.RoundRect>(),
    )

    session.write(name = "side", value = WRITTEN_WIDTH)

    assertEquals(
      expected = listOf(background(width = WRITTEN_WIDTH, height = FRAME_HEIGHT)),
      actual = session.settledFrame().filterIsInstance<Drawn.RoundRect>(),
    )
  }

  @Test
  fun aRoundedBackgroundFollowsTheWindowsNewSize() {
    val session = paint(resource = "/rccreation-rounded-background-fill.rc")
    assertEquals(
      expected = listOf(background(width = WINDOW_SIDE, height = WINDOW_SIDE)),
      actual = session.frame().filterIsInstance<Drawn.RoundRect>(),
    )

    session.resize(width = RESIZED_WIDTH, height = RESIZED_HEIGHT)

    assertEquals(
      expected = listOf(background(width = RESIZED_WIDTH, height = RESIZED_HEIGHT)),
      actual = session.frame().filterIsInstance<Drawn.RoundRect>(),
    )
  }

  /** The frame after a host write still draws the old width in AndroidX, the next one the new. */
  private fun PaintSession.settledFrame(): List<Drawn> {
    frame()
    return frame()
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
    const val BORDER_INSET = 1f
    const val WRITTEN_WIDTH = 32f
    const val WINDOW_SIDE = 100f
    const val RESIZED_WIDTH = 160f
    const val RESIZED_HEIGHT = 80f
  }
}
