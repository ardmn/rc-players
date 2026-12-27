package ee.schimke.composeai.rcplayer.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcFontData
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextStyle
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty.IntValue
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertSame

private fun coreText(textId: Int, familyId: Int) = RcCoreText(textId, listOf(IntValue(8, familyId)))

/** A text size and a color around the typeface, whose style is in the high half. */
private fun paint(style: Int, font: Int) =
  RcPaintData(listOf(1, 0x41200000, (style shl 16) or 16, font, 4, 42))

private val source =
  document(
    RcTextData(42, "Lobster"),
    RcTextData(43, "serif"),
    RcTextData(44, "google:Inter"),
    RcTextStyle(listOf(IntValue(1, 45), IntValue(8, 44))),
    // It shows the name of the font that it is in.
    coreText(textId = 42, familyId = 42),
    coreText(textId = 42, familyId = 43),
  )

val RcEmbedFontsTest by testSuite {
  test("the families are those that a player may not have") {
    assertEquals(listOf("Lobster", "google:Inter"), source.fontFamilies)
  }

  test("a font is embedded once, and what is in it points there") {
    val font = byteArrayOf(1, 2, 3)
    val embedded = source.embedFonts(mapOf("Lobster" to font, "google:Inter" to byteArrayOf(4)))

    val fonts = embedded.operations.filterIsInstance<RcFontData>()
    assertEquals(2, fonts.map { it.fontId }.distinct().size)
    assertContentEquals(font, fonts[0].data)
    val texts = embedded.operations.filterIsInstance<RcCoreText>()
    assertEquals(coreText(textId = 42, familyId = fonts[0].fontId), texts[0])
    assertEquals(source.operations.last(), texts[1])
    val style = embedded.operations.filterIsInstance<RcTextStyle>().single()
    assertEquals(IntValue(8, fonts[1].fontId), style.properties.last())
    // The text that shows the name still can.
    assertEquals(source.operations.first(), embedded.operations.first())
    assertEquals(emptyList(), embedded.fontFamilies)
  }

  test("a paint's typeface is a family too, and its style stays") {
    // In italics (2).
    val drawn = document(RcTextData(42, "Lobster"), paint(2, 42), RcPaintData(listOf(16, 2)))
    assertEquals(listOf("Lobster"), drawn.fontFamilies)

    val embedded = drawn.embedFonts(mapOf("Lobster" to byteArrayOf(1)))
    val font = embedded.operations.filterIsInstance<RcFontData>().single()
    assertEquals(
      listOf(paint(2 or 1024, font.fontId), RcPaintData(listOf(16, 2))),
      embedded.operations.filterIsInstance<RcPaintData>(),
    )
    assertEquals(emptyList(), embedded.fontFamilies)
  }

  test("a family that is not there leaves the document as it was") {
    assertSame(source, source.embedFonts(mapOf("Roboto" to byteArrayOf(1))))
  }
}
