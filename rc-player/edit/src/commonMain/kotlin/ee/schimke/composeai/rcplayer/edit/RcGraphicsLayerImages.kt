package ee.schimke.composeai.rcplayer.edit

import ee.schimke.composeai.rcplayer.protocol.RcAccessibilitySemantics
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBorderModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasContent
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcCollapsibleColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcCollapsibleRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmap
import ee.schimke.composeai.rcplayer.protocol.RcDrawToBitmap
import ee.schimke.composeai.rcplayer.protocol.RcFitBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatFunctionCall
import ee.schimke.composeai.rcplayer.protocol.RcFloatFunctionDefine
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcFontData
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerAttribute
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderProperty
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcIncludeReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcMacroCall
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcMacroForEach
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcRemark
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcStateLayout
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import ee.schimke.composeai.rcplayer.protocol.startsContainer
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.sin

/** The size of a component as laid out, in pixels. */
public data class RcComponentSize(val width: Float, val height: Float)

/**
 * One graphics layer for an [RcLayerRasterizer] to draw: [document] played at [width] × [height]
 * pixels, drawn through [matrix] at [alpha], into an image of [imageWidth] × [imageHeight] pixels.
 */
public class RcLayerPicture
internal constructor(
  /** The component the layer is on. */
  public val componentId: Int,
  /**
   * The component alone, without its layer, or any other, so any player can draw it. It fills the
   * document, and every size it reads from outside itself is a constant.
   */
  public val document: RcDocument,
  public val width: Int,
  public val height: Int,
  /**
   * From [document]'s pixels to the image's: a 3 × 3 matrix by rows, perspective last, as
   * `android.graphics.Matrix.setValues` takes it.
   */
  public val matrix: List<Float>,
  /** The layer's opacity, for the whole drawing as a group. */
  public val alpha: Float,
  public val imageWidth: Int,
  public val imageHeight: Int,
)

/**
 * What an [RcLayerRasterizer] drew: an encoded image in any format the target's player decodes. It
 * is drawn over the picture's whole area, so it may be smaller than that where bytes matter more
 * than detail.
 */
public class RcLayerImage(public val data: ByteArray, public val width: Int, public val height: Int)

/** Draws a layer to an image for [graphicsLayersAsImages], with whatever player the host has. */
public fun interface RcLayerRasterizer {
  /** [picture] as an image, or null to leave its layer as it is. */
  public fun rasterize(picture: RcLayerPicture): RcLayerImage?
}

/** A document whose graphics layers were drawn to images, and what was done with each. */
public data class RcLayerImages(
  val document: RcDocument,
  /** Component ids of the layers now shown as images. */
  val images: List<Int>,
  /** Component ids of the layers left as they were. */
  val skipped: List<Int>,
)

/**
 * This document with its graphics layers drawn to images by [rasterizer], for a player that can't
 * draw `MODIFIER_GRAPHICS_LAYER`: Android 16's launcher accepts one but leaves its component out,
 * and has no operation that could stand in for a perspective tilt. The author writes the layer as
 * it should look; this gives the target an equivalent document.
 *
 * **The result is a still.** A layer's drawing is captured as it is now, so nothing in it animates,
 * follows a theme, or reads a value the host changes later. Serve a new document for each change.
 * Run after baking host values ([hardcodeNamedValues]) and [collapseConstantStateLayouts], and
 * before [flattenGraphicsLayers], which approximates a tilt, and [optimize], which drops the
 * definitions only the captured drawing read.
 *
 * Each layer whose attributes are constant is handled as follows, innermost first, so a layer
 * inside another is part of the outer one's image:
 * - One that changes nothing, and isn't drawn off screen as a group, is removed, and one that shows
 *   nothing keeps only its space.
 * - An opacity [flattenGraphicsLayers] can carry exactly is flattened, with no image.
 * - Any other scale, turn, move or opacity becomes an image, in a component of the same id, size
 *   and place. A layer draws outside its component without changing its layout, and so does the
 *   image. A screen reader still finds the text and labels that were inside it, each as large as
 *   the component.
 *
 * A layer is left as it was, and listed in [RcLayerImages.skipped], when an attribute isn't
 * constant; when it has a shadow, blur, shape or modulated alpha; when something inside it takes
 * taps, which an image can't; when the component itself takes taps and the layer moves it, since
 * the taps would stay behind; when its component's size is unknown, or has padding outside it, its
 * layer or its taps; when it draws straight into itself, not in a canvas, scrolls, clips to a path,
 * or is aligned by a baseline; when something outside it reads the size or place of a component
 * inside it; when its drawing reads the window's size, its own place, or a size or place outside it
 * that isn't known; when it needs a function or a conditional value defined outside it; when it
 * draws into a bitmap used outside it, or uses one drawn into there; when a text or label inside it
 * may not be showing; when it blends with what is behind it; when it is on the document's root;
 * when the document has macros or referenced operations; or when [rasterizer] declines it. What a
 * component draws outside its own bounds may be cut off.
 *
 * [componentSize] is the size of a component in pixels as the document is laid out on [display],
 * from a player or from [hardcodeComponentSizes]'s rules, or null when unknown. The result is for
 * that display and size alone. Images are larger than drawing operations: check [sizeReport]
 * against the target's limits.
 */
public fun RcDocument.graphicsLayersAsImages(
  rasterizer: RcLayerRasterizer,
  display: RcDisplay = RcDisplay.DEFAULT,
  componentSize: (componentId: Int) -> RcComponentSize?,
): RcLayerImages {
  val unchanged = RcLayerImages(this, emptyList(), emptyList())
  if (operations.none { it is RcGraphicsLayerModifier }) return unchanged
  // What a macro or an include expands to can write any id and any component.
  val expands = operations.any {
    it is RcMacroDefine ||
      it is RcMacroCall ||
      it is RcMacroForEach ||
      it is RcReferencedOperations ||
      it is RcIncludeReferencedOperations
  }
  var document = this
  val images = mutableListOf<Int>()
  val skipped = mutableListOf<Int>()
  while (true) {
    val tree = operationTree(document.operations) ?: return unchanged
    val node = tree.firstNotNullOfOrNull { it.innermostLayer(skipped) } ?: break
    val id = node.operation.declaredComponentId() ?: break
    val replaced =
      if (expands) null
      else LayerCapture(document, node, id, display, componentSize).replace(rasterizer)
    if (replaced == null) {
      skipped += id
      continue
    }
    if (replaced.image) images += id
    document =
      document.copy(
        operations =
          document.operations.take(node.start) +
            replaced.operations +
            document.operations.drop(node.end + 1),
      )
  }
  return RcLayerImages(document, images, skipped)
}

/** The first component with a layer of its own, and none inside it, that isn't in [skipped]. */
private fun RcOperationNode.innermostLayer(skipped: List<Int>): RcOperationNode? {
  children
    .firstNotNullOfOrNull { it.innermostLayer(skipped) }
    ?.let {
      return it
    }
  val id = operation.declaredComponentId() ?: return null
  return takeIf {
    id !in skipped && modifierNodes().any { it.operation is RcGraphicsLayerModifier }
  }
}

/** A component's own modifiers, containers among them: what comes before its content. */
private fun RcOperationNode.modifierNodes(): List<RcOperationNode> = children.takeWhile {
  !it.operation.isLayoutComponent()
}

private class Replaced(val operations: List<RcOperation>, val image: Boolean)

private class LayerCapture(
  private val document: RcDocument,
  private val node: RcOperationNode,
  private val id: Int,
  private val display: RcDisplay,
  private val componentSize: (Int) -> RcComponentSize?,
) {
  private val operations = document.operations

  /**
   * The document as this display plays it now, each operation at its own index: density and sizes
   * written in, animations settled, host values as they stand, and what follows from them folded.
   */
  private val settled =
    document
      .hardcodeDensity(display.density, display.fontScale)
      .let { it.copy(operations = it.operations.map(::asItIsNow)) }
      .withoutExpressionAnimations()
      .foldConstantExpressions()
      .operations
  private val values = RcValueAnalysis(settled)

  private fun asItIsNow(operation: RcOperation): RcOperation {
    // A name is the host's handle on the value beside it, which a still keeps.
    if (operation is RcNamedVariable) return RcRemark("")
    if (operation !is RcComponentValue) return operation
    val size = componentSize(operation.componentId) ?: return operation
    val value =
      when (operation.type) {
        RcComponentValue.WIDTH -> size.width
        RcComponentValue.HEIGHT -> size.height
        else -> return operation
      }
    return RcFloatConstant(operation.valueId, RcFloatWord.literal(value))
  }

  fun replace(rasterizer: RcLayerRasterizer): Replaced? {
    val modifiers = node.modifierNodes()
    val layerAt =
      modifiers.singleOrNull { it.operation is RcGraphicsLayerModifier }?.start ?: return null
    val layer = layer(operations[layerAt] as RcGraphicsLayerModifier, layerAt) ?: return null
    if (layer.isIdentity) {
      return Replaced(
        operations.subList(node.start, layerAt) + operations.subList(layerAt + 1, node.end + 1),
        image = false,
      )
    }
    flattened(layer, layerAt)?.let {
      return Replaced(it, image = false)
    }

    // A document without its root has no layout, nor a component without its content.
    val replaceable =
      node.operation !is RcRootLayout &&
        node.operation !is RcLayoutContent &&
        node.operation !is RcCanvasContent
    if (!replaceable) return null
    val size = componentSize(id)?.takeIf { it.width >= 1f && it.height >= 1f } ?: return null
    // Padding ahead of a size is outside it: the component's bounds aren't its size then.
    val lastSize = modifiers.indexOfLast { it.operation.isSize() }
    if (modifiers.take(lastSize.coerceAtLeast(0)).any { it.operation is RcPaddingModifier }) {
      return null
    }
    val content = node.children.drop(modifiers.size)
    if (content.any { it.takesTouch() }) return null
    // Nor are they the layer's, which is inside any padding ahead of it. A player may put a layer
    // off until something is drawn, and so inside the padding before that too.
    val drawnFrom =
      modifiers
        .firstOrNull { it.operation.isDrawn() && it.operation !is RcGraphicsLayerModifier }
        ?.start ?: node.end
    val paddedLayer = modifiers.any {
      it.start < maxOf(layerAt, drawnFrom) && settled[it.start].insets()
    }
    if (!layer.onlyFades && paddedLayer) return null
    // One drawn neither with the layer nor with its component would be drawn as if there were none.
    if (modifiers.any { !it.operation.hasItsPlace() }) return null
    // An offset after the layer, or after the first thing drawn, moves only part of the drawing.
    val layerFrom = minOf(layerAt, drawnFrom)
    if (modifiers.any { it.start > layerFrom && it.operation is RcOffsetModifier }) return null
    // The layer moves where a tap lands too, and the image alone would move away from its taps.
    if (!layer.onlyFades && modifiers.any { it.showsTouch() }) return null
    // Padding ahead of a tap is outside where it lands, and the image's component has none.
    val lastTap = modifiers.indexOfLast { it.showsTouch() }
    if (modifiers.take(lastTap.coerceAtLeast(0)).any { settled[it.start].insets() }) return null
    val lost = lostValues() ?: return null
    // One left as it was, inside this one, would leave a hole in the image.
    if (content.any { it.holdsLayer() }) return null

    // One that isn't drawn as a group blends with what is behind it, which an image doesn't have.
    val grouped = layer.isolated || layer.alpha < 1f
    if (!grouped && (node.start..node.end).any { settled[it].blendsWithWhatIsBehind() }) return null
    // Nothing in a component that can't be seen is read out either.
    if (layer.isInvisible) return Replaced(component(modifiers, size, emptyList()), image = false)
    val own = ownText(node, modifiers)
    val labels = labelsInside(node, modifiers) ?: return null
    if ((own + labels).any { op -> op.mentionedValues()?.any { it in lost } ?: true }) return null
    val bounds = layer.bounds(size) ?: return null
    val image =
      rasterizer.rasterize(
        RcLayerPicture(
          componentId = id,
          document = picture(modifiers, size) ?: return null,
          width = ceil(size.width).toInt(),
          height = ceil(size.height).toInt(),
          matrix = layer.matrix(size, bounds.left, bounds.top),
          alpha = layer.alpha,
          imageWidth = bounds.width,
          imageHeight = bounds.height,
        ),
      ) ?: return null
    if (image.width <= 0 || image.height <= 0) return null
    val bitmapId = ids.next()
    val drawing =
      listOf(
        RcBitmapData(
          bitmapId,
          image.width,
          image.height,
          RcBitmapData.TYPE_PNG_8888,
          RcBitmapData.ENCODING_INLINE,
          image.data,
        ),
        RcPaintData(listOf(PAINT_COLOR, WHITE, PAINT_FILTER_BITMAP or (1 shl 16))),
        RcDrawBitmap(
          bitmapId,
          RcFloatWord.literal(bounds.left.toFloat()),
          RcFloatWord.literal(bounds.top.toFloat()),
          RcFloatWord.literal((bounds.left + bounds.width).toFloat()),
          RcFloatWord.literal((bounds.top + bounds.height).toFloat()),
          0,
        ),
      )
    return Replaced(component(modifiers, size, drawing, own, labels), image = true)
  }

  private val ids by lazy {
    RcFreshIds(
      operations.flatMapTo(mutableSetOf()) { it.mentionedValues() ?: emptySet() },
      componentIds(operations),
    )
  }

  /** This component with an opacity carried by what it draws, where that is exact. */
  private fun flattened(layer: Layer, layerAt: Int): List<RcOperation>? {
    if (!layer.onlyFades || layer.isolated || layer.alpha <= FLATTENED_AWAY) return null
    val component =
      (node.start..node.end).map { if (it == layerAt) layer.asAlpha() else operations[it] }
    val colors = settled.filterIsInstance<RcColorConstant>()
    val flat = RcDocument(document.header, colors + component).flattenGraphicsLayers().operations
    if (flat.any { it is RcGraphicsLayerModifier } || flat.size == colors.size) return null
    return flat.drop(colors.size)
  }

  /**
   * What stands in for the component: its id, size and place, its taps, [drawing], and what a
   * screen reader reads: [own] text and the [labels] inside it. The values its content defined
   * stay, since ids are document-wide.
   */
  private fun component(
    modifiers: List<RcOperationNode>,
    size: RcComponentSize,
    drawing: List<RcOperation>,
    own: List<RcOperation> = emptyList(),
    labels: List<RcOperation> = emptyList(),
  ): List<RcOperation> = buildList {
    for (i in node.start..node.end) {
      if (operations[i].isKeptDefinition())
        add(if (operations[i] is RcComponentValue) settled[i] else operations[i])
    }
    add(RcBoxLayout(id, -1, START, TOP))
    addAll(exactly(size))
    val lastTap = modifiers.indexOfLast { it.showsTouch() }
    modifiers.forEachIndexed { index, it ->
      val op = it.operation
      // A clip ahead of a tap cuts where it lands as well as what is drawn.
      val drawn = op.isDrawn() && !(op.isClip() && index < lastTap)
      if (!op.isSize() && op !is RcPaddingModifier && !drawn && !op.isKeptDefinition()) {
        addAll(operations.subList(it.start, it.end + 1))
      }
    }
    addAll(own)
    add(RcLayoutContent(ids.nextComponent()))
    if (drawing.isNotEmpty()) {
      add(RcCanvasLayout(ids.nextComponent(), -1))
      addAll(filling())
      add(RcLayoutContent(ids.nextComponent()))
      addAll(drawing)
      add(END)
      add(END)
    }
    addAll(labels)
    add(END)
    add(END)
  }

  /**
   * The values that go with the component's content: those a container inside it works out, and
   * those that follow from them. Null when something outside the component reads one, or where a
   * component inside it is.
   */
  private fun lostValues(): Set<Int>? {
    val inside = node.start..node.end
    val components = inside.mapNotNullTo(HashSet()) { operations[it].declaredComponentId() }
    components -= id
    val measuresLost = { op: RcOperation -> op is RcComponentValue && op.componentId in components }
    val outside = operations.indices.filter { it !in inside }
    if (outside.any { measuresLost(operations[it]) }) return null
    if (callsFunctionOf(callers = outside, definers = inside)) return null
    if (drawsForOther(writers = inside, others = outside)) return null
    if (drawsForOther(writers = outside, others = inside)) return null
    // A loop or a condition goes too, and with it when what it holds is worked out.
    val unconditional = unconditionalOperations(operations) ?: return null
    // One measured inside is a constant by now, unless its size is unknown.
    val (kept, gone) =
      inside.partition {
        operations[it].isKeptDefinition() && unconditional[it] && !measuresLost(settled[it])
      }
    val lost = gone.flatMapTo(HashSet()) { operations[it].definedIds().orEmpty() }
    if (lost.isEmpty()) return lost
    // Nor does one that is kept hold its value without what it is worked out from.
    do {
      val more = kept.filter { i -> operations[i].mentionedValues()?.any { it in lost } ?: true }
    } while (lost.addAll(more.flatMap { operations[it].definedIds().orEmpty() }))
    val read = outside.any { i -> operations[i].mentionedValues()?.any { it in lost } ?: true }
    return lost.takeUnless { read }
  }

  /** What a text says to a screen reader without being told to, which an image of it doesn't. */
  private fun ownText(
    node: RcOperationNode,
    modifiers: List<RcOperationNode>,
  ): List<RcAccessibilitySemantics> {
    if (modifiers.any { it.operation is RcAccessibilitySemantics }) return emptyList()
    val textId =
      when (val text = node.operation) {
        is RcTextLayout -> text.textId
        is RcCoreText -> text.textId
        else -> return emptyList()
      }
    return listOf(
      RcAccessibilitySemantics(
        contentDescriptionId = 0,
        role = -1,
        textId = textId,
        stateDescriptionId = 0,
        mode = RcAccessibilitySemantics.MODE_SET,
        enabled = true,
        clickable = false,
      ),
    )
  }

  /**
   * What a screen reader finds inside [node], as components that draw nothing: each fills the
   * image, since where it was isn't known. Null when only the player can tell which of it is shown.
   */
  private fun labelsInside(
    node: RcOperationNode,
    modifiers: List<RcOperationNode>,
  ): List<RcOperation>? {
    val clears = modifiers.any {
      (it.operation as? RcAccessibilitySemantics)?.mode ==
        RcAccessibilitySemantics.MODE_CLEAR_AND_SET
    }
    if (clears) return emptyList()
    val labels = node.children.drop(modifiers.size).flatMap { labels(it) ?: return null }
    return labels.takeUnless { it.isNotEmpty() && node.operation.showsSomeOfItsContent() }
  }

  private fun labels(node: RcOperationNode): List<RcOperation>? {
    if (node.operation.declaredComponentId() == null && !node.operation.isLayoutComponent()) {
      return node.children.flatMap { labels(it) ?: return null }.takeIf { it.isEmpty() }
    }
    val modifiers = node.modifierNodes()
    val inside = labelsInside(node, modifiers) ?: return null
    val own =
      modifiers.map { it.operation }.filterIsInstance<RcAccessibilitySemantics>() +
        ownText(node, modifiers)
    if (own.isEmpty() && inside.isEmpty()) return emptyList()
    val visibility = modifiers.map { it.operation }.filterIsInstance<RcVisibilityModifier>()
    if (own.isEmpty() && visibility.isEmpty()) return inside
    return buildList {
      add(RcBoxLayout(ids.nextComponent(), -1, START, TOP))
      addAll(filling())
      addAll(visibility)
      addAll(own)
      add(RcLayoutContent(ids.nextComponent()))
      addAll(inside)
      add(END)
      add(END)
    }
  }

  private fun filling(): List<RcOperation> =
    listOf(
      RcWidthModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
      RcHeightModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
    )

  /**
   * Whether an operation of [writers] draws into a bitmap that one of [others] uses, or draws a
   * component of theirs into one: the two are no longer drawn together.
   */
  private fun drawsForOther(writers: Iterable<Int>, others: Iterable<Int>): Boolean {
    val drawn = writers.mapNotNull { operations[it] as? RcDrawToBitmap }.filter { it.bitmapId != 0 }
    if (drawn.isEmpty()) return false
    val own = writers.mapNotNullTo(HashSet()) { operations[it].declaredComponentId() }
    // One that isn't a component's id is a variable's, and may name any.
    if (drawn.any { it.mode and RcDrawToBitmap.MODE_COMPONENT_ID != 0 && it.color !in own }) {
      return true
    }
    val bitmaps = drawn.mapTo(HashSet()) { it.bitmapId }
    return others.any { i ->
      operations[i] !is RcBitmapData &&
        operations[i].mentionedValues()?.any { it in bitmaps } ?: true
    }
  }

  /** Whether an operation of [callers] calls a function that is defined among [definers]. */
  private fun callsFunctionOf(callers: Iterable<Int>, definers: Iterable<Int>): Boolean {
    val functions =
      definers.mapNotNullTo(HashSet()) { (operations[it] as? RcFloatFunctionDefine)?.id }
    return functions.isNotEmpty() &&
      callers.any { (operations[it] as? RcFloatFunctionCall)?.functionId in functions }
  }

  /** The component alone, at its size, with the definitions the rest of the document gives it. */
  private fun picture(modifiers: List<RcOperationNode>, size: RcComponentSize): RcDocument? {
    val unconditional = unconditionalOperations(operations) ?: return null
    val outside = operations.indices.filter { it !in node.start..node.end }
    if (callsFunctionOf(callers = node.start..node.end, definers = outside)) return null
    val out = ArrayList<RcOperation>()
    fun isDefinition(i: Int): Boolean {
      val op = settled[i]
      // A size still measured is of a component that isn't in the picture.
      return unconditional[i] &&
        !op.startsContainer &&
        op.definedIds() != null &&
        op !is RcComponentValue
    }
    for (i in 0 until node.start) if (isDefinition(i)) out += settled[i]
    // One written later is read too, unless it only changes a value this component read before.
    val defined = out.flatMapTo(HashSet()) { it.definedIds().orEmpty() }
    for (i in node.end + 1 until settled.size) {
      if (isDefinition(i) && settled[i].definedIds().orEmpty().none { it in defined }) {
        out += settled[i]
      }
    }
    out += RcRootLayout(ids.nextComponent())
    out += RcLayoutContent(ids.nextComponent())
    out += node.operation
    out += exactly(size)
    modifiers.forEach {
      val op = it.operation
      if (
        op.isKeptDefinition() ||
          op is RcPaddingModifier ||
          op.isDrawn() && op !is RcGraphicsLayerModifier
      ) {
        out += settled.subList(it.start, it.end + 1)
      }
    }
    val content = modifiers.lastOrNull()?.end ?: node.start
    out += settled.subList(content + 1, node.end + 1)
    out += END
    out += END
    val width = ceil(size.width).toInt()
    val height = ceil(size.height).toInt()
    val header = document.header
    val sized =
      header.copy(
        legacyWidth = width,
        legacyHeight = height,
        properties =
          if (!header.modern) header.properties
          else
            header.properties.filterNot { it.key in DOCUMENT_SIZE } +
              RcHeaderProperty(RcHeader.DOC_WIDTH, RcHeaderValue.IntValue(width)) +
              RcHeaderProperty(RcHeader.DOC_HEIGHT, RcHeaderValue.IntValue(height)),
      )
    val picture = RcDocument(sized, out).optimize()
    // Played alone, the document's window is this component's, nothing outside it is laid out, and
    // it is at the top left.
    val elsewhere =
      setOf(RcSystemVariables.WINDOW_WIDTH, RcSystemVariables.WINDOW_HEIGHT) +
        settled.indices.mapNotNull { i ->
          (settled[i] as? RcComponentValue)
            ?.takeIf { i !in node.start..node.end || it.isMovedWith(id) }
            ?.valueId
        }
    if (picture.operations.any { it.readsAnyOf(elsewhere) }) return null
    // Nor does it have a value that only a loop, a condition or a theme outside gives, whether the
    // drawing reads it or a definition that came along does.
    val gated =
      outside
        .filter { !unconditional[it] }
        .flatMapTo(HashSet()) { settled[it].definedIds().orEmpty() }
    if (gated.isEmpty()) return picture
    return picture.takeIf {
      it.operations.none { op -> op.mentionedValues()?.any { id -> id in gated } ?: true }
    }
  }

  /** [size] as this document writes one: in dp where it is written in dp, otherwise in pixels. */
  private fun exactly(size: RcComponentSize): List<RcOperation> {
    val inDp = document.header.densityBehavior == RcHeader.DENSITY_BEHAVIOR_DP
    val unit = if (inDp) display.density else 1f
    return listOf(
      RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(size.width / unit)),
      RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(size.height / unit)),
    )
  }

  /** The layer [modifier] is, or null when it isn't constant or has more than an image can show. */
  private fun layer(modifier: RcGraphicsLayerModifier, at: Int): Layer? {
    val floats = HashMap<Int, Float>()
    var isolated = false
    for (attribute in modifier.attributes) {
      when (attribute) {
        is RcGraphicsLayerAttribute.IntValue ->
          if (attribute.index in SHAPING && attribute.value != 0) {
            val offscreen =
              attribute.index == RcGraphicsLayerModifier.COMPOSITING_STRATEGY &&
                attribute.value == RcGraphicsLayerModifier.COMPOSITING_STRATEGY_OFFSCREEN
            if (!offscreen) return null
            isolated = true
          }
        is RcGraphicsLayerAttribute.FloatValue -> {
          val word = attribute.value
          val value =
            if (word.isNaNEncoded) values.float(word.referencedId ?: return null, at) else word
          if (value == null || value.isNaNEncoded || !value.value.isFinite()) return null
          if (attribute.index in SHAPING && value.value != 0f) return null
          floats[attribute.index] = value.value
        }
      }
    }
    fun of(index: Int, default: Float = 0f) = floats[index] ?: default
    return Layer(
      scaleX = of(RcGraphicsLayerModifier.SCALE_X, 1f),
      scaleY = of(RcGraphicsLayerModifier.SCALE_Y, 1f),
      rotationX = of(RcGraphicsLayerModifier.ROTATION_X),
      rotationY = of(RcGraphicsLayerModifier.ROTATION_Y),
      rotationZ = of(RcGraphicsLayerModifier.ROTATION_Z),
      // The format's own default, as every player reads it: the top left, not the middle.
      originX = of(RcGraphicsLayerModifier.TRANSFORM_ORIGIN_X),
      originY = of(RcGraphicsLayerModifier.TRANSFORM_ORIGIN_Y),
      translationX = of(RcGraphicsLayerModifier.TRANSLATION_X),
      translationY = of(RcGraphicsLayerModifier.TRANSLATION_Y),
      alpha = of(RcGraphicsLayerModifier.ALPHA, 1f).coerceIn(0f, 1f),
      cameraDistance = of(RcGraphicsLayerModifier.CAMERA_DISTANCE, DEFAULT_CAMERA_DISTANCE),
      isolated = isolated,
    )
  }
}

private class Bounds(val left: Int, val top: Int, val width: Int, val height: Int)

/** A layer's numbers, drawn as Android's `RenderNode` and Compose's `graphicsLayer` draw them. */
private class Layer(
  val scaleX: Float,
  val scaleY: Float,
  val rotationX: Float,
  val rotationY: Float,
  val rotationZ: Float,
  val originX: Float,
  val originY: Float,
  val translationX: Float,
  val translationY: Float,
  val alpha: Float,
  val cameraDistance: Float,
  /**
   * Drawn off screen as a group, so clearing or blending in it stops at its edge. An image is that
   * group; the drawing without its layer isn't.
   */
  val isolated: Boolean,
) {
  val onlyFades: Boolean =
    scaleX == 1f &&
      scaleY == 1f &&
      rotationX == 0f &&
      rotationY == 0f &&
      rotationZ == 0f &&
      translationX == 0f &&
      translationY == 0f

  val isIdentity: Boolean = onlyFades && alpha == 1f && !isolated

  val isInvisible: Boolean = alpha == 0f || scaleX == 0f || scaleY == 0f

  fun asAlpha(): RcGraphicsLayerModifier =
    RcGraphicsLayerModifier(
      listOf(
        RcGraphicsLayerAttribute.FloatValue(
          RcGraphicsLayerModifier.ALPHA,
          RcFloatWord.literal(alpha),
        ),
      ),
    )

  /**
   * From the component's pixels to the image's, whose corner is at [left], [top] of the component:
   * scaled about the pivot, turned about z, y, then x, seen by a camera on the pivot, and moved.
   */
  fun matrix(size: RcComponentSize, left: Int, top: Int): List<Float> =
    exact(size, left, top).map { it.toFloat() }

  private fun exact(size: RcComponentSize, left: Int, top: Int): DoubleArray {
    val x = radians(rotationX)
    val y = radians(rotationY)
    val z = radians(rotationZ)
    // Where one unit along each axis of the component lands: across, down, and away.
    val alongX = doubleArrayOf(cos(z) * scaleX, sin(z) * scaleX)
    val alongY = doubleArrayOf(-sin(z) * scaleY, cos(z) * scaleY)
    val camera = abs(cameraDistance.toDouble()).coerceAtLeast(MIN_CAMERA_DISTANCE) * CAMERA_PIXELS
    fun turned(v: DoubleArray) =
      doubleArrayOf(
        v[0] * cos(y),
        v[1] * cos(x) + v[0] * sin(y) * sin(x),
        (v[0] * sin(y) * cos(x) - v[1] * sin(x)) / camera,
      )
    val a = turned(alongX)
    val b = turned(alongY)
    val pivotX = originX.toDouble() * size.width
    val pivotY = originY.toDouble() * size.height
    val toX = pivotX + translationX - left
    val toY = pivotY + translationY - top
    val w = 1 - a[2] * pivotX - b[2] * pivotY
    return doubleArrayOf(
      a[0] + toX * a[2],
      b[0] + toX * b[2],
      -a[0] * pivotX - b[0] * pivotY + toX * w,
      a[1] + toY * a[2],
      b[1] + toY * b[2],
      -a[1] * pivotX - b[1] * pivotY + toY * w,
      a[2],
      b[2],
      w,
    )
  }

  /** The pixels the component's corners reach, or null when one is at or behind the camera. */
  fun bounds(size: RcComponentSize): Bounds? {
    val m = exact(size, 0, 0)
    val xs = mutableListOf<Double>()
    val ys = mutableListOf<Double>()
    for (x in listOf(0f, size.width)) {
      for (y in listOf(0f, size.height)) {
        val w = m[6] * x + m[7] * y + m[8]
        if (w <= NEAREST) return null
        xs += (m[0] * x + m[1] * y + m[2]) / w
        ys += (m[3] * x + m[4] * y + m[5]) / w
      }
    }
    // A hair's breadth of rounding isn't another row of pixels.
    val left = floor(xs.min() + ROUNDING).toInt()
    val top = floor(ys.min() + ROUNDING).toInt()
    val width = (ceil(xs.max() - ROUNDING).toInt() - left).coerceAtLeast(1)
    val height = (ceil(ys.max() - ROUNDING).toInt() - top).coerceAtLeast(1)
    return Bounds(left, top, width, height)
  }

  private fun radians(degrees: Float) = degrees * PI / 180.0
}

private val DOCUMENT_SIZE: Set<Int> = setOf(RcHeader.DOC_WIDTH, RcHeader.DOC_HEIGHT)

/** Whether this sets a paint that does more than draw over what is there, or one not known here. */
private fun RcOperation.blendsWithWhatIsBehind(): Boolean {
  if (this !is RcPaintData) return false
  val commands = commands() ?: return true
  return commands.any {
    words[it] and 0xffff == PAINT_BLEND_MODE && words[it] ushr 16 != BLEND_SRC_OVER
  }
}

/** Where in the words each command is, its operands after it; null when one is not known here. */
internal fun RcPaintData.commands(): List<Int>? {
  val commands = ArrayList<Int>()
  var at = 0
  while (at < words.size) {
    commands += at
    val command = words[at++]
    val packed = command ushr 16
    when (command and 0xffff) {
      PAINT_BLEND_MODE,
      in PAINT_WITHOUT_OPERANDS -> Unit
      in PAINT_WITH_AN_OPERAND -> at++
      PAINT_TEXTURE -> at += 3
      PAINT_FONT_AXIS -> at += packed * 2
      PAINT_PATH_EFFECT -> at += packed
      PAINT_GRADIENT -> {
        val colors = (words.getOrNull(at) ?: return null) and 0xff
        val stops = words.getOrNull(at + 1 + colors) ?: return null
        if (stops != 0 && stops != colors) return null
        val geometry =
          when (packed) {
            GRADIENT_LINEAR -> 5
            GRADIENT_RADIAL -> 4
            GRADIENT_SWEEP -> 2
            else -> return null
          }
        at += 2 + colors + stops + geometry
      }
      else -> return null
    }
  }
  return commands.takeIf { at == words.size }
}

/** Whether a player lays out only some of what this holds, by a state or by the room there is. */
private fun RcOperation.showsSomeOfItsContent(): Boolean =
  this is RcStateLayout ||
    this is RcFitBoxLayout ||
    this is RcCollapsibleRowLayout ||
    this is RcCollapsibleColumnLayout

private fun RcOperation.isSize(): Boolean =
  this is RcWidthModifier ||
    this is RcHeightModifier ||
    opcode == RcOpcodes.MODIFIER_WIDTH_IN ||
    opcode == RcOpcodes.MODIFIER_HEIGHT_IN

private fun RcOperation.insets(): Boolean =
  this is RcPaddingModifier &&
    listOf(left, top, right, bottom).any { it.isNaNEncoded || it.value != 0f }

/** A modifier that is part of what the layer draws, rather than of where its component is. */
private fun RcOperation.isDrawn(): Boolean =
  this is RcGraphicsLayerModifier ||
    this is RcBackgroundModifier ||
    this is RcBorderModifier ||
    isClip() ||
    opcode == RcOpcodes.MODIFIER_DRAW_CONTENT ||
    opcode == RcOpcodes.CANVAS_OPERATIONS

private fun RcOperation.isClip(): Boolean =
  this is RcRoundedClipRectModifier || this === RcClipRectModifier

/**
 * Whether [LayerCapture] knows where this belongs: in the picture, or on the component that stands
 * in for the one captured. A drawing operation written straight into the component, a clip to a
 * path or a scroll has no such place, and an image has no baseline to be aligned by.
 */
private fun RcOperation.hasItsPlace(): Boolean =
  isSize() ||
    this is RcPaddingModifier ||
    this is RcRemark ||
    isDrawn() ||
    isKeptDefinition() ||
    opcode in ON_THE_COMPONENT

private val ON_THE_COMPONENT: Set<Int> =
  setOf(
    RcOpcodes.MODIFIER_CLICK,
    RcOpcodes.MODIFIER_MULTI_CLICK,
    RcOpcodes.MODIFIER_TOUCH_DOWN,
    RcOpcodes.MODIFIER_TOUCH_UP,
    RcOpcodes.MODIFIER_TOUCH_CANCEL,
    RcOpcodes.MODIFIER_RIPPLE,
    RcOpcodes.MODIFIER_OFFSET,
    RcOpcodes.MODIFIER_ZINDEX,
    RcOpcodes.MODIFIER_VISIBILITY,
    RcOpcodes.MODIFIER_COLLAPSIBLE_PRIORITY,
    RcOpcodes.MODIFIER_PROPERTY_BUNDLE,
    RcOpcodes.ACCESSIBILITY_SEMANTICS,
    RcOpcodes.ANIMATION_SPEC,
  )

/**
 * A definition that stays when the drawing around it goes, since ids are document-wide: a value, a
 * font, a list. One that is a container goes with its content.
 */
private fun RcOperation.isKeptDefinition(): Boolean =
  isPlainValue() || definedIds() != null && !startsContainer

/** Whether this is a position that changes when component [moved], this one or around it, moves. */
private fun RcComponentValue.isMovedWith(moved: Int): Boolean =
  when (type) {
    RcComponentValue.ROOT_X,
    RcComponentValue.ROOT_Y -> true
    RcComponentValue.LOCAL_X,
    RcComponentValue.LOCAL_Y -> componentId == moved
    else -> false
  }

/** Whether a float in this names one of [ids]: a NaN with the id in it, wherever it is written. */
private fun RcOperation.readsAnyOf(ids: Set<Int>): Boolean {
  if (this is RcBitmapData || this is RcFontData) return false
  val bytes =
    RcWireWriter().also { RcDocumentCodec.encodeOperation(it, this@readsAnyOf) }.toByteArray()
  fun byte(at: Int) = bytes[at].toInt() and 0xff
  return (0..bytes.size - 4).any { at ->
    byte(at) == 0xff && byte(at + 1) == 0x80 && ((byte(at + 2) shl 8) or byte(at + 3)) in ids
  }
}

private fun RcOperationNode.holdsLayer(): Boolean =
  operation is RcGraphicsLayerModifier || children.any { it.holdsLayer() }

private fun RcOperationNode.takesTouch(): Boolean =
  operation.opcode in TOUCH_OPCODES || children.any { it.takesTouch() }

/** Whether this takes taps, or draws where one landed. */
private fun RcOperationNode.showsTouch(): Boolean =
  takesTouch() || operation.opcode == RcOpcodes.MODIFIER_RIPPLE

private val TOUCH_OPCODES: Set<Int> =
  setOf(
    RcOpcodes.MODIFIER_CLICK,
    RcOpcodes.MODIFIER_MULTI_CLICK,
    RcOpcodes.MODIFIER_TOUCH_DOWN,
    RcOpcodes.MODIFIER_TOUCH_UP,
    RcOpcodes.MODIFIER_TOUCH_CANCEL,
    RcOpcodes.MODIFIER_SCROLL,
    RcOpcodes.TOUCH_EXPRESSION,
    RcOpcodes.LAYOUT_TEXT_INPUT,
  )

/** An opacity [flattenGraphicsLayers] drops the whole component at, its space with it. */
private const val FLATTENED_AWAY: Float = 0.005f

/** Attributes that do more than place and fade a drawing; zero is each one's default. */
private val SHAPING: Set<Int> =
  setOf(
    RcGraphicsLayerModifier.SHADOW_ELEVATION,
    // Players add it to the elevation, so it casts a shadow too.
    RcGraphicsLayerModifier.TRANSLATION_Z,
    RcGraphicsLayerModifier.COMPOSITING_STRATEGY,
    RcGraphicsLayerModifier.HAS_BLUR,
    RcGraphicsLayerModifier.BLUR_RADIUS_X,
    RcGraphicsLayerModifier.BLUR_RADIUS_Y,
    RcGraphicsLayerModifier.SHAPE,
    RcGraphicsLayerModifier.SHAPE_RADIUS,
  )

/** A layer's camera distance when it names none, and the pixels one unit of it is. */
private const val DEFAULT_CAMERA_DISTANCE: Float = 8f
private const val CAMERA_PIXELS: Double = 72.0
private const val MIN_CAMERA_DISTANCE: Double = 0.01

/** How near the camera, as a part of its distance, a corner may come. */
private const val NEAREST: Double = 0.05
private const val ROUNDING: Double = 0.001

/** AndroidX `PaintBundle.COLOR` and `FILTER_BITMAP`, whose value is in its high half. */
// AndroidX `PaintBundle`'s commands, each in the low half of its word.
private const val PAINT_TEXT_SIZE: Int = 1
private const val PAINT_COLOR: Int = 4
private const val PAINT_STROKE_WIDTH: Int = 5
private const val PAINT_STROKE_MITER: Int = 6
private const val PAINT_STROKE_CAP: Int = 7
private const val PAINT_STYLE: Int = 8
private const val PAINT_SHADER: Int = 9
private const val PAINT_IMAGE_FILTER_QUALITY: Int = 10
private const val PAINT_GRADIENT: Int = 11
private const val PAINT_ALPHA: Int = 12
private const val PAINT_COLOR_FILTER: Int = 13
private const val PAINT_ANTI_ALIAS: Int = 14
private const val PAINT_STROKE_JOIN: Int = 15
internal const val PAINT_TYPEFACE: Int = 16
private const val PAINT_FILTER_BITMAP: Int = 17
private const val PAINT_BLEND_MODE: Int = 18
private const val PAINT_COLOR_ID: Int = 19
private const val PAINT_COLOR_FILTER_ID: Int = 20
private const val PAINT_CLEAR_COLOR_FILTER: Int = 21
private const val PAINT_SHADER_MATRIX: Int = 22
private const val PAINT_FONT_AXIS: Int = 23
private const val PAINT_TEXTURE: Int = 24
private const val PAINT_PATH_EFFECT: Int = 25
private const val PAINT_FALLBACK_TYPEFACE: Int = 26

private val PAINT_WITHOUT_OPERANDS: Set<Int> =
  setOf(
    PAINT_STROKE_CAP,
    PAINT_STYLE,
    PAINT_IMAGE_FILTER_QUALITY,
    PAINT_ANTI_ALIAS,
    PAINT_STROKE_JOIN,
    PAINT_FILTER_BITMAP,
    PAINT_CLEAR_COLOR_FILTER,
  )

private val PAINT_WITH_AN_OPERAND: Set<Int> =
  setOf(
    PAINT_TEXT_SIZE,
    PAINT_COLOR,
    PAINT_STROKE_WIDTH,
    PAINT_STROKE_MITER,
    PAINT_SHADER,
    PAINT_ALPHA,
    PAINT_COLOR_FILTER,
    PAINT_TYPEFACE,
    PAINT_COLOR_ID,
    PAINT_COLOR_FILTER_ID,
    PAINT_SHADER_MATRIX,
    PAINT_FALLBACK_TYPEFACE,
  )

private const val GRADIENT_LINEAR: Int = 0
private const val GRADIENT_RADIAL: Int = 1
private const val GRADIENT_SWEEP: Int = 2

/** `PaintBundle.BLEND_MODE_SRC_OVER`: what a paint does unless told otherwise. */
private const val BLEND_SRC_OVER: Int = 3
private const val WHITE: Int = -1

/** AndroidX `BoxLayout.START` and `TOP`. */
private const val START: Int = 1
private const val TOP: Int = 4

private val END = RcNoArg(RcOpcodes.CONTAINER_END)
