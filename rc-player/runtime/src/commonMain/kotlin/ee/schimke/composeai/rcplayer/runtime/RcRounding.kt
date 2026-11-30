package ee.schimke.composeai.rcplayer.runtime

import kotlin.math.floor

/**
 * Rounds to the nearest `Int`, a tie up, NaN to 0, past `Int` saturated: AndroidX's
 * `Math.round(float)`. Unlike `roundToInt`, it never throws, and its sum is exact (in double).
 */
public fun Float.roundHalfUpToInt(): Int = floor(toDouble() + 0.5).toInt()
