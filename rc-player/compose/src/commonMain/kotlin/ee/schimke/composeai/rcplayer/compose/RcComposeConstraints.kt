package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** Conservative size cap that fits beside every valid second Compose Constraints axis. */
internal const val RC_COMPOSE_CONSTRAINT_PX = 8_190f

internal fun Float.capForComposeConstraints(density: Density): Float =
  coerceAtMost(RC_COMPOSE_CONSTRAINT_PX / density.density)

internal fun Dp.capForComposeConstraints(density: Density): Dp =
  if (value * density.density > RC_COMPOSE_CONSTRAINT_PX - 0.5f)
    (RC_COMPOSE_CONSTRAINT_PX / density.density).dp
  else this
