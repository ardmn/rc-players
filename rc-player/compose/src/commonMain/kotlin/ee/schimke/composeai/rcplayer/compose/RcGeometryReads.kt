package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBinaryData
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBorderModifier
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcCustomLayout
import ee.schimke.composeai.rcplayer.protocol.RcDataMapLookup
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDraw3
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcDraw6
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcFontData
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerModifier
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIdLookup
import ee.schimke.composeai.rcplayer.protocol.RcIdMap
import ee.schimke.composeai.rcplayer.protocol.RcImpulseStart
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcMarqueeModifier
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcParticleDefine
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcStateLayout
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.protocol.RcTimeAttribute
import ee.schimke.composeai.rcplayer.protocol.RcTouchExpression
import ee.schimke.composeai.rcplayer.protocol.RcTransform2
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueStringChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWakeIn
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter

/**
 * Whether a document's first layout has to settle ([RcSettledLayout]): whether a size it reads of
 * its own components (`ComponentValue`) can reach anything composition or measurement uses.
 *
 * Settling composes and measures the whole tree up to [MAX_SETTLE_PASSES] extra times before the
 * kept tree, and disposes those compositions on the next frame. In a feed that is most of what a
 * card costs, so it is worth knowing when it buys nothing. The common case is the creation
 * library's own: every component with a circle or a rounded clip reads its width and height to size
 * the corners, and a clip, a background or a border reads its values at paint time, from the state,
 * after the component has been measured. So does everything drawn in a canvas or over a component's
 * content, such as a fold in a card's corner placed by the card's width. For those a size published
 * from the kept tree's measure pass is already in place when the frame is drawn, so the first frame
 * is the same.
 *
 * The answer is conservative. A geometry value is followed through the float expressions that read
 * it; every other operation that might name one of those ids, by [mentionedAmong], counts as a
 * layout read unless it is one of the paint-time readers above. A wrong "settles" costs only the
 * time it always cost; a wrong "doesn't" would draw a first frame against zero sizes.
 */
internal fun rcGeometryReachesLayout(operations: List<RcOperation>): Boolean {
  val values = operations.filterIsInstance<RcComponentValue>()
  if (values.isEmpty()) return false
  val geometry = values.mapTo(mutableSetOf()) { it.valueId }
  val expressions = operations.filterIsInstance<RcFloatExpression>()
  // An expression over a geometry value is a geometry value too. Each pass adds at least one id to
  // a finite set, so this ends.
  var growing = true
  while (growing) {
    growing = false
    for (expression in expressions) {
      if (expression.id in geometry) continue
      if (expression.expression.any { word -> word.referencedId?.let { it in geometry } == true }) {
        geometry += expression.id
        growing = true
      }
    }
  }
  for (operation in operations) {
    when (operation) {
      is RcComponentValue -> continue
      is RcFloatExpression -> if (operation.id in geometry) continue
      // Read in the layer and draw phases (see `applyPaintDecorator`), after measure.
      is RcRoundedClipRectModifier,
      is RcBackgroundModifier,
      is RcBorderModifier,
      // Drawing, and what moves or paints it: a canvas and `drawWithContent` run in the draw phase.
      is RcDraw3,
      is RcDraw4,
      is RcDraw6,
      is RcTransform2,
      is RcPaintData -> continue
      // Names ids as marked values, so what it reads is exact: a byte window over its operators
      // and literals would match small ids it never reads.
      is RcIntegerExpression -> if (operation.reads(geometry)) return true else continue
      // An image or a font is its own encoded payload, which names no id; scanning it would only
      // allocate a window per byte of a possibly large asset.
      is RcBitmapData,
      is RcFontData -> continue
      else -> Unit
    }
    if (operation.mentionedAmong(geometry)?.isNotEmpty() != false) return true
  }
  return false
}

/**
 * Scroll variables something besides their own scroll (and its touch expression, which reads them
 * live mid-gesture) names, by [mentionedAmong]: at least one per read scroll. O(encoded bytes),
 * plus O(scrolls) per new read.
 */
internal fun rcReadScrollVariables(operations: List<RcOperation>): Set<Int> {
  val scrolls =
    operations
      .filterIsInstance<RcScrollModifier>()
      .map { it.variableIds() }
      .filter { it.isNotEmpty() }
  val variables = scrolls.flatMapTo(mutableSetOf()) { it }
  if (variables.isEmpty()) return emptySet()
  val read = mutableSetOf<Int>()
  // The variables of the scroll whose linked children (up to its container end) are being read.
  var enclosingScroll = emptySet<Int>()
  for (operation in operations) {
    val written =
      when (operation) {
        // Payloads: an image, a font, or an embedded document's own namespace.
        is RcBitmapData,
        is RcFontData,
        is RcBinaryData -> continue
        is RcScrollModifier -> operation.variableIds().also { enclosingScroll = it }
        is RcTouchExpression -> enclosingScroll
        // A starting position's declaration writes it.
        is RcFloatConstant -> setOf(operation.id)
        else -> {
          if (operation is RcNoArg && operation.opcode == RcOpcodes.CONTAINER_END) {
            enclosingScroll = emptySet()
          }
          emptySet()
        }
      }
    val mentioned = operation.mentionedAmong(variables) ?: return variables
    val readBefore = read.size
    mentioned.filterTo(read) { it !in written }
    // Rechecked only when a read was found: O(scrolls) per new read, not per operation.
    if (read.size > readBefore && scrolls.all { ids -> ids.any(read::contains) }) break
  }
  return read
}

/** Whether this expression reads any of [ids]: a marked value below the operators is an id. */
private fun RcIntegerExpression.reads(ids: Set<Int>): Boolean =
  values.indices.any { index ->
    isMarked(index) && values[index] < RcIntegerExpression.OFFSET && values[index] in ids
  }

/** The variables a scroll writes: its position, maximum offset and content length. */
internal fun RcScrollModifier.variableIds(): Set<Int> =
  setOfNotNull(position.referencedId, max.referencedId, notchMax.referencedId)

/**
 * Which of [ids] any 2-, 3- or 4-byte window or NaN box of this operation's encoding names (wider
 * than its reads, so callers stay cautious); null when it does not encode.
 */
private fun RcOperation.mentionedAmong(ids: Set<Int>): Set<Int>? {
  if (this is RcTextData) return if (id in ids) setOf(id) else emptySet()
  // What a vendor's operation reads is its extension's business: its fields need not say.
  if (this is RcExtensionOperation) return null
  val bytes =
    runCatching { RcWireWriter().also { RcDocumentCodec.encodeOperation(it, this) }.toByteArray() }
      .getOrNull() ?: return null
  val found = mutableSetOf<Int>()
  var lastFourBytes = 0
  for (offset in bytes.indices) {
    // Big-endian; the 2- and 3-byte windows ending here are its low bits.
    lastFourBytes = (lastFourBytes shl 8) or (bytes[offset].toInt() and 0xff)
    if (offset >= 1 && (lastFourBytes and 0xffff) in ids) found += lastFourBytes and 0xffff
    if (offset >= 2 && (lastFourBytes and 0xffffff) in ids) found += lastFourBytes and 0xffffff
    if (offset >= 3) {
      if (lastFourBytes in ids) found += lastFourBytes
      RcFloatWord(lastFourBytes).referencedId?.takeIf { it in ids }?.let(found::add)
    }
  }
  return found
}

/**
 * Whether a document can change its layout without a host value changing: it animates, reads the
 * clock, scrolls, takes input, runs touch expressions, impulses, particles or a marquee, switches
 * state layouts, or has actions that write its own state. Such a document keeps the lookahead pass
 * its bounds animations need from its first frame. Any other document's layout changes only when
 * its host hands it a value or someone touches it, and a player defers that pass until then (see
 * `RcComposePlayerResolved`). Conservative: an operation it cannot account for counts as moving.
 */
internal fun rcChangesLayoutOnItsOwn(operations: List<RcOperation>): Boolean {
  for (operation in operations) {
    when (operation) {
      is RcImpulseStart,
      is RcParticleDefine,
      is RcTimeAttribute,
      is RcWakeIn,
      is RcScrollModifier,
      is RcMarqueeModifier,
      is RcStateLayout,
      is RcTouchExpression,
      // A host-rendered component (a text field, say) holds state of its own, which rebuilding the
      // tree when the pass switches on would lose: focus, selection, an IME composition.
      is RcCustomLayout,
      is RcTextInputLayout,
      is RcLoopOperation,
      // A tap that writes the document's own state changes it there and then; one that only tells
      // the host (Livery's actions) changes it through a host value, which the player sees coming.
      is RcValueFloatChangeAction,
      is RcValueFloatExpressionChangeAction,
      is RcValueIntegerChangeAction,
      is RcValueIntegerExpressionChangeAction,
      is RcValueStringChangeAction -> return true
      is RcFloatExpression -> if (operation.animation != null) return true
      else -> Unit
    }
  }
  // A clock read that can reach layout. A moving value is followed through the float expressions
  // that read it; a reader that only paints (a graphics layer, a background, a border, a clip, all
  // applied after measure) moves pixels, never bounds, so it needs no lookahead pass. A pulse on a
  // "live" badge's layer is the common case. Anything else naming a moving id counts.
  val moving = RcSystemVariables.MOVING.toMutableSet()
  // What a moving value flows into, by id: an expression over it, a map or list holding it, and a
  // lookup that can select it. Each pass adds at least one id to a finite set, so this ends.
  val flows = operations.mapNotNull { operation ->
    when (operation) {
      is RcFloatExpression ->
        operation.id to operation.expression.mapNotNull { it.referencedId }.toSet()
      is RcIdMap -> operation.id to operation.entries.mapTo(mutableSetOf()) { it.id }
      is RcIdList -> operation.id to operation.ids.toSet()
      is RcDataMapLookup -> operation.outId to setOf(operation.mapId)
      is RcIdLookup ->
        operation.outId to setOfNotNull(operation.listId, operation.index.referencedId)
      else -> null
    }
  }
  var growing = true
  while (growing) {
    growing = false
    for ((id, inputs) in flows) {
      if (id !in moving && inputs.any { it in moving }) {
        moving += id
        growing = true
      }
    }
  }
  return operations.any { operation ->
    when (operation) {
      is RcTextData,
      is RcBitmapData,
      is RcFontData,
      is RcGraphicsLayerModifier,
      is RcRoundedClipRectModifier,
      is RcBackgroundModifier,
      is RcBorderModifier -> false
      is RcFloatExpression -> false // followed above; what reads it is checked in its place
      // An integer expression names ids as marked values, not NaN boxes: a clock (or an expression
      // over one) read there feeds whatever reads its result.
      is RcIntegerExpression -> operation.reads(moving)
      // Names its value as a plain id, not a NaN box: a component a clock shows and hides.
      is RcVisibilityModifier -> operation.visibilityId in moving
      else -> operation.referencedFloatIds()?.any { it in moving } != false
    }
  }
}

/**
 * The ids the NaN-boxed float words of this operation's encoding name; null if it does not encode.
 */
private fun RcOperation.referencedFloatIds(): Set<Int>? {
  // As above: a vendor's operation may read what its fields do not name, and change by itself.
  if (this is RcExtensionOperation) return null
  val bytes =
    runCatching { RcWireWriter().also { RcDocumentCodec.encodeOperation(it, this) }.toByteArray() }
      .getOrNull() ?: return null
  return buildSet {
    for (offset in 0..bytes.size - 4) {
      var bits = 0
      for (i in 0 until 4) bits = (bits shl 8) or (bytes[offset + i].toInt() and 0xff)
      RcFloatWord(bits).referencedId?.let(::add)
    }
  }
}
