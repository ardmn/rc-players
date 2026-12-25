package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.geometry.Rect
import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlin.test.assertNull

val RcTextMeasurementTest by testSuite {
  test("selects every AndroidX text attribute mode") {
    val expected = listOf(30f, 12f, -2f, 28f, -4f, 8f, 7f)

    expected.forEachIndexed { type, value ->
      assertEquals(value, selectTextMeasurement(type, -2f, -4f, 28f, 8f, 7))
    }
  }

  test("text measure does not implement text length") {
    assertNull(selectTextMeasurement(6, 0f, 0f, 0f, 0f, 7, supportsLength = false))
  }

  test("unknown measurement mode leaves destination untouched") {
    assertNull(selectTextMeasurement(7, 0f, 0f, 0f, 0f, 0, supportsLength = true))
  }

  test("without flags measures ink rounded out as paint get text bounds") {
    assertEquals(listOf(1f, -11f, 21f, 1f), bounds(0))
  }

  test("font height takes rounded ascent and descent") {
    assertEquals(listOf(1f, -15f, 21f, 4f), bounds(TEXT_MEASURE_FONT_HEIGHT))
  }

  test("spaces measure the advance from zero") {
    assertEquals(listOf(0f, -11f, 22.5f, 1f), bounds(TEXT_MEASURE_SPACES))
  }

  test("monospace width ends at the advance less the ink left") {
    assertEquals(listOf(1f, -11f, 21.5f, 1f), bounds(TEXT_MEASURE_MONOSPACE_WIDTH))
  }

  test("spaces win over monospace width") {
    assertEquals(
      listOf(0f, -15f, 22.5f, 4f),
      bounds(TEXT_MEASURE_SPACES or TEXT_MEASURE_MONOSPACE_WIDTH or TEXT_MEASURE_FONT_HEIGHT),
    )
  }

  test("ink is moved to the baseline") {
    assertEquals(Rect(1f, -30f, 20f, 2f), baselineRelativeInk(Rect(1f, 10f, 20f, 42f), 40f))
  }

  test("no ink stays an empty rectangle at the origin") {
    assertEquals(Rect.Zero, baselineRelativeInk(Rect.Zero, 37.4f))
  }
}

// A run whose ink sits inside its advance (side bearings) and inside the font's line extents.
private fun bounds(flags: Int) =
  androidXTextBounds(
    flags,
    inkLeft = 1.4f,
    inkTop = -10.2f,
    inkRight = 20.3f,
    inkBottom = 0.4f,
    advance = 22.5f,
    ascent = -14.6f,
    descent = 3.7f,
  )
