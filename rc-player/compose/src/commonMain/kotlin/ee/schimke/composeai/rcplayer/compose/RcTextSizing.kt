// AndroidX counterpart: `setTextSize` of `AndroidPaintContext`'s `PaintChanges` (remote-player-core
// androidx/compose/remote/player/core/platform/AndroidPaintContext.java:1036) passes the size to
// Android's `Paint`; the size rules here are `Paint`'s, and the autosize defaults `CoreText`'s.
package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.runtime.rcFontWeight

/**
 * A text size in pixels as Android's `Paint.setTextSize` keeps it: the [previous] size for a NaN or
 * negative one (hwui Paint.cpp:1001), and at most [RC_MAX_TEXT_SIZE_PX], where Skia stays finite.
 */
internal fun rcTextSizePixels(size: Float, previous: Float = RC_DEFAULT_TEXT_SIZE_PX): Float =
  if (size >= 0f) size.coerceAtMost(RC_MAX_TEXT_SIZE_PX) else previous

/**
 * A `CoreText`'s autosize range in pixels: AndroidX's defaults for an unset bound
 * (CoreText.java:720-721), capped, since AndroidX's search never ends on an infinite one (:725).
 */
internal fun rcAutoSizeRange(minimum: Float, maximum: Float): ClosedFloatingPointRange<Float> {
  val max =
    (if (maximum > 0f) maximum else RC_AUTOSIZE_DEFAULT_MAX_PX).coerceAtMost(RC_MAX_TEXT_SIZE_PX)
  val min = (if (minimum > 0f) minimum else RC_AUTOSIZE_DEFAULT_MIN_PX).coerceAtMost(max)
  return min..max
}

/** AndroidX `CoreText`'s autosize bounds when the document sets none (CoreText.java:720-721). */
private const val RC_AUTOSIZE_DEFAULT_MIN_PX = 4f
private const val RC_AUTOSIZE_DEFAULT_MAX_PX = 400f

/** The text size a fresh Android `Paint` holds: Skia's `SkFont` default. */
internal const val RC_DEFAULT_TEXT_SIZE_PX: Float = 12f

/** The largest text size laid out: past any screen, and well inside where Skia stays finite. */
internal const val RC_MAX_TEXT_SIZE_PX: Float = 1_000_000f

/**
 * [rcFontWeight] as the native snapshot carries it. Swift twin: `NativeSwiftTextSnapshot.weight`.
 */
internal fun rcTextWeight(resolved: Float): Float = rcFontWeight(resolved).toFloat()
