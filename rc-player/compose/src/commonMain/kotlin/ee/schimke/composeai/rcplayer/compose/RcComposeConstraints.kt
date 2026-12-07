package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.unit.Constraints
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

/**
 * Returns the largest finite constraint size Compose's `Constraints` bit-packing accepts alongside
 * [otherMin]..[otherMax] on the opposite axis.
 */
internal fun maxFiniteAxisConstraint(otherMin: Int, otherMax: Int): Int {
  val otherLimit = if (otherMax == Constraints.Infinity) otherMin else otherMax
  return when {
    otherLimit <= 8_190 -> 262_142
    otherLimit <= 32_766 -> 65_534
    otherLimit <= 65_534 -> 32_766
    else -> 8_190
  }
}

/**
 * Replaces an infinite [vertical] or horizontal upper bound with [maxFiniteAxisConstraint] so
 * Compose scroll modifiers can still measure unbounded nested same-axis content without crashing.
 */
internal fun Constraints.boundUnboundedAxis(vertical: Boolean): Constraints =
  if (vertical && !hasBoundedHeight) {
    copy(maxHeight = maxFiniteAxisConstraint(minWidth, maxWidth))
  } else if (!vertical && !hasBoundedWidth) {
    copy(maxWidth = maxFiniteAxisConstraint(minHeight, maxHeight))
  } else {
    this
  }
