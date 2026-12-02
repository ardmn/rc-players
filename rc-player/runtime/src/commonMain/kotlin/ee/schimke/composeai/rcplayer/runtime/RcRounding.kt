package ee.schimke.composeai.rcplayer.runtime

import kotlin.math.floor

/**
 * Java's `Math.round(float)`, which AndroidX rounds with (AnimatedFloatExpression.java:947 at
 * androidx 4cd983e9): a tie up, NaN to 0, saturated past `Int`. Unlike `roundToInt` it never
 * throws.
 */
public fun Float.roundHalfUpToInt(): Int = floor(toDouble() + 0.5).toInt()
