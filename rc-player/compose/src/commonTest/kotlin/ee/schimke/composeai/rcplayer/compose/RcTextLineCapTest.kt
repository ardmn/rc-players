package ee.schimke.composeai.rcplayer.compose

import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * AndroidX sets an ellipsis only for the three ellipsis overflows; every other value takes the
 * `default` branch and keeps laying out past `maxLines` (AndroidPaintContext.java:714-735 at
 * eea249910d72, observed in docs/design/RC_TEXT_METRICS.md).
 */
class RcTextLineCapTest {
  @Test
  fun anUnsetOverflowLaysOutPastTheDeclaredLines() {
    assertEquals(
      Int.MAX_VALUE,
      androidXMaxLines(overflow = UNSET_OVERFLOW, maxLines = DECLARED_MAX_LINES),
    )
  }

  private companion object {
    /** A writer that never sets the overflow leaves its wire word at zero. */
    const val UNSET_OVERFLOW = 0

    /** Above one, because TextLayout.java:532 wraps text only when maxLines > 1. */
    const val DECLARED_MAX_LINES = 3
  }
}
