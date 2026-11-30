package ee.schimke.composeai.rcplayer.compose

/**
 * A `CoreText` style's property ids and default font size, named as AndroidX names them: AndroidX
 * `TextStyle.P_*` (remote-core
 * `androidx/compose/remote/core/operations/layout/managers/TextStyle.java:48-73`), so
 * `RcTextStylePropertyIds.P_FONT_SIZE` reads as `TextStyle.P_FONT_SIZE`. The protocol's
 * `RcTextStyle` and `RcTextStyleProperty` hold the decoded operation and its values.
 */
internal object RcTextStylePropertyIds {
  const val P_ID = 1
  const val P_ANIMATION_ID = 2
  const val P_COLOR = 3
  const val P_COLOR_ID = 4
  const val P_FONT_SIZE = 5
  const val P_FONT_STYLE = 6
  const val P_FONT_WEIGHT = 7
  const val P_FONT_FAMILY = 8
  const val P_TEXT_ALIGN = 9
  const val P_OVERFLOW = 10
  const val P_MAX_LINES = 11
  const val P_LETTER_SPACING = 12
  const val P_LINE_HEIGHT_ADD = 13
  const val P_LINE_HEIGHT_MULTIPLIER = 14
  const val P_BREAK_STRATEGY = 15
  const val P_HYPHENATION_FREQUENCY = 16
  const val P_JUSTIFICATION_MODE = 17
  const val P_UNDERLINE = 18
  const val P_STRIKETHROUGH = 19
  const val P_FONT_AXIS = 20
  const val P_FONT_AXIS_VALUES = 21
  const val P_AUTOSIZE = 22
  const val P_FLAGS = 23
  const val P_PARENT_ID = 24
  const val P_MIN_FONT_SIZE = 25
  const val P_MAX_FONT_SIZE = 26

  /** AndroidX `TextStyle.DEFAULT_FONT_SIZE` (TextStyle.java:45). */
  const val DEFAULT_FONT_SIZE = 36f
}
