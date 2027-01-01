package ee.schimke.composeai.rcplayer.desktop

import androidx.compose.ui.text.font.FontFamily
import ee.schimke.composeai.rcplayer.compose.RcFontFace
import ee.schimke.composeai.rcplayer.compose.RcFontFaces
import ee.schimke.composeai.rcplayer.compose.RcFontVariations
import ee.schimke.composeai.rcplayer.compose.RcTypefaceLoader

/**
 * Roboto Flex for text that names no family, as on a phone and in the web player.
 *
 * Documents are laid out for Roboto. A computer's own default can be much wider: DejaVu Sans, which
 * most Linux machines have, takes about a quarter more, so text that fits on a phone lost its end.
 * It also made one document look different on each computer.
 *
 * It also stands in for the families in [missing], which the document names and nobody has.
 */
internal class RcPhoneTypefaces(missing: List<String> = emptyList()) : RcTypefaceLoader {
  override val families: Set<String> = OWN + missing.map { it.trim().lowercase() }

  private val faces by lazy {
    RcFontFaces((100..900 step 100).map { RcFontFace("RobotoFlex", data, weight = it) })
  }

  override fun typeface(family: String, variations: RcFontVariations?): FontFamily? =
    if (family in families) faces.family(variations) else null

  private companion object {
    /** `default` is the player's key for text that names no family. */
    val OWN = setOf("default", "roboto", "roboto flex")

    /**
     * The font's bytes, shared: each loader keeps its own [RcFontFaces], which isn't thread-safe.
     */
    val data: ByteArray by lazy {
      checkNotNull(RcPhoneTypefaces::class.java.getResourceAsStream("/fonts/RobotoFlex.ttf")) {
          "RobotoFlex.ttf is missing from the player"
        }
        .use { it.readBytes() }
    }
  }
}
