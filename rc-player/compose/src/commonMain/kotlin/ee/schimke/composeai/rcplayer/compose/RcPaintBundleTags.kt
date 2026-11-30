package ee.schimke.composeai.rcplayer.compose

/**
 * The paint command tags this player reads (the low 16 bits of a command's first word), named as
 * AndroidX names them: AndroidX `PaintBundle`'s tag constants (remote-core
 * `androidx/compose/remote/core/operations/paint/PaintBundle.java:808-830`), so
 * `RcPaintBundleTags.TEXT_SIZE` reads as `PaintBundle.TEXT_SIZE`.
 */
internal object RcPaintBundleTags {
  const val TEXT_SIZE = 1
  const val COLOR = 4
  const val STROKE_WIDTH = 5
  const val STROKE_CAP = 7
  const val STYLE = 8
  const val SHADER = 9
  const val IMAGE_FILTER_QUALITY = 10
  const val GRADIENT = 11
  const val ALPHA = 12
  const val COLOR_FILTER = 13
  const val ANTI_ALIAS = 14
  const val STROKE_JOIN = 15
  const val TYPEFACE = 16
  const val FILTER_BITMAP = 17
  const val BLEND_MODE = 18
  const val COLOR_ID = 19
  const val COLOR_FILTER_ID = 20
  const val CLEAR_COLOR_FILTER = 21
  const val SHADER_MATRIX = 22
  const val FONT_AXIS = 23
  const val TEXTURE = 24
}
