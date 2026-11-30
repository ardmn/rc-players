package ee.schimke.composeai.rcplayer.runtime

/**
 * A text's font weight from its resolved wire value, truncated toward zero and held to
 * [RC_MIN_FONT_WEIGHT]..[RC_MAX_FONT_WEIGHT], as AndroidX's players take it
 * (RcPlayerTextLayout.kt:354 `toInt()`, CoreText.java:517 `(int)`, androidx-main 66ea9cc4); NaN
 * keeps the normal weight (androidx-main `300a543b2`). The live player and the text it bakes into
 * images both read it.
 */
public fun rcFontWeight(resolved: Float): Int =
  if (resolved.isNaN()) RC_NORMAL_TEXT_WEIGHT
  else resolved.toInt().coerceIn(RC_MIN_FONT_WEIGHT, RC_MAX_FONT_WEIGHT)

/** The weight a text whose weight does not resolve to a number takes: CSS and Android's normal. */
public const val RC_NORMAL_TEXT_WEIGHT: Int = 400

/** Compose `FontWeight`'s valid range, which throws outside it. */
public const val RC_MIN_FONT_WEIGHT: Int = 1
public const val RC_MAX_FONT_WEIGHT: Int = 1000
