package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.size
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcMarqueeModifier
import kotlin.test.Test
import kotlin.test.assertTrue
import org.jetbrains.skia.Color

/**
 * AndroidX's `RcPlayerMarqueeMotionTest` on the Compose player: a 60 x 20 marquee box in an 80 dp
 * window, over a row of a red then a blue box as large as it, scrolls its content over time.
 */
@OptIn(ExperimentalTestApi::class)
class RcMarqueeMotionTest {
  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/androidTest/java/androidx/compose/remote/player/compose/embedded/RcPlayerMarqueeMotionTest.kt (marqueeContentScrollsOverTime).
  @Test
  fun marqueeContentScrollsOverTime() =
    runSkikoComposeUiTest(size = Size(WINDOW_SIDE, WINDOW_SIDE), density = Density(1f)) {
      mainClock.autoAdvance = false
      val document =
        RcDescribedBoxDocuments.document(marqueeOverRedThenBlue(), side = WINDOW_SIDE.toInt())
      setContent { RcComposePlayer(document, modifier = Modifier.size(WINDOW_SIDE.dp)) }
      mainClock.advanceTimeByFrame()

      val before = band()
      mainClock.advanceTimeBy(SCROLL_MILLIS)
      val after = band()

      val redBefore = before.count { Color.getR(it) > MIN_RED }
      val changed = before.indices.count { before[it] != after[it] }
      assertTrue(redBefore > 0, "the red half must be visible before scrolling")
      assertTrue(changed > MIN_CHANGED_PIXELS, "marquee content must scroll: $changed")
    }

  /** The source's document: a basic marquee box holding a row of a red and a blue box. */
  private fun marqueeOverRedThenBlue() =
    RcDescribedBoxDocuments.box(
      id = MARQUEE_ID,
      modifiers = boxSize() + basicMarqueeDefaults(),
      children =
        RcDescribedBoxDocuments.row(
          id = ROW_ID,
          modifiers = emptyList(),
          children =
            RcDescribedBoxDocuments.box(RED_BOX_ID, boxSize() + rcSolidBackground(SOURCE_RED)) +
              RcDescribedBoxDocuments.box(BLUE_BOX_ID, boxSize() + rcSolidBackground(SOURCE_BLUE)),
        ),
    )

  /** The source's 60 x 20 size: the marquee box and each box of its content. */
  private fun boxSize() = RcDescribedBoxDocuments.exactSize(width = BOX_WIDTH, height = BOX_HEIGHT)

  /**
   * `RemoteModifier.basicMarquee()` with its defaults
   * (https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-creation-compose/src/jvmAndAndroidMain/kotlin/androidx/compose/remote/creation/compose/modifier/MarqueeModifier.kt#L65-L71).
   */
  private fun basicMarqueeDefaults() =
    RcMarqueeModifier(
      iterations = Int.MAX_VALUE,
      animationMode = 0,
      repeatDelayMillis = RcFloatWord.literal(0f),
      initialDelayMillis = RcFloatWord.literal(0f),
      spacing = RcFloatWord.literal(0f),
      velocity = RcFloatWord.literal(BASIC_MARQUEE_VELOCITY),
    )

  /** The source's band: row [BAND_Y] of the marquee box, across its width, as ARGB. */
  private fun SkikoComposeUiTest.band(): List<Int> {
    val pixels = onRoot().captureToImage().toPixelMap()
    return (0 until BOX_WIDTH.toInt()).map { pixels[it, BAND_Y].toArgb() }
  }

  private companion object {
    /** The source's geometry: an 80 dp window, 60 x 20 boxes, the band at y 10. */
    const val WINDOW_SIDE = 80f
    const val BOX_WIDTH = 60f
    const val BOX_HEIGHT = 20f
    const val BAND_Y = 10

    /** The source's box colours. */
    const val SOURCE_RED = 0xffcc0000.toInt()
    const val SOURCE_BLUE = 0xff0000cc.toInt()

    /** The source's "red" test, `red(pixel) > 150`, its 2 s advance and its "changed > 3". */
    const val MIN_RED = 150
    const val SCROLL_MILLIS = 2000L
    const val MIN_CHANGED_PIXELS = 3

    /** `RemoteModifier.basicMarquee`'s default velocity, dp/s. */
    const val BASIC_MARQUEE_VELOCITY = 20f

    const val MARQUEE_ID = 10
    const val ROW_ID = 20
    const val RED_BOX_ID = 30
    const val BLUE_BOX_ID = 40
  }
}
