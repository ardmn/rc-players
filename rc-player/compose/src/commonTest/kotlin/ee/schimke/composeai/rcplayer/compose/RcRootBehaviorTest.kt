package ee.schimke.composeai.rcplayer.compose

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcRootContentBehavior
import ee.schimke.composeai.rcplayer.protocol.RcTheme
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

val RcRootBehaviorTest by testSuite {
  test("absent sizing does not scale canvas operations") {
    assertEquals(RcRootTransform(1f, 1f, 0f, 0f), computeRootTransform(100f, 50f, 400f, 400f, null))
  }

  test("scale fit centers using AndroidX alignment bits") {
    val behavior =
      RcRootContentBehavior(
        scroll = RcRootContentBehavior.NONE,
        alignment = RcRootContentBehavior.ALIGNMENT_CENTER,
        sizing = RcRootContentBehavior.SIZING_SCALE,
        mode = RcRootContentBehavior.SCALE_FIT,
      )

    assertEquals(
      RcRootTransform(4f, 4f, 0f, 100f),
      computeRootTransform(100f, 50f, 400f, 400f, behavior),
    )
  }

  test("scale fill bounds uses independent axes and end bottom alignment") {
    val behavior =
      RcRootContentBehavior(
        scroll = RcRootContentBehavior.NONE,
        alignment = RcRootContentBehavior.ALIGNMENT_END + RcRootContentBehavior.ALIGNMENT_BOTTOM,
        sizing = RcRootContentBehavior.SIZING_SCALE,
        mode = RcRootContentBehavior.SCALE_FILL_BOUNDS,
      )

    assertEquals(
      RcRootTransform(4f, 8f, 0f, 0f),
      computeRootTransform(100f, 50f, 400f, 400f, behavior),
    )
  }

  test("theme sections match AndroidX paint filtering") {
    assertTrue(isThemeVisible(RcTheme.UNSPECIFIED, RcTheme.DARK))
    assertTrue(isThemeVisible(RcTheme.DARK, RcTheme.UNSPECIFIED))
    assertTrue(isThemeVisible(RcTheme.DARK, RcTheme.DARK))
    assertFalse(isThemeVisible(RcTheme.DARK, RcTheme.LIGHT))
  }
}
