@file:Suppress("RestrictedApiAndroidX")

package ee.schimke.composeai.rcplayer.compat

import androidx.compose.remote.core.CoreDocument
import androidx.compose.remote.core.PaintContext
import androidx.compose.remote.core.RcPlatformServices
import androidx.compose.remote.core.RemoteComposeBuffer
import androidx.compose.remote.core.RemoteComposeState
import androidx.compose.remote.core.RemoteContext
import androidx.compose.remote.core.operations.Theme
import androidx.compose.remote.core.operations.paint.PaintBundle
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * The Swift writer's padded canvas, played by AndroidX. `RemoteCanvasSizeFixtureTests.swift` keeps
 * the fixture equal to what the writer produces.
 */
class RccreationPaddedCanvasTest {

  /** A 24x40 frame with 3 of padding leaves an 18x34 content box. */
  @Test
  fun aPaddedCanvasDrawsWithItsContentSize() {
    val drawn = paint("/rccreation-padded-canvas.rc")

    assertEquals(
      expected =
        listOf(
          Drawn.Rect(left = 0f, top = 0f, right = 18f, bottom = 34f),
          Drawn.Circle(centerX = 9f, centerY = 17f, radius = 4f),
        ),
      actual = drawn,
    )
  }

  private fun paint(resource: String): List<Drawn> {
    val buffer =
      requireNotNull(javaClass.getResourceAsStream(resource)).use {
        RemoteComposeBuffer.fromInputStream(it)
      }
    val context = StateContext(state = RemoteComposeState())
    val recorder = RecordingPaintContext(context = context)
    context.mWidth = DOCUMENT_SIDE
    context.mHeight = DOCUMENT_SIDE
    context.setPaintContext(recorder)
    CoreDocument().apply {
      initFromBuffer(buffer)
      initializeContext(context)
      paint(context, Theme.UNSPECIFIED)
    }
    return recorder.drawn
  }

  private companion object {
    const val DOCUMENT_SIDE = 100f
  }
}

private sealed interface Drawn {
  data class Rect(val left: Float, val top: Float, val right: Float, val bottom: Float) : Drawn

  data class Circle(val centerX: Float, val centerY: Float, val radius: Float) : Drawn
}

/** Records the rects and circles painted, in their canvas's coordinates; ignores the rest. */
private class RecordingPaintContext(context: RemoteContext) : PaintContext(context) {
  val drawn = mutableListOf<Drawn>()

  override fun drawRect(left: Float, top: Float, right: Float, bottom: Float) {
    drawn += Drawn.Rect(left = left, top = top, right = right, bottom = bottom)
  }

  override fun drawCircle(centerX: Float, centerY: Float, radius: Float) {
    drawn += Drawn.Circle(centerX = centerX, centerY = centerY, radius = radius)
  }

  override fun drawBitmap(
    imageId: Int,
    srcLeft: Int,
    srcTop: Int,
    srcRight: Int,
    srcBottom: Int,
    dstLeft: Int,
    dstTop: Int,
    dstRight: Int,
    dstBottom: Int,
    cdId: Int,
  ) = Unit

  override fun drawBitmap(id: Int, left: Float, top: Float, right: Float, bottom: Float) = Unit

  override fun scale(scaleX: Float, scaleY: Float) = Unit

  override fun translate(translateX: Float, translateY: Float) = Unit

  override fun drawArc(
    left: Float,
    top: Float,
    right: Float,
    bottom: Float,
    startAngle: Float,
    sweepAngle: Float,
  ) = Unit

  override fun drawSector(
    left: Float,
    top: Float,
    right: Float,
    bottom: Float,
    startAngle: Float,
    sweepAngle: Float,
  ) = Unit

  override fun drawLine(x1: Float, y1: Float, x2: Float, y2: Float) = Unit

  override fun drawOval(left: Float, top: Float, right: Float, bottom: Float) = Unit

  override fun drawPath(id: Int, start: Float, end: Float) = Unit

  override fun savePaint() = Unit

  override fun restorePaint() = Unit

  override fun replacePaint(paint: PaintBundle) = Unit

  override fun drawRoundRect(
    left: Float,
    top: Float,
    right: Float,
    bottom: Float,
    radiusX: Float,
    radiusY: Float,
  ) = Unit

  override fun drawTextOnPath(textId: Int, pathId: Int, hOffset: Float, vOffset: Float) = Unit

  override fun getTextBounds(textId: Int, start: Int, end: Int, flags: Int, bounds: FloatArray) =
    Unit

  override fun layoutComplexText(
    textId: Int,
    start: Int,
    end: Int,
    alignment: Int,
    overflow: Int,
    maxLines: Int,
    maxWidth: Float,
    maxHeight: Float,
    letterSpacing: Float,
    lineHeightAdd: Float,
    lineHeightMultiplier: Float,
    lineBreakStrategy: Int,
    hyphenationFrequency: Int,
    justificationMode: Int,
    underline: Boolean,
    strikethrough: Boolean,
    flags: Int,
  ): RcPlatformServices.ComputedTextLayout? = null

  override fun drawTextRun(
    textId: Int,
    start: Int,
    end: Int,
    contextStart: Int,
    contextEnd: Int,
    x: Float,
    y: Float,
    rtl: Boolean,
  ) = Unit

  override fun drawComplexText(layout: RcPlatformServices.ComputedTextLayout?) = Unit

  override fun drawTweenPath(
    path1Id: Int,
    path2Id: Int,
    tween: Float,
    start: Float,
    stop: Float,
  ) = Unit

  override fun tweenPath(out: Int, path1: Int, path2: Int, tween: Float) = Unit

  override fun combinePath(out: Int, path1: Int, path2: Int, operation: Byte) = Unit

  override fun applyPaint(paintData: PaintBundle) = Unit

  override fun matrixScale(scaleX: Float, scaleY: Float, centerX: Float, centerY: Float) = Unit

  override fun matrixTranslate(translateX: Float, translateY: Float) = Unit

  override fun matrixSkew(skewX: Float, skewY: Float) = Unit

  override fun matrixRotate(rotate: Float, pivotX: Float, pivotY: Float) = Unit

  override fun matrixSave() = Unit

  override fun matrixRestore() = Unit

  override fun clipRect(left: Float, top: Float, right: Float, bottom: Float) = Unit

  override fun clipPath(pathId: Int, regionOp: Int) = Unit

  override fun roundedClipRect(
    width: Float,
    height: Float,
    topStart: Float,
    topEnd: Float,
    bottomStart: Float,
    bottomEnd: Float,
  ) = Unit

  override fun reset() = Unit

  override fun startGraphicsLayer(width: Int, height: Int) = Unit

  override fun setGraphicsLayer(attributes: java.util.HashMap<Int, Any>) = Unit

  override fun endGraphicsLayer() = Unit

  override fun getText(textId: Int): String? = null

  override fun matrixFromPath(pathId: Int, fraction: Float, vOffset: Float, flags: Int) = Unit

  override fun drawToBitmap(bitmapId: Int, mode: Int, color: Int) = Unit
}
