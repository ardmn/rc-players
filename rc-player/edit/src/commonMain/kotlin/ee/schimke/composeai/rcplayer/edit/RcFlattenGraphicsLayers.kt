package ee.schimke.composeai.rcplayer.edit

import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBorderModifier
import ee.schimke.composeai.rcplayer.protocol.RcCanvasContent
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDocLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerAttribute
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos

/**
 * This document with static [RcGraphicsLayerModifier]s flattened into plain layout operations so
 * players that cannot draw `MODIFIER_GRAPHICS_LAYER` (or nested layers) — such as Android 16's
 * launcher widget `RemoteViews` player — render the same static frame without them.
 *
 * Run after baking host values ([hardcodeNamedValues]), stripping expression animations
 * ([withoutExpressionAnimations]), and folding constants ([optimize]), so animated layer attributes
 * have already resolved to literal floats.
 *
 * Each static layer (every attribute is a literal float, `COMPOSITING_STRATEGY_AUTO`, or an
 * irrelevant pivot/camera property) is handled as follows:
 * - **Invisible** (`alpha <= 0.005`, `|rotationX| >= 80°`, `scaleX == 0`, or `scaleY == 0`): the
 *   entire component subtree is dropped.
 * - **Identity** (`alpha >= 0.999`, `|rotationX| <= 0.5°`, `scaleX == 1`, `scaleY == 1`): the
 *   graphics-layer modifier is stripped.
 * - **Translucent** (`0.005 < alpha < 0.999`, `scaleX == 1`, `scaleY == 1`): flattened only when
 *   the subtree contains no unsupported drawing operations (text, borders, canvas, dynamic alpha,
 *   nested layers) and at most one alpha-absorbing draw ([RcBackgroundModifier] with literal alpha
 *   or constant `colorId`, or [RcImageLayout] with literal alpha), preserving group compositing.
 *   Subtrees with text, multiple draws, or unsupported operations retain their layer.
 * - **Tilted around X** (`0.5° < |rotationX| < 80°`, `scaleX == 1`, `scaleY == 1`): the modifier is
 *   stripped and the component's direct literal `EXACT`/`EXACT_DP` [RcHeightModifier] (or a `FILL`
 *   height, using the enclosing parent's literal height) is scaled by `cos(rotationX)`.
 * - **Dynamic or unsupported** (any NaN-encoded attribute, non-unit non-zero scale, or another
 *   non-zero transform): left untouched.
 *
 * Returns this document itself when there are no static graphics layers to flatten, or when its
 * containers do not balance.
 */
public fun RcDocument.flattenGraphicsLayers(): RcDocument {
  if (operations.none { it is RcGraphicsLayerModifier }) return this
  // Refuse to rewrite an unbalanced container stream.
  if (operationTree(operations) == null) return this
  val colors = operations.filterIsInstance<RcColorConstant>().associateBy { it.id }
  val out = ArrayList<RcOperation>(operations.size)
  flattenRange(
    ops = operations,
    from = 0,
    to = operations.size,
    parentHeight = null,
    alphaScale = 1f,
    colors = colors,
    out = out,
  )
  return if (out == operations) this else copy(operations = out)
}

private fun flattenRange(
  ops: List<RcOperation>,
  from: Int,
  to: Int,
  parentHeight: RcHeightModifier?,
  alphaScale: Float,
  colors: Map<Int, RcColorConstant>,
  out: MutableList<RcOperation>,
) {
  var i = from
  while (i < to) {
    val op = ops[i]
    if (op.opcode in RcOpcodes.CONTAINER_STARTS) {
      val end = findContainerEnd(ops, i, to)
      if (end < 0) {
        out += op
        i++
        continue
      }
      val directLayer = findDirectGraphicsLayer(ops, i + 1, end)
      val staticLayer = directLayer?.let(::parseStaticLayer)
      if (staticLayer != null) {
        val effectiveAlpha = (alphaScale * staticLayer.alpha).coerceIn(0f, 1f)
        val invisible =
          effectiveAlpha <= 0.005f ||
            abs(staticLayer.rotationX) >= 80f ||
            staticLayer.scaleX == 0f ||
            staticLayer.scaleY == 0f
        if (invisible) {
          i = end + 1
          continue
        }
        val canFlatten =
          staticLayer.scaleX == 1f &&
            staticLayer.scaleY == 1f &&
            (effectiveAlpha >= 0.999f ||
              canFlattenTranslucentSubtree(ops, i, end, directLayer, colors))
        if (canFlatten) {
          val heightFactor =
            if (abs(staticLayer.rotationX) > 0.5f) {
              cos(staticLayer.rotationX * PI / 180.0).toFloat().coerceIn(0.05f, 1f)
            } else 1f
          val ownHeight =
            findDirectLiteralHeight(ops, i + 1, end)?.let { h ->
              if (heightFactor < 0.999f) scaleHeight(h, heightFactor) else h
            }
              ?: parentHeight?.let { h ->
                if (heightFactor < 0.999f) scaleHeight(h, heightFactor) else h
              }
          out += op.withScaledImageAlpha(effectiveAlpha)
          flattenContainerBody(
            ops = ops,
            from = i + 1,
            to = end,
            dropLayer = directLayer,
            heightFactor = heightFactor,
            parentHeight = parentHeight,
            childParentHeight = ownHeight,
            alphaScale = effectiveAlpha,
            colors = colors,
            out = out,
          )
          out += ops[end]
          i = end + 1
          continue
        }
      }
      val nextParentHeight = findDirectLiteralHeight(ops, i + 1, end) ?: parentHeight
      out += op.withScaledImageAlpha(alphaScale)
      flattenRange(ops, i + 1, end, nextParentHeight, alphaScale, colors, out)
      out += ops[end]
      i = end + 1
    } else {
      out +=
        if (alphaScale < 0.999f && op is RcBackgroundModifier) {
          op.withScaledAlpha(alphaScale, colors)
        } else op
      i++
    }
  }
}

private fun flattenContainerBody(
  ops: List<RcOperation>,
  from: Int,
  to: Int,
  dropLayer: RcGraphicsLayerModifier,
  heightFactor: Float,
  parentHeight: RcHeightModifier?,
  childParentHeight: RcHeightModifier?,
  alphaScale: Float,
  colors: Map<Int, RcColorConstant>,
  out: MutableList<RcOperation>,
) {
  var i = from
  while (i < to) {
    val op = ops[i]
    if (op === dropLayer) {
      i++
      continue
    }
    if (op.opcode in RcOpcodes.CONTAINER_STARTS) {
      val end = findContainerEnd(ops, i, to)
      if (end >= 0) {
        flattenRange(ops, i, end + 1, childParentHeight, alphaScale, colors, out)
        i = end + 1
        continue
      }
    }
    val rewritten =
      when {
        heightFactor < 0.999f && op is RcHeightModifier && isLiteralHeight(op) ->
          scaleHeight(op, heightFactor)
        heightFactor < 0.999f &&
          op is RcHeightModifier &&
          op.type == DIMENSION_FILL &&
          parentHeight != null -> scaleHeight(parentHeight, heightFactor)
        alphaScale < 0.999f && op is RcBackgroundModifier -> op.withScaledAlpha(alphaScale, colors)
        else -> op
      }
    out += rewritten
    i++
  }
}

private data class StaticLayer(
  val alpha: Float,
  val rotationX: Float,
  val scaleX: Float,
  val scaleY: Float,
)

private fun parseStaticLayer(modifier: RcGraphicsLayerModifier): StaticLayer? {
  var alpha = 1f
  var rotationX = 0f
  var scaleX = 1f
  var scaleY = 1f
  for (attribute in modifier.attributes) {
    when (attribute) {
      is RcGraphicsLayerAttribute.FloatValue -> {
        val word = attribute.value
        if (word.isNaNEncoded) return null
        when (attribute.index) {
          RcGraphicsLayerModifier.ALPHA -> alpha = word.value
          RcGraphicsLayerModifier.ROTATION_X -> rotationX = word.value
          RcGraphicsLayerModifier.SCALE_X -> scaleX = word.value
          RcGraphicsLayerModifier.SCALE_Y -> scaleY = word.value
          in LAYER_IRRELEVANT -> Unit
          else -> if (word.value != 0f) return null
        }
      }
      is RcGraphicsLayerAttribute.IntValue -> {
        if (
          attribute.index != RcGraphicsLayerModifier.COMPOSITING_STRATEGY ||
            attribute.value != RcGraphicsLayerModifier.COMPOSITING_STRATEGY_AUTO
        ) {
          return null
        }
      }
    }
  }
  return StaticLayer(alpha = alpha, rotationX = rotationX, scaleX = scaleX, scaleY = scaleY)
}

private fun findContainerEnd(ops: List<RcOperation>, start: Int, limit: Int): Int {
  var depth = 0
  for (i in start until limit) {
    val op = ops[i]
    if (op.opcode in RcOpcodes.CONTAINER_STARTS) depth++
    else if (op.opcode == RcOpcodes.CONTAINER_END) {
      depth--
      if (depth == 0) return i
    }
  }
  return -1
}

private fun findDirectGraphicsLayer(
  ops: List<RcOperation>,
  from: Int,
  to: Int,
): RcGraphicsLayerModifier? {
  var depth = 0
  for (i in from until to) {
    val op = ops[i]
    if (depth == 0 && op is RcGraphicsLayerModifier) return op
    if (op.opcode in RcOpcodes.CONTAINER_STARTS) depth++
    else if (op.opcode == RcOpcodes.CONTAINER_END) depth--
  }
  return null
}

private fun findDirectLiteralHeight(
  ops: List<RcOperation>,
  from: Int,
  to: Int,
): RcHeightModifier? {
  var depth = 0
  var found: RcHeightModifier? = null
  for (i in from until to) {
    val op = ops[i]
    if (depth == 0 && op is RcHeightModifier && isLiteralHeight(op)) found = op
    if (op.opcode in RcOpcodes.CONTAINER_STARTS) depth++
    else if (op.opcode == RcOpcodes.CONTAINER_END) depth--
  }
  return found
}

private fun isLiteralHeight(op: RcHeightModifier): Boolean =
  (op.type == DIMENSION_EXACT || op.type == DIMENSION_EXACT_DP) && !op.value.isNaNEncoded

private fun scaleHeight(op: RcHeightModifier, factor: Float): RcHeightModifier =
  RcHeightModifier(op.type, RcFloatWord.literal(op.value.value * factor))

private fun canFlattenTranslucentSubtree(
  ops: List<RcOperation>,
  start: Int,
  end: Int,
  directLayer: RcGraphicsLayerModifier,
  colors: Map<Int, RcColorConstant>,
): Boolean {
  var alphaAbsorbingDraws = 0
  for (idx in start..end) {
    val candidate = ops[idx]
    if (candidate === directLayer) continue
    when (candidate) {
      is RcGraphicsLayerModifier -> return false
      is RcBackgroundModifier -> {
        val canAbsorb =
          if (!candidate.usesColorId) !candidate.alpha.isNaNEncoded else candidate.colorId in colors
        if (!canAbsorb) return false
        alphaAbsorbingDraws++
      }
      is RcImageLayout -> {
        if (candidate.alpha.isNaNEncoded) return false
        alphaAbsorbingDraws++
      }
      is RcBorderModifier,
      is RcTextLayout,
      is RcCoreText,
      is RcCanvasLayout,
      is RcCanvasContent,
      is RcDocLayout,
      is RcTextInputLayout -> return false
      else -> if (candidate.opcode == RcOpcodes.CANVAS_OPERATIONS) return false
    }
    if (alphaAbsorbingDraws > 1) return false
  }
  return true
}

private fun RcOperation.withScaledImageAlpha(scale: Float): RcOperation =
  if (scale < 0.999f && this is RcImageLayout && !alpha.isNaNEncoded) {
    copy(alpha = RcFloatWord.literal((alpha.value * scale).coerceIn(0f, 1f)))
  } else this

private fun RcBackgroundModifier.withScaledAlpha(
  scale: Float,
  colors: Map<Int, RcColorConstant>,
): RcBackgroundModifier {
  if (!usesColorId) {
    if (alpha.isNaNEncoded) return this
    return copy(alpha = RcFloatWord.literal((alpha.value * scale).coerceIn(0f, 1f)))
  }
  val argb = colors[colorId]?.argb ?: return this
  val a = (((argb ushr 24) and 0xFF) / 255f * scale).coerceIn(0f, 1f)
  val r = ((argb ushr 16) and 0xFF) / 255f
  val g = ((argb ushr 8) and 0xFF) / 255f
  val b = (argb and 0xFF) / 255f
  return copy(
    flags = flags and RcBackgroundModifier.COLOR_REFERENCE_FLAG.inv(),
    colorId = 0,
    red = RcFloatWord.literal(r),
    green = RcFloatWord.literal(g),
    blue = RcFloatWord.literal(b),
    alpha = RcFloatWord.literal(a),
  )
}

/** What a layer's look does not depend on unless another transform is set: its pivot and camera. */
private val LAYER_IRRELEVANT: Set<Int> =
  setOf(
    RcGraphicsLayerModifier.TRANSFORM_ORIGIN_X,
    RcGraphicsLayerModifier.TRANSFORM_ORIGIN_Y,
    RcGraphicsLayerModifier.CAMERA_DISTANCE,
  )

/** `DimensionModifierOperation.Type`: pixels, fill-parent, and dp. */
private const val DIMENSION_EXACT: Int = 0
private const val DIMENSION_FILL: Int = 1
private const val DIMENSION_EXACT_DP: Int = 6
