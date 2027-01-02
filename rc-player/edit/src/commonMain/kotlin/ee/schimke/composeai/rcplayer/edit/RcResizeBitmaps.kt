package ee.schimke.composeai.rcplayer.edit

import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmap
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapInt
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapScaled
import ee.schimke.composeai.rcplayer.protocol.RcDrawToBitmap
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcImageAttribute
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcMacroCall
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcMacroForEach
import ee.schimke.composeai.rcplayer.protocol.RcOperation

/**
 * An encoded picture of [width] by [height] pixels, a PNG or anything else the target's image
 * decoder reads, to put in a document in place of one of its own ([resizeBitmaps]).
 */
public class RcEncodedPicture(
  public val width: Int,
  public val height: Int,
  public val data: ByteArray,
) {
  init {
    require(width in 1..MAX_BITMAP_SIDE && height in 1..MAX_BITMAP_SIDE) {
      "A bitmap is 1 to $MAX_BITMAP_SIDE pixels on a side: $width x $height"
    }
  }
}

/**
 * This document with the bitmaps [resize] returns a picture for replaced by those pictures, which
 * may have other sizes than the ones they replace. They keep their ids, and are drawn in the same
 * places.
 *
 * For a player that is slow to decode an image or short of memory for it, where the one in the
 * document has more pixels than it is drawn with: a host that knows how large it is drawn there
 * scales it beforehand. This only puts the picture in; measuring and scaling are the host's.
 *
 * **Conservative by construction.** [resize] is asked only about a bitmap that is inline and
 * encoded, and whose own size nothing but these reads:
 * - `DrawBitmap`, which stretches the whole bitmap over its destination;
 * - `DrawBitmapInt` and `DrawBitmapScaled` with the whole bitmap as their source, in numbers, and a
 *   scale type that fits the source to the destination. One that draws a part of it, as a sheet of
 *   sprites does, would take pixels from its neighbours once scaled, and the scale types that draw
 *   at the bitmap's own size would draw another size.
 *
 * Any other bitmap stays: one in an image layout (which may wrap its picture), a texture, a mesh or
 * a list, one whose size is read or that is drawn into, one a host can replace by name (freeze the
 * names it won't first, with [hardcodeUnboundNamedValues]), and every one in a document that picks
 * a bitmap while it plays, by a value or with macros, which could pick any.
 *
 * Keep the aspect ratio, as near as whole pixels allow: a scale type that keeps the picture's draws
 * the new one's.
 */
public fun RcDocument.resizeBitmaps(resize: (RcBitmapData) -> RcEncodedPicture?): RcDocument {
  if (operations.any { it is RcMacroDefine || it is RcMacroCall || it is RcMacroForEach }) {
    return this
  }
  val defined = operations.filterIsInstance<RcBitmapData>().mapTo(mutableSetOf()) { it.imageId }
  if (operations.any { operation -> operation.sizedBitmapId()?.let { it !in defined } == true }) {
    return this
  }
  val encoded = operations.filterIsInstance<RcBitmapData>().filter { it.isEncoded() }
  val pictures = buildMap {
    for (bitmap in encoded) {
      if (operations.all { it === bitmap || it.allowsResizing(bitmap) }) {
        resize(bitmap)?.let { put(bitmap.imageId, it) }
      }
    }
  }
  if (pictures.isEmpty()) return this
  return copy(operations = operations.map { it.with(pictures) })
}

/** The bitmap whose size matters to this, which may be a value's id in place of the bitmap's. */
private fun RcOperation.sizedBitmapId(): Int? =
  when (this) {
    is RcDrawBitmapInt -> imageId
    is RcDrawBitmapScaled -> imageId
    is RcImageLayout -> bitmapId
    is RcImageAttribute -> imageId
    // 0 goes back to the document's own canvas.
    is RcDrawToBitmap -> bitmapId.takeIf { it != 0 }
    else -> null
  }

private fun RcBitmapData.isEncoded(): Boolean =
  encoding == RcBitmapData.ENCODING_INLINE &&
    (type == RcBitmapData.TYPE_PNG_8888 || type == RcBitmapData.TYPE_PNG)

/** Whether this is right, or can be made right, whatever size [bitmap] has. */
private fun RcOperation.allowsResizing(bitmap: RcBitmapData): Boolean =
  when {
    this is RcDrawBitmap && imageId == bitmap.imageId -> true
    this is RcDrawBitmapInt && imageId == bitmap.imageId ->
      srcLeft == 0 && srcTop == 0 && srcRight == bitmap.width && srcBottom == bitmap.height
    this is RcDrawBitmapScaled && imageId == bitmap.imageId ->
      scaleType in FITTING_SCALE_TYPES &&
        srcLeft.isLiteral(0) &&
        srcTop.isLiteral(0) &&
        srcRight.isLiteral(bitmap.width) &&
        srcBottom.isLiteral(bitmap.height)
    else -> !namesId(bitmap.imageId)
  }

private fun RcFloatWord.isLiteral(number: Int): Boolean = !isNaNEncoded && value == number.toFloat()

/** Whether any id this operation has is [id], as the codec knows its fields. */
private fun RcOperation.namesId(id: Int): Boolean {
  // The codec need only be asked about the few that have the number somewhere.
  if (mentionedValues()?.contains(id) == false) return false
  val other = if (id == UNUSED_ID) UNUSED_ID - 1 else UNUSED_ID
  val mapped = runCatching {
    remapDocumentOperations(listOf(this), mapOf(id to other), setOf(other))
  }
  return mapped.getOrNull()?.singleOrNull() != this
}

private fun RcOperation.with(pictures: Map<Int, RcEncodedPicture>): RcOperation =
  when (this) {
    is RcBitmapData ->
      pictures[imageId]?.let { copy(width = it.width, height = it.height, data = it.data) } ?: this
    is RcDrawBitmapInt ->
      pictures[imageId]?.let { copy(srcRight = it.width, srcBottom = it.height) } ?: this
    is RcDrawBitmapScaled ->
      pictures[imageId]?.let {
        copy(
          srcRight = RcFloatWord.literal(it.width.toFloat()),
          srcBottom = RcFloatWord.literal(it.height.toFloat()),
        )
      } ?: this
    else -> this
  }

/** AndroidX's `ImageScaling`: fill width, fill height, fit, crop and fill bounds. */
private val FITTING_SCALE_TYPES = 2..6

private const val MAX_BITMAP_SIDE = 0xffff

/** Within the 16 bits some operations keep an id in. */
private const val UNUSED_ID = 0xfffe
