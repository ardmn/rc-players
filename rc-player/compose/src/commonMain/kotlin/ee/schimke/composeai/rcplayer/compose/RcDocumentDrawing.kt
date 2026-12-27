package ee.schimke.composeai.rcplayer.compose

import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.paint
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.center
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.ClipOp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.ImageShader
import androidx.compose.ui.graphics.Matrix
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.PathMeasure
import androidx.compose.ui.graphics.PathOperation
import androidx.compose.ui.graphics.Shader
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.VertexMode
import androidx.compose.ui.graphics.Vertices
import androidx.compose.ui.graphics.addOutline
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Fill
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.text
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.offset
import ee.schimke.composeai.rcplayer.protocol.RcAddMesh2D
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBitmapTextMeasure
import ee.schimke.composeai.rcplayer.protocol.RcBorderModifier
import ee.schimke.composeai.rcplayer.protocol.RcClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcColorAttribute
import ee.schimke.composeai.rcplayer.protocol.RcColorExpression
import ee.schimke.composeai.rcplayer.protocol.RcColorTheme
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDataMapLookup
import ee.schimke.composeai.rcplayer.protocol.RcDebugMessage
import ee.schimke.composeai.rcplayer.protocol.RcDimensionConstraintsModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw3
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcDraw6
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmap
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapFontTextRun
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapFontTextRunOnPath
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapInt
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapScaled
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapTextAnchored
import ee.schimke.composeai.rcplayer.protocol.RcDrawMesh2D
import ee.schimke.composeai.rcplayer.protocol.RcDrawText
import ee.schimke.composeai.rcplayer.protocol.RcDrawTextAnchored
import ee.schimke.composeai.rcplayer.protocol.RcDrawTextOnCircle
import ee.schimke.composeai.rcplayer.protocol.RcDrawTextOnPath
import ee.schimke.composeai.rcplayer.protocol.RcDrawToBitmap
import ee.schimke.composeai.rcplayer.protocol.RcDrawTweenPath
import ee.schimke.composeai.rcplayer.protocol.RcDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatFunctionCall
import ee.schimke.composeai.rcplayer.protocol.RcFloatFunctionDefine
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerAttribute
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerModifier
import ee.schimke.composeai.rcplayer.protocol.RcHapticFeedback
import ee.schimke.composeai.rcplayer.protocol.RcHeightInModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcIdLookup
import ee.schimke.composeai.rcplayer.protocol.RcIdOperation
import ee.schimke.composeai.rcplayer.protocol.RcImageAttribute
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcImpulseProcess
import ee.schimke.composeai.rcplayer.protocol.RcImpulseStart
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcMatrixExpression
import ee.schimke.composeai.rcplayer.protocol.RcMatrixFromMesh2D
import ee.schimke.composeai.rcplayer.protocol.RcMatrixFromPath
import ee.schimke.composeai.rcplayer.protocol.RcMatrixVectorMath
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcParticleCompare
import ee.schimke.composeai.rcplayer.protocol.RcParticleDefine
import ee.schimke.composeai.rcplayer.protocol.RcParticleLoop
import ee.schimke.composeai.rcplayer.protocol.RcPathAppend
import ee.schimke.composeai.rcplayer.protocol.RcPathCombine
import ee.schimke.composeai.rcplayer.protocol.RcPathCommands
import ee.schimke.composeai.rcplayer.protocol.RcPathCreate
import ee.schimke.composeai.rcplayer.protocol.RcPathData
import ee.schimke.composeai.rcplayer.protocol.RcPathExpression
import ee.schimke.composeai.rcplayer.protocol.RcPathTween
import ee.schimke.composeai.rcplayer.protocol.RcPlaySound
import ee.schimke.composeai.rcplayer.protocol.RcPropertyBundleLookup
import ee.schimke.composeai.rcplayer.protocol.RcRootContentBehavior
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcShaderData
import ee.schimke.composeai.rcplayer.protocol.RcTextAttribute
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextLength
import ee.schimke.composeai.rcplayer.protocol.RcTextLookup
import ee.schimke.composeai.rcplayer.protocol.RcTextLookupInt
import ee.schimke.composeai.rcplayer.protocol.RcTextMeasure
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcTextSubtext
import ee.schimke.composeai.rcplayer.protocol.RcTextTransform
import ee.schimke.composeai.rcplayer.protocol.RcTheme
import ee.schimke.composeai.rcplayer.protocol.RcTimeAttribute
import ee.schimke.composeai.rcplayer.protocol.RcTransform2
import ee.schimke.composeai.rcplayer.protocol.RcUpdateDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWakeIn
import ee.schimke.composeai.rcplayer.protocol.RcWidthInModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcImpulsePhase
import ee.schimke.composeai.rcplayer.runtime.RcLinkedNode
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.rcFontWeight
import ee.schimke.composeai.rcplayer.runtime.roundHalfUpToInt
import ee.schimke.composeai.rcplayer.trace.RcFrameStats
import ee.schimke.composeai.rcplayer.trace.RcTraceCategory
import ee.schimke.composeai.rcplayer.trace.rcTrace
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.ceil
import kotlin.math.floor
import kotlinx.coroutines.CancellationException

internal data class RcRootTransform(
  val scaleX: Float,
  val scaleY: Float,
  val translateX: Float,
  val translateY: Float,
)

/** AndroidX CoreDocument.computeScale/computeTranslate semantics for root canvas documents. */
internal fun computeRootTransform(
  documentWidth: Float,
  documentHeight: Float,
  viewportWidth: Float,
  viewportHeight: Float,
  behavior: RcRootContentBehavior?,
): RcRootTransform {
  if (behavior?.sizing != RcRootContentBehavior.SIZING_SCALE) {
    return RcRootTransform(1f, 1f, 0f, 0f)
  }
  val widthRatio = viewportWidth / documentWidth.coerceAtLeast(1f)
  val heightRatio = viewportHeight / documentHeight.coerceAtLeast(1f)
  val scale =
    when (behavior.mode) {
      RcRootContentBehavior.SCALE_INSIDE -> minOf(1f, widthRatio, heightRatio)
      RcRootContentBehavior.SCALE_FIT -> minOf(widthRatio, heightRatio)
      RcRootContentBehavior.SCALE_FILL_WIDTH -> widthRatio
      RcRootContentBehavior.SCALE_FILL_HEIGHT -> heightRatio
      RcRootContentBehavior.SCALE_CROP -> maxOf(widthRatio, heightRatio)
      else -> 1f
    }
  val scaleX = if (behavior.mode == RcRootContentBehavior.SCALE_FILL_BOUNDS) widthRatio else scale
  val scaleY = if (behavior.mode == RcRootContentBehavior.SCALE_FILL_BOUNDS) heightRatio else scale
  val contentWidth = documentWidth * scaleX
  val contentHeight = documentHeight * scaleY
  val translateX =
    when (behavior.alignment and 0xf0) {
      RcRootContentBehavior.ALIGNMENT_HORIZONTAL_CENTER -> (viewportWidth - contentWidth) / 2f
      RcRootContentBehavior.ALIGNMENT_END -> viewportWidth - contentWidth
      else -> 0f
    }
  val translateY =
    when (behavior.alignment and 0x0f) {
      RcRootContentBehavior.ALIGNMENT_VERTICAL_CENTER -> (viewportHeight - contentHeight) / 2f
      RcRootContentBehavior.ALIGNMENT_BOTTOM -> viewportHeight - contentHeight
      else -> 0f
    }
  return RcRootTransform(scaleX, scaleY, translateX, translateY)
}

/**
 * The canvas paint, as `PaintData` operations leave it.
 *
 * [typefaces] is the host's loader, so canvas text resolves its families the way `CoreText` does —
 * a host that supplies a default face gets it on a `DrawText` as well as on a text component.
 */
internal class RcPaintState(
  val typefaces: RcTypefaceLoader = RcTypefaceLoader.Empty,
  /** Told about each text run as it is drawn; null — the default — records nothing. */
  val observer: RcDrawObserver? = null,
  /** The document's `FontData` fonts, which a `TYPEFACE` may name as `CoreText` does. */
  val documentFonts: RcDocumentFonts = RcDocumentFonts.Empty,
  /** Draws operations decoded by installed player extensions; null when none apply. */
  val extensions: RcExtensionSessions? = null,
  /** The root transform's scale this stream is drawn under; extensions size their output by it. */
  val rootScaleX: Float = 1f,
  val rootScaleY: Float = 1f,
) {
  var color: Int = 0xff000000.toInt()
  var strokeWidth: Float = 1f
  var strokeMiter: Float = Stroke.DefaultMiter
  var stroke: Boolean = false
  var strokeCap: StrokeCap = StrokeCap.Butt
  var strokeJoin: StrokeJoin = StrokeJoin.Miter
  /** The dash a `PATH_EFFECT` set, or null for solid strokes. */
  var pathEffect: PathEffect? = null
  var alpha: Float = 1f
  var blendMode: BlendMode = BlendMode.SrcOver
  var blendModeValue: Int = 3
  var brush: Brush? = null
  var baseShader: Shader? = null
  var runtimeShaderOwner: Any? = null
  var colorFilter: ColorFilter? = null
  /** How bitmaps are sampled when scaled — `FILTER_BITMAP` / `IMAGE_FILTER_QUALITY`. */
  var filterQuality: FilterQuality = FilterQuality.Low
  var textSize: Float = 16f
  /**
   * The family a `TYPEFACE` command named — a generic or a host family — or null for the default.
   * Kept as a name rather than a resolved [FontFamily] because `FONT_AXIS` may come after it in the
   * same `PaintData`, and the family has to be instanced at those axes.
   */
  var fontName: String? = null
  /** The `FontData` id a `TYPEFACE` named, or -1; see [rcPaintTypeface]. */
  var fontDataId: Int = -1
  /** The axes the last `FONT_AXIS` command set; it replaces the whole set, as AndroidX does. */
  var fontVariations: RcFontVariations? = null
  /**
   * Until a `PaintData` names a font type, the host's default face — as `CoreText` gets it.
   * Resolved per use: the host caches each family per axis set, so this is a lookup.
   */
  val fontFamily: FontFamily
    get() =
      rcResolveTypeface(
        fontName,
        fontDataId,
        documentFonts,
        typefaces,
        fontVariations,
        fontWeight.weight,
        fontStyle == FontStyle.Italic,
      )

  var fontWeight: FontWeight = FontWeight.Normal
  var fontStyle: FontStyle = FontStyle.Normal
  var fontType: Int = 0

  fun composeColor(): Color {
    val color = Color(color)
    return color.copy(alpha = color.alpha * alpha)
  }

  /**
   * The paint's alpha as an Android `Paint` applies it to a shader, brush or bitmap: the colour's
   * own alpha channel times [alpha]. `RemotePaint` writes its alpha into `COLOR` rather than a
   * separate `ALPHA`, so reading [alpha] alone drew translucent gradients and bitmaps opaque.
   */
  fun effectiveAlpha(): Float = (Color(color).alpha * alpha).coerceIn(0f, 1f)

  fun glyphPaint(): RcGlyphPaint =
    RcGlyphPaint(effectiveAlpha(), colorFilter, blendMode, filterQuality)

  fun style() =
    if (stroke) {
      Stroke(
        width = strokeWidth,
        miter = strokeMiter,
        cap = strokeCap,
        join = strokeJoin,
        pathEffect = pathEffect,
      )
    } else {
      Fill
    }
}

/**
 * The float functions a draw stream can call: those it defines itself, then any the document
 * defines elsewhere ([document]). Core resolves a `FloatFunctionCall` against the whole document,
 * and writers put definitions ahead of the layout, so a component's stream calls functions it does
 * not contain.
 */
internal class RcFloatFunctionRuntime(
  private val document: Map<Int, RcLinkedNode.Container> = emptyMap(),
) {
  val definitions = mutableMapOf<Int, RcLinkedNode.Container>()

  fun definition(id: Int): RcLinkedNode.Container? = definitions[id] ?: document[id]

  val executing = mutableSetOf<Int>()
  val shaders = mutableMapOf<Int, RcShaderData>()
}

/**
 * Runs a document's custom visibility animations: the `FloatFunctionDefine` an `AnimationSpec`
 * names with `enterFunctionId` / `exitFunctionId` for a `CUSTOM` enter or exit (remote-core alpha22
 * `AnimateMeasure.executeCustomAnimation`).
 *
 * The function is bound as core binds it — (progress, width, height, x, y, component id), the
 * position in the component's parent — and draws in its parent's space from a reset paint. Its
 * `DrawContent` draws the component, clipped to its bounds in a layer at the paint's alpha, as
 * core's `DrawContent` composites an animating component. The component is also the *active* one
 * for alpha22's component offscreen buffers: one drawn into is sized to it, and a `DrawContent`
 * while the buffer is the target paints the component into it at the buffer's origin. Each call
 * runs in an offscreen-buffer scope of its own, as core's `AnimateMeasure` does.
 */
internal class RcVisibilityFunctions(
  private var operations: List<RcLinkedNode>,
  private val state: RcPlayerState,
  private val textMeasurer: TextMeasurer,
  private val images: MutableMap<Int, ImageBitmap>,
  private val theme: Int,
  private val typefaces: RcTypefaceLoader,
  private val drawObserver: RcDrawObserver?,
  private val offscreenTargets: RcOffscreenTargetPool,
  private val captures: RcComponentCaptures? = null,
  /** The document's `FontData` fonts, which a function's paint may name as other streams do. */
  private val documentFonts: RcDocumentFonts = RcDocumentFonts.Empty,
  private val extensionSessions: RcExtensionSessions? = null,
) {
  private var definitionsCache: Map<Int, RcLinkedNode.Container>? = null

  /**
   * Looks functions up in [next] from now on: a version the player took in place (see
   * [RcPreparedDocument.stateBase]).
   */
  fun retarget(next: List<RcLinkedNode>) {
    if (next === operations) return
    operations = next
    definitionsCache = null
  }

  /** Every function the document defines, wherever it sits; found on first use. */
  val definitions: Map<Int, RcLinkedNode.Container>
    get() = definitionsCache ?: definitionsOf().also { definitionsCache = it }

  private fun definitionsOf(): Map<Int, RcLinkedNode.Container> = buildMap {
    fun collect(nodes: List<RcLinkedNode>) {
      for (node in nodes) {
        if (node !is RcLinkedNode.Container) continue
        (node.operation as? RcFloatFunctionDefine)?.let { put(it.id, node) }
        collect(node.children)
      }
    }
    collect(operations)
  }

  /** How deep each function is running: a nested component can animate with the same one. */
  private val depths = mutableMapOf<Int, Int>()

  /**
   * Draws [scope]'s component through function [functionId] at [progress], or returns false — and
   * draws nothing — when the document defines no such function, so the caller paints the component
   * as it is, as core does.
   */
  fun draw(
    scope: ContentDrawScope,
    functionId: Int,
    progress: Float,
    position: Offset,
    componentId: Int,
  ): Boolean {
    val definition = definitions[functionId] ?: return false
    val parameters = (definition.operation as RcFloatFunctionDefine).parameterIds
    val depth = depths[functionId] ?: 0
    // Core's `FloatFunctionDefine.MAX_EXECUTION_DEPTH`; past it core throws and we paint plainly.
    if (depth >= MAX_FUNCTION_DEPTH) return false
    val x = floor(position.x)
    val y = floor(position.y)
    val arguments =
      floatArrayOf(
        progress,
        ceil(position.x - x + scope.size.width),
        ceil(position.y - y + scope.size.height),
        x,
        y,
        // Core loads the component id as both an integer and a float; `setFloat` keeps both.
        componentId.toFloat(),
      )
    val bound = parameters.take(arguments.size)
    // Re-entered from a nested component's content: the outer call's arguments come back after.
    val outer =
      if (depth > 0) bound.map { state.resolve(RcFloatWord(NAN_REFERENCE or (it and ID_MASK))) }
      else null
    bound.forEachIndexed { index, id -> state.setFloat(id, arguments[index]) }
    depths[functionId] = depth + 1
    val canvas = scope.drawContext.canvas
    val paint = RcPaintState(typefaces, drawObserver, documentFonts, extensionSessions)
    canvas.save()
    canvas.translate(-position.x, -position.y)
    // Core's `AnimateMeasure` runs the function in an offscreen-buffer scope of its own, so a
    // nested component animating with this function gets its own buffers.
    offscreenTargets.pushScope()
    try {
      scope.drawOperations(
        definition.children,
        state,
        paint,
        mutableMapOf(),
        textMeasurer,
        images,
        RcFloatFunctionRuntime().also { it.definitions.putAll(definitions) },
        theme,
        filterTheme = false,
        drawContent = {
          val target = scope.drawContext.canvas
          target.save()
          target.translate(position.x, position.y)
          target.saveLayer(
            Rect(0f, 0f, scope.size.width, scope.size.height),
            Paint().apply { alpha = paint.effectiveAlpha() },
          )
          try {
            scope.drawContent()
          } finally {
            target.restore()
            target.restore()
          }
        },
        offscreenTargets = offscreenTargets,
        // The animating component is the active one: a buffer it is captured into is sized to it,
        // and core's `DrawContent` paints it there as it is, at the buffer's origin.
        active = RcActiveComponent(componentId, scope.size, drawSelf = { scope.drawContent() }),
        captures = captures,
        inFunction = true,
      )
    } finally {
      offscreenTargets.popScope(images)
      canvas.restore()
      if (depth == 0) depths.remove(functionId) else depths[functionId] = depth
      outer?.forEachIndexed { index, value -> state.setFloat(bound[index], value) }
    }
    return true
  }

  private companion object {
    const val MAX_FUNCTION_DEPTH = 16
    const val NAN_REFERENCE = 0x7fc00000
    const val ID_MASK = 0x003fffff
  }
}

/**
 * Per-draw-pass canvas routing for AndroidX's mutable bitmap targets, after core's `DrawToBitmap`.
 *
 * A declared bitmap is redirected to as it always was. A component offscreen buffer (alpha22) is
 * sized to its component first, cleared, clipped to its size and pushed as an *offscreen target*
 * with the component it captures; so is any bitmap drawn to with `MODE_COMPONENT_ID`. While one is
 * the innermost target, a function body's `DrawContent` draws that component into it
 * ([drawContent]), and `DrawToBitmap(0)` pops it and resumes the target it interrupted rather than
 * the main canvas — core's `PaintContext.pushOffscreenTarget` / `popOffscreenTarget`.
 *
 * [active] is the component whose stream this pass runs (core's `mLastComponent`), [functionDepth]
 * counts the function bodies the pass is inside: core's `DrawContent` paints the offscreen target's
 * component only when no component owns it, which in a stream is only the case in a function body.
 */
internal class RcDrawTargetState(
  private val mainCanvas: androidx.compose.ui.graphics.Canvas,
  private val mainSize: Size,
  private val images: MutableMap<Int, ImageBitmap>,
  private val offscreenTargets: RcOffscreenTargetPool,
  private val state: RcPlayerState,
  private val active: RcActiveComponent?,
  private val captures: RcComponentCaptures?,
  var functionDepth: Int = 0,
) {
  private var mainCanvasSaves = 0

  /** The component this pass draws, or -1 for the document root; see [RcExtensionDrawScope]. */
  val activeComponentId: Int
    get() = active?.componentId ?: -1

  /** An offscreen target: the component it captures, if any, and the canvas to resume. */
  private class Offscreen(
    val componentId: Int?,
    val canvas: androidx.compose.ui.graphics.Canvas,
    val size: Size,
    val clipped: Boolean,
  )

  private val offscreen = ArrayList<Offscreen>()

  /**
   * Whether [scope] draws on the main canvas, which carries the document's root transform. A
   * `DRAW_TO_BITMAP` target is a canvas of its own, in its bitmap's pixels with no root scale.
   */
  fun onMainCanvas(scope: DrawScope): Boolean = scope.drawContext.canvas === mainCanvas

  fun enter() = offscreenTargets.enterDraw()

  fun countOperation() = offscreenTargets.countDrawOperation()

  fun leave(scope: DrawScope, failed: Boolean) {
    var unwound = false
    try {
      // A stream that never returned to the main canvas still leaves every buffer unclipped.
      while (offscreen.isNotEmpty()) popOffscreen()
      if (failed) repeat(mainCanvasSaves) { mainCanvas.restore() }
      unwound = true
    } finally {
      restoreMain(scope)
      offscreenTargets.leaveDraw(failed || !unwound)
    }
  }

  fun saveCanvas(canvas: androidx.compose.ui.graphics.Canvas) {
    canvas.save()
    if (canvas === mainCanvas) mainCanvasSaves++
  }

  fun restoreCanvas(canvas: androidx.compose.ui.graphics.Canvas) {
    canvas.restore()
    if (canvas === mainCanvas && mainCanvasSaves > 0) mainCanvasSaves--
  }

  fun redirect(scope: DrawScope, operation: RcDrawToBitmap, bitmapId: Int) {
    if (bitmapId == 0) {
      if (offscreen.isNotEmpty()) {
        popOffscreen()
        offscreen.lastOrNull()?.let {
          // Back to the target this one interrupted, without clearing it.
          scope.drawContext.canvas = it.canvas
          scope.drawContext.size = it.size
          return
        }
      }
      restoreMain(scope)
      return
    }
    val byComponent = operation.mode and RcDrawToBitmap.MODE_COMPONENT_ID != 0
    var mode = operation.mode
    var color = operation.color
    // Core draws the active component unless the colour word names one the document has.
    var target = active?.componentId
    if (byComponent) {
      mode = mode and RcDrawToBitmap.MODE_COMPONENT_ID.inv()
      val named = state.resolveComponentReference(operation.color)
      if (named == active?.componentId || captures?.exists(named) == true) target = named
      color = 0
    }
    val buffer = offscreenTargets.componentBuffers[bitmapId]
    if (buffer != null) {
      val bound = ensureComponentBuffer(bitmapId, buffer, target)
      val size = Size(bound.image.width.toFloat(), bound.image.height.toFloat())
      val canvas = offscreenTargets.canvasForDraw(bound)
      redirectTo(scope, canvas, size, mode, color)
      canvas.save()
      canvas.clipRect(0f, 0f, size.width, size.height)
      offscreen += Offscreen(target, canvas, size, clipped = true)
      return
    }
    // A bitmap id the document never defined has no pixels to back a canvas. The AndroidX player
    // redirects only when the id resolves to a bitmap, so the stream keeps drawing to the target it
    // was already on rather than failing the document.
    val source = images[bitmapId] ?: return
    val canvas = offscreenTargets.canvasFor(bitmapId, source, images)
    val size = Size(source.width.toFloat(), source.height.toFloat())
    if (byComponent) offscreen += Offscreen(target, canvas, size, clipped = false)
    redirectTo(scope, canvas, size, mode, color)
  }

  /**
   * A component offscreen buffer the stream declares inline: core's `BitmapData.apply` sizes it
   * there and then, to its own component or the current target's or the active one.
   */
  fun declare(operation: RcBitmapData) {
    if (operation.encoding != RcBitmapData.ENCODING_COMPONENT_OFFSCREEN_BUFFER) return
    val buffer = offscreenTargets.componentBuffers[operation.imageId] ?: operation
    val sized = sizeFor(buffer, offscreen.lastOrNull()?.componentId ?: active?.componentId)
    if (sized != null) bind(operation.imageId, sized)
  }

  /**
   * `DrawContent`. Inside a function body, while an offscreen target captures a component, that is
   * the component to draw, into the target; anywhere else it is the stream's own content.
   */
  fun drawContent(scope: DrawScope, drawContent: (() -> Unit)?) {
    val captured = offscreen.lastOrNull()?.componentId
    if (captured == null || functionDepth == 0) {
      drawContent?.invoke()
      return
    }
    if (captured == active?.componentId) {
      active.drawSelf?.invoke()
    } else {
      captures?.draw(scope, captured)
    }
  }

  private fun ensureComponentBuffer(
    bitmapId: Int,
    buffer: RcBitmapData,
    target: Int?,
  ): RcOffscreenTargetPool.Target {
    val size = sizeFor(buffer, target)
    if (size != null) return bind(bitmapId, size)
    // Nothing to size it to: core keeps whatever the bitmap was last bound to, and has nothing to
    // draw into when it never was.
    return requireNotNull(offscreenTargets.boundComponentBuffer(bitmapId)) {
      "DrawToBitmap component offscreen buffer $bitmapId has no component to size it to"
    }
  }

  /**
   * The size core's `ensureOffscreenBitmap` gives [buffer]: its payload's component when the
   * document has it, else [fallback] — the component being drawn into it, or the active one.
   */
  private fun sizeFor(buffer: RcBitmapData, fallback: Int?): Size? {
    val named =
      buffer.offscreenComponentId.takeIf { it != 0 }?.let(state::resolveComponentReference)
    val component =
      named?.takeIf { it == active?.componentId || captures?.exists(it) == true } ?: fallback
    return when {
      component == null -> null
      component == active?.componentId -> active.size
      else -> captures?.size(component)?.let { Size(it.width.toFloat(), it.height.toFloat()) }
    }
  }

  private fun bind(bitmapId: Int, size: Size): RcOffscreenTargetPool.Target {
    // Core's `ensureOffscreenBitmap`: whole pixels covering the component, at least one each way.
    val width = ceil(size.width).toInt().coerceAtLeast(1)
    val height = ceil(size.height).toInt().coerceAtLeast(1)
    require(width <= MAX_OFFSCREEN_DIMENSION && height <= MAX_OFFSCREEN_DIMENSION) {
      "Dimension of image is invalid ${width}x$height"
    }
    return offscreenTargets.componentBuffer(bitmapId, width, height, images)
  }

  private fun redirectTo(
    scope: DrawScope,
    canvas: androidx.compose.ui.graphics.Canvas,
    size: Size,
    mode: Int,
    color: Int,
  ) {
    scope.drawContext.canvas = canvas
    scope.drawContext.size = size
    if (mode and RcDrawToBitmap.MODE_NO_INITIALIZE == 0) {
      canvas.drawRect(
        0f,
        0f,
        size.width,
        size.height,
        Paint().apply {
          this.color = Color(color)
          blendMode = BlendMode.Src
        },
      )
    }
  }

  private fun popOffscreen() {
    val popped = offscreen.removeAt(offscreen.lastIndex)
    if (popped.clipped) popped.canvas.restore()
  }

  private fun restoreMain(scope: DrawScope) {
    scope.drawContext.canvas = mainCanvas
    scope.drawContext.size = mainSize
  }

  private companion object {
    /** Core's `Limits.MAX_IMAGE_DIMENSION`. */
    const val MAX_OFFSCREEN_DIMENSION = 8000
  }
}

internal fun DrawScope.drawOperations(
  operations: List<RcLinkedNode>,
  state: RcPlayerState,
  paint: RcPaintState,
  computedPaths: MutableMap<Int, Path>,
  textMeasurer: TextMeasurer,
  images: MutableMap<Int, ImageBitmap>,
  functions: RcFloatFunctionRuntime,
  requestedTheme: Int,
  filterTheme: Boolean,
  drawContent: (() -> Unit)? = null,
  offscreenTargets: RcOffscreenTargetPool? = null,
  targets: RcDrawTargetState? = null,
  active: RcActiveComponent? = null,
  captures: RcComponentCaptures? = null,
  inFunction: Boolean = false,
) {
  val activeTargets =
    targets
      ?: RcDrawTargetState(
        drawContext.canvas,
        drawContext.size,
        images,
        requireNotNull(offscreenTargets) { "Top-level drawing requires an offscreen target pool" },
        state,
        active,
        captures,
        functionDepth = if (inFunction) 1 else 0,
      )
  if (targets == null) activeTargets.enter()
  state.beginPaint()
  var completed = false
  try {
    drawOperationsRouted(
      operations,
      state,
      paint,
      computedPaths,
      textMeasurer,
      images,
      functions,
      requestedTheme,
      filterTheme,
      drawContent,
      activeTargets,
    )
    completed = true
  } catch (limit: RcDrawOperationLimitExceeded) {
    // Unwind to the canvas that started this frame: it stops here, undrawn past the budget, and
    // the host is told; an enclosing canvas (DrawContent) runs out on its next operation in turn.
    if (targets != null) throw limit
    state.reportPlaybackFailure(DRAW_OPERATION_LIMIT_MESSAGE, limit)
  } catch (invalid: RuntimeException) {
    // Data the document carries that this player cannot draw (an unknown paint command, a font or
    // shader it never declared) stops this frame the same way, instead of failing the host's draw.
    if (targets != null || invalid is CancellationException) throw invalid
    state.reportPlaybackFailure(
      invalid.message ?: invalid::class.simpleName ?: "Invalid document",
      invalid,
    )
  } finally {
    state.endPaint()
    if (targets == null) {
      activeTargets.leave(this, failed = !completed)
      // Extensions learn which content to keep after one complete drawing of this stream.
      paint.extensions?.endPass(activeTargets.activeComponentId)
    }
  }
}

/**
 * The containers that belong to a layout tree: components and their content wrappers. Drawn from
 * the operation stream, they have no root around them (see [drawOperationsRouted]).
 */
private val UNROOTED_LAYOUT_CONTAINERS: Set<Int> =
  setOf(
    RcOpcodes.LAYOUT_ROOT,
    RcOpcodes.LAYOUT_CONTENT,
    RcOpcodes.LAYOUT_CANVAS_CONTENT,
    RcOpcodes.LAYOUT_CUSTOM,
    RcOpcodes.LAYOUT_BOX,
    RcOpcodes.LAYOUT_TEXT_INPUT,
    RcOpcodes.LAYOUT_ROW,
    RcOpcodes.LAYOUT_COLUMN,
    RcOpcodes.LAYOUT_STATE,
    RcOpcodes.LAYOUT_FLOW,
    RcOpcodes.LAYOUT_COLLAPSIBLE_ROW,
    RcOpcodes.LAYOUT_COLLAPSIBLE_COLUMN,
    RcOpcodes.LAYOUT_CANVAS,
    RcOpcodes.LAYOUT_FIT_BOX,
    RcOpcodes.LAYOUT_IMAGE,
    RcOpcodes.LAYOUT_RC_DOC,
    RcOpcodes.LAYOUT_TEXT,
    RcOpcodes.CORE_TEXT,
  )

/**
 * Containers that draw nothing outside a layout pass: the event modifiers, which an unrooted
 * component never receives a touch through, and `LayoutCompute`, which only a layout pass runs.
 */
private val UNROOTED_INERT_CONTAINERS: Set<Int> =
  setOf(
    RcOpcodes.LAYOUT_COMPUTE,
    RcOpcodes.MODIFIER_CLICK,
    RcOpcodes.MODIFIER_MULTI_CLICK,
    RcOpcodes.MODIFIER_TOUCH_DOWN,
    RcOpcodes.MODIFIER_TOUCH_UP,
    RcOpcodes.MODIFIER_TOUCH_CANCEL,
    RcOpcodes.MODIFIER_SCROLL,
  )

/**
 * Paints a component that has no `RootLayoutComponent` around it the way AndroidX's
 * `Component.paint` and `LayoutComponent.paintingComponent` do when no layout pass ever placed it
 * (remote-core 1.0.0-alpha25):
 * - A component its visibility modifier makes anything but visible paints nothing.
 * - The canvas is saved, and restored once the whole component has painted, so nothing its
 *   modifiers or content do to the canvas leaks out.
 * - It sits at its origin, (0, 0), at the size `inflate()` gives it from its own modifiers
 *   ([rcUnrootedSize]). A graphics layer of that size wraps the rest ([withUnrootedGraphicsLayer]).
 * - Its modifiers paint in wire order ([drawUnrootedModifiers]), as `ComponentModifiers.paint`
 *   paints them, against that size.
 * - A `CanvasOperations` block draws next, at the component's full bounds, and the component's
 *   content draws where the block's `DrawContent` does. AndroidX's writer attaches the block to the
 *   component whether it sits among the component's own operations or inside its
 *   `LayoutComponentContent` ([rcUnrootedCanvasOperations], the same choice the layout tree makes).
 *   With no block, the content draws after the modifiers.
 * - The content is the component's own content operations and child components, inset by its
 *   padding. An `ImageLayout` draws its bitmap instead, scaled into its padded size as
 *   `ImageLayout.paintingComponent` scales it. A text draws no glyphs: AndroidX only takes up its
 *   string in a measure pass, which never ran.
 *
 * A clip clips pixels, not execution, so content under an empty clip still runs: a paint change
 * inside it carries over to later drawing.
 */
private fun DrawScope.drawUnrootedComponent(
  node: RcLinkedNode.Container,
  state: RcPlayerState,
  images: Map<Int, ImageBitmap>,
  draw: DrawScope.(List<RcLinkedNode>, (() -> Unit)?) -> Unit,
) {
  val operation = node.operation
  val children = node.children
  val modifiers = children.mapNotNull { (it as? RcLinkedNode.Operation)?.operation }
  val visibility = modifiers.lastOrNull { it is RcVisibilityModifier } as RcVisibilityModifier?
  if (visibility != null && androidXVisibility(state.integer(visibility.visibilityId) ?: 0) != 1) {
    return
  }
  val paddings = modifiers.filterIsInstance<RcPaddingModifier>()
  fun px(word: RcFloatWord) = state.dpTypedPixels(state.resolve(word), this)
  val left = paddings.sumOf { px(it.left).toDouble() }.toFloat()
  val top = paddings.sumOf { px(it.top).toDouble() }.toFloat()
  val right = paddings.sumOf { px(it.right).toDouble() }.toFloat()
  val bottom = paddings.sumOf { px(it.bottom).toDouble() }.toFloat()
  val size = rcUnrootedSize(modifiers, state)
  // Saved on the canvas the component starts on: content may redirect into an offscreen target,
  // but the component's own save belongs to the canvas it was painted on.
  val canvas = drawContext.canvas
  canvas.save()
  try {
    withUnrootedGraphicsLayer(modifiers, size, state) {
      drawUnrootedModifiers(modifiers, size, state)
      val content: () -> Unit = {
        translate(left, top) {
          when (operation) {
            is RcImageLayout ->
              drawUnrootedImage(
                operation,
                images,
                state,
                Size(size.width - left - right, size.height - top - bottom),
              )
            // `TextLayout.paintingComponent` and `CoreText`'s stop at a string no measure pass took
            // up; their modifiers have painted.
            is RcTextLayout,
            is RcCoreText -> Unit
            else -> draw(rcUnrootedContent(node), null)
          }
        }
      }
      // The leaf kinds paint themselves and draw no `CanvasOperations` block.
      val canvasOperations =
        if (operation is RcImageLayout || operation is RcTextLayout || operation is RcCoreText) null
        else rcUnrootedCanvasOperations(node)
      if (canvasOperations != null) draw(canvasOperations.children, content) else content()
    }
  } finally {
    canvas.restore()
  }
}

/**
 * The `CanvasOperations` block AndroidX attaches to a component as its draw-content operations: the
 * last one among its own operations or inside its `LayoutComponentContent`, as the layout tree's
 * `canvasOperations` chooses it.
 */
private fun rcUnrootedCanvasOperations(node: RcLinkedNode.Container): RcLinkedNode.Container? {
  val own = node.children.filterIsInstance<RcLinkedNode.Container>()
  val wrapped =
    own
      .filter { it.operation is RcLayoutContent }
      .flatMap { it.children.filterIsInstance<RcLinkedNode.Container>() }
  return (own + wrapped).lastOrNull { it.operation.opcode == RcOpcodes.CANVAS_OPERATIONS }
}

/**
 * A component's content, in wire order: the operations it holds that are not modifiers (so a
 * `CanvasContent` met on its own is all content), its `LayoutComponentContent` wrappers flattened
 * into their operations and child components, and the child components it holds directly. The
 * modifiers have painted, and the `CanvasOperations` block is drawn around the content, not in it.
 */
private fun rcUnrootedContent(node: RcLinkedNode.Container): List<RcLinkedNode> =
  node.children.flatMap { child ->
    when {
      child is RcLinkedNode.Operation ->
        if (child.operation.opcode in UNROOTED_MODIFIER_OPCODES) emptyList() else listOf(child)
      child !is RcLinkedNode.Container -> listOf(child)
      child.operation is RcLayoutContent -> child.children.filterNot { it.isCanvasOperations() }
      child.isCanvasOperations() -> emptyList()
      else -> listOf(child)
    }
  }

/**
 * The modifiers AndroidX keeps in `ComponentModifiers`: they paint before the content, not in it.
 */
private val UNROOTED_MODIFIER_OPCODES =
  setOf(
    RcOpcodes.MODIFIER_WIDTH,
    RcOpcodes.MODIFIER_HEIGHT,
    RcOpcodes.MODIFIER_PADDING,
    RcOpcodes.MODIFIER_CLIP_RECT,
    RcOpcodes.MODIFIER_ROUNDED_CLIP_RECT,
    RcOpcodes.MODIFIER_BACKGROUND,
    RcOpcodes.MODIFIER_BORDER,
    RcOpcodes.MODIFIER_OFFSET,
    RcOpcodes.MODIFIER_ZINDEX,
    RcOpcodes.MODIFIER_WIDTH_IN,
    RcOpcodes.MODIFIER_HEIGHT_IN,
    RcOpcodes.MODIFIER_DIMENSION_CONSTRAINTS,
    RcOpcodes.MODIFIER_COLLAPSIBLE_PRIORITY,
    RcOpcodes.MODIFIER_ALIGN_BY,
    RcOpcodes.MODIFIER_CLICK,
    RcOpcodes.MODIFIER_MULTI_CLICK,
    RcOpcodes.MODIFIER_TOUCH_DOWN,
    RcOpcodes.MODIFIER_TOUCH_UP,
    RcOpcodes.MODIFIER_TOUCH_CANCEL,
    RcOpcodes.MODIFIER_RIPPLE,
    RcOpcodes.MODIFIER_MARQUEE,
    RcOpcodes.MODIFIER_SCROLL,
    RcOpcodes.MODIFIER_VISIBILITY,
    RcOpcodes.MODIFIER_GRAPHICS_LAYER,
  )

/**
 * `ImageLayout.paintingComponent`: the bitmap scaled into the component's padded size by AndroidX's
 * `ImageScaling` ([computeImageScaling]), clipped to that size, at the layout's alpha.
 */
private fun DrawScope.drawUnrootedImage(
  operation: RcImageLayout,
  images: Map<Int, ImageBitmap>,
  state: RcPlayerState,
  size: Size,
) {
  clipRect(0f, 0f, size.width, size.height) {
    val image = images[operation.bitmapId] ?: return@clipRect
    val scaled =
      computeImageScaling(
        0f,
        0f,
        image.width.toFloat(),
        image.height.toFloat(),
        0f,
        0f,
        size.width,
        size.height,
        operation.scaleType,
        1f,
      ) ?: return@clipRect
    drawImage(
      image,
      srcOffset = IntOffset.Zero,
      srcSize = IntSize(image.width, image.height),
      dstOffset = IntOffset(scaled.left.toInt(), scaled.top.toInt()),
      dstSize = IntSize((scaled.right - scaled.left).toInt(), (scaled.bottom - scaled.top).toInt()),
      alpha = state.resolve(operation.alpha).coerceIn(0f, 1f),
    )
  }
}

/**
 * AndroidX's `startGraphicsLayer(width, height)`, `setGraphicsLayer` and `endGraphicsLayer` around
 * a component, for the attributes a canvas can apply: scale and Z rotation about the transform
 * origin, translation, and alpha. A camera rotation about X or Y, a shadow and a blur need a render
 * node; they are not applied.
 */
private fun DrawScope.withUnrootedGraphicsLayer(
  modifiers: List<RcOperation>,
  size: Size,
  state: RcPlayerState,
  block: DrawScope.() -> Unit,
) {
  val layer = modifiers.lastOrNull { it is RcGraphicsLayerModifier } as RcGraphicsLayerModifier?
  if (layer == null) {
    block()
    return
  }
  val attributes = layer.attributes.associateBy { it.index }
  fun float(index: Int, default: Float): Float =
    when (val attribute = attributes[index]) {
      is RcGraphicsLayerAttribute.FloatValue -> state.resolve(attribute.value)
      else -> default
    }
  val scaleX = float(RcGraphicsLayerModifier.SCALE_X, 1f)
  val scaleY = float(RcGraphicsLayerModifier.SCALE_Y, 1f)
  val rotation = float(RcGraphicsLayerModifier.ROTATION_Z, 0f)
  val pivotX = float(RcGraphicsLayerModifier.TRANSFORM_ORIGIN_X, 0f) * size.width
  val pivotY = float(RcGraphicsLayerModifier.TRANSFORM_ORIGIN_Y, 0f) * size.height
  val translationX = float(RcGraphicsLayerModifier.TRANSLATION_X, 0f)
  val translationY = float(RcGraphicsLayerModifier.TRANSLATION_Y, 0f)
  val alpha = float(RcGraphicsLayerModifier.ALPHA, 1f).coerceIn(0f, 1f)
  val canvas = drawContext.canvas
  canvas.save()
  try {
    canvas.translate(translationX + pivotX, translationY + pivotY)
    canvas.rotate(rotation)
    canvas.scale(scaleX, scaleY)
    canvas.translate(-pivotX, -pivotY)
    if (alpha < 1f) {
      canvas.saveLayer(
        androidx.compose.ui.geometry.Rect(-1e6f, -1e6f, 1e6f, 1e6f),
        Paint().apply { this.alpha = alpha },
      )
      try {
        block()
      } finally {
        canvas.restore()
      }
    } else block()
  } finally {
    canvas.restore()
  }
}

/**
 * The size AndroidX's `LayoutComponent.inflate()` gives a component before any layout pass:
 * `computeModifierDefinedWidth(isMin = true)`. That is the padding met before the width modifier,
 * plus an exact width (a fill counts as 0), raised to a `widthIn` minimum; the same holds for the
 * height. An unsized component is 0 by 0.
 */
private fun DrawScope.rcUnrootedSize(modifiers: List<RcOperation>, state: RcPlayerState): Size {
  fun px(word: RcFloatWord) = state.dpTypedPixels(state.resolve(word), this)
  fun exact(type: Int, value: RcFloatWord): Float =
    when (type) {
      RcDimensionType.EXACT -> px(value)
      RcDimensionType.EXACT_DP -> state.resolve(value) * density
      else -> 0f
    }
  // `computeModifierDefinedWidth` reads the first width modifier and the paddings before it (all
  // of them, with no width modifier); `inflate` hands that modifier the last `widthIn` or
  // horizontal `DimensionConstraints` as its minimum.
  var widthIn: Float? = null
  var heightIn: Float? = null
  modifiers.forEach { operation ->
    when (operation) {
      is RcWidthInModifier -> widthIn = px(operation.minimum)
      is RcHeightInModifier -> heightIn = px(operation.minimum)
      is RcDimensionConstraintsModifier ->
        when (operation.type) {
          RcDimensionConstraintsModifier.HORIZONTAL,
          RcDimensionConstraintsModifier.REQUIRED_HORIZONTAL -> widthIn = px(operation.minimum)
          RcDimensionConstraintsModifier.VERTICAL,
          RcDimensionConstraintsModifier.REQUIRED_VERTICAL -> heightIn = px(operation.minimum)
          else -> Unit
        }
      else -> Unit
    }
  }
  fun along(
    isDimension: (RcOperation) -> Boolean,
    value: (RcOperation) -> Float,
    padding: (RcPaddingModifier) -> Float,
    minimum: Float?,
  ): Float {
    var pad = 0f
    for (operation in modifiers) {
      if (isDimension(operation)) {
        val size = value(operation)
        return pad + if (minimum != null) maxOf(size, minimum) else size
      }
      if (operation is RcPaddingModifier) pad += padding(operation)
    }
    return pad
  }
  val width =
    along(
      { it is RcWidthModifier },
      { (it as RcWidthModifier).let { w -> exact(w.type, w.value) } },
      { px(it.left) + px(it.right) },
      widthIn,
    )
  val height =
    along(
      { it is RcHeightModifier },
      { (it as RcHeightModifier).let { h -> exact(h.type, h.value) } },
      { px(it.top) + px(it.bottom) },
      heightIn,
    )
  return Size(width, height)
}

/**
 * AndroidX's `ComponentModifiers.paint` for a component no layout pass placed: each modifier in
 * wire order, a padding translating the ones after it and shrinking the size the decorators after
 * it are laid out to (`ComponentModifiers.layout`), the paddings backed out at the end. An offset
 * translates and a clip clips for the rest of the component, inside its saved canvas. Click, touch
 * and ripple modifiers only draw a ripple once a touch reaches them, which never happens here.
 */
private fun DrawScope.drawUnrootedModifiers(
  modifiers: List<RcOperation>,
  size: Size,
  state: RcPlayerState,
) {
  fun px(word: RcFloatWord) = state.dpTypedPixels(state.resolve(word), this)
  val canvas = drawContext.canvas
  var tx = 0f
  var ty = 0f
  var width = size.width
  var height = size.height
  modifiers.forEach { operation ->
    when (operation) {
      is RcPaddingModifier -> {
        val l = px(operation.left)
        val t = px(operation.top)
        canvas.translate(l, t)
        tx += l
        ty += t
        width -= l + px(operation.right)
        height -= t + px(operation.bottom)
      }
      is RcOffsetModifier -> canvas.translate(px(operation.x), px(operation.y))
      is RcClipRectModifier -> canvas.clipRect(0f, 0f, width, height)
      is RcRoundedClipRectModifier -> {
        val outline =
          RcCornerClipShape(
              topLeft = px(operation.topStart),
              topRight = px(operation.topEnd),
              bottomRight = px(operation.bottomEnd),
              bottomLeft = px(operation.bottomStart),
            )
            .createOutline(
              Size(width.coerceAtLeast(0f), height.coerceAtLeast(0f)),
              layoutDirection,
              this,
            )
        canvas.clipPath(androidx.compose.ui.graphics.Path().apply { addOutline(outline) })
      }
      is RcBackgroundModifier ->
        if (width > 0f && height > 0f) drawRcBackground(operation, state, Size(width, height))
      is RcBorderModifier ->
        if (width > 0f && height > 0f) drawRcBorder(operation, state, this, Size(width, height))
      else -> Unit
    }
  }
  canvas.translate(-tx, -ty)
}

private fun RcLinkedNode.isCanvasOperations(): Boolean =
  this is RcLinkedNode.Container && operation.opcode == RcOpcodes.CANVAS_OPERATIONS

private fun DrawScope.drawOperationsRouted(
  operations: List<RcLinkedNode>,
  state: RcPlayerState,
  paint: RcPaintState,
  computedPaths: MutableMap<Int, Path>,
  textMeasurer: TextMeasurer,
  images: MutableMap<Int, ImageBitmap>,
  functions: RcFloatFunctionRuntime,
  requestedTheme: Int,
  filterTheme: Boolean,
  drawContent: (() -> Unit)?,
  targets: RcDrawTargetState,
) {
  var currentTheme = RcTheme.UNSPECIFIED
  val stats = RcFrameStats.current
  for (operationIndex in operations.indices) {
    val node = operations[operationIndex]
    targets.countOperation()
    if (stats != null) stats.opsExecuted++
    if (node is RcLinkedNode.Container) {
      val functionDefinition = node.operation as? RcFloatFunctionDefine
      if (functionDefinition != null) {
        functions.definitions[functionDefinition.id] = node
        continue
      }
      if (!filterTheme || isThemeVisible(requestedTheme, currentTheme)) {
        when (node.operation.opcode) {
          RcOpcodes.CANVAS_OPERATIONS ->
            drawOperations(
              node.children,
              state,
              paint,
              computedPaths,
              textMeasurer,
              images,
              functions,
              requestedTheme,
              filterTheme = false,
              drawContent = drawContent,
              targets = targets,
            )
          RcOpcodes.RUN_ACTION -> state.executeRunAction(node.children)
          RcOpcodes.CONDITIONAL_OPERATIONS -> {
            val conditional = node.operation as RcConditionalOperations
            val holds = state.evaluateConditional(conditional)
            paint.observer?.onConditional(
              RcBranch(
                conditional,
                state.resolve(conditional.left),
                state.resolve(conditional.right),
                holds,
              ),
            )
            if (holds) {
              drawOperations(
                node.children,
                state,
                paint,
                computedPaths,
                textMeasurer,
                images,
                functions,
                requestedTheme,
                filterTheme = false,
                drawContent = drawContent,
                targets = targets,
              )
            }
          }
          RcOpcodes.LOOP_START -> {
            val loop = node.operation as RcLoopOperation
            state.forEachLoopValue(loop) {
              targets.countOperation()
              if (stats != null) stats.opsExecuted++
              drawOperations(
                node.children,
                state,
                paint,
                computedPaths,
                textMeasurer,
                images,
                functions,
                requestedTheme,
                filterTheme = false,
                drawContent = drawContent,
                targets = targets,
              )
            }
          }
          RcOpcodes.PARTICLE_LOOP -> {
            val loop = node.operation as RcParticleLoop
            state.forEachParticle(loop) {
              drawOperations(
                node.children,
                state,
                paint,
                computedPaths,
                textMeasurer,
                images,
                functions,
                requestedTheme,
                filterTheme = false,
                drawContent = drawContent,
                targets = targets,
              )
            }
          }
          RcOpcodes.PARTICLE_COMPARE -> {
            val comparison = node.operation as RcParticleCompare
            state.compareParticles(comparison) {
              drawOperations(
                node.children,
                state,
                paint,
                computedPaths,
                textMeasurer,
                images,
                functions,
                requestedTheme,
                filterTheme = false,
                drawContent = drawContent,
                targets = targets,
              )
            }
          }
          RcOpcodes.IMPULSE_START -> {
            val impulse = node.operation as RcImpulseStart
            val process =
              (node.children.lastOrNull() as? RcLinkedNode.Container)?.takeIf {
                it.operation === RcImpulseProcess
              }
            when (state.evaluateImpulse(impulse)) {
              RcImpulsePhase.INITIALIZE ->
                drawOperations(
                  if (process == null) node.children else node.children.dropLast(1),
                  state,
                  paint,
                  computedPaths,
                  textMeasurer,
                  images,
                  functions,
                  requestedTheme,
                  filterTheme = false,
                  drawContent = drawContent,
                  targets = targets,
                )
              RcImpulsePhase.PROCESS ->
                process?.let {
                  drawOperations(
                    it.children,
                    state,
                    paint,
                    computedPaths,
                    textMeasurer,
                    images,
                    functions,
                    requestedTheme,
                    filterTheme = false,
                    drawContent = drawContent,
                    targets = targets,
                  )
                }
              RcImpulsePhase.WAITING,
              RcImpulsePhase.IDLE -> Unit
            }
          }
          RcOpcodes.IMPULSE_PROCESS ->
            drawOperations(
              node.children,
              state,
              paint,
              computedPaths,
              textMeasurer,
              images,
              functions,
              requestedTheme,
              filterTheme = false,
              drawContent = drawContent,
              targets = targets,
            )
          // A component or content container met while drawing the operation
          // stream has no `RootLayoutComponent` around it: a layout document never draws its root
          // here. AndroidX still applies it in its paint loop with no layout pass: at the origin
          // and its modifier-defined size (see [drawUnrootedComponent]).
          in UNROOTED_LAYOUT_CONTAINERS ->
            drawUnrootedComponent(node, state, images) { children, content ->
              drawOperations(
                children,
                state,
                paint,
                computedPaths,
                textMeasurer,
                images,
                functions,
                requestedTheme,
                filterTheme = false,
                drawContent = content,
                targets = targets,
              )
            }
          // An event modifier's actions run only when a touch reaches it through the root, which
          // an unrooted one never gets (AndroidX's paint of it draws only a ripple, which needs
          // that touch too), and only a layout pass runs a `LayoutCompute`.
          in UNROOTED_INERT_CONTAINERS -> Unit
          else -> error("Container opcode ${node.operation.opcode} is not renderable")
        }
      }
      continue
    }
    val operation = (node as RcLinkedNode.Operation).operation
    if (operation is RcTheme) {
      currentTheme = operation.theme
      continue
    }
    if (filterTheme && !isThemeVisible(requestedTheme, currentTheme)) continue
    if (stats != null && operation.opcode in DRAW_COMMAND_OPCODES) stats.drawCommands++
    when (operation) {
      is RcPaintData -> applyPaint(operation, paint, state, images, functions.shaders)
      is RcDraw4 -> draw4(operation, paint, state)
      is RcDraw3 -> draw3(operation, paint, state)
      is RcDraw6 -> draw6(operation, paint, state)
      is RcTransform2 -> transform2(operation, state)
      is RcIdOperation -> drawIdOperation(operation, paint, state, computedPaths)
      is RcPathTween ->
        tweenPathData(
            operation.outId,
            operation.path1Id,
            operation.path2Id,
            state.resolve(operation.tween),
            state,
          )
          ?.let { state.setPath(operation.outId, it) }
      is RcPathCreate ->
        state.setPath(
          operation.id,
          RcPathData(
            operation.id,
            listOf(
              RcFloatWord(0x7fc00000 or RcPathCommands.MOVE),
              operation.startX,
              operation.startY,
            ),
          ),
        )
      is RcPathAppend -> {
        val firstCommand = operation.words.firstOrNull()?.referencedId
        if (firstCommand == RcPathCommands.RESET) {
          state.setPath(operation.id, RcPathData(operation.id, emptyList()))
        } else {
          val existing = state.path(operation.id)
          state.setPath(
            operation.id,
            RcPathData(
              existing?.idAndWinding ?: operation.id,
              existing.orEmptyWords() + operation.words,
            ),
          )
        }
      }
      is RcPathCombine -> {
        val first = pathForId(operation.path1Id, state, computedPaths)
        val second = pathForId(operation.path2Id, state, computedPaths)
        val pathOperation =
          when (operation.operation) {
            0 -> PathOperation.Difference
            1 -> PathOperation.Intersect
            2 -> PathOperation.ReverseDifference
            3 -> PathOperation.Union
            4 -> PathOperation.Xor
            else -> error("Unknown AndroidX path operation ${operation.operation}")
          }
        computedPaths[operation.outId] = Path().apply { op(first, second, pathOperation) }
      }
      is RcPathExpression -> state.applyPathExpression(operation)
      is RcFloatExpression -> state.applyFloatExpression(operation)
      is RcMatrixFromPath -> applyMatrixFromPath(operation, state, computedPaths)
      is RcMatrixVectorMath -> state.applyMatrixVectorMath(operation)
      is RcMatrixExpression -> state.applyMatrixExpression(operation)
      is RcTextMerge,
      is RcTextLength,
      is RcTextSubtext -> state.applyTextOperation(operation)
      is RcTextTransform -> state.applyTextOperation(operation)
      is RcTextFromFloat -> state.applyTextOperation(operation)
      is RcTextLookup -> state.applyTextOperation(operation)
      is RcTextLookupInt -> state.applyTextOperation(operation)
      is RcDataMapLookup -> state.applyDataOperation(operation)
      is RcIdLookup -> state.applyDataOperation(operation)
      is RcPropertyBundleLookup -> state.applyDataOperation(operation)
      is RcDynamicFloatList -> state.applyDataOperation(operation)
      is RcUpdateDynamicFloatList -> state.applyDataOperation(operation)
      is RcFloatFunctionCall -> {
        val definition =
          requireNotNull(functions.definition(operation.functionId)) {
            "Missing float function ${operation.functionId}"
          }
        val descriptor = definition.operation as RcFloatFunctionDefine
        require(operation.arguments.size <= descriptor.parameterIds.size) {
          "Float function ${operation.functionId} received ${operation.arguments.size} arguments " +
            "for ${descriptor.parameterIds.size} parameters"
        }
        require(functions.executing.add(operation.functionId)) {
          "Recursive float function ${operation.functionId} is not allowed"
        }
        targets.functionDepth++
        try {
          operation.arguments.forEachIndexed { index, argument ->
            state.setFloat(descriptor.parameterIds[index], state.resolve(argument))
          }
          drawOperations(
            definition.children,
            state,
            paint,
            computedPaths,
            textMeasurer,
            images,
            functions,
            requestedTheme,
            filterTheme = false,
            drawContent = drawContent,
            targets = targets,
          )
        } finally {
          targets.functionDepth--
          functions.executing.remove(operation.functionId)
        }
      }
      is RcImageAttribute -> {
        // A URL or file bitmap's declared size is a placeholder until the image arrives.
        images[operation.imageId]?.let {
          state.setLoadedImageSize(operation.imageId, it.width, it.height)
        }
        state.applyImageAttribute(operation)
      }
      is RcColorAttribute -> state.applyColorAttribute(operation)
      is RcColorExpression -> state.applyColorExpression(operation)
      is RcColorTheme -> state.applyColorTheme(operation, requestedTheme)
      is RcIntegerExpression -> state.applyIntegerExpression(operation)
      is RcHapticFeedback -> state.performHapticFeedback(operation)
      is RcPlaySound -> state.playSound(operation)
      is RcTimeAttribute -> state.applyTimeAttribute(operation)
      is RcWakeIn -> state.requestWakeIn(operation)
      // Re-seeds on every paint, as in the View player; an impulse around it seeds once.
      is RcParticleDefine -> state.seedParticles(operation)
      is RcDebugMessage -> state.emitDebugMessage(operation)
      is RcDrawText -> drawTextOperation(operation, state, paint, textMeasurer)
      is RcDrawTextAnchored -> drawTextAnchored(operation, state, paint, textMeasurer)
      is RcDrawTextOnPath -> drawTextOnPath(operation, state, paint, computedPaths, textMeasurer)
      is RcDrawTextOnCircle -> drawTextOnCircle(operation, state, paint, textMeasurer)
      is RcDrawBitmap -> drawBitmap(operation, state, paint, images)
      is RcDrawBitmapInt -> drawBitmapInt(operation, state, paint, images)
      is RcDrawBitmapScaled -> drawBitmapScaled(operation, state, paint, images)
      is RcDrawBitmapFontTextRun ->
        drawBitmapFontTextRun(operation, state, images, paint.glyphPaint())
      is RcDrawBitmapFontTextRunOnPath ->
        drawBitmapFontTextOnPath(
          operation,
          pathForId(resolveBitmapFontPathId(operation.pathId, state), state, computedPaths),
          state,
          images,
          paint.glyphPaint(),
        )
      is RcDrawBitmapTextAnchored ->
        drawAnchoredBitmapText(operation, state, images, paint.glyphPaint())
      is RcBitmapTextMeasure -> applyBitmapTextMeasure(operation, state)
      is RcTextMeasure -> measureTextOperation(operation, state, paint, textMeasurer)
      is RcTextAttribute ->
        measureTextOperation(
          operation.outId,
          operation.textId,
          operation.type,
          state,
          paint,
          textMeasurer,
        )
      is RcDrawTweenPath -> drawTweenPath(operation, paint, state)
      is RcDrawToBitmap -> targets.redirect(this, operation, state.drawId(operation.bitmapId))
      is RcBitmapData -> targets.declare(operation)
      is RcShaderData -> functions.shaders[operation.shaderId] = operation
      is RcAddMesh2D -> state.applyAddMesh2D(operation)
      is RcDrawMesh2D -> drawMesh2D(operation, state, paint, images)
      is RcMatrixFromMesh2D -> applyMatrixFromMesh2D(operation, state)
      is RcNoArg ->
        when (operation.opcode) {
          RcOpcodes.MATRIX_SAVE -> targets.saveCanvas(drawContext.canvas)
          RcOpcodes.MATRIX_RESTORE -> targets.restoreCanvas(drawContext.canvas)
          RcOpcodes.DRAW_CONTENT -> targets.drawContent(this, drawContent)
        }
      is RcExtensionOperation -> {
        state.evaluateExtension(operation)
        paint.extensions?.draw(
          operation,
          RcExtensionDrawScopeImpl(
            this,
            state,
            paint.composeColor().toArgb(),
            images,
            targets.activeComponentId,
            if (targets.onMainCanvas(this)) {
              Size(unscale(size.width, paint.rootScaleX), unscale(size.height, paint.rootScaleY))
            } else {
              size
            },
          ),
        )
      }
      else -> Unit // Constants/data have already populated RcPlayerState.
    }
  }
}

/** [length] in the drawing's units under a root [scale]; an empty or degenerate scale leaves it. */
private fun unscale(length: Float, scale: Float): Float =
  if (scale > 0f && scale.isFinite()) length / scale else length

private class RcExtensionDrawScopeImpl(
  override val drawScope: DrawScope,
  override val state: RcPlayerState,
  override val paintColor: Int,
  private val images: Map<Int, ImageBitmap>,
  override val componentId: Int,
  override val size: Size,
) : RcExtensionDrawScope {
  override fun bitmap(id: Int): ImageBitmap? = images[id]
}

internal fun decodeInlineImages(document: RcDocument): MutableMap<Int, ImageBitmap> =
  rcTrace(RcTraceCategory.DOCUMENT, "rc:decodeImages") { decodeInlineImagesUncounted(document) }

private fun decodeInlineImagesUncounted(document: RcDocument): MutableMap<Int, ImageBitmap> =
  document.operations
    .filterIsInstance<RcBitmapData>()
    .mapNotNull { bitmap ->
      when (bitmap.encoding) {
        RcBitmapData.ENCODING_INLINE ->
          runCatching { bitmap.imageId to decodeInlineImage(bitmap) }.getOrNull()
        // `createBitmap(id, width, height)`: a blank bitmap to draw into, as core allocates one.
        RcBitmapData.ENCODING_EMPTY -> bitmap.imageId to ImageBitmap(bitmap.width, bitmap.height)
        else -> null
      }
    }
    .toMap()
    .toMutableMap()

internal fun decodeInlineFonts(document: RcDocument): RcDocumentFonts =
  rcTrace(RcTraceCategory.DOCUMENT, "rc:decodeFonts") { RcDocumentFonts.of(document) }

/**
 * The [FontFamily] a text op's `fontFamilyId` names, instanced at [settings] when the host holds
 * the face's bytes.
 *
 * [variations] are the document's font-variation axes. They apply to a face whose bytes the player
 * holds — a host face ([RcFontFaces]) or the document's own `FontData` ([RcDocumentFonts]); a
 * generic family resolves to a `FontFamily` whose faces are already built, so for that the axes are
 * dropped rather than approximated. That is a substitution the render shows honestly; approximating
 * `wdth` by scaling would not be.
 *
 * The naming rules themselves live in [rcResolveTypeface], which is shared so every host gets them
 * rather than reimplementing them. All this adds is reading the recorded name out of player state.
 */
internal fun resolveFontFamily(
  fontFamilyId: Int,
  state: RcPlayerState,
  embeddedFonts: RcDocumentFonts,
  typefaces: RcTypefaceLoader,
  variations: RcFontVariations? = null,
  weight: Int = 400,
  italic: Boolean = false,
): FontFamily =
  rcResolveTypeface(
    state.text(fontFamilyId),
    fontFamilyId,
    embeddedFonts,
    typefaces,
    variations,
    weight,
    italic,
  )

/**
 * The font-variation axes a `CoreText` style declares: property 20 is a list of *text ids* naming
 * the axis tags (`wght`, `wdth`, …) and property 21 the matching values, which may themselves be
 * document floats rather than literals. Empty when the style names none.
 *
 * Extracted (and pure) so the pairing rule — an axis counts only when both its tag and its value
 * are present — is unit-testable without a document.
 */
internal const val CORE_TEXT_FONT_AXIS_TAGS = 20

internal const val CORE_TEXT_FONT_AXIS_VALUES = 21

internal fun fontVariationSettings(
  axisTags: List<String?>,
  axisValues: List<Float?>,
): RcFontVariations? {
  val axes = axisTags.mapIndexedNotNull { index, tag ->
    val value = axisValues.getOrNull(index) ?: return@mapIndexedNotNull null
    // A malformed tag fails when the face is instanced, or when Compose builds the setting, and
    // takes the whole text down with it; the paint's FONT_AXIS path already drops one.
    tag?.takeIf(::isFontAxisTag)?.let { RcFontAxis(it, value) }
  }
  return if (axes.isEmpty()) null else RcFontVariations(axes)
}

/**
 * The axes OpenType registers, all lowercase: every other variation axis is foundry-defined and its
 * tag must begin with an uppercase letter (`GRAD`, `XOPQ`). So a four-character, all-lowercase tag
 * outside this set is not an axis of any font — it is a layout feature (`tnum`, `liga`, `ss01`).
 */
private val REGISTERED_FONT_AXES = setOf("wght", "wdth", "opsz", "ital", "slnt")

/**
 * Whether [tag], from a `CoreText` style's axis list, is an OpenType layout feature rather than a
 * variation axis. Remote Compose writes both into the one list
 * (`RemoteTextStyle.fontFeatureSettings` beside `fontVariationSettings`); the OpenType tag rules
 * tell them apart — see [REGISTERED_FONT_AXES].
 */
internal fun isFontFeatureTag(tag: String): Boolean =
  tag.length == 4 &&
    tag !in REGISTERED_FONT_AXES &&
    tag[0] in 'a'..'z' &&
    tag.all { it in 'a'..'z' || it in '0'..'9' }

/**
 * Whether [tag] could be either a variation axis or a layout feature, so the shared list cannot say
 * which the document meant: `ital`, which OpenType registers as both (the Italics GSUB feature is
 * what CJK fonts use for italic Latin), and the uppercase tags, which name foundry axes (`GRAD`)
 * and private features (`PKRN`) alike. Such a tag is applied as both; each is a no-op on a face
 * that lacks it.
 */
private fun isAxisOrFeatureTag(tag: String): Boolean =
  tag == "ital" || (tag.length == 4 && tag[0] in 'A'..'Z')

/**
 * The layout features in [settings], as a `TextStyle.fontFeatureSettings` value — `tnum, liga 0,
 * salt 2` — or null when there are none.
 *
 * Tags are written bare, not CSS-quoted: Skia's `FontFeature.parseW3`, which Compose Desktop, Web
 * and iOS parse this with, takes a tag only when it is exactly four characters, so `'tnum'` is
 * dropped there; Android's HarfBuzz parser takes either spelling. A value of 1 is the tag alone.
 */
internal fun fontFeatureSettings(settings: RcFontVariations?): String? =
  settings
    ?.axes
    ?.filter {
      isFontFeatureTag(it.tag) ||
        // A feature value is a whole number from zero: `GRAD -50` can only be the axis.
        (isAxisOrFeatureTag(it.tag) &&
          it.value >= 0f &&
          it.value == it.value.roundHalfUpToInt().toFloat())
    }
    ?.joinToString(", ") { feature ->
      val setting = feature.value.roundHalfUpToInt().coerceAtLeast(0)
      if (setting == 1) feature.tag else "${feature.tag} $setting"
    }
    ?.ifEmpty { null }

/** [this] without its layout features: the variation axes alone, or null when none are left. */
internal fun RcFontVariations?.withoutFeatures(): RcFontVariations? {
  val axes = this?.axes?.filterNot { isFontFeatureTag(it.tag) }.orEmpty()
  return if (axes.isEmpty()) null
  else if (axes.size == this?.axes?.size) this else RcFontVariations(axes)
}

/**
 * [settings] with the style's weight added as a `wght` axis, unless the document named `wght`
 * itself.
 *
 * `TextStyle.fontWeight` only picks *between* registered faces, so a family carrying one variable
 * file registered at 400 — which is what a `fonts.json` default role usually is — renders every
 * weight at 400: a `CoreText` asking for Medium came out visibly lighter than the reference, which
 * rasterizes with a real 500 face. Naming the axis is what actually moves a variable font, and on a
 * static face an axis the file does not define is ignored by the font engine, so this is a no-op
 * for families that select by weight in the ordinary way.
 *
 * An explicit `wght` from the document wins: a specimen sweeping the axis is naming the value it
 * wants, and the style weight beside it is only there so a non-variable fallback picks a face.
 */
internal fun withWeightAxis(variations: RcFontVariations?, weight: Int): RcFontVariations? {
  val existing = variations?.axes.orEmpty()
  if (existing.any { it.tag == "wght" }) return variations
  return RcFontVariations(existing + RcFontAxis("wght", weight.coerceIn(1, 1000).toFloat()))
}

/**
 * [variations] with `ital` set when the style is italic and the document declared axes of its own
 * but not that one.
 *
 * Declared axes put the text on a variable instance, and an instance names every axis it moves: a
 * `CoreText` asking for italic with only, say, `wdth` came out upright. The embedded player appends
 * `FontVariation.italic(1f)` in exactly this case since androidx/androidx@530b47a2e (the `wght`
 * half of that change is [withWeightAxis]). With no declared axes nothing is added — the italic
 * face is then picked by `FontStyle`, as before.
 */
internal fun withItalicAxis(variations: RcFontVariations?, italic: Boolean): RcFontVariations? {
  if (!italic || variations == null || variations.axes.any { it.tag == "ital" }) return variations
  return RcFontVariations(variations.axes + RcFontAxis("ital", 1f))
}

private fun decodeInlineImage(bitmap: RcBitmapData): ImageBitmap =
  when (bitmap.type) {
    RcBitmapData.TYPE_PNG_8888,
    RcBitmapData.TYPE_PNG,
    RcBitmapData.TYPE_PNG_ALPHA_8 -> decodeRcEncodedImage(bitmap.data)
    RcBitmapData.TYPE_RAW8888 -> {
      require(bitmap.data.size >= bitmap.width * 4 * bitmap.height) { "Truncated RGBA bitmap" }
      rcRasterImage(bitmap.width, bitmap.height, bitmap.data, alphaOnly = false)
    }
    RcBitmapData.TYPE_RAW8 -> {
      require(bitmap.data.size >= bitmap.width * bitmap.height) { "Truncated alpha bitmap" }
      rcRasterImage(bitmap.width, bitmap.height, bitmap.data, alphaOnly = true)
    }
    else -> error("Unknown AndroidX bitmap type ${bitmap.type}")
  }

private fun DrawScope.drawBitmap(
  operation: RcDrawBitmap,
  state: RcPlayerState,
  paint: RcPaintState,
  images: Map<Int, ImageBitmap>,
) {
  val image = images[state.drawId(operation.imageId)] ?: return
  val left = state.resolve(operation.left)
  val top = state.resolve(operation.top)
  val width = state.resolve(operation.right) - left
  val height = state.resolve(operation.bottom) - top
  if (width == 0f || height == 0f) return
  withTransform({
    translate(left, top)
    scale(width / image.width, height / image.height, Offset.Zero)
  }) {
    // The rect overload: it is the one that takes a sampling quality.
    drawImage(
      image = image,
      dstSize = IntSize(image.width, image.height),
      alpha = paint.effectiveAlpha(),
      // AndroidX draws a bitmap with the whole paint (`AndroidPaintContext.drawBitmap`), so a
      // colour filter tints it: a text mask drawn in a host colour, say.
      colorFilter = paint.colorFilter,
      blendMode = paint.blendMode,
      filterQuality = paint.filterQuality,
    )
  }
}

private fun DrawScope.drawBitmapInt(
  operation: RcDrawBitmapInt,
  state: RcPlayerState,
  paint: RcPaintState,
  images: Map<Int, ImageBitmap>,
) {
  val image = images[state.drawId(operation.imageId)] ?: return
  drawBitmapRegion(
    image,
    operation.srcLeft,
    operation.srcTop,
    operation.srcRight,
    operation.srcBottom,
    operation.dstLeft,
    operation.dstTop,
    operation.dstRight,
    operation.dstBottom,
    paint,
  )
}

private fun DrawScope.drawBitmapScaled(
  operation: RcDrawBitmapScaled,
  state: RcPlayerState,
  paint: RcPaintState,
  images: Map<Int, ImageBitmap>,
) {
  val image = images[state.drawId(operation.imageId)] ?: return
  val sl = state.resolve(operation.srcLeft)
  val st = state.resolve(operation.srcTop)
  val sr = state.resolve(operation.srcRight)
  val sb = state.resolve(operation.srcBottom)
  val dl = state.resolve(operation.dstLeft)
  val dt = state.resolve(operation.dstTop)
  val dr = state.resolve(operation.dstRight)
  val db = state.resolve(operation.dstBottom)
  val scaled =
    computeImageScaling(
      sl,
      st,
      sr,
      sb,
      dl,
      dt,
      dr,
      db,
      operation.scaleType,
      state.resolve(operation.scaleFactor),
    ) ?: return
  withTransform({ clipRect(dl, dt, dr, db) }) {
    drawBitmapRegion(
      image,
      sl.toInt(),
      st.toInt(),
      sr.toInt(),
      sb.toInt(),
      scaled.left.toInt(),
      scaled.top.toInt(),
      scaled.right.toInt(),
      scaled.bottom.toInt(),
      paint,
    )
  }
}

private fun DrawScope.drawBitmapRegion(
  image: ImageBitmap,
  srcLeft: Int,
  srcTop: Int,
  srcRight: Int,
  srcBottom: Int,
  dstLeft: Int,
  dstTop: Int,
  dstRight: Int,
  dstBottom: Int,
  paint: RcPaintState,
) {
  val srcWidth = srcRight - srcLeft
  val srcHeight = srcBottom - srcTop
  val dstWidth = dstRight - dstLeft
  val dstHeight = dstBottom - dstTop
  if (srcWidth <= 0 || srcHeight <= 0 || dstWidth == 0 || dstHeight == 0) return
  drawImage(
    image = image,
    srcOffset = IntOffset(srcLeft, srcTop),
    srcSize = IntSize(srcWidth, srcHeight),
    dstOffset = IntOffset(dstLeft, dstTop),
    dstSize = IntSize(dstWidth, dstHeight),
    alpha = paint.effectiveAlpha(),
    colorFilter = paint.colorFilter,
    blendMode = paint.blendMode,
    filterQuality = paint.filterQuality,
  )
}

/**
 * Maps an `ImageLayout`'s AndroidX `ImageScaling` type onto Compose's [ContentScale], as AndroidX's
 * embedded player does. The `ImageLayout` operation carries no scale factor, so `SCALE_FIXED_SCALE`
 * (7) draws 1:1 — [ContentScale.None], which is `FixedScale(1f)`.
 */
internal fun imageLayoutContentScale(scaleType: Int): ContentScale =
  when (scaleType) {
    0 -> ContentScale.None
    1 -> ContentScale.Inside
    2 -> ContentScale.FillWidth
    3 -> ContentScale.FillHeight
    4 -> ContentScale.Fit
    5 -> ContentScale.Crop
    6 -> ContentScale.FillBounds
    7 -> ContentScale.None
    else -> error("Unknown AndroidX image scale type $scaleType")
  }

internal data class RcScaledRect(
  val left: Float,
  val top: Float,
  val right: Float,
  val bottom: Float,
)

/** Exact integer-centering arithmetic from AndroidX ImageScaling.adjustDrawToType. */
internal fun computeImageScaling(
  srcLeft: Float,
  srcTop: Float,
  srcRight: Float,
  srcBottom: Float,
  dstLeft: Float,
  dstTop: Float,
  dstRight: Float,
  dstBottom: Float,
  scaleType: Int,
  scaleFactor: Float,
): RcScaledRect? {
  val srcWidth = (srcRight - srcLeft).toInt()
  val srcHeight = (srcBottom - srcTop).toInt()
  if (srcWidth == 0 || srcHeight == 0) return null
  val dstWidth = (dstRight - dstLeft).toInt()
  val dstHeight = (dstBottom - dstTop).toInt()
  var width = dstWidth
  var height = dstHeight
  when (scaleType) {
    0 -> {
      width = srcWidth
      height = srcHeight
    }
    1 ->
      if (!(dstHeight > srcHeight && dstWidth > srcWidth)) {
        if (srcWidth.toFloat() * (dstBottom - dstTop) > (dstRight - dstLeft) * srcHeight) {
          height = dstWidth * srcHeight / srcWidth
        } else width = dstHeight * srcWidth / srcHeight
      } else {
        width = srcWidth
        height = srcHeight
      }
    2 -> height = dstWidth * srcHeight / srcWidth
    3 -> width = dstHeight * srcWidth / srcHeight
    4 ->
      if (srcWidth.toFloat() * (dstBottom - dstTop) > (dstRight - dstLeft) * srcHeight) {
        height = dstWidth * srcHeight / srcWidth
      } else width = dstHeight * srcWidth / srcHeight
    5 ->
      if (srcWidth.toFloat() * (dstBottom - dstTop) < (dstRight - dstLeft) * srcHeight) {
        height = dstWidth * srcHeight / srcWidth
      } else width = dstHeight * srcWidth / srcHeight
    6 -> Unit
    7 -> {
      width = (srcWidth * scaleFactor).toInt()
      height = (srcHeight * scaleFactor).toInt()
    }
    else -> error("Unknown AndroidX image scale type $scaleType")
  }
  val x = (dstWidth - width) / 2
  val y = (dstHeight - height) / 2
  return RcScaledRect(dstLeft + x, dstTop + y, dstLeft + x + width, dstTop + y + height)
}

private fun DrawScope.textStyle(paint: RcPaintState): TextStyle =
  TextStyle(
    color = paint.composeColor(),
    // Same conversion as `RcTextLayout` and `CoreText`, for the same reason: `DrawScope` is a
    // `Density`, so `/ density` divided out the density and left the font scale in.
    fontSize = paint.textSize.toSp(),
    fontFamily = paint.fontFamily,
    fontWeight = paint.fontWeight,
    fontStyle = paint.fontStyle,
  )

private fun DrawScope.drawTextOperation(
  operation: RcDrawText,
  state: RcPlayerState,
  paint: RcPaintState,
  textMeasurer: TextMeasurer,
) {
  val source = state.text(operation.textId) ?: return
  val end =
    if (operation.end == -1 || operation.end > source.length) source.length else operation.end
  val text = source.substring(operation.start, end)
  val style = textStyle(paint)
  val layout =
    rcTrace(RcTraceCategory.FRAME, "rc:measureText") {
      textMeasurer
        .measure(
          text,
          style,
          layoutDirection = if (operation.rtl) LayoutDirection.Rtl else LayoutDirection.Ltr,
        )
        .counted()
    }
  drawRcTextLayout(
    layout,
    Offset(state.resolve(operation.x), state.resolve(operation.y) - layout.firstBaseline),
    paint,
  )
}

/**
 * Draws an already-measured text layout with the paint's brush or colour, alpha, stroke and blend
 * mode, as AndroidX's `Canvas.drawText` takes them all from its `Paint`.
 *
 * Drawing the measured [layout] rather than handing the text back to `drawText(textMeasurer, …)`
 * saves a second layout per text per frame.
 */
private fun DrawScope.drawRcTextLayout(
  layout: TextLayoutResult,
  topLeft: Offset,
  paint: RcPaintState,
) {
  val brush = paint.brush
  if (brush != null) {
    drawText(
      layout,
      brush = brush,
      topLeft = topLeft,
      alpha = paint.effectiveAlpha(),
      drawStyle = paint.style(),
      blendMode = paint.blendMode,
    )
  } else {
    drawText(
      layout,
      color = paint.composeColor(),
      topLeft = topLeft,
      drawStyle = paint.style(),
      blendMode = paint.blendMode,
    )
  }
}

internal data class RcAnchoredTextPosition(val x: Float, val baselineY: Float)

internal fun computeAnchoredTextPosition(
  anchorX: Float,
  anchorY: Float,
  panX: Float,
  panY: Float,
  left: Float,
  top: Float,
  right: Float,
  bottom: Float,
  baselineRelative: Boolean,
): RcAnchoredTextPosition {
  val width = right - left
  val height = bottom - top
  val x = anchorX - width * (1f + panX) / 2f - left
  val y =
    if (panY.isNaN()) anchorY
    else anchorY - height * (1f - panY) / 2f + if (baselineRelative) height / 2f else -top
  return RcAnchoredTextPosition(x, y)
}

private fun DrawScope.drawTextAnchored(
  operation: RcDrawTextAnchored,
  state: RcPlayerState,
  paint: RcPaintState,
  textMeasurer: TextMeasurer,
) {
  val text = state.text(operation.textId) ?: return
  val style = textStyle(paint)
  val rtl = operation.flags and RcDrawTextAnchored.TEXT_RTL != 0
  val layout =
    rcTrace(RcTraceCategory.FRAME, "rc:measureText") {
      textMeasurer
        .measure(
          text,
          style,
          layoutDirection = if (rtl) LayoutDirection.Rtl else LayoutDirection.Ltr,
        )
        .counted()
    }
  val boxes = text.indices.map(layout::getBoundingBox)
  val left = boxes.minOfOrNull { it.left } ?: 0f
  val right = boxes.maxOfOrNull { it.right } ?: layout.size.width.toFloat()
  val top = (boxes.minOfOrNull { it.top } ?: 0f) - layout.firstBaseline
  val bottom =
    (boxes.maxOfOrNull { it.bottom } ?: layout.size.height.toFloat()) - layout.firstBaseline
  val panY = if (operation.panY.referencedId == 0) Float.NaN else state.resolve(operation.panY)
  val position =
    computeAnchoredTextPosition(
      state.resolve(operation.x),
      state.resolve(operation.y),
      state.resolve(operation.panX),
      panY,
      left,
      top,
      right,
      bottom,
      operation.flags and RcDrawTextAnchored.BASELINE_RELATIVE != 0,
    )
  drawRcTextLayout(layout, Offset(position.x, position.baselineY - layout.firstBaseline), paint)
  paint.observer?.let { observer ->
    val origin = toDevice(Offset(position.x, position.baselineY))
    observer.onTextRun(RcTextRun(text, unicodeScalars(text).size, origin.x, origin.y))
  }
}

/** [local] in device pixels, through every transform the canvas is under — for [RcDrawObserver]. */
/** The angle the current transform turns the local x-axis to on the device, in degrees. */
private fun DrawScope.deviceRotationDegrees(): Float {
  val m = rcLocalToDevice()
  return atan2(m[3], m[0]) * (180f / PI.toFloat())
}

private fun DrawScope.toDevice(local: Offset): Offset {
  val m = rcLocalToDevice()
  return Offset(
    m[0] * local.x + m[1] * local.y + m[2],
    m[3] * local.x + m[4] * local.y + m[5],
  )
}

/**
 * Curved text, laid along an arc cut to the measured width of the string.
 *
 * This mirrors `DrawTextOnCircle.paint` rather than reimplementing it: measure the text, turn that
 * width into a sweep at the effective radius, resolve [RcDrawTextOnCircle.alignment] into the angle
 * the arc actually starts at, then hand the arc to the same glyph-walker `DrawTextOnPath` uses. The
 * measure and the draw share one [TextMeasurer] and one style for a reason — an arc cut to a width
 * measured under a different typeface would lay the string along the wrong curve.
 *
 * [RcDrawTextOnCircle.PLACEMENT_INSIDE] is a negative sweep, which reverses the tangent the
 * glyph-walker rotates each glyph by, and so flips them upright for a reader at the bottom of the
 * dial. That falls out of the shared walker; there is no second code path for it.
 */
private fun DrawScope.drawTextOnCircle(
  operation: RcDrawTextOnCircle,
  state: RcPlayerState,
  paint: RcPaintState,
  textMeasurer: TextMeasurer,
) {
  val text = state.text(operation.textId).orEmpty()
  if (text.isEmpty()) return
  val centerX = state.resolve(operation.centerX)
  val centerY = state.resolve(operation.centerY)
  val radius = state.resolve(operation.radius) + state.resolve(operation.warpRadiusOffset)
  val startAngle = state.resolve(operation.startAngle)
  // A variable can resolve to anything, and a zero or negative radius divides the sweep by zero.
  // Drawing nothing is what the AndroidX player does with an unusable circle, and it keeps a live
  // document that animates the radius through zero from throwing mid-frame.
  if (!centerX.isFinite() || !centerY.isFinite() || !startAngle.isFinite() || !(radius > 0f)) {
    return
  }
  val style = textStyle(paint)
  // Measured once, summed for the arc, then walked — all from the same list. The arc has to be as
  // long as what the walker will actually consume, and the walker consumes per-glyph advances,
  // whose sum is not the width of the string measured whole: shaping and kerning apply across a
  // whole string and not across one-glyph measurements, and every measurement rounds. Cutting the
  // arc to the whole-string width leaves it a few points short, the walker runs off the end, and
  // the trailing glyphs are dropped — "REMOTE COMPOSE" drawn as "REMOTE COMPOS". Sharing one list
  // between the two is what makes that unrepresentable rather than merely fixed.
  val segments = measureTextSegments(text, style, textMeasurer)
  val textWidth = segments.sumOf { it.advance.toDouble() }.toFloat()
  if (textWidth <= 0f) return
  val arc = arcForCircleText(centerX, centerY, radius, startAngle, textWidth, operation)
  val measure = RcPathMeasure(arc)
  if (measure.length <= 0f) return
  drawTextSegmentsOnPath(
    segments = segments,
    measure = measure,
    horizontalOffset = 0f,
    verticalOffset = 0f,
    paint = paint,
  )
}

/**
 * The arc [drawTextOnCircle] lays its glyphs along, split out so the angle arithmetic is testable
 * without a draw scope. [radius] is already the effective radius (the operation's radius plus its
 * warp offset), and [textWidth] the measured width of the whole string.
 */
internal fun arcForCircleText(
  centerX: Float,
  centerY: Float,
  radius: Float,
  startAngle: Float,
  textWidth: Float,
  operation: RcDrawTextOnCircle,
): Path {
  val clockwise = operation.placement != RcDrawTextOnCircle.PLACEMENT_INSIDE
  // Arc length over radius is the angle it subtends, in radians.
  val magnitude = textWidth / radius * 180f / PI.toFloat()
  val sweep = if (clockwise) magnitude else -magnitude
  // `startAngle` pins whichever end of the string `alignment` names, so CENTER and END walk the
  // start of the arc backwards along the direction of travel. Signs differ between the two
  // placements because the direction of travel does.
  val offset =
    when (operation.alignment) {
      RcDrawTextOnCircle.ALIGN_CENTER -> magnitude / 2f
      RcDrawTextOnCircle.ALIGN_END -> magnitude
      else -> 0f
    }
  val arcStart = if (clockwise) startAngle - offset else startAngle + offset
  return Path().apply {
    addArc(
      Rect(centerX - radius, centerY - radius, centerX + radius, centerY + radius),
      arcStart,
      sweep,
    )
  }
}

/** AndroidX-compatible glyph-centre placement implemented with Compose's cross-platform fonts. */
private fun DrawScope.drawTextOnPath(
  operation: RcDrawTextOnPath,
  state: RcPlayerState,
  paint: RcPaintState,
  computedPaths: Map<Int, Path>,
  textMeasurer: TextMeasurer,
) {
  val text = state.text(operation.textId).orEmpty()
  if (text.isEmpty()) return
  val path = pathForId(state.drawId(operation.pathId), state, computedPaths)
  val measure = RcPathMeasure(path)
  if (measure.length <= 0f) return
  drawTextOnPathWithCompose(
    text = text,
    measure = measure,
    horizontalOffset = state.resolve(operation.horizontalOffset),
    verticalOffset = state.resolve(operation.verticalOffset),
    paint = paint,
    textMeasurer = textMeasurer,
  )
}

/**
 * Compose text layout supplies the same bundled/fallback fonts on desktop and Wasm. The AndroidX
 * glyph-centre path placement rule is retained, and surrogate pairs are never split.
 */
private fun DrawScope.drawTextOnPathWithCompose(
  text: String,
  measure: RcPathMeasure,
  horizontalOffset: Float,
  verticalOffset: Float,
  paint: RcPaintState,
  textMeasurer: TextMeasurer,
) {
  val style = textStyle(paint)
  drawTextSegmentsOnPath(
    segments = measureTextSegments(text, style, textMeasurer),
    measure = measure,
    horizontalOffset = horizontalOffset,
    verticalOffset = verticalOffset,
    paint = paint,
  )
}

/** One scalar of a string with the advance the path walker will consume for it. */
private class RcTextSegment(
  val text: String,
  val advance: Float,
  val firstBaseline: Float,
  /** The scalar as measured, drawn as it is rather than measured again where it lands. */
  val layout: TextLayoutResult,
)

/**
 * Measure a string one unicode scalar at a time — the unit the path walker places — so a caller
 * that needs the total width gets the number the walker will really consume rather than one
 * measured a different way. [drawTextOnCircle] cuts its arc from exactly this sum.
 */
private fun measureTextSegments(
  text: String,
  style: androidx.compose.ui.text.TextStyle,
  textMeasurer: TextMeasurer,
): List<RcTextSegment> =
  rcTrace(RcTraceCategory.FRAME, "rc:measureText") {
    unicodeScalars(text).map { scalar ->
      val layout = textMeasurer.measure(scalar, style).counted()
      RcTextSegment(scalar, layout.size.width.toFloat(), layout.firstBaseline, layout)
    }
  }

private fun DrawScope.drawTextSegmentsOnPath(
  segments: List<RcTextSegment>,
  measure: RcPathMeasure,
  horizontalOffset: Float,
  verticalOffset: Float,
  paint: RcPaintState,
) {
  var contourLength = measure.length
  var distance = horizontalOffset
  val glyphs = paint.observer?.let { mutableListOf<RcGlyphPlacement>() }
  for (segment in segments) {
    val advance = segment.advance
    val center = distance + advance / 2f
    if (center > contourLength) {
      // Out of path: stop drawing, but still report the glyphs that were drawn.
      if (!measure.nextContour()) break
      contourLength = measure.length
      distance = 0f
    }
    val position = measure.position(distance + advance / 2f)
    val tangent = measure.tangent(distance + advance / 2f)
    if (position != null && tangent != null) {
      val composePosition = Offset(position.x, position.y)
      val placement =
        computePathTextPlacement(
          composePosition,
          Offset(tangent.x, tangent.y),
          advance,
          verticalOffset,
          segment.firstBaseline,
        )
      withTransform({ rotate(placement.angleDegrees, composePosition) }) {
        // The measured layout, as canvas text draws: handing the scalar back to
        // `drawText(textMeasurer, …)` measures it again within what is left of the draw scope's
        // size from its corner, which inside a canvas component can be nothing, so no glyph
        // reached the frame.
        drawRcTextLayout(segment.layout, placement.topLeft, paint)
        // The glyph's baseline origin and angle, read inside its own rotation so both are where
        // and how it was actually drawn — including any rotation the canvas was already under.
        glyphs?.add(
          toDevice(placement.topLeft + Offset(0f, segment.firstBaseline)).let {
            RcGlyphPlacement(it.x, it.y, deviceRotationDegrees())
          },
        )
      }
    }
    distance += advance
  }
  if (glyphs != null && glyphs.isNotEmpty()) {
    paint.observer?.onTextRun(
      RcTextRun(
        text = segments.joinToString("") { it.text },
        glyphCount = glyphs.size,
        originX = glyphs.first().x,
        originY = glyphs.first().y,
        glyphs = glyphs,
      ),
    )
  }
}

internal data class RcPathTextPlacement(val topLeft: Offset, val angleDegrees: Float)

internal fun computePathTextPlacement(
  position: Offset,
  tangent: Offset,
  advance: Float,
  verticalOffset: Float,
  firstBaseline: Float,
): RcPathTextPlacement =
  RcPathTextPlacement(
    topLeft = Offset(position.x - advance / 2f, position.y + verticalOffset - firstBaseline),
    angleDegrees = atan2(tangent.y, tangent.x) * 180f / PI.toFloat(),
  )

private fun unicodeScalars(text: String): List<String> = buildList {
  var offset = 0
  while (offset < text.length) {
    val first = text[offset].code
    val length =
      if (
        first in 0xd800..0xdbff &&
          offset + 1 < text.length &&
          text[offset + 1].code in 0xdc00..0xdfff
      )
        2
      else 1
    add(text.substring(offset, offset + length))
    offset += length
  }
}

private fun DrawScope.measureTextOperation(
  operation: RcTextMeasure,
  state: RcPlayerState,
  paint: RcPaintState,
  textMeasurer: TextMeasurer,
) =
  measureTextOperation(
    operation.outId,
    operation.textId,
    operation.type,
    state,
    paint,
    textMeasurer,
    supportsLength = false,
  )

private fun DrawScope.measureTextOperation(
  outId: Int,
  textId: Int,
  type: Int,
  state: RcPlayerState,
  paint: RcPaintState,
  textMeasurer: TextMeasurer,
  supportsLength: Boolean = true,
) {
  val text = state.text(textId).orEmpty()
  val layout =
    rcTrace(RcTraceCategory.FRAME, "rc:measureText") {
      textMeasurer.measure(text, textStyle(paint)).counted()
    }
  val baseline = layout.firstBaseline
  // Ink: the pixels the glyphs cover, as `Paint.getTextBounds` measures them. Empty for blank text.
  val ink = baselineRelativeInk(rcTextInk(layout), baseline)
  val lineTop = if (layout.lineCount > 0) layout.getLineTop(0) else 0f
  val lineBottom =
    if (layout.lineCount > 0) layout.getLineBottom(0) else layout.size.height.toFloat()
  val (left, top, right, bottom) =
    androidXTextBounds(
      flags = type ushr 8,
      inkLeft = ink.left,
      inkTop = ink.top,
      inkRight = ink.right,
      inkBottom = ink.bottom,
      advance = layout.multiParagraph.intrinsics.maxIntrinsicWidth,
      ascent = lineTop - baseline,
      descent = lineBottom - baseline,
    )
  selectTextMeasurement(type, left, top, right, bottom, text.length, supportsLength)?.let { value ->
    state.updateFloat(id = outId, value = value)
  }
}

/**
 * [ink] in a layout's coordinates, moved to be relative to its [baseline]. No ink (blank text)
 * stays the empty rectangle at the origin, as `Paint.getTextBounds` reports it, rather than one
 * offset to the baseline.
 */
internal fun baselineRelativeInk(ink: Rect, baseline: Float): Rect =
  if (ink == Rect.Zero) Rect.Zero else ink.translate(0f, -baseline)

/**
 * The bounds AndroidX's View player reports for a text run, from
 * `AndroidPaintContext.getTextBounds` (and, since androidx `697c967d0d9`, the embedded player's
 * `GraphPaintContext.getTextBounds`): `left, top, right, bottom` relative to the run's origin on
 * its baseline.
 *
 * Without flags the box is the run's ink, rounded out to whole pixels as `Paint.getTextBounds`
 * rounds its `Rect`. [TEXT_MEASURE_SPACES] measures horizontally from 0 to the advance width, so
 * leading and trailing spaces count; [TEXT_MEASURE_MONOSPACE_WIDTH] keeps the ink's left edge but
 * ends at the advance width less it; [TEXT_MEASURE_FONT_HEIGHT] takes the font's ascent and
 * descent, rounded, rather than the ink's top and bottom.
 */
internal fun androidXTextBounds(
  flags: Int,
  inkLeft: Float,
  inkTop: Float,
  inkRight: Float,
  inkBottom: Float,
  advance: Float,
  ascent: Float,
  descent: Float,
): List<Float> {
  val left: Float
  val right: Float
  if (flags and TEXT_MEASURE_SPACES != 0) {
    left = 0f
    right = advance
  } else {
    left = floor(inkLeft)
    right = if (flags and TEXT_MEASURE_MONOSPACE_WIDTH != 0) advance - left else ceil(inkRight)
  }
  val top: Float
  val bottom: Float
  if (flags and TEXT_MEASURE_FONT_HEIGHT != 0) {
    top = ascent.roundHalfUpToInt().toFloat()
    bottom = descent.roundHalfUpToInt().toFloat()
  } else {
    top = floor(inkTop)
    bottom = ceil(inkBottom)
  }
  return listOf(left, top, right, bottom)
}

/** `PaintContext.TEXT_MEASURE_MONOSPACE_WIDTH`. */
internal const val TEXT_MEASURE_MONOSPACE_WIDTH: Int = 0x01

/** `PaintContext.TEXT_MEASURE_FONT_HEIGHT`. */
internal const val TEXT_MEASURE_FONT_HEIGHT: Int = 0x02

/** `PaintContext.TEXT_MEASURE_SPACES`. */
internal const val TEXT_MEASURE_SPACES: Int = 0x04

/**
 * Selects the value written by AndroidX's text measurement operations.
 *
 * `TextMeasure` (155) only defines selectors 0..5; `TextAttribute` additionally defines selector 6
 * for string length. AndroidX leaves the destination untouched for an unknown selector, hence the
 * nullable result.
 */
internal fun selectTextMeasurement(
  type: Int,
  left: Float,
  top: Float,
  right: Float,
  bottom: Float,
  textLength: Int,
  supportsLength: Boolean = true,
): Float? =
  when (type and 0xff) {
    0 -> right - left
    1 -> bottom - top
    2 -> left
    3 -> right
    4 -> top
    5 -> bottom
    6 -> if (supportsLength) textLength.toFloat() else null
    else -> null
  }

private fun DrawScope.applyMatrixFromPath(
  operation: RcMatrixFromPath,
  state: RcPlayerState,
  computedPaths: Map<Int, Path>,
) {
  val path = pathForId(operation.pathId, state, computedPaths)
  val measure = PathMeasure().apply { setPath(path, forceClosed = false) }
  if (measure.length <= 0f) return
  // This modulo, and the currently unused vertical offset, intentionally match AndroidPaintContext.
  val distance = (measure.length * state.resolve(operation.percent)) % measure.length
  if (operation.flags and POSITION_MATRIX_FLAG != 0) {
    val position = measure.getPosition(distance)
    drawContext.transform.translate(position.x, position.y)
  }
  if (operation.flags and TANGENT_MATRIX_FLAG != 0) {
    val tangent = measure.getTangent(distance)
    val degrees = atan2(tangent.y, tangent.x) * 180f / PI.toFloat()
    drawContext.transform.rotate(degrees, Offset.Zero)
  }
}

/**
 * `MatrixFromMesh2D`: concatenates the mesh's local frame at (u, v), as `AndroidPaintContext` does,
 * so the stream's save/restore scopes it like any other transform. A mesh that is not there, or has
 * no vertices, leaves the matrix alone.
 */
private fun DrawScope.applyMatrixFromMesh2D(operation: RcMatrixFromMesh2D, state: RcPlayerState) {
  val mesh = state.mesh2D(operation.meshId) ?: return
  val frame =
    mesh.frameMatrix(state.resolve(operation.u), state.resolve(operation.v), operation.flags)
      ?: return
  val matrix = Matrix()
  // [duX, duY, dvX, dvY, originX, originY] is the affine x' = duX·x + dvX·y + originX.
  matrix.values[Matrix.ScaleX] = frame[0]
  matrix.values[Matrix.SkewY] = frame[1]
  matrix.values[Matrix.SkewX] = frame[2]
  matrix.values[Matrix.ScaleY] = frame[3]
  matrix.values[Matrix.TranslateX] = frame[4]
  matrix.values[Matrix.TranslateY] = frame[5]
  drawContext.transform.transform(matrix)
}

/**
 * `DrawMesh2D`: the geometry the last `AddMesh2D` for the id stored, through Compose's
 * `drawVertices` — Skia's `drawVertices` on Skiko, `android.graphics.Canvas.drawVertices` on
 * Android — with the current paint, as `AndroidPaintContext.drawMesh` draws it.
 *
 * Compose's [Vertices] always carries a colour and a texture coordinate per vertex, where the
 * platform calls take them optionally, so the absent channels are filled in: a mesh without vertex
 * colours takes the paint's colour at every vertex (white under an image, so the texel shows
 * unchanged), and an untextured mesh passes its positions, which nothing samples. A textured mesh
 * maps its normalised uv onto the bitmap's pixels and modulates the texel by the vertex colour.
 * [RcDrawMesh2D.BLEND_COLORS_ONLY] ignores the image and lets the vertex colours through, as
 * AndroidX's `ComposePaintContext.drawMesh` does.
 */
private fun DrawScope.drawMesh2D(
  operation: RcDrawMesh2D,
  state: RcPlayerState,
  paint: RcPaintState,
  images: Map<Int, ImageBitmap>,
) {
  val mesh = state.mesh2D(operation.meshId) ?: return
  val count = mesh.vertexCount
  if (count == 0 || mesh.indices.isEmpty()) return
  val image =
    if (
      operation.blend != RcDrawMesh2D.BLEND_COLORS_ONLY &&
        operation.imageId != RcDrawMesh2D.NO_IMAGE &&
        mesh.uv.size == mesh.positions.size
    ) {
      images[state.drawId(operation.imageId)]
    } else {
      null
    }
  val points = mesh.positions
  val positions = List(count) { Offset(points[it * 2], points[it * 2 + 1]) }
  val textureCoordinates =
    if (image == null) {
      positions
    } else {
      val uv = mesh.uv
      List(count) { Offset(uv[it * 2] * image.width, uv[it * 2 + 1] * image.height) }
    }
  val vertexColors = mesh.colors.isNotEmpty()
  // Untextured, the mesh is filled by the paint's own shader (a gradient, a runtime shader) when it
  // has one, sampled at the vertex positions: `ComposePaintContext.drawMesh` leaves the paint's
  // shader in place and passes no texture coordinates. Vertex colours modulate it.
  val brush = if (image == null) paint.brush else null
  val colors =
    when {
      vertexColors -> List(count) { Color(mesh.colors[it]) }
      image != null || brush != null -> List(count) { Color.White }
      else -> List(count) { paint.composeColor() }
    }
  val composePaint =
    Paint().apply {
      // Skia modulates the vertex colours by the paint's shader, or by its colour when there is
      // none, so the colour is white: the vertex colours carry it. They keep the paint's alpha,
      // as on Android; without vertex colours or a shader the colour, alpha included, is in every
      // vertex.
      color = Color.White
      alpha = if (vertexColors || image != null || brush != null) paint.effectiveAlpha() else 1f
      colorFilter = paint.colorFilter
      blendMode = paint.blendMode
      filterQuality = paint.filterQuality
      if (image != null) shader = ImageShader(image, TileMode.Clamp, TileMode.Clamp)
      brush?.applyTo(size, this, paint.effectiveAlpha())
    }
  drawContext.canvas.drawVertices(
    Vertices(VertexMode.Triangles, positions, textureCoordinates, colors, mesh.indices.asList()),
    BlendMode.Modulate,
    composePaint,
  )
}

private const val POSITION_MATRIX_FLAG = 0x01
private const val TANGENT_MATRIX_FLAG = 0x02

private fun RcPathData?.orEmptyWords(): List<RcFloatWord> = this?.words ?: emptyList()

private fun DrawScope.drawTweenPath(
  operation: RcDrawTweenPath,
  paint: RcPaintState,
  state: RcPlayerState,
) {
  val data =
    tweenPathData(
      -1,
      state.drawId(operation.path1Id),
      state.drawId(operation.path2Id),
      state.resolve(operation.tween),
      state,
    ) ?: return
  val path = buildPath(data, state)
  val start = state.resolve(operation.start)
  val stop = state.resolve(operation.stop)
  val trimmed = trimPath(path, start, stop)
  drawRcPath(trimmed, paint)
}

/**
 * The interpolated path, or null when either source path is not in the cache.
 *
 * A missing source is not an error: `path_tween_morph` ships a `PATH_TWEEN` that references two
 * paths the document never declares, and both reference implementations record the tween without
 * morphing anything — the vendored TypeScript player stubs `PathTween` outright. Throwing here took
 * the rest of the document with it, so the tween is skipped instead, exactly as a `DrawPath` with
 * no path draws nothing.
 */
internal fun tweenPathData(
  outId: Int,
  path1Id: Int,
  path2Id: Int,
  tween: Float,
  state: RcPlayerState,
): RcPathData? {
  val first = state.path(path1Id) ?: return null
  val second = state.path(path2Id) ?: return null
  if (tween == 0f) return first.copy(idAndWinding = outId)
  if (tween == 1f) return second.copy(idAndWinding = outId)
  require(first.words.size >= second.words.size) {
    "Path $path1Id has fewer words than path $path2Id"
  }
  // AndroidPaintContext.getPathArray: word by word over the second path, keeping the first path's
  // word wherever either side is a NaN marker (a command, padding) and interpolating the rest. It
  // does not walk the command structure, so a path whose words are not well-formed commands still
  // tweens; only drawing it has to make sense of them.
  val words =
    List(second.words.size) { index ->
      val firstWord = first.words[index]
      val secondWord = second.words[index]
      if (firstWord.isPathMarker() || secondWord.isPathMarker()) {
        firstWord
      } else {
        val start = state.resolve(firstWord)
        val end = state.resolve(secondWord)
        RcFloatWord.literal(start + (end - start) * tween)
      }
    }
  return RcPathData(outId, words)
}

/**
 * Whether a path word stays NaN once AndroidX's `PathData.updateVariables` has resolved the path: a
 * NaN that `Utils.isVariable` does not count as a variable. Ids 10 to 40 (the path commands among
 * them) and id 0 are markers; every other NaN is a variable whose value replaces it.
 */
private fun RcFloatWord.isPathMarker(): Boolean {
  val id = referencedId ?: return false
  return id == 0 || id in 10..40
}

/** AndroidX `Utils.idFromNan`: the low 22 bits, read whether or not the word is a NaN. */
private fun RcFloatWord.pathCommand(): Int = bits and 0x003fffff

private fun trimPath(path: Path, start: Float, stop: Float): Path {
  if (start <= 0f && stop >= 1f) return path
  val result = Path()
  if (start < stop) {
    val measure = PathMeasure().apply { setPath(path, forceClosed = false) }
    measure.getSegment(
      start.coerceAtLeast(0f) * measure.length,
      stop.coerceAtMost(1f) * measure.length,
      result,
      startWithMoveTo = true,
    )
  }
  return result
}

internal fun isThemeVisible(requestedTheme: Int, operationTheme: Int): Boolean =
  requestedTheme == RcTheme.UNSPECIFIED ||
    operationTheme == RcTheme.UNSPECIFIED ||
    operationTheme == requestedTheme

private fun DrawScope.drawIdOperation(
  operation: RcIdOperation,
  paint: RcPaintState,
  state: RcPlayerState,
  computedPaths: Map<Int, Path>,
) {
  when (operation.opcode) {
    RcOpcodes.DRAW_PATH -> {
      drawRcPath(pathForId(state.drawId(operation.id), state, computedPaths), paint)
    }
    RcOpcodes.CLIP_PATH -> {
      // AndroidX packs the path id in the low 20 bits and the Region.Op in the high byte.
      val pathId = operation.id and 0x000fffff
      val regionOp = operation.id shr 24
      drawContext.canvas.clipPath(
        pathForId(pathId, state, computedPaths),
        if (regionOp == 1) ClipOp.Difference else ClipOp.Intersect,
      )
    }
  }
}

private fun DrawScope.drawRcPath(path: Path, paint: RcPaintState) {
  val brush = paint.brush
  if (brush == null) {
    drawPath(
      path = path,
      color = paint.composeColor(),
      style = paint.style(),
      colorFilter = paint.colorFilter,
      blendMode = paint.blendMode,
    )
  } else {
    drawPath(
      path = path,
      brush = brush,
      alpha = paint.effectiveAlpha(),
      style = paint.style(),
      colorFilter = paint.colorFilter,
      blendMode = paint.blendMode,
    )
  }
}

/**
 * The path [id] names, or an empty one when the document never defined it: AndroidPaintContext's
 * `getPath` hands back a fresh `Path` when there is no path data, so a `DrawPath` draws nothing, a
 * `ClipPath` clips everything away and a `MatrixFromPath` measures a zero-length path.
 */
private fun pathForId(id: Int, state: RcPlayerState, computedPaths: Map<Int, Path>): Path =
  computedPaths[id] ?: state.path(id)?.let { buildPath(it, state) } ?: Path()

/** Convert AndroidX's padded float-word path encoding without canonicalising command NaNs. */
private fun buildPath(data: RcPathData, state: RcPlayerState): Path {
  val path =
    Path().apply {
      fillType = if (data.winding == 1) PathFillType.EvenOdd else PathFillType.NonZero
    }
  var index = 0
  // Common `Path` cannot report its current point, and a conic drawn as quads needs its start.
  var lastX = 0f
  var lastY = 0f
  var contourX = 0f
  var contourY = 0f
  fun argument(): Float {
    if (index >= data.words.size) error("Truncated PathData ${data.id} at word $index")
    return state.resolve(data.words[index++])
  }
  fun skipLegacyPadding() {
    if (index + 2 > data.words.size) error("Truncated PathData ${data.id} legacy padding")
    index += 2
  }
  while (index < data.words.size) {
    // AndroidX reads the command with `idFromNan` alone, so a word that is not a NaN still names a
    // command by its low bits.
    when (data.words[index++].pathCommand()) {
      RcPathCommands.MOVE -> {
        lastX = argument()
        lastY = argument()
        contourX = lastX
        contourY = lastY
        path.moveTo(lastX, lastY)
      }
      RcPathCommands.LINE -> {
        skipLegacyPadding()
        lastX = argument()
        lastY = argument()
        path.lineTo(lastX, lastY)
      }
      RcPathCommands.QUADRATIC -> {
        skipLegacyPadding()
        val cx = argument()
        val cy = argument()
        lastX = argument()
        lastY = argument()
        path.quadraticTo(cx, cy, lastX, lastY)
      }
      RcPathCommands.CONIC -> {
        skipLegacyPadding()
        val cx = argument()
        val cy = argument()
        val x = argument()
        val y = argument()
        path.rcConicTo(lastX, lastY, cx, cy, x, y, argument())
        lastX = x
        lastY = y
      }
      RcPathCommands.CUBIC -> {
        skipLegacyPadding()
        val c1x = argument()
        val c1y = argument()
        val c2x = argument()
        val c2y = argument()
        lastX = argument()
        lastY = argument()
        path.cubicTo(c1x, c1y, c2x, c2y, lastX, lastY)
      }
      RcPathCommands.CLOSE -> {
        path.close()
        lastX = contourX
        lastY = contourY
      }
      RcPathCommands.DONE -> return path
      // AndroidX's `FloatsToPath.genPath` logs an odd command and never moves past it, so nothing
      // after it reaches the path. Keep what came before, as the GPUI player does.
      else -> return path
    }
  }
  return path
}

private fun DrawScope.draw4(operation: RcDraw4, paint: RcPaintState, state: RcPlayerState) {
  val a = state.resolve(operation.first)
  val b = state.resolve(operation.second)
  val c = state.resolve(operation.third)
  val d = state.resolve(operation.fourth)
  when (operation.opcode) {
    RcOpcodes.DRAW_RECT -> {
      val topLeft = Offset(a, b)
      val size = Size(c - a, d - b)
      val brush = paint.brush
      if (brush == null) {
        drawRect(
          paint.composeColor(),
          topLeft,
          size,
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      } else {
        drawRect(
          brush,
          topLeft,
          size,
          alpha = paint.effectiveAlpha(),
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      }
    }
    RcOpcodes.DRAW_OVAL -> {
      val brush = paint.brush
      if (brush == null) {
        drawOval(
          paint.composeColor(),
          Offset(a, b),
          Size(c - a, d - b),
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      } else {
        drawOval(
          brush,
          Offset(a, b),
          Size(c - a, d - b),
          alpha = paint.effectiveAlpha(),
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      }
    }
    RcOpcodes.DRAW_LINE -> {
      val brush = paint.brush
      if (brush == null) {
        drawLine(
          paint.composeColor(),
          Offset(a, b),
          Offset(c, d),
          strokeWidth = paint.strokeWidth,
          cap = paint.strokeCap,
          pathEffect = paint.pathEffect,
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      } else {
        drawLine(
          brush,
          Offset(a, b),
          Offset(c, d),
          strokeWidth = paint.strokeWidth,
          cap = paint.strokeCap,
          pathEffect = paint.pathEffect,
          alpha = paint.effectiveAlpha(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      }
    }
    RcOpcodes.CLIP_RECT -> drawContext.canvas.clipRect(a, b, c, d)
    RcOpcodes.MATRIX_SCALE -> drawContext.transform.scale(a, b, rcMatrixPivot(c, d))
  }
}

private fun DrawScope.draw3(operation: RcDraw3, paint: RcPaintState, state: RcPlayerState) {
  val a = state.resolve(operation.first)
  val b = state.resolve(operation.second)
  val c = state.resolve(operation.third)
  when (operation.opcode) {
    RcOpcodes.DRAW_CIRCLE -> {
      // A gradient set on the paint shades a circle as it does a rect: drawing the flat colour
      // instead painted `canvas_shader_gradient`'s sweep-gradient disc solid black.
      val brush = paint.brush
      if (brush == null) {
        drawCircle(
          paint.composeColor(),
          c,
          Offset(a, b),
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      } else {
        drawCircle(
          brush,
          c,
          Offset(a, b),
          alpha = paint.effectiveAlpha(),
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      }
    }
    RcOpcodes.MATRIX_ROTATE -> drawContext.transform.rotate(a, rcMatrixPivot(b, c))
  }
}

/** AndroidX encodes an omitted matrix pivot as NaN in the first pivot coordinate. */
internal fun rcMatrixPivot(x: Float, y: Float): Offset =
  if (x.isNaN()) Offset.Zero else Offset(x, y)

private fun DrawScope.draw6(operation: RcDraw6, paint: RcPaintState, state: RcPlayerState) {
  val a = state.resolve(operation.first)
  val b = state.resolve(operation.second)
  val c = state.resolve(operation.third)
  val d = state.resolve(operation.fourth)
  val e = state.resolve(operation.fifth)
  val f = state.resolve(operation.sixth)
  when (operation.opcode) {
    RcOpcodes.DRAW_ROUND_RECT -> {
      val topLeft = Offset(a, b)
      val size = Size(c - a, d - b)
      val cornerRadius = CornerRadius(e, f)
      val brush = paint.brush
      if (brush == null) {
        drawRoundRect(
          paint.composeColor(),
          topLeft,
          size,
          cornerRadius,
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      } else {
        drawRoundRect(
          brush,
          topLeft,
          size,
          cornerRadius,
          alpha = paint.effectiveAlpha(),
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      }
    }
    RcOpcodes.DRAW_ARC,
    RcOpcodes.DRAW_SECTOR -> {
      val useCenter = operation.opcode == RcOpcodes.DRAW_SECTOR
      val brush = paint.brush
      if (brush == null) {
        drawArc(
          paint.composeColor(),
          e,
          f,
          useCenter = useCenter,
          topLeft = Offset(a, b),
          size = Size(c - a, d - b),
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      } else {
        drawArc(
          brush,
          e,
          f,
          useCenter = useCenter,
          topLeft = Offset(a, b),
          size = Size(c - a, d - b),
          alpha = paint.effectiveAlpha(),
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      }
    }
  }
}

private fun DrawScope.transform2(operation: RcTransform2, state: RcPlayerState) {
  val a = state.resolve(operation.first)
  val b = state.resolve(operation.second)
  when (operation.opcode) {
    RcOpcodes.MATRIX_TRANSLATE -> drawContext.transform.translate(a, b)
    RcOpcodes.MATRIX_SKEW -> {
      val matrix =
        Matrix().apply {
          this[1, 0] = a
          this[0, 1] = b
        }
      drawContext.transform.transform(matrix)
    }
  }
}

private fun applyPaint(
  operation: RcPaintData,
  state: RcPaintState,
  values: RcPlayerState,
  images: Map<Int, ImageBitmap>,
  shaders: Map<Int, RcShaderData>,
) {
  var index = 0
  while (index < operation.words.size) {
    val command = operation.words[index++]
    when (command and 0xffff) {
      1 ->
        state.textSize =
          rcTextSizePixels(
            size =
              values.resolve(
                ee.schimke.composeai.rcplayer.protocol.RcFloatWord(operation.words[index++]),
              ),
            previous = state.textSize,
          )
      4 -> state.color = operation.words[index++] // PaintBundle.COLOR
      5 ->
        state.strokeWidth =
          values.resolve(
            ee.schimke.composeai.rcplayer.protocol.RcFloatWord(operation.words[index++]),
          )
      PAINT_STROKE_MITER ->
        state.strokeMiter = values.resolve(RcFloatWord(operation.words[index++]))
      7 ->
        state.strokeCap =
          when (command ushr 16) {
            1 -> StrokeCap.Round
            2 -> StrokeCap.Square
            else -> StrokeCap.Butt
          }
      8 -> state.stroke = command ushr 16 == 1
      9 -> {
        val shaderId = operation.words[index++]
        if (shaderId == 0) {
          state.baseShader = null
          state.runtimeShaderOwner = null
          state.brush = null
        } else {
          val runtimeShader = buildRuntimeShader(shaderId, values, images, shaders)
          state.runtimeShaderOwner = runtimeShader.owner
          state.baseShader = runtimeShader.shader
          state.brush = constantShaderBrush(runtimeShader.shader)
        }
      }
      11 -> index = applyGradient(operation.words, index, command, state, values)
      12 ->
        state.alpha =
          values
            .resolve(ee.schimke.composeai.rcplayer.protocol.RcFloatWord(operation.words[index++]))
            .coerceIn(0f, 1f)
      15 ->
        state.strokeJoin =
          when (command ushr 16) {
            1 -> StrokeJoin.Round
            2 -> StrokeJoin.Bevel
            else -> StrokeJoin.Miter
          }
      18 -> {
        state.blendModeValue = command ushr 16
        state.blendMode = blendMode(state.blendModeValue)
      }
      // Sampling hints whose value is packed in the command's high bits, with no operand word. A
      // container painter emits FILTER_BITMAP ahead of its TEXTURE, so rejecting one rejected the
      // whole document. The bitmap ones set how scaled bitmaps are sampled, as the embedded player
      // maps them; ANTI_ALIAS is Compose's to decide and is consumed.
      10 ->
        state.filterQuality =
          when (command ushr 16) {
            0 -> FilterQuality.None
            1 -> FilterQuality.Low
            2 -> FilterQuality.Medium
            3 -> FilterQuality.High
            else -> FilterQuality.Low
          }
      17 ->
        state.filterQuality = if (command ushr 16 != 0) FilterQuality.Low else FilterQuality.None
      14 -> Unit
      19 -> state.color = values.color(operation.words[index++])
      13 -> {
        state.colorFilter =
          ColorFilter.tint(Color(operation.words[index++]), blendMode(command ushr 16))
      }
      20 -> {
        state.colorFilter =
          ColorFilter.tint(
            Color(values.color(operation.words[index++])),
            blendMode(command ushr 16),
          )
      }
      21 -> state.colorFilter = null
      22 -> {
        val matrixId =
          ee.schimke.composeai.rcplayer.protocol.RcFloatWord(operation.words[index++]).referencedId
        val shader = state.baseShader
        if (shader != null) {
          state.brush =
            constantShaderBrush(transformRcShader(shader, matrixId?.let(values::matrixValues)))
        }
      }
      23 -> {
        val count = command ushr 16
        val axes = mutableListOf<RcFontAxis>()
        repeat(count) {
          val tag = paintFontAxisTag(operation.words[index++], values)
          val value =
            values.resolve(
              ee.schimke.composeai.rcplayer.protocol.RcFloatWord(operation.words[index++]),
            )
          // The face is instanced at every axis below; wght/ital/slnt also pick the face when the
          // family is not a variable host face, as a static family's weights and styles do.
          when (tag) {
            "wght" -> state.fontWeight = FontWeight(rcFontWeight(value))
            "ital" -> state.fontStyle = if (value >= 0.5f) FontStyle.Italic else FontStyle.Normal
            "slnt" -> state.fontStyle = if (value != 0f) FontStyle.Italic else FontStyle.Normal
          }
          if (tag != null) axes += RcFontAxis(tag, value)
        }
        state.fontVariations = RcFontVariations(axes).takeUnless { it.isEmpty }
      }
      24 -> {
        val imageId = operation.words[index++]
        val tileModes = operation.words[index++]
        index++ // filter/max-anisotropy; Compose owns bitmap sampling.
        state.baseShader =
          images[imageId]?.let {
            ImageShader(
              it,
              gradientTileMode(tileModes and 0xf),
              gradientTileMode((tileModes ushr 16) and 0xf),
            )
          }
        state.brush = state.baseShader?.let(::constantShaderBrush)
      }
      16 -> {
        val style = command ushr 16
        val fontType = operation.words[index++]
        state.fontType = fontType
        val typeface = rcPaintTypeface(fontType, style, values::text, state.documentFonts)
        state.fontName = typeface.familyName
        state.fontDataId = typeface.fontDataId
        state.fontWeight = FontWeight((style and 0x3ff).takeIf { it > 0 } ?: 400)
        state.fontStyle = if (style and 0x800 != 0) FontStyle.Italic else FontStyle.Normal
      }
      PAINT_PATH_EFFECT -> {
        val count = command ushr 16
        state.pathEffect =
          when (
            val effect =
              rcPathEffect(operation.words, index, count) { word ->
                values.resolve(RcFloatWord(word))
              }
          ) {
            is RcPathEffect.Dash -> PathEffect.dashPathEffect(effect.intervals, effect.phase)
            // An effect the player cannot draw strokes solid, as the support report says.
            RcPathEffect.None,
            is RcPathEffect.Unsupported -> null
          }
        index += count
      }
      else -> error("Paint command ${command and 0xffff} is not implemented by the baseline player")
    }
  }
}

private fun buildRuntimeShader(
  shaderId: Int,
  state: RcPlayerState,
  images: Map<Int, ImageBitmap>,
  shaders: Map<Int, RcShaderData>,
): RcRuntimeShader {
  val data =
    requireNotNull(
      shaders[shaderId]
        ?: state.document.operations.filterIsInstance<RcShaderData>().lastOrNull {
          it.shaderId == shaderId
        },
    ) {
      "Missing ShaderData for shader $shaderId"
    }
  val source =
    requireNotNull(state.text(data.shaderTextId)) {
      "Shader $shaderId references missing text ${data.shaderTextId}"
    }
  return try {
    val builder = rcRuntimeShaderBuilder(source)
    data.floatUniforms.forEach { (name, words) ->
      val dynamic = words.singleOrNull()?.referencedId?.let(state::floatValues)
      builder.floatUniform(name, dynamic ?: words.map(state::resolve).toFloatArray())
    }
    data.intUniforms.forEach { (name, values) ->
      require(values.size in 1..4) {
        "Shader $shaderId integer uniform '$name' has ${values.size} values; expected 1..4"
      }
      builder.intUniform(name, values.toIntArray())
    }
    data.bitmapUniforms.forEach { (name, bitmapId) ->
      val image =
        requireNotNull(images[bitmapId]) {
          "Shader $shaderId bitmap uniform '$name' references missing bitmap $bitmapId"
        }
      builder.bitmapUniform(name, image)
    }
    builder.build()
  } catch (failure: Throwable) {
    throw IllegalArgumentException(
      "Shader $shaderId is unsupported by the platform runtime: ${failure.message}",
      failure,
    )
  }
}

/**
 * The most colours a gradient holds: its descriptor's low byte, as AndroidX writes and plays it
 * (`PaintBundle`). Only the first [GRADIENT_COLOR_ID_SLOTS] may be colour ids.
 */
internal const val MAX_GRADIENT_COLORS: Int = 255

/** How many of a gradient's colours its descriptor's high half can mark as colour ids. */
internal const val GRADIENT_COLOR_ID_SLOTS: Int = 16

/**
 * Whether a gradient's [colorIndex]th colour is a colour id under [idMask]. Past the mask's 16
 * slots it never is: a shift of 32 or more would wrap onto an earlier colour's bit.
 */
internal fun isGradientColorId(idMask: Int, colorIndex: Int): Boolean =
  colorIndex < GRADIENT_COLOR_ID_SLOTS && idMask and (1 shl colorIndex) != 0

private fun applyGradient(
  words: List<Int>,
  startIndex: Int,
  command: Int,
  state: RcPaintState,
  values: RcPlayerState,
): Int {
  var index = startIndex
  val descriptor = words[index++]
  val colorCount = descriptor and 0xff
  val colorIdMask = descriptor ushr 16
  val colors =
    List(colorCount) { colorIndex ->
      val word = words[index++]
      Color(if (isGradientColorId(colorIdMask, colorIndex)) values.color(word) else word)
    }
  val stopCount = words[index++]
  val stops = List(stopCount) { values.resolve(RcFloatWord(words[index++])) }
  fun coordinate(): Float = values.resolve(RcFloatWord(words[index++]))
  // A gradient replaces the preceding shader, so a following SHADER_MATRIX clear must not
  // resurrect an image texture from an earlier PaintData operation.
  state.baseShader = null
  state.brush =
    when (command ushr 16) {
      0 -> {
        val start = Offset(coordinate(), coordinate())
        val end = Offset(coordinate(), coordinate())
        val tileMode = gradientTileMode(words[index++])
        if (stops.isEmpty()) Brush.linearGradient(colors, start, end, tileMode)
        else
          Brush.linearGradient(
            *stops.zip(colors).map { it.first to it.second }.toTypedArray(),
            start = start,
            end = end,
            tileMode = tileMode,
          )
      }
      1 -> {
        val center = Offset(coordinate(), coordinate())
        val radius = coordinate()
        val tileMode = gradientTileMode(words[index++])
        if (stops.isEmpty()) Brush.radialGradient(colors, center, radius, tileMode)
        else
          Brush.radialGradient(
            *stops.zip(colors).map { it.first to it.second }.toTypedArray(),
            center = center,
            radius = radius,
            tileMode = tileMode,
          )
      }
      2 -> {
        val center = Offset(coordinate(), coordinate())
        if (stops.isEmpty()) Brush.sweepGradient(colors, center)
        else
          Brush.sweepGradient(
            *stops.zip(colors).map { it.first to it.second }.toTypedArray(),
            center = center,
          )
      }
      else -> error("Gradient type ${command ushr 16} is not implemented")
    }
  return index
}

private fun constantShaderBrush(shader: Shader): Brush =
  object : ShaderBrush() {
    override fun createShader(size: Size): Shader = shader
  }

internal expect fun transformRcShader(shader: Shader, matrix: FloatArray?): Shader

private fun gradientTileMode(value: Int): TileMode =
  when (value) {
    1 -> TileMode.Repeated
    2 -> TileMode.Mirror
    3 -> TileMode.Decal
    else -> TileMode.Clamp
  }

/**
 * The axis tag a `FONT_AXIS` word names. AndroidX writes the text id of the tag (`RcPaint.setAxis`
 * and the Compose paint tracker both `addText` it); a four-character code packed into the word is
 * also accepted, for documents written by hand. Null when the word is neither.
 */
internal fun paintFontAxisTag(word: Int, values: RcPlayerState): String? =
  values.text(word)?.takeIf(::isFontAxisTag) ?: fourCharacterTag(word)

internal fun fourCharacterTag(word: Int): String? =
  CharArray(4) { ((word ushr (24 - it * 8)) and 0xff).toChar() }
    .concatToString()
    .takeIf(::isFontAxisTag)

/**
 * An OpenType axis tag: four printable ASCII characters, not starting with a space. Anything else
 * would fail when the face is instanced and take the whole family down to the default with it.
 */
internal fun isFontAxisTag(tag: String): Boolean =
  tag.length == 4 && tag.all { it in ' '..'~' } && tag[0] != ' '

private fun blendMode(value: Int): BlendMode =
  when (value) {
    0 -> BlendMode.Clear
    1 -> BlendMode.Src
    2 -> BlendMode.Dst
    3 -> BlendMode.SrcOver
    4 -> BlendMode.DstOver
    5 -> BlendMode.SrcIn
    6 -> BlendMode.DstIn
    7 -> BlendMode.SrcOut
    8 -> BlendMode.DstOut
    9 -> BlendMode.SrcAtop
    10 -> BlendMode.DstAtop
    11 -> BlendMode.Xor
    12 -> BlendMode.Plus
    13 -> BlendMode.Modulate
    14 -> BlendMode.Screen
    15 -> BlendMode.Overlay
    16 -> BlendMode.Darken
    17 -> BlendMode.Lighten
    18 -> BlendMode.ColorDodge
    19 -> BlendMode.ColorBurn
    20 -> BlendMode.Hardlight
    21 -> BlendMode.Softlight
    22 -> BlendMode.Difference
    23 -> BlendMode.Exclusion
    24 -> BlendMode.Multiply
    25 -> BlendMode.Hue
    26 -> BlendMode.Saturation
    27 -> BlendMode.Color
    28 -> BlendMode.Luminosity
    else -> BlendMode.SrcOver
  }
