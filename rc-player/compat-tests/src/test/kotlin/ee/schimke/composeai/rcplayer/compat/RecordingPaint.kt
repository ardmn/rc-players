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

private const val DOCUMENT_SIDE = 100f

/** AndroidX's `CoreDocument` playing the fixture at [resource], first in a 100x100 window. */
internal fun paint(resource: String): PaintSession {
  val buffer =
    requireNotNull(Drawn::class.java.getResourceAsStream(resource)).use {
      RemoteComposeBuffer.fromInputStream(it)
    }
  val context = StateContext(state = RemoteComposeState())
  val recorder = RecordingPaintContext(context = context)
  context.mWidth = DOCUMENT_SIDE
  context.mHeight = DOCUMENT_SIDE
  context.setPaintContext(recorder)
  // A new size is otherwise reached through an animation, and no time passes between frames here.
  context.setAnimationEnabled(false)
  val document =
    CoreDocument().apply {
      initFromBuffer(buffer)
      initializeContext(context)
    }
  return PaintSession(document = document, context = context, recorder = recorder)
}

/** One document and its state, painted frame by frame. */
internal class PaintSession(
  private val document: CoreDocument,
  private val context: StateContext,
  private val recorder: RecordingPaintContext,
) {
  /** Paints the next frame and returns what it drew. */
  fun frame(): List<Drawn> {
    recorder.drawn.clear()
    document.paint(context, Theme.UNSPECIFIED)
    return recorder.drawn.toList()
  }

  /** Writes the float the document names [name], as a host does. */
  fun write(name: String, value: Float) {
    context.overrideFloat(requireNotNull(context.variableIds[name]), value)
  }

  fun resize(width: Float, height: Float) {
    context.mWidth = width
    context.mHeight = height
  }
}

internal sealed interface Drawn {
  data class RoundRect(
    val left: Float,
    val top: Float,
    val right: Float,
    val bottom: Float,
    val radiusX: Float,
    val radiusY: Float,
  ) : Drawn

  data class Rect(val left: Float, val top: Float, val right: Float, val bottom: Float) : Drawn

  data class Circle(val centerX: Float, val centerY: Float, val radius: Float) : Drawn
}

/** Records the rects, round rects and circles painted, in local coordinates; ignores the rest. */
internal class RecordingPaintContext(context: RemoteContext) : PaintContext(context) {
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
  ) {
    drawn +=
      Drawn.RoundRect(
        left = left,
        top = top,
        right = right,
        bottom = bottom,
        radiusX = radiusX,
        radiusY = radiusY,
      )
  }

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

  override fun setGraphicsLayer(attributes: HashMap<Int, Any>) = Unit

  override fun endGraphicsLayer() = Unit

  override fun getText(textId: Int): String? = null

  override fun matrixFromPath(pathId: Int, fraction: Float, vOffset: Float, flags: Int) = Unit

  override fun drawToBitmap(bitmapId: Int, mode: Int, color: Int) = Unit
}
