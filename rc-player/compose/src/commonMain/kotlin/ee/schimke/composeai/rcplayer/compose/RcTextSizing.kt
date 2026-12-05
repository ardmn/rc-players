package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.runtime.rcFontWeight

/**
 * A text size in pixels as Android's `Paint.setTextSize` keeps it: the [previous] size for a NaN or
 * negative one (hwui Paint.cpp:1001). +Infinity also keeps [previous] until AndroidX's own handling
 * of it is shown.
 */
internal fun rcTextSizePixels(size: Float, previous: Float = RC_DEFAULT_TEXT_SIZE_PX): Float =
  if (size >= 0f && size.isFinite()) size else previous

/** The text size a fresh Android `Paint` holds: Skia's `SkFont` default. */
internal const val RC_DEFAULT_TEXT_SIZE_PX: Float = 12f

/**
 * [rcFontWeight] as the native snapshot carries it. Swift twin: `NativeSwiftTextSnapshot.weight`.
 */
internal fun rcTextWeight(resolved: Float): Float = rcFontWeight(resolved).toFloat()
