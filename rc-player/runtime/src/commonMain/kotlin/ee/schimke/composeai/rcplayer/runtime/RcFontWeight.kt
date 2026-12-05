package ee.schimke.composeai.rcplayer.runtime

/**
 * A text's font weight from its resolved wire value: truncated and clamped as AndroidX takes it
 * (RcPlayerTextLayout.kt:354, CoreText.java:517 at androidx-main 4cd983e9), NaN as normal.
 */
public fun rcFontWeight(resolved: Float): Int =
  if (resolved.isNaN()) RC_NORMAL_TEXT_WEIGHT
  else resolved.toInt().coerceIn(RC_MIN_FONT_WEIGHT, RC_MAX_FONT_WEIGHT)

/** The weight a text whose weight does not resolve to a number takes: CSS and Android's normal. */
public const val RC_NORMAL_TEXT_WEIGHT: Int = 400

/** The lightest weight Compose's `FontWeight` accepts; it throws below it. */
public const val RC_MIN_FONT_WEIGHT: Int = 1

/** The heaviest weight Compose's `FontWeight` accepts; it throws past it. */
public const val RC_MAX_FONT_WEIGHT: Int = 1000
