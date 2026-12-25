@file:Suppress("RestrictedApiAndroidX")

package ee.schimke.composeai.rcplayer.compat

import androidx.compose.remote.core.CoreDocument
import androidx.compose.remote.core.PaintContext
import androidx.compose.remote.core.RcPlatformServices
import androidx.compose.remote.core.RemoteComposeBuffer
import androidx.compose.remote.core.RemoteComposeState
import androidx.compose.remote.core.RemoteContext
import androidx.compose.remote.core.SystemClock
import androidx.compose.remote.core.operations.Theme
import androidx.compose.remote.core.operations.paint.PaintBundle
import androidx.compose.remote.core.operations.paint.PaintChangeAdapter
import de.infix.testBalloon.framework.core.testSuite
import java.io.ByteArrayInputStream
import kotlin.test.assertEquals

/**
 * A document RcCreation wrote with a default-coloured text and a light/dark rectangle, loaded and
 * painted by AndroidX's `CoreDocument`. The Swift `RemoteColorProfileFixtureTests` owns the bytes.
 */
val RccreationDefaultColourTest by testSuite {
  test("a light theme paints the light colour") {
    val document = load(FIXTURE)

    val painted = paint(document, theme = Theme.LIGHT)

    assertEquals(listOf(LIGHT_ARGB), painted.colouredRectangle())
  }

  test("a dark theme paints the dark colour") {
    val document = load(FIXTURE)

    val painted = paint(document, theme = Theme.DARK)

    assertEquals(listOf(DARK_ARGB), painted.colouredRectangle())
  }

  test("a light theme paints default text black") {
    val document = load(FIXTURE)

    val painted = paint(document, theme = Theme.LIGHT)

    assertEquals(listOf(LABEL_LIGHT_ARGB), painted.textRunColours)
  }

  test("a dark theme paints default text white") {
    val document = load(FIXTURE)

    val painted = paint(document, theme = Theme.DARK)

    assertEquals(listOf(LABEL_DARK_ARGB), painted.textRunColours)
  }
}

private const val FIXTURE = "/rccreation-default-colour.rc"
private const val DOCUMENT_SIDE = 100f

/** The fixture's `displayScale`, and the platform's default text size at that scale. */
private const val DENSITY = 1f
private const val FONT_SIZE = 14f
private const val RECTANGLE_WIDTH = 30f
private const val RECTANGLE_HEIGHT = 20f
private const val LIGHT_ARGB = 0xFF336699.toInt()
private const val DARK_ARGB = 0xFFFFCC00.toInt()

/** SwiftUI's label colour, which text takes by default. */
private const val LABEL_LIGHT_ARGB = 0xFF000000.toInt()
private const val LABEL_DARK_ARGB = 0xFFFFFFFF.toInt()

private fun load(resource: String): CoreDocument {
  val bytes =
    requireNotNull(PaintColourRecorder::class.java.getResourceAsStream(resource)) {
        "missing fixture $resource"
      }
      .use { it.readBytes() }
  val document = CoreDocument(SystemClock())
  document.initFromBuffer(RemoteComposeBuffer.fromInputStream(ByteArrayInputStream(bytes)))
  return document
}

/** What AndroidX draws for [document] in [theme]. */
private fun paint(document: CoreDocument, theme: Int): PaintColourRecorder {
  val context = StateContext(RemoteComposeState())
  val paint = PaintColourRecorder(context)
  context.mWidth = DOCUMENT_SIDE
  context.mHeight = DOCUMENT_SIDE
  context.setPaintContext(paint)
  // AndroidX's density starts as NaN, which a text size expression cannot evaluate.
  context.setDensity(DENSITY)
  document.initializeContext(context)
  // A host asks for the themed colours; only then does `paint` hand them its theme.
  document.getThemedColors()
  context.loadFloat(RemoteContext.ID_FONT_SIZE, FONT_SIZE)

  document.paint(context, theme)

  return paint
}

/** Paint colours, one for each drawn rectangle of the fixture's rectangle size. */
private fun PaintColourRecorder.colouredRectangle(): List<Int> =
  rectangles.filter { it.width == RECTANGLE_WIDTH && it.height == RECTANGLE_HEIGHT }.map { it.argb }

private data class PaintedRectangle(val width: Float, val height: Float, val argb: Int)

/** `android.graphics.Paint`'s colour until a paint operation sets one. */
private const val DEFAULT_PAINT_ARGB = 0xFF000000.toInt()

/** Records the paint colour of every rectangle and text run; other drawing calls do nothing. */
private class PaintColourRecorder(context: RemoteContext) : PaintContext(context) {
  val rectangles = mutableListOf<PaintedRectangle>()
  val textRunColours = mutableListOf<Int>()
  private var colour = DEFAULT_PAINT_ARGB
  private val savedColours = ArrayDeque<Int>()

  // PaintBundle reports its contents only through PaintChanges; only the colour is followed.
  private val changes =
    object : PaintChangeAdapter() {
      override fun setColor(color: Int) {
        colour = color
      }
    }

  override fun applyPaint(mPaintData: PaintBundle) = mPaintData.applyPaintChange(this, changes)

  /** As `AndroidPaintContext.replacePaint`: the paint is reset before the bundle applies. */
  override fun replacePaint(paintBundle: PaintBundle) {
    reset()
    applyPaint(paintBundle)
  }

  override fun savePaint() = savedColours.addLast(colour)

  override fun restorePaint() {
    colour = savedColours.removeLast()
  }

  override fun drawRect(left: Float, top: Float, right: Float, bottom: Float) {
    rectangles += PaintedRectangle(width = right - left, height = bottom - top, argb = colour)
  }

  override fun getText(textId: Int): String? = mContext.getText(textId)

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

  override fun drawCircle(centerX: Float, centerY: Float, radius: Float) = Unit

  override fun drawLine(x1: Float, y1: Float, x2: Float, y2: Float) = Unit

  override fun drawOval(left: Float, top: Float, right: Float, bottom: Float) = Unit

  override fun drawPath(id: Int, start: Float, end: Float) = Unit

  override fun drawRoundRect(
    left: Float,
    top: Float,
    right: Float,
    bottom: Float,
    radiusX: Float,
    radiusY: Float,
  ) = Unit

  override fun drawTextOnPath(textId: Int, pathId: Int, hOffset: Float, vOffset: Float) = Unit

  override fun drawTextRun(
    textId: Int,
    start: Int,
    end: Int,
    contextStart: Int,
    contextEnd: Int,
    x: Float,
    y: Float,
    rtl: Boolean,
  ) {
    textRunColours += colour
  }

  override fun drawComplexText(computedTextLayout: RcPlatformServices.ComputedTextLayout?) = Unit

  override fun drawTweenPath(
    path1Id: Int,
    path2Id: Int,
    tween: Float,
    start: Float,
    stop: Float,
  ) = Unit

  override fun tweenPath(out: Int, path1: Int, path2: Int, tween: Float) = Unit

  override fun combinePath(out: Int, path1: Int, path2: Int, operation: Byte) = Unit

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

  override fun reset() {
    colour = DEFAULT_PAINT_ARGB
  }

  override fun startGraphicsLayer(w: Int, h: Int) = Unit

  override fun setGraphicsLayer(attributes: HashMap<Int, Any>) = Unit

  override fun endGraphicsLayer() = Unit

  override fun matrixFromPath(pathId: Int, fraction: Float, vOffset: Float, flags: Int) = Unit

  override fun drawToBitmap(bitmapId: Int, mode: Int, color: Int) = Unit
}
