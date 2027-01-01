package ee.schimke.composeai.rcplayer.compose

import android.graphics.BitmapFactory
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.RobolectricTestSuiteContent
import de.infix.testBalloon.integration.robolectric.robolectric
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import ee.schimke.composeai.rcplayer.runtime.RcStyledText
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import org.robolectric.RuntimeEnvironment

/**
 * The Android rasterizer draws a text as the other platforms' does, so a device can draw its own
 * documents' bitmap fonts: a PNG of the laid-out box, taller where a glyph's ink stands above the
 * line, and nothing for a family it hasn't got.
 */
val RcAndroidTextRasterizerTest by testSuite {
  robolectricTestSuite<RcAndroidTextRasterizerTestContent>(
    "API 35",
    testConfig = TestConfig.robolectric { sdk = 35 },
  )
}

internal class RcAndroidTextRasterizerTestContent :
  RobolectricTestSuiteContent({
    testFixture {
      object {
        val rasterizer = RcComposeTextRasterizer(RuntimeEnvironment.getApplication(), typefaces)
      }
    } asContextForEach
      {
        test("a text is drawn as a png of its box") {
          val drawn = assertNotNull(rasterizer.rasterize(text("A")))
          val bitmap = assertNotNull(BitmapFactory.decodeByteArray(drawn.png, 0, drawn.png.size))
          assertEquals(drawn.width, bitmap.width)
          assertEquals(drawn.height, bitmap.height)
          assertTrue(
            drawn.baseline in 1f..drawn.height.toFloat(),
            "a baseline inside the box: ${drawn.baseline}",
          )
        }

        test("a glyph above its line is drawn whole on a lower baseline") {
          val plain = assertNotNull(rasterizer.rasterize(text("A")))
          val tall = assertNotNull(rasterizer.rasterize(text("Ǻ")))
          val above = tall.baseline - plain.baseline
          assertTrue(above > 4f, "the acute and ring above the line: $above")
          assertEquals(plain.height + above, tall.height.toFloat(), 1f)
        }

        /**
         * A face loaded asynchronously would be drawn in the default face until it arrives:
         * declined.
         */
        test("a face still downloading is declined") {
          val downloading =
            FontFamily(
              object : androidx.compose.ui.text.font.Font {
                override val weight = androidx.compose.ui.text.font.FontWeight.Normal
                override val style = androidx.compose.ui.text.font.FontStyle.Normal
                override val loadingStrategy =
                  androidx.compose.ui.text.font.FontLoadingStrategy.Async
              },
            )
          val loader =
            object : RcTypefaceLoader {
              override val families: Set<String>
                get() = setOf("exo 2")

              override fun typeface(family: String, variations: RcFontVariations?): FontFamily? =
                downloading.takeIf {
                  family == "exo 2"
                }
            }
          val rasterizer = RcComposeTextRasterizer(RuntimeEnvironment.getApplication(), loader)
          assertNull(rasterizer.rasterize(text("A", family = "google:Exo 2")))
        }

        test("a family it hasnt got is declined") {
          assertNull(rasterizer.rasterize(text("A", family = "Orbitron")))
        }
      }
  })

private val robotoFlex by lazy {
  FontFamily(Font(File("../wasm/dist-assets/fonts/RobotoFlex.ttf")))
}

private val typefaces by lazy {
  object : RcTypefaceLoader {
    override val families: Set<String>
      get() = setOf("roboto flex")

    override fun typeface(family: String, variations: RcFontVariations?): FontFamily? =
      robotoFlex.takeIf {
        family == "roboto flex"
      }
  }
}

private fun text(text: String, family: String = "Roboto Flex") =
  RcStyledText(text, 2f, 56f, 0xff000000.toInt(), 400, false, family, null)
