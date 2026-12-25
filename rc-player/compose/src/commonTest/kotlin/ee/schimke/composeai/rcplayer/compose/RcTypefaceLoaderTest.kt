package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.text.font.FontFamily
import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

/**
 * The naming rules used to live inside the player and be re-derived by each host, which is how a
 * catalog's body text once ended up in a fallback face on one lane and the real one on another.
 * They are stated once now, so they are worth pinning once — and on a target that is not Wasm,
 * which is where they could previously only be exercised.
 */
val RcTypefaceLoaderTest by testSuite {
  test("a document naming no family asks for the literal default key") {
    val loader = RecordingLoader(setOf("default"))
    assertSame(FontFamily.Cursive, resolve(null, loader))
    assertEquals(listOf("default"), loader.asked)
  }

  test("the google prefix is a source marker and is stripped") {
    val loader = RecordingLoader(setOf("roboto flex"))
    assertSame(FontFamily.Cursive, resolve("google:Roboto Flex", loader))
    assertEquals(listOf("roboto flex"), loader.asked)
  }

  test("the apple prefix is kept for an explicit apple host") {
    val loader = RecordingLoader(setOf("apple:system"))
    assertSame(FontFamily.Cursive, resolve("apple:System", loader))
    assertEquals(listOf("apple:system"), loader.asked)
  }

  test("generic families try the host then fall back to composes built ins") {
    val empty = RecordingLoader(emptySet())
    assertSame(FontFamily.SansSerif, resolve("sans-serif", empty))
    assertSame(FontFamily.Serif, resolve("serif", empty))
    assertSame(FontFamily.Monospace, resolve("monospace", empty))
    assertEquals(listOf("sans-serif", "default", "serif", "monospace"), empty.asked)

    // A host that does supply a generic wins — overriding one is allowed, supplying one is not
    // required.
    val overriding = RecordingLoader(setOf("serif"))
    assertSame(FontFamily.Cursive, resolve("serif", overriding))
  }

  test("sans serif is the hosts default family where it has no sans serif") {
    // Android's sans-serif is its default face; Compose's built-in one has a regular face only in
    // the browser, which drew a medium (500) label regular.
    val defaultOnly = RecordingLoader(setOf("default"))
    assertSame(FontFamily.Cursive, resolve("sans-serif", defaultOnly))
    assertEquals(listOf("sans-serif", "default"), defaultOnly.asked)
  }

  test("a documents own embedded face wins over the host") {
    val loader = RecordingLoader(setOf("acme"))
    val embedded = RcDocumentFonts(mapOf(12 to byteArrayOf(1, 2, 3)))
    assertSame(
      embedded.family(12),
      rcResolveTypeface("Acme", fontFamilyId = 12, embedded = embedded, loader = loader),
    )
    assertTrue(loader.asked.isEmpty(), "the host should not be consulted at all")
  }

  test("a font data id with no family name resolves to the embedded font") {
    // What AndroidX's creation API writes: the style's family id *is* the `FontData` id, and no
    // text is declared under it. Both AndroidX players draw the embedded font; this one drew the
    // default face.
    val loader = RecordingLoader(emptySet())
    val embedded = RcDocumentFonts(mapOf(42 to byteArrayOf(1, 2, 3)))
    assertSame(
      embedded.family(42),
      rcResolveTypeface(null, fontFamilyId = 42, embedded = embedded, loader = loader),
    )
  }

  test("a generic name is not an embedded font") {
    val embedded = RcDocumentFonts(mapOf(42 to byteArrayOf(1, 2, 3)))
    assertSame(
      FontFamily.Serif,
      rcResolveTypeface(
        "serif",
        fontFamilyId = 42,
        embedded = embedded,
        loader = RecordingLoader(emptySet()),
      ),
    )
  }

  test("embedded instances are cached per weight slant and axis set") {
    val fonts = RcDocumentFonts(mapOf(42 to byteArrayOf(1, 2, 3)))
    val wdth = RcFontVariations(listOf(RcFontAxis("wdth", 25f)))
    val regular = fonts.family(42)
    assertSame(regular, fonts.family(42, 400, false, RcFontVariations.None))
    assertSame(fonts.family(42, variations = wdth), fonts.family(42, variations = wdth))
    val distinct =
      listOf(
        regular,
        fonts.family(42, weight = 700),
        fonts.family(42, italic = true),
        fonts.family(42, variations = wdth),
      )
    assertEquals(distinct.size, distinct.toSet().size, "each key must be its own instance")
    assertNull(fonts.family(7), "an id the document embeds nothing under")
  }

  test("two documents embedding different fonts under one id do not share an instance") {
    // Compose's typeface cache is process-wide and keyed on the font's identity; an identity built
    // from the document's id alone handed the second document the first one's typeface.
    val first = RcDocumentFonts(mapOf(42 to byteArrayOf(1, 2, 3))).family(42)
    val second = RcDocumentFonts(mapOf(42 to byteArrayOf(3, 2, 1))).family(42)
    val again = RcDocumentFonts(mapOf(42 to byteArrayOf(1, 2, 3))).family(42)
    assertTrue(first != second, "different bytes must be different fonts")
    assertEquals(first, again, "the same bytes are the same font")
  }

  test("an animated embedded axis keeps a bounded number of instances") {
    val fonts = RcDocumentFonts(mapOf(42 to byteArrayOf(1, 2, 3)))
    repeat(RcDocumentFonts.MAX_INSTANCES * 3) { i ->
      assertNotNull(
        fonts.family(42, variations = RcFontVariations(listOf(RcFontAxis("wght", i + 1f)))),
      )
    }
    assertEquals(RcDocumentFonts.MAX_INSTANCES, fonts.cachedInstanceCount)
  }

  test("an unresolvable name ends at composes default rather than failing") {
    assertSame(FontFamily.Default, resolve("acme", RecordingLoader(emptySet())))
  }

  test("the bundled loader lowercases its keys so a manifest read verbatim still resolves") {
    val faces = RcFontFaces(RcFontFace(identity = "acme", data = ByteArray(0)))
    val loader = RcBundledTypefaceLoader(mapOf("Acme Grotesk" to faces))
    assertEquals(setOf("acme grotesk"), loader.families)
    assertNotNull(loader.typeface("acme grotesk"))
    assertNull(loader.typeface("acme"))
  }

  test("the default loader resolves nothing for now") {
    // #4061 decides what a real platform default is. Until then this is `Empty`, and a consumer can
    // rely on documents rendering in Compose's built-in faces rather than something host-specific.
    assertEquals(emptySet(), RcTypefaceLoader.Default.families)
    assertNull(RcTypefaceLoader.Default.typeface("anything"))
    assertEquals(emptySet(), RcTypefaceLoader.Empty.families)
  }
}

private class RecordingLoader(override val families: Set<String>) : RcTypefaceLoader {
  val asked = mutableListOf<String>()
  private val answers = families.associateWith { FontFamily.Cursive }

  override fun typeface(family: String, variations: RcFontVariations?): FontFamily? {
    asked += family
    return answers[family]
  }
}

private fun resolve(recordedName: String?, loader: RcTypefaceLoader): FontFamily =
  rcResolveTypeface(
    recordedName,
    fontFamilyId = -1,
    embedded = RcDocumentFonts.Empty,
    loader = loader,
  )
