package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import kotlin.test.Test
import kotlin.test.assertEquals

class RcComposeConstraintsTest {
  @Test
  fun capsAnExactSizeAfterDensityConversion() {
    val density = Density(2f)

    assertEquals(4_095.dp, 5_000.dp.capForComposeConstraints(density))
  }

  @Test
  fun keepsARepresentableExactSize() {
    val density = Density(2f)

    assertEquals(4_000.dp, 4_000.dp.capForComposeConstraints(density))
  }
}
