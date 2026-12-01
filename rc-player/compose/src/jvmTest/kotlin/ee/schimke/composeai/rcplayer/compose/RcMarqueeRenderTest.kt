package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.mutableStateMapOf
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
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcMarqueeModifier
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * A marquee row [MARQUEE_WIDTH] px wide in a [WINDOW_WIDTH] px window, over a red then a blue
 * canvas as wide as the row: at rest the probe shows red, once scrolled [SCROLLED_PX] it shows
 * blue.
 */
@OptIn(ExperimentalTestApi::class)
class RcMarqueeRenderTest {
  @Test
  fun marqueeClipsAndScrollsOverflowingLayoutContent() = runMarqueeTest {
    // Pinned like a real host: a bare player wraps to its row, and the clipped probe needs the
    // whole window.
    setContent { RcComposePlayer(marqueeDocument(literal(VELOCITY)), Modifier.fillMaxSize()) }
    mainClock.advanceTimeByFrame()
    val atRest = probeColours()
    mainClock.advanceTimeBy(SCROLL_MILLIS)
    val scrolled = probeColours()

    assertEquals(RED, atRest.inside)
    assertEquals(0, atRest.pastTheRow, "blue overflow must be clipped to the marquee width")
    assertEquals(BLUE, scrolled.inside, "the marquee must scroll as the clock advances")
    assertEquals(0, scrolled.pastTheRow, "scrolled content stays clipped")
  }

  /**
   * AndroidX's MarqueeModifierOperation.paint (java:177-186) sweeps -v as v and stands still at 0;
   * NaN or an infinity, its own or a host's, has no sweep, so it stands still too.
   */
  @Test
  fun aMarqueeTakesAnyVelocityAsAndroidXPaintsIt() {
    val cases =
      listOf(
        VelocityCase("-v", literal(-VELOCITY), sweeps = true),
        VelocityCase("0", literal(0f), sweeps = false),
        VelocityCase("NaN", literal(Float.NaN), sweeps = false),
        VelocityCase("+inf", literal(Float.POSITIVE_INFINITY), sweeps = false),
        VelocityCase("host NaN", HOST_VELOCITY, sweeps = false),
      )

    for (velocityCase in cases) {
      runMarqueeTest {
        val hostValues =
          mutableStateMapOf<String, RcNamedValue>(
            RcHostNames.userName(VELOCITY_NAME) to RcNamedValue.FloatValue(Float.NaN),
          )
        setContent {
          RcComposePlayer(
            marqueeDocument(velocityCase.velocity),
            Modifier.fillMaxSize(),
            namedValues = hostValues,
          )
        }
        mainClock.advanceTimeByFrame()
        val atRest = probeColours()
        mainClock.advanceTimeBy(SCROLL_MILLIS)
        val later = probeColours()

        assertEquals(RED, atRest.inside, velocityCase.label)
        assertEquals(if (velocityCase.sweeps) BLUE else RED, later.inside, velocityCase.label)
      }
    }
  }

  /**
   * AndroidX never starts a marquee whose delay is infinite (`(long)` of it); an endless one with
   * infinite delays must still play here, standing still.
   */
  @Test
  fun anEndlessMarqueeWithInfiniteDelaysStandsStill() = runMarqueeTest {
    val infinite = literal(Float.POSITIVE_INFINITY)
    setContent {
      RcComposePlayer(
        marqueeDocument(literal(VELOCITY), delay = infinite, iterations = ENDLESS),
        Modifier.fillMaxSize(),
      )
    }

    mainClock.advanceTimeByFrame()
    mainClock.advanceTimeBy(SCROLL_MILLIS)

    assertEquals(RED, probeColours().inside)
  }

  /** A velocity, and whether AndroidX sweeps the content at it. */
  private class VelocityCase(val label: String, val velocity: RcFloatWord, val sweeps: Boolean)

  /** The colours at the probe inside the row and at the probe past its right edge. */
  private class ProbeColours(val inside: Int, val pastTheRow: Int)

  private fun runMarqueeTest(block: SkikoComposeUiTest.() -> Unit) =
    runSkikoComposeUiTest(
      size = Size(WINDOW_WIDTH.toFloat(), ROW_HEIGHT.toFloat()),
      density = Density(1f),
    ) {
      mainClock.autoAdvance = false
      block()
    }

  private fun SkikoComposeUiTest.probeColours(): ProbeColours {
    val pixels = onRoot().captureToImage().toPixelMap()
    return ProbeColours(
      inside = pixels[INSIDE_PROBE_X, PROBE_Y].toArgb(),
      pastTheRow = pixels[PAST_THE_ROW_PROBE_X, PROBE_Y].toArgb(),
    )
  }

  /** The marquee row over a red then a blue canvas, moving at [velocity] dp/s. */
  private fun marqueeDocument(
    velocity: RcFloatWord,
    delay: RcFloatWord = literal(0f),
    iterations: Int = 1,
  ): RcDocument =
    RcDocument(
      RcHeader(
        RcVersion(1, 0, 0),
        legacyWidth = WINDOW_WIDTH,
        legacyHeight = ROW_HEIGHT,
        modern = false,
      ),
      listOf(
        RcFloatConstant(VELOCITY_ID, literal(VELOCITY)),
        RcNamedVariable(
          VELOCITY_ID,
          RcNamedVariable.FLOAT_TYPE,
          RcHostNames.userName(VELOCITY_NAME),
        ),
        RcRootLayout(1),
        RcLayoutContent(2),
        RcRowLayout(3, 30, LAYOUT_START, LAYOUT_TOP, literal(0f)),
        exactWidth(MARQUEE_WIDTH),
        exactHeight(ROW_HEIGHT),
        RcMarqueeModifier(
          iterations = iterations,
          animationMode = 0,
          repeatDelayMillis = delay,
          initialDelayMillis = delay,
          spacing = literal(0f),
          velocity = velocity,
        ),
        RcLayoutContent(4),
      ) + filledCanvas(5, RED) + filledCanvas(6, BLUE) + List(4) { RC_CONTAINER_END },
    )

  /** A canvas as wide as the marquee row, filled with [color]. */
  private fun filledCanvas(componentId: Int, color: Int): List<RcOperation> =
    listOf(
      RcCanvasLayout(componentId, componentId * 10),
      exactWidth(MARQUEE_WIDTH),
      exactHeight(ROW_HEIGHT),
      RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
      RcPaintData(listOf(RcPaintBundleTags.COLOR, color)),
      RcDraw4(
        RcOpcodes.DRAW_RECT,
        literal(0f),
        literal(0f),
        literal(MARQUEE_WIDTH.toFloat()),
        literal(ROW_HEIGHT.toFloat()),
      ),
      RC_CONTAINER_END,
      RC_CONTAINER_END,
    )

  private fun exactWidth(px: Int) = RcWidthModifier(RcDimensionType.EXACT, literal(px.toFloat()))

  private fun exactHeight(px: Int) = RcHeightModifier(RcDimensionType.EXACT, literal(px.toFloat()))

  private companion object {
    const val WINDOW_WIDTH = 80
    const val MARQUEE_WIDTH = 40
    const val ROW_HEIGHT = 20
    const val PROBE_Y = ROW_HEIGHT / 2

    /** dp/s; at density 1, px/s. */
    const val VELOCITY = 40f
    const val SCROLL_MILLIS = 750L

    const val MILLIS_PER_SECOND = 1000

    /** How far the content moves in [SCROLL_MILLIS] at [VELOCITY]: 30 px. */
    const val SCROLLED_PX = (VELOCITY * SCROLL_MILLIS / MILLIS_PER_SECOND).toInt()

    /** In the red canvas at rest, and in the blue one once scrolled, as 2 x 30 > 40. */
    const val INSIDE_PROBE_X = SCROLLED_PX

    /** Past the row's right edge, where the blue canvas lies unless the row clips it. */
    const val PAST_THE_ROW_PROBE_X = MARQUEE_WIDTH + MARQUEE_WIDTH / 2

    /** AndroidX's iteration count for a marquee that never stops. */
    const val ENDLESS = -1

    /** The host's name for the marquee's velocity. */
    const val VELOCITY_NAME = "velocity"
    const val VELOCITY_ID = 70
    val HOST_VELOCITY = rcFloatReference(VELOCITY_ID)

    const val RED = 0xffff0000.toInt()
    const val BLUE = 0xff0000ff.toInt()

    fun literal(value: Float) = RcFloatWord.literal(value)
  }
}
