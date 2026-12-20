package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.asSkiaBitmap
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcFitBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutAnimation
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import java.io.File
import kotlin.test.Test
import org.jetbrains.skia.Bitmap
import org.jetbrains.skia.Canvas
import org.jetbrains.skia.Color
import org.jetbrains.skia.Image
import org.jetbrains.skia.Paint
import org.jetbrains.skia.Rect
import org.jetbrains.skia.Surface

/**
 * Writes the PR's FitBox filmstrips. Not a check — set `RC_FITBOX_FILMSTRIP` to a directory to run
 * it.
 *
 * `fitbox-swap.png`: a 120 px box whose `FitBox` narrows to 70 px on a click, so it gives up its
 * 100 px red alternative for its 50 px green one. The FitBox's own spec does not animate; each
 * alternative fades over 300 ms. Frames at rest, then 0, 75, 150, 225 and 600 ms after the click.
 *
 * `fitbox-nothing-fits.png`: a 100 px blue-backed `FitBox` whose alternatives are 200 and 150 px.
 */
class RcFitBoxFilmstripTest {
  private val end = RcNoArg(RcOpcodes.CONTAINER_END)

  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun writeFilmstrips() {
    val target = System.getenv("RC_FITBOX_FILMSTRIP")?.let(::File) ?: return
    target.mkdirs()
    val swap = mutableListOf<Bitmap>()
    runSkikoComposeUiTest(size = Size(120f, 60f), density = Density(1f)) {
      mainClock.autoAdvance = false
      setContent { RcComposePlayer(swapDocument(), Modifier.fillMaxSize()) }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      mainClock.advanceTimeBy(350)
      waitForIdle()
      swap += onRoot().captureToImage().asSkiaBitmap()
      onNode(hasClickAction()).performTouchInput { click() }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      swap += onRoot().captureToImage().asSkiaBitmap()
      repeat(3) {
        mainClock.advanceTimeBy(75)
        waitForIdle()
        swap += onRoot().captureToImage().asSkiaBitmap()
      }
      mainClock.advanceTimeBy(400)
      waitForIdle()
      swap += onRoot().captureToImage().asSkiaBitmap()
    }
    write(File(target, "fitbox-swap.png"), swap, 120, 60)

    val nothingFits = mutableListOf<Bitmap>()
    runSkikoComposeUiTest(size = Size(120f, 120f), density = Density(1f)) {
      setContent { RcComposePlayer(nothingFitsDocument(), Modifier.fillMaxSize()) }
      waitForIdle()
      nothingFits += onRoot().captureToImage().asSkiaBitmap()
    }
    write(File(target, "fitbox-nothing-fits.png"), nothingFits, 120, 120)
  }

  private fun write(file: File, frames: List<Bitmap>, frameWidth: Int, frameHeight: Int) {
    val gap = 8
    val width = frames.size * frameWidth + (frames.size + 1) * gap
    val surface = Surface.makeRasterN32Premul(width, frameHeight + 2 * gap)
    val canvas: Canvas = surface.canvas
    canvas.clear(Color.WHITE)
    val border = Paint().apply { color = Color.makeARGB(255, 200, 200, 200) }
    frames.forEachIndexed { index, bitmap ->
      val x = (gap + index * (frameWidth + gap)).toFloat()
      canvas.drawRect(
        Rect.makeXYWH(x - 1, gap - 1f, frameWidth + 2f, frameHeight + 2f),
        border,
      )
      canvas.drawImage(Image.makeFromBitmap(bitmap), x, gap.toFloat())
    }
    file.writeBytes(surface.makeImageSnapshot().encodeToData()!!.bytes)
  }

  private fun swapDocument(): RcDocument =
    RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = 120, legacyHeight = 60, modern = false),
      listOf<RcOperation>(
        RcFloatConstant(20, RcFloatWord.literal(120f)),
        RcRootLayout(1),
        RcLayoutContent(2),
        RcBoxLayout(3, 0, 1, 4),
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(120f)),
        RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(60f)),
        RcClickModifier,
        RcValueFloatChangeAction(20, RcFloatWord.literal(70f)),
        end,
        RcLayoutContent(4),
        RcFitBoxLayout(5, 0, horizontalPositioning = 1, verticalPositioning = 4),
        fade(animationId = 0, millis = 0f),
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord(0x7fc00014)),
        RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(60f)),
        RcLayoutContent(6),
      ) +
        canvas(7, width = 100f, color = 0xffd93025.toInt(), spec = fade(7, 300f)) +
        canvas(8, width = 50f, color = 0xff188038.toInt(), spec = fade(8, 300f)) +
        List(6) { end },
    )

  private fun nothingFitsDocument(): RcDocument =
    RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = 120, legacyHeight = 120, modern = false),
      listOf<RcOperation>(
        RcRootLayout(1),
        RcLayoutContent(2),
        RcFitBoxLayout(3, 30, horizontalPositioning = 2, verticalPositioning = 2),
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(100f)),
        RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(100f)),
        RcBackgroundModifier(
          flags = 0,
          colorId = 0,
          reserved1 = 0,
          reserved2 = 0,
          red = RcFloatWord.literal(0.1f),
          green = RcFloatWord.literal(0.45f),
          blue = RcFloatWord.literal(0.9f),
          alpha = RcFloatWord.literal(1f),
          shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
        ),
        RcLayoutContent(4),
      ) +
        canvas(5, width = 200f, color = 0xffd93025.toInt()) +
        canvas(6, width = 150f, color = 0xff188038.toInt()) +
        List(4) { end },
    )

  private fun canvas(
    componentId: Int,
    width: Float,
    color: Int,
    spec: RcAnimationSpec? = null,
  ): List<RcOperation> =
    listOfNotNull(
      RcCanvasLayout(componentId, componentId * 10),
      RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(width)),
      RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(60f)),
      spec,
      RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
      RcPaintData(listOf(4, color)),
      RcDraw4(
        RcOpcodes.DRAW_RECT,
        RcFloatWord.literal(0f),
        RcFloatWord.literal(0f),
        RcFloatWord.literal(width),
        RcFloatWord.literal(60f),
      ),
      end,
      end,
    )

  private fun fade(animationId: Int, millis: Float) =
    RcAnimationSpec(
      animationId = animationId,
      motionDurationMillis = RcFloatWord.literal(millis),
      motionEasingType = 4,
      visibilityDurationMillis = RcFloatWord.literal(millis),
      visibilityEasingType = 4,
      enterAnimation = RcLayoutAnimation.FadeIn,
      exitAnimation = RcLayoutAnimation.FadeOut,
    )
}
