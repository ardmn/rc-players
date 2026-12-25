package ee.schimke.composeai.rcplayer.compose

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.test.advanceUntilIdle

val RcOnDemandTypefaceLoaderTest by testSuite {
  test("a family is fetched once and drawn when it arrives") {
    testScope.run {
      val asked = mutableListOf<String>()
      val loader =
        RcOnDemandTypefaceLoader(RcTypefaceLoader.Empty, this) { family ->
          asked += family
          if (family != "lato") null
          else
            RcManifestTypefaceLoader { url ->
                if (url.endsWith("fonts.json")) manifest.encodeToByteArray() else ByteArray(4)
              }
              .load("./google/$family/")
        }

      // A miss draws the fallback face and asks for the family; asking again does not fetch again.
      assertNull(loader.typeface("lato"))
      assertNull(loader.typeface("lato"))
      assertNull(loader.typeface("unknown"))
      // A generic family is never fetched.
      assertNull(loader.typeface("sans-serif"))
      assertNull(loader.typeface("default"))
      advanceUntilIdle()
      assertEquals(listOf("lato", "unknown"), asked)

      assertNotNull(loader.typeface("lato"))
      assertTrue("lato" in loader.families)
      // A family that could not be fetched keeps its fallback face, and is not asked for again.
      assertNull(loader.typeface("unknown"))
      advanceUntilIdle()
      assertEquals(listOf("lato", "unknown"), asked)
    }
  }

  test("a documents families are prefetched before it is checked") {
    val asked = mutableListOf<String>()
    val loader =
      RcOnDemandTypefaceLoader(RcTypefaceLoader.Empty, this) { family ->
        asked += family
        RcManifestTypefaceLoader { url ->
            if (url.endsWith("fonts.json")) manifest.encodeToByteArray() else ByteArray(4)
          }
          .load("./google/$family/")
      }
    loader.prefetch(listOf("google:Lato", "Lato", "sans-serif"))
    assertTrue("lato" in loader.families)
    assertNotNull(loader.typeface("lato"))
    assertEquals(listOf("lato"), asked)
  }

  test("a face that came later is fetched once per face") {
    testScope.run {
      var weights = listOf(400)
      val asked = mutableListOf<String>()
      val loader =
        RcOnDemandTypefaceLoader(RcTypefaceLoader.Empty, this) { family ->
          asked += family
          val listing = weights.joinToString(",") { """{ "file": "$it.ttf", "weight": $it }""" }
          RcManifestTypefaceLoader { url ->
              if (url.endsWith("fonts.json"))
                """{"version":1,"families":[{"name":"lato","fonts":[$listing]}]}"""
                  .encodeToByteArray()
              else ByteArray(4)
            }
            .load("./google/$family/")
        }
      loader.prefetch(listOf("google:Lato"))
      assertEquals(listOf("lato"), asked)

      // A face it has: nothing more to fetch.
      assertNotNull(
        rcResolveTypeface("google:Lato", -1, RcDocumentFonts.Empty, loader, weight = 400),
      )
      advanceUntilIdle()
      assertEquals(listOf("lato"), asked)

      // The app downloads its bold later: text in it fetches the family's faces once more.
      weights = listOf(400, 700)
      rcResolveTypeface("google:Lato", -1, RcDocumentFonts.Empty, loader, weight = 700)
      rcResolveTypeface("google:Lato", -1, RcDocumentFonts.Empty, loader, weight = 700)
      advanceUntilIdle()
      assertEquals(listOf("lato", "lato"), asked)
      assertTrue(loader.fetchedFaces("lato")?.has(700, italic = false) == true)

      // A face the host never gets is asked for once, not on every draw.
      rcResolveTypeface("google:Lato", -1, RcDocumentFonts.Empty, loader, weight = 900)
      advanceUntilIdle()
      rcResolveTypeface("google:Lato", -1, RcDocumentFonts.Empty, loader, weight = 900)
      advanceUntilIdle()
      assertEquals(listOf("lato", "lato", "lato"), asked)
    }
  }

  test("the base loader answers first") {
    testScope.run {
      val base = RcManifestTypefaceLoader { url ->
        if (url.endsWith("fonts.json")) manifest.encodeToByteArray() else ByteArray(4)
      }
        .load("./fonts/")
      val asked = mutableListOf<String>()
      val loader =
        RcOnDemandTypefaceLoader(base, this) {
          asked += it
          null
        }
      assertNotNull(loader.typeface("lato"))
      advanceUntilIdle()
      assertEquals(emptyList(), asked)
    }
  }
}

private val manifest =
  """
  {
    "version": 1,
    "families": [
      { "name": "lato", "role": "named",
        "fonts": [
          { "file": "400.ttf", "weight": 400 },
          { "file": "700.ttf", "weight": 700 }
        ] }
    ]
  }
  """
    .trimIndent()
