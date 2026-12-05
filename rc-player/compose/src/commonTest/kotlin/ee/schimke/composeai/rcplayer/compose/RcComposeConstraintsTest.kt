package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import kotlin.test.Test
import kotlin.test.assertEquals

class RcComposeConstraintsTest {
  private val cappedDpAtTwoX = (RC_COMPOSE_CONSTRAINT_PX / DENSITY).dp

  @Test
  fun capsAnExactSizeAfterDensityConversion() {
    val density = Density(DENSITY)

    assertEquals(cappedDpAtTwoX, SIZE_PAST_CAP_DP.dp.capForComposeConstraints(density))
  }

  @Test
  fun keepsARepresentableExactSize() {
    val density = Density(DENSITY)

    assertEquals(SIZE_WITHIN_CAP_DP.dp, SIZE_WITHIN_CAP_DP.dp.capForComposeConstraints(density))
  }

  private companion object {
    const val DENSITY = 2f
    const val SIZE_PAST_CAP_DP = 50_000f
    const val SIZE_WITHIN_CAP_DP = 4_000f
  }
}
