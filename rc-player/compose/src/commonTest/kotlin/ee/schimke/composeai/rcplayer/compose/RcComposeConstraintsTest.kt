package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlin.test.assertTrue

val RcComposeConstraintsTest by testSuite {
  test("caps an exact size after density conversion") {
    val density = Density(DENSITY)

    assertEquals(cappedDpAtTwoX, SIZE_PAST_CAP_DP.dp.capForComposeConstraints(density))
  }

  test("keeps a representable exact size") {
    val density = Density(DENSITY)

    assertEquals(SIZE_WITHIN_CAP_DP.dp, SIZE_WITHIN_CAP_DP.dp.capForComposeConstraints(density))
  }

  test("bounds unbounded vertical and horizontal scroll axes across every bit budget") {
    val cases =
      listOf(
        Constraints(maxWidth = 400, maxHeight = Constraints.Infinity) to 262_142,
        Constraints(maxWidth = 20_000, maxHeight = Constraints.Infinity) to 65_534,
        Constraints(maxWidth = 50_000, maxHeight = Constraints.Infinity) to 32_766,
        Constraints(maxWidth = 100_000, maxHeight = Constraints.Infinity) to 8_190,
        Constraints(maxWidth = Constraints.Infinity, maxHeight = Constraints.Infinity) to 262_142,
      )
    cases.forEach { (constraints, expectedMaxHeight) ->
      val bounded = constraints.boundUnboundedAxis(vertical = true)
      assertTrue(bounded.hasBoundedHeight)
      assertEquals(expectedMaxHeight, bounded.maxHeight)
      assertEquals(constraints.maxWidth, bounded.maxWidth)
    }

    val horizontal =
      Constraints(maxWidth = Constraints.Infinity, maxHeight = 20_000)
        .boundUnboundedAxis(vertical = false)
    assertTrue(horizontal.hasBoundedWidth)
    assertEquals(65_534, horizontal.maxWidth)
    assertEquals(20_000, horizontal.maxHeight)

    val alreadyBounded = Constraints(maxWidth = 400, maxHeight = 600)
    assertEquals(alreadyBounded, alreadyBounded.boundUnboundedAxis(vertical = true))
    assertEquals(alreadyBounded, alreadyBounded.boundUnboundedAxis(vertical = false))
  }
}

private const val DENSITY = 2f

private const val SIZE_PAST_CAP_DP = 50_000f

private const val SIZE_WITHIN_CAP_DP = 4_000f

private val cappedDpAtTwoX = (RC_COMPOSE_CONSTRAINT_PX / DENSITY).dp
