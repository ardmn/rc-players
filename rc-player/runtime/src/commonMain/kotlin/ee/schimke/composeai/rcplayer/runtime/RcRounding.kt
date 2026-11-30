package ee.schimke.composeai.rcplayer.runtime

import kotlin.math.floor

/**
 * Rounds to the nearest `Int`, a tie up, NaN to 0, past `Int` saturated: AndroidX's
 * `Math.round(float)`. Unlike `roundToInt`, it never throws, and its sum is exact (in double).
 *
 * AndroidX counterpart: Java's `Math.round(float)`, as remote-core
 * androidx/compose/remote/core/RemoteContext.java:747 calls it.
 */
public fun Float.roundHalfUpToInt(): Int = floor(toDouble() + 0.5).toInt()
