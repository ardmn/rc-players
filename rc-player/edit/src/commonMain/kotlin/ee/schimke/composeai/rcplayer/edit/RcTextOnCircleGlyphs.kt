package ee.schimke.composeai.rcplayer.edit

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw3
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcDrawTextAnchored
import ee.schimke.composeai.rcplayer.protocol.RcDrawTextOnCircle
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextMeasure

/**
 * This document with each `DrawTextOnCircle` of a constant string drawn a glyph at a time, from
 * operations every AndroidX profile reads, for a player that has no reader for the operation —
 * released AndroidX players register one in no profile, though their writer produces it under
 * `WEAR_WIDGETS`.
 *
 * It lays the glyphs out as the operation does: each glyph's advance is measured by the player
 * (`TextMeasure`, counting spaces), the whole string's sweep is that width over the effective
 * radius (`radius + warpRadiusOffset`), [RcDrawTextOnCircle.alignment] pins which end of it sits at
 * `startAngle`, and each glyph is drawn centred on its own slice of the arc with its baseline on
 * the circle, turned to the tangent. [RcDrawTextOnCircle.PLACEMENT_INSIDE] runs counter-clockwise
 * with the glyphs inside the circle, upright at the bottom of a dial. Every geometry field may
 * still be a variable: the angles are float expressions over it, evaluated where the operation was.
 *
 * What differs is only what a glyph-at-a-time layout cannot carry: kerning between neighbouring
 * glyphs, and ligatures. A string the document computes (a `TextFromFloat`, a merge, a lookup) has
 * no glyphs to split ahead of time, and is left as it was.
 */
public fun RcDocument.textOnCircleAsGlyphs(): RcDocument {
  if (operations.none { it is RcDrawTextOnCircle }) return this
  val constantTexts = constantTexts(operations)
  if (operations.none { it is RcDrawTextOnCircle && constantTexts[it.textId] != null }) return this
  val ids =
    RcFreshIds(
      operations.flatMapTo(mutableSetOf()) { it.mentionedValues() ?: emptySet() },
      componentIds(operations),
    )
  // One text and one measure per distinct glyph, shared by every circle in the document.
  val glyphTexts = mutableMapOf<String, Int>()
  val definitions = mutableListOf<RcOperation>()
  fun glyphText(glyph: String): Int =
    glyphTexts.getOrPut(glyph) { ids.next().also { definitions += RcTextData(it, glyph) } }

  val rewritten = buildList {
    for (operation in operations) {
      val text = (operation as? RcDrawTextOnCircle)?.let { constantTexts[it.textId] }
      if (operation !is RcDrawTextOnCircle || text == null) {
        add(operation)
        continue
      }
      // An empty string, or a radius known not to be positive, draws nothing: neither leaves the
      // operation behind for a player that cannot read it.
      if (text.isEmpty() || operation.knownRadius()?.let { it <= 0f } == true) continue
      addAll(operation.asGlyphs(glyphs(text), ::glyphText, ids))
    }
  }
  return copy(operations = definitions + rewritten)
}

/**
 * The ids each set only by one `TextData`, to its string: what [textOnCircleAsGlyphs] can split.
 */
private fun constantTexts(operations: List<RcOperation>): Map<Int, String> {
  val texts = mutableMapOf<Int, String?>()
  for (operation in operations) {
    val defined = operation.definedIds() ?: continue
    for (id in defined) {
      // A second definition of the id, or one that is not a constant, makes it a variable.
      texts[id] = if (id in texts || operation !is RcTextData) null else operation.text
    }
  }
  return texts.filterValues { it != null }.mapValues { it.value!! }
}

/** `radius + warpRadiusOffset` when both are literals; null when either is a variable. */
private fun RcDrawTextOnCircle.knownRadius(): Float? =
  if (radius.isNaNEncoded || warpRadiusOffset.isNaNEncoded) null
  else radius.value + warpRadiusOffset.value

/** [text] split into what a player draws as one glyph each: code points, surrogate pairs kept. */
private fun glyphs(text: String): List<String> = buildList {
  var index = 0
  while (index < text.length) {
    val pair = text[index].isHighSurrogate() && index + 1 < text.length
    val end = if (pair && text[index + 1].isLowSurrogate()) index + 2 else index + 1
    add(text.substring(index, end))
    index = end
  }
}

private fun RcDrawTextOnCircle.asGlyphs(
  glyphs: List<String>,
  glyphText: (String) -> Int,
  ids: RcFreshIds,
): List<RcOperation> = buildList {
  val inside = placement == RcDrawTextOnCircle.PLACEMENT_INSIDE
  // Each glyph's advance, measured under the paint in effect here, as the operation measures.
  val advances = glyphs.map { glyph ->
    ids.next().also { add(RcTextMeasure(it, glyphText(glyph), ADVANCE_WIDTH)) }
  }
  fun expression(words: List<RcFloatWord>): RcFloatWord =
    reference(ids.next().also { add(RcFloatExpression(it, words, null)) })

  // Degrees of arc per pixel along the effective radius.
  val radiusWord = expression(listOf(radius, warpRadiusOffset, operator(ADD)))
  val degreesPerPixel = expression(listOf(literal(DEGREES_PER_RADIAN), radiusWord, operator(DIV)))
  // The whole string's width, summed glyph by glyph as the arc is walked.
  var width = reference(advances.first())
  for (advance in advances.drop(1)) width =
    expression(listOf(width, reference(advance), operator(ADD)))
  // The pinned end's share of the sweep: none, half or all of it.
  val pinned =
    when (alignment) {
      RcDrawTextOnCircle.ALIGN_CENTER -> 0.5f
      RcDrawTextOnCircle.ALIGN_END -> 1f
      else -> 0f
    }
  // The first glyph's centre, in degrees clockwise from twelve o'clock: `startAngle` is a canvas
  // angle (from three o'clock), the sweep runs back from it by the pinned share, and the glyph sits
  // half its own advance along. Inside, everything runs the other way and the glyph is drawn at
  // six o'clock, so a half turn takes it back.
  val first =
    expression(
      listOf(
        startAngle,
        literal(if (inside) -90f else 90f),
        operator(ADD),
        width,
        literal(pinned),
        operator(MUL),
        reference(advances.first()),
        literal(0.5f),
        operator(MUL),
        operator(SUB),
        degreesPerPixel,
        operator(MUL),
        operator(if (inside) ADD else SUB),
      ),
    )
  add(RcNoArg(RcOpcodes.MATRIX_SAVE))
  if (knownRadius() == null) {
    // The operation draws nothing unless the effective radius is positive. A variable one can
    // cross zero, so the glyphs are scaled by `max(sign(R), 0)`: to nothing while it is not.
    val shown = expression(listOf(radiusWord, operator(SIGN), literal(0f), operator(MAX)))
    add(RcDraw4(RcOpcodes.MATRIX_SCALE, shown, shown, centerX, centerY))
  }
  add(RcDraw3(RcOpcodes.MATRIX_ROTATE, first, centerX, centerY))
  // The baseline on the circle, above the centre outside and below it inside.
  val baseline = expression(listOf(centerY, radiusWord, operator(if (inside) ADD else SUB)))
  glyphs.forEachIndexed { index, glyph ->
    if (glyph.isNotBlank()) {
      add(RcDrawTextAnchored(glyphText(glyph), centerX, baseline, literal(0f), NAN, 0))
    }
    if (index < glyphs.lastIndex) {
      // From this glyph's centre to the next one's: half of each advance.
      val step =
        expression(
          listOf(
            reference(advances[index]),
            reference(advances[index + 1]),
            operator(ADD),
            literal(if (inside) -0.5f else 0.5f),
            operator(MUL),
            degreesPerPixel,
            operator(MUL),
          ),
        )
      add(RcDraw3(RcOpcodes.MATRIX_ROTATE, step, centerX, centerY))
    }
  }
  add(RcNoArg(RcOpcodes.MATRIX_RESTORE))
}

private fun literal(value: Float): RcFloatWord = RcFloatWord.literal(value)

private fun reference(id: Int): RcFloatWord = RcFloatWord(REFERENCE or id)

private fun operator(code: Int): RcFloatWord = RcFloatWord(OPERATOR or (OPERATOR_OFFSET + code))

/** `TextMeasure` of the width with `PaintContext.TEXT_MEASURE_SPACES`: the advance, spaces too. */
private const val ADVANCE_WIDTH = 0x04 shl 8

/** A NaN `panY`: the anchor's y is the baseline. */
private val NAN = RcFloatWord.literal(Float.NaN)

private const val DEGREES_PER_RADIAN = 57.29578f
private const val REFERENCE = 0x7fc00000
private const val OPERATOR = 0xff800000.toInt()
private const val OPERATOR_OFFSET = 0x310000
private const val ADD = 1
private const val SUB = 2
private const val MUL = 3
private const val DIV = 4
private const val MAX = 7
private const val SIGN = 11
