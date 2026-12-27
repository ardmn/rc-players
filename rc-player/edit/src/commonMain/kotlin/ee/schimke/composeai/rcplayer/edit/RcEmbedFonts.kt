package ee.schimke.composeai.rcplayer.edit

import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFontData
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextStyle
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty

/**
 * The font families this document's texts name and does not embed, in document order, as they are
 * written: `google:Lobster`, or only `Lobster`. The families every player has (`sans-serif`,
 * `serif`, `monospace`, `default`) are left out.
 *
 * Only top-level operations, as in [bitmapUrls].
 */
public val RcDocument.fontFamilies: List<String>
  get() = externalFonts().values.distinct()

/**
 * This document with each family in [fonts], as [fontFamilies] says it, embedded: a `FontData` with
 * the bytes, which must be a font file that the target players read (TrueType or OpenType), and the
 * texts in that family pointing at it. The name stays, for whatever else shows it; [optimize] drops
 * it when nothing does.
 */
public fun RcDocument.embedFonts(fonts: Map<String, ByteArray>): RcDocument {
  val embedded = externalFonts().filterValues { it in fonts }
  if (embedded.isEmpty()) return this
  val ids =
    RcFreshIds(
      operations.flatMapTo(mutableSetOf()) { it.mentionedValues() ?: emptySet() },
      componentIds(operations),
    )
  val fontIds = embedded.values.distinct().associateWith { ids.next() }
  val renamed = embedded.mapValues { (_, family) -> fontIds.getValue(family) }
  val written = mutableSetOf<String>()
  return copy(
    operations =
      operations.flatMap { operation ->
        val family = (operation as? RcTextData)?.let { embedded[it.id] }
        if (family != null && written.add(family)) {
          listOf(operation, RcFontData(fontIds.getValue(family), 0, fonts.getValue(family)))
        } else {
          listOf(operation.inFonts(renamed))
        }
      },
  )
}

/** The families by the id of the text that names each. */
private fun RcDocument.externalFonts(): Map<Int, String> {
  val fonts = operations.filterIsInstance<RcFontData>().mapTo(mutableSetOf()) { it.fontId }
  val used = operations.flatMapTo(mutableSetOf()) { it.namedFonts }
  return operations
    .filterIsInstance<RcTextData>()
    .filter { it.id in used && it.id !in fonts && it.text.lowercase() !in GENERIC_FAMILIES }
    .associate { it.id to it.text }
}

/** The ids of the texts whose families this draws in. */
private val RcOperation.namedFonts: List<Int>
  get() =
    if (this is RcPaintData) namedTypefaces.map { words[it + 1] } else listOfNotNull(fontFamily)

/** Where in a paint's words a typeface is named by a text, and not by the id of a `FontData`. */
private val RcPaintData.namedTypefaces: List<Int>
  get() =
    commands().orEmpty().filter {
      words[it] and 0xffff == PAINT_TYPEFACE &&
        words[it + 1] > MAX_GENERIC_FONT_TYPE &&
        (words[it] ushr 16) and FONT_DATA_STYLE == 0
    }

private fun RcPaintData.inFonts(ids: Map<Int, Int>): RcPaintData {
  val changed = words.toMutableList()
  for (at in namedTypefaces) {
    changed[at + 1] = ids[words[at + 1]] ?: continue
    changed[at] = words[at] or (FONT_DATA_STYLE shl 16)
  }
  return if (changed == words) this else copy(words = changed)
}

private val RcOperation.fontFamily: Int?
  get() =
    when (this) {
      is RcTextLayout -> fontFamilyId
      is RcCoreText -> properties.fontFamily
      is RcTextStyle -> properties.fontFamily
      else -> null
    }

private val List<RcTextStyleProperty>.fontFamily: Int?
  get() =
    filterIsInstance<RcTextStyleProperty.IntValue>().lastOrNull { it.id == FONT_FAMILY }?.value

private fun RcOperation.inFonts(ids: Map<Int, Int>): RcOperation {
  if (this is RcPaintData) return inFonts(ids)
  val id = ids[fontFamily ?: return this] ?: return this
  fun List<RcTextStyleProperty>.inFont() = map {
    if (it.id == FONT_FAMILY) RcTextStyleProperty.IntValue(FONT_FAMILY, id) else it
  }
  return when (this) {
    is RcTextLayout -> copy(fontFamilyId = id)
    is RcCoreText -> copy(properties = properties.inFont())
    is RcTextStyle -> copy(properties = properties.inFont())
    else -> this
  }
}

/** The property of a text's style that names its font. */
private const val FONT_FAMILY = 8

private val GENERIC_FAMILIES = setOf("default", "sans-serif", "serif", "monospace")
