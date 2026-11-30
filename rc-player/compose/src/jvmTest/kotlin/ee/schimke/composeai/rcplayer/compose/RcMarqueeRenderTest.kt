package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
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
import androidx.compose.ui.unit.dp
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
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
import kotlin.test.assertTrue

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

  // Ports RcPlayerMarqueeMotionTest.marqueeContentScrollsOverTime:
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/androidTest/java/androidx/compose/remote/player/compose/embedded/RcPlayerMarqueeMotionTest.kt
  @Test
  fun marqueeContentScrollsOverTime() =
    runSkikoComposeUiTest(
      size = Size(MOTION_WINDOW_SIDE, MOTION_WINDOW_SIDE),
      density = Density(1f),
    ) {
      mainClock.autoAdvance = false
      val halves =
        RcDescribedBoxDocuments.box(MOTION_RED_ID, motionBoxSize() + background(RED)) +
          RcDescribedBoxDocuments.box(MOTION_BLUE_ID, motionBoxSize() + background(BLUE))
      val marquee =
        RcDescribedBoxDocuments.box(
          MOTION_MARQUEE_ID,
          motionBoxSize() + basicMarqueeDefaults(),
          RcDescribedBoxDocuments.row(MOTION_ROW_ID, emptyList(), halves),
        )
      val document = RcDescribedBoxDocuments.document(marquee, side = MOTION_WINDOW_SIDE.toInt())
      setContent { RcComposePlayer(document, Modifier.size(MOTION_WINDOW_SIDE.dp)) }
      mainClock.advanceTimeByFrame()

      val before = motionBand()
      mainClock.advanceTimeBy(MOTION_MILLIS)
      val after = motionBand()

      assertTrue(before.any { it == RED }, "the red half must be visible before scrolling")
      val changed = before.indices.count { before[it] != after[it] }
      assertTrue(changed > MOTION_MIN_CHANGED_PIXELS, "marquee content must scroll: $changed")
    }

  /** The source's 60 x 20 boxes: the marquee box and each half of its content. */
  private fun motionBoxSize() =
    RcDescribedBoxDocuments.exactSize(MOTION_BOX_WIDTH, MOTION_BOX_HEIGHT)

  /** A solid [argb] background, `RemoteModifier.background(Color)`. */
  private fun background(argb: Int): RcBackgroundModifier =
    RcBackgroundModifier(
      flags = 0,
      colorId = 0,
      reserved1 = 0,
      reserved2 = 0,
      red = literal(((argb shr RED_SHIFT) and CHANNEL_MASK) / CHANNEL_MAX),
      green = literal(((argb shr GREEN_SHIFT) and CHANNEL_MASK) / CHANNEL_MAX),
      blue = literal((argb and CHANNEL_MASK) / CHANNEL_MAX),
      alpha = literal(1f),
      shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
    )

  /** `RemoteModifier.basicMarquee()` with its defaults (MarqueeModifier.kt:65-71). */
  private fun basicMarqueeDefaults() =
    RcMarqueeModifier(
      iterations = Int.MAX_VALUE,
      animationMode = 0,
      repeatDelayMillis = literal(0f),
      initialDelayMillis = literal(0f),
      spacing = literal(0f),
      velocity = literal(BASIC_MARQUEE_VELOCITY),
    )

  /** The source's band: row 10 of the marquee box, across its width. */
  private fun SkikoComposeUiTest.motionBand(): List<Int> {
    val pixels = onRoot().captureToImage().toPixelMap()
    return (0 until MOTION_BOX_WIDTH.toInt()).map { pixels[it, MOTION_BAND_Y].toArgb() }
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
            rcUserName(VELOCITY_NAME) to RcNamedValue.FloatValue(Float.NaN),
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
        RcNamedVariable(VELOCITY_ID, RcNamedVariable.FLOAT_TYPE, rcUserName(VELOCITY_NAME)),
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
      ) + filledCanvas(5, RED) + filledCanvas(6, BLUE) + List(4) { END },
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
      END,
      END,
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

    /** `RcPlayerMarqueeMotionTest`'s geometry: an 80 dp window, 60 x 20 boxes, the band at y 10. */
    const val MOTION_WINDOW_SIDE = 80f
    const val MOTION_BOX_WIDTH = 60f
    const val MOTION_BOX_HEIGHT = 20f
    const val MOTION_BAND_Y = 10

    /** The source's 2 s advance and its "changed > 3" threshold. */
    const val MOTION_MILLIS = 2000L
    const val MOTION_MIN_CHANGED_PIXELS = 3

    /** `RemoteModifier.basicMarquee`'s default velocity, dp/s (MarqueeModifier.kt:71). */
    const val BASIC_MARQUEE_VELOCITY = 20f

    const val MOTION_MARQUEE_ID = 10
    const val MOTION_ROW_ID = 20
    const val MOTION_RED_ID = 30
    const val MOTION_BLUE_ID = 40

    /** An ARGB colour's channel positions, and a channel's largest value. */
    const val RED_SHIFT = 16
    const val GREEN_SHIFT = 8
    const val CHANNEL_MASK = 0xff
    const val CHANNEL_MAX = 255f

    const val RED = 0xffff0000.toInt()
    const val BLUE = 0xff0000ff.toInt()
    val END = RcNoArg(RcOpcodes.CONTAINER_END)

    fun literal(value: Float) = RcFloatWord.literal(value)
  }
}
