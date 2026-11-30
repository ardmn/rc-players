package ee.schimke.composeai.rcplayer.compose

/** How both suites spell an observed value as text; the Swift `DifferentialSpelling` agrees. */
internal object DifferentialSpelling {
  const val NONE = "-"
  const val NAN = "nan"
  const val STRING_INDEX_PREFIX = "#"
  const val UNKNOWN_STRING_PREFIX = "?"
  private const val HEX_RADIX = 16

  /** Its bits in hex, `nan` for any NaN. */
  fun float(observed: Float?): String =
    when {
      observed == null -> NONE
      observed.isNaN() -> NAN
      else -> observed.toRawBits().toUInt().toString(HEX_RADIX)
    }

  fun integer(observed: Int?, floatView: Float?): String = "${observed ?: NONE}/${float(floatView)}"

  /** Its index into [DifferentialStrings.ALL]. */
  fun string(observed: String?): String {
    val index = observed?.let(DifferentialStrings.ALL::indexOf)
    return when {
      observed == null -> NONE
      index != null && index >= 0 -> "$STRING_INDEX_PREFIX$index"
      else -> "$UNKNOWN_STRING_PREFIX$observed"
    }
  }

  /** Unsigned hex. */
  fun color(argb: Int): String = argb.toUInt().toString(HEX_RADIX)

  fun long(observed: Long?): String = observed?.toString() ?: NONE

  /** Each float as [float] spells it, comma-separated in brackets. */
  fun floatArray(observed: List<Float>?): String =
    observed?.joinToString(separator = ",", prefix = "[", postfix = "]") { float(it) } ?: NONE
}
