package ee.schimke.composeai.rcplayer.aot.sample

import ee.schimke.composeai.rcplayer.aot.sample.direct.rcFormat
import ee.schimke.composeai.rcplayer.runtime.RcTextFormatter
import kotlin.test.Test
import kotlin.test.assertEquals

/** The support file's copy of the player's number formatting stays the player's. */
class RcAotDirectFormatTest {
  @Test
  fun directFormattingIsThePlayers() {
    val values =
      listOf(0f, 1f, -1f, 0.5f, -0.4f, 7.25f, 123f, 1234.5678f, -98765.43f, 1e9f, 12345678f)
    // Every modern flag combination: padding (bits 0-3), grouping, separator and options.
    val flags = (0 until (1 shl 10)).toList()
    for (value in values) for (before in listOf(1, 2, 5, 12)) for (after in 0..3) for (flag in
      flags) {
      assertEquals(
        RcTextFormatter.format(value, before, after, flag),
        rcFormat(value, before, after, flag),
        "value=$value before=$before after=$after flags=$flag",
      )
    }
  }
}
