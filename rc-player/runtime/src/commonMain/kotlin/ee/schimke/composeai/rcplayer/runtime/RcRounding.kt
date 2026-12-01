package ee.schimke.composeai.rcplayer.runtime

import kotlin.math.floor

/**
 * Rounds to the nearest `Int`, a tie up, NaN to 0, past `Int` saturated: AndroidX's
 * `Math.round(float)`. Unlike `roundToInt`, it never throws, and its sum is exact (in double).
 *
 * AndroidX counterpart: Java's `Math.round(float)`, as the expression `ROUND` calls it (remote-core
 * androidx/compose/remote/core/operations/utilities/AnimatedFloatExpression.java:928).
 */
public fun Float.roundHalfUpToInt(): Int = floor(toDouble() + 0.5).toInt()
