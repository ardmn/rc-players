package ee.schimke.composeai.rcplayer.desktop

import androidx.compose.ui.text.ParagraphIntrinsics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.font.createFontFamilyResolver
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.sp
import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

val RcPhoneTypefacesTest by testSuite {
  // Roboto takes 82 and 78, and Roboto Flex about 5% more. DejaVu Sans, which Linux machines often
  // fall back to, takes 101 and 90.
  for ((weight, width) in listOf(FontWeight.Bold to 84f..88f, FontWeight.Normal to 80f..84f)) {
    test("text without a family is about as wide as on a phone, at weight ${weight.weight}") {
      val measured = width("Mode: LIVE", "default", weight)
      assertTrue(measured in width, "$measured")
    }
  }

  test("a family that nobody has is drawn in the phone's font") {
    val typefaces = RcGoogleFonts.typefaces(listOf("No Such Family"), download = false)
    assertTrue("no such family" in typefaces.families)
    assertEquals(typefaces.typeface("default"), typefaces.typeface("no such family"))
  }

  test("leaves the computer's serif and monospace fonts alone") {
    assertNull(RcPhoneTypefaces().typeface("serif"))
    assertNull(RcPhoneTypefaces().typeface("monospace"))
  }
}

private fun width(text: String, family: String, weight: FontWeight): Float =
  ParagraphIntrinsics(
      text = text,
      style =
        TextStyle(
          fontSize = 16.sp,
          fontWeight = weight,
          fontFamily = assertNotNull(RcPhoneTypefaces().typeface(family)),
        ),
      annotations = emptyList(),
      density = Density(1f),
      fontFamilyResolver = createFontFamilyResolver(),
    )
    .maxIntrinsicWidth
