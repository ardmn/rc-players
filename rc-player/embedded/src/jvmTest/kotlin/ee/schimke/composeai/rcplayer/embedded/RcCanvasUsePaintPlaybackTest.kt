package ee.schimke.composeai.rcplayer.embedded

import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Paint
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.layout.RemoteDrawScope
import ee.schimke.composeai.rccreation.compose.painter.RemoteImageBitmapPainter
import ee.schimke.composeai.rccreation.compose.state.RemoteBlendMode
import ee.schimke.composeai.rccreation.compose.state.RemoteBlendModeColorFilter
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.rf

/**
 * `RemoteCanvas.usePaint` writes the paint it is given, so what is drawn after it without a paint
 * of its own is drawn with it: a painter's alpha and blend mode, a colour filter, a plain colour.
 */
val RcCanvasUsePaintPlaybackTest by testSuite {
  /** A painter drawn at half alpha over blue is half red, half blue. */
  test("a painter drawn with alpha is blended") {
    val pixels = playCanvas(SIZE, SIZE, painterAtHalfAlpha)
    assertColor(Color(0.5f, 0f, 0.5f), pixels[SIZE / 2, SIZE / 2], "the painter over blue")
  }

  /** A bitmap drawn under a tint colour filter takes the tint's colour. */
  test("a colour filter tints what is drawn under it") {
    val pixels = playCanvas(SIZE, SIZE, tintedBitmap)
    assertColor(Color.Green, pixels[SIZE / 2, SIZE / 2], "the tinted bitmap")
  }

  /** A shape drawn with no paint of its own takes the paint `usePaint` set. */
  test("a draw without a paint uses the paint set") {
    val pixels = playCanvas(SIZE, SIZE, colourForADrawWithoutAPaint)
    assertColor(Color.Green, pixels[SIZE / 2, SIZE / 2], "the circle")
    assertColor(Color.Blue, pixels[2, 2], "the background")
  }

  /** Evidence for `renders/creation-canvas-paint/`: the three cells above. */
  test("write use paint evidence") {
    writeEvidence(
      "use-paint",
      listOf(painterAtHalfAlpha, tintedBitmap, colourForADrawWithoutAPaint).map {
        playDocument(captureCanvas(SIZE, SIZE, it), SIZE, SIZE)
      },
    )
  }
}

private const val SIZE = 40

private val red: ImageBitmap by lazy {
  ImageBitmap(8, 8).also { bitmap ->
    Canvas(bitmap).drawRect(Rect(0f, 0f, 8f, 8f), Paint().apply { color = Color.Red })
  }
}

private fun paint(color: Color) = RemotePaint { this.color = RemoteColor(color) }

private val painterAtHalfAlpha: RemoteDrawScope.() -> Unit = {
  drawRect(paint(Color.Blue))
  with(RemoteImageBitmapPainter(RemoteImageBitmap(red))) { draw(alpha = 0.5f.rf) }
}

private val tintedBitmap: RemoteDrawScope.() -> Unit = {
  drawRect(paint(Color.Blue))
  usePaint(
    RemotePaint {
      colorFilter = RemoteBlendModeColorFilter(RemoteColor(Color.Green), RemoteBlendMode.SrcIn)
    },
  ) {
    drawScaledBitmap(RemoteImageBitmap(red))
  }
}

private val colourForADrawWithoutAPaint: RemoteDrawScope.() -> Unit = {
  drawRect(paint(Color.Blue))
  usePaint(paint(Color.Green)) { remoteCanvas.drawCircle(center.x, center.y, 10f.rf) }
}
