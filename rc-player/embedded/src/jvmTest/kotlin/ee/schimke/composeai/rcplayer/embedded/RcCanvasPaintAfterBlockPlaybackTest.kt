package ee.schimke.composeai.rcplayer.embedded

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toPixelMap
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.layout.RemoteDrawScope
import ee.schimke.composeai.rccreation.compose.layout.RemoteOffset
import ee.schimke.composeai.rccreation.compose.layout.RemoteSize
import ee.schimke.composeai.rccreation.compose.state.RemoteBoolean
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.rf

/**
 * The paint a draw asks for is the paint it is drawn with, whatever a conditional block or an
 * offscreen bitmap before it did to the player's paint: the canvas sends the whole paint for the
 * first draw inside such a block and the first after it, because the paint it last sent is not
 * necessarily the one the player has there.
 */
val RcCanvasPaintAfterBlockPlaybackTest by testSuite {
  test("a draw after a skipped conditional block has its own paint") {
    val pixels = play(afterASkippedBlock(shown = false)).toPixelMap()
    assertColor(Color.Red, pixels[MID, MID], "before the block")
    assertColor(Color.Transparent, pixels[CELL + MID, MID], "the skipped block")
    assertColor(Color.Blue, pixels[2 * CELL + MID, MID], "after the block")
  }

  test("a draw after a conditional block that ran has its own paint") {
    val pixels = play(afterASkippedBlock(shown = true)).toPixelMap()
    assertColor(Color.Red, pixels[MID, MID], "before the block")
    assertColor(Color.Blue, pixels[CELL + MID, MID], "the block")
    assertColor(Color.Blue, pixels[2 * CELL + MID, MID], "after the block")
  }

  test("draws in and after an offscreen bitmap have their own paints") {
    val pixels = play(aroundAnOffscreenBitmap).toPixelMap()
    assertColor(Color.Red, pixels[MID, MID], "before the bitmap")
    assertColor(Color.Red, pixels[CELL + 2, 2], "the bitmap's background")
    assertColor(Color.Blue, pixels[CELL + MID, MID], "the bitmap's circle")
    assertColor(Color.Blue, pixels[2 * CELL + MID, MID], "after the bitmap")
  }

  /** Evidence for `renders/creation-canvas-paint/`: the skipped block, and the bitmap. */
  test("write paint after block evidence") {
    writeEvidence(
      "paint-after-block",
      listOf(play(afterASkippedBlock(shown = false)), play(aroundAnOffscreenBitmap)),
    )
  }
}

private const val CELL = 20

private const val MID = CELL / 2

private fun paint(color: Color) = RemotePaint { this.color = RemoteColor(color) }

private fun RemoteDrawScope.cell(index: Int, color: Color) =
  drawRect(paint(color), RemoteOffset((index * CELL).rf, 0f.rf), RemoteSize(CELL.rf, CELL.rf))

/**
 * Red, then a block that is skipped and would have drawn blue, then blue: the paint the canvas last
 * wrote is blue, the player's is still red.
 */
private fun afterASkippedBlock(shown: Boolean): RemoteDrawScope.() -> Unit = {
  val flag = RemoteBoolean.createNamedRemoteBoolean("shown", shown)
  cell(0, Color.Red)
  drawConditionally(flag) { cell(1, Color.Blue) }
  cell(2, Color.Blue)
}

/** The same around an offscreen bitmap, which is then drawn. */
private val aroundAnOffscreenBitmap: RemoteDrawScope.() -> Unit = {
  val bitmap = RemoteImageBitmap.createOffscreenRemoteBitmap(CELL, CELL)
  cell(0, Color.Red)
  drawToOffscreenBitmap(bitmap) {
    drawRect(paint(Color.Red), RemoteOffset.Zero, RemoteSize(CELL.rf, CELL.rf))
    drawCircle(paint(Color.Blue), 4f.rf, RemoteOffset((CELL / 2f).rf, (CELL / 2f).rf))
  }
  cell(2, Color.Blue)
  remoteCanvas.drawBitmap(bitmap, CELL.rf, 0f.rf, (2 * CELL).rf, CELL.rf, null)
}

private fun play(onDraw: RemoteDrawScope.() -> Unit) =
  playDocument(captureCanvas(3 * CELL, CELL, onDraw), 3 * CELL, CELL)
