package ee.schimke.composeai.rcplayer.runtime

import kotlin.math.floor

/**
 * Rounds to the nearest `Int`, a tie up toward positive infinity, NaN to 0, and a value past `Int`
 * saturated: the rule of `Math.round(float)`, which AndroidX rounds with.
 *
 * The sum is exact in double: Kotlin/Native's `roundToInt` adds 0.5f in float (stdlib
 * math.kt:1337), which rounds 0.49999997f to 1, and throws on NaN.
 */
public fun Float.roundHalfUpToInt(): Int = floor(toDouble() + 0.5).toInt()
