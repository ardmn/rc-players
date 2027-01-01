/*
 * Copyright 2026 The Android Open Source Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

package ee.schimke.composeai.rcembedded

import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.RobolectricTestSuiteContent
import de.infix.testBalloon.integration.robolectric.robolectric
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import ee.schimke.composeai.fonts.google.GoogleFontKey
import ee.schimke.composeai.fonts.google.GoogleFontSource
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

/**
 * The seam that instances a `google:` family at a document's font-variation axes.
 *
 * Hermetic: the [GoogleFontSource] is faked over the repo's vendored Roboto Flex — a genuine
 * variable file (1.7 MB, `fvar` present), which is the whole point, since the CSS API's answer for
 * the same family is a baked static instance with no axes left to apply.
 */
val GoogleFontFamiliesTest by testSuite {
    robolectricTestSuite<GoogleFontFamiliesTestContent>(
        "API 34",
        testConfig =
            TestConfig.robolectric {
                sdk = 34
                qualifiers = "xhdpi"
            },
    )
}

internal class GoogleFontFamiliesTestContent :
    RobolectricTestSuiteContent({
        test("two axis sets on one file are two different families") {
            val source = FakeSource(robotoFlex())
            val resolver = GoogleFontFamilies(source)

            val narrow =
                resolver.composeFontFamily(GOOGLE_ROBOTO_FLEX, WEIGHT, UPRIGHT, listOf(WDTH to 25f))
            val wide =
                resolver.composeFontFamily(
                    GOOGLE_ROBOTO_FLEX,
                    WEIGHT,
                    UPRIGHT,
                    listOf(WDTH to 151f),
                )

            assertNotNull(narrow)
            assertNotNull(wide)
            // The failure this guards: a cache keyed on the family alone hands the second line the
            // first line's instance, and a `wdth` ramp draws three identical rows.
            assertNotEquals(narrow, wide)
            // One file serves both instances — the source is asked once, not once per axis set.
            assertEquals(1, source.variableCalls)
            // An axis request never falls back to a static instance: there would be nothing to
            // vary.
            assertEquals(0, source.staticCalls)
        }

        test("a repeated request is served from the cache") {
            val source = FakeSource(robotoFlex())
            val resolver = GoogleFontFamilies(source)
            val axes = listOf(WGHT to 700f)

            val first = resolver.composeFontFamily(GOOGLE_ROBOTO_FLEX, WEIGHT, UPRIGHT, axes)
            val second = resolver.composeFontFamily(GOOGLE_ROBOTO_FLEX, WEIGHT, UPRIGHT, axes)

            assertNotNull(first)
            assertSame(first, second)
        }

        test("an unvaried request resolves the family's static face") {
            val source = FakeSource(file = null, staticFile = robotoFlex())
            val resolver = GoogleFontFamilies(source)

            val first = resolver.composeFontFamily(GOOGLE_ROBOTO_FLEX, WEIGHT, UPRIGHT, emptyList())
            val second =
                resolver.composeFontFamily(GOOGLE_ROBOTO_FLEX, WEIGHT, UPRIGHT, emptyList())

            // A family, not null. The downloadable-font path this used to defer to needs a font
            // provider, and a Robolectric render without the `FontsContractCompat` shadow has none
            // — which is how the `rc-compare` harness drew every branded family in the platform
            // default (compose-ai-tools#4170).
            assertNotNull(first)
            assertSame(first, second)
            assertEquals(1, source.staticCalls)
            // …and it stays the *static* file: no reason to fetch 1.7 MB of variable face to draw
            // an instance nothing varies.
            assertEquals(0, source.variableCalls)
        }

        test("an unvaried request the cache cannot serve is left to the downloadable-font path") {
            val source = FakeSource(file = null, staticFile = null)
            val resolver = GoogleFontFamilies(source)

            assertNull(resolver.composeFontFamily(GOOGLE_ROBOTO_FLEX, WEIGHT, UPRIGHT, emptyList()))
            assertEquals(0, source.variableCalls)
        }

        test("only a google-namespaced family opts in") {
            val source = FakeSource(robotoFlex())
            val resolver = GoogleFontFamilies(source)
            val axes = listOf(WGHT to 700f)

            assertNull(resolver.composeFontFamily("Roboto Flex", WEIGHT, UPRIGHT, axes))
            assertNull(resolver.composeFontFamily("device:roboto-flex", WEIGHT, UPRIGHT, axes))
            assertNull(resolver.composeFontFamily("google:", WEIGHT, UPRIGHT, axes))
            assertNull(resolver.composeFontFamily(null, WEIGHT, UPRIGHT, axes))
            assertEquals(0, source.variableCalls)
        }

        test("a family with no variable file is remembered as a miss") {
            // Lobster Two is the real case: catalogued and resolvable at a weight, no variable file
            // anywhere. Asking again per text op would re-probe the network for every line.
            val source = FakeSource(null)
            val resolver = GoogleFontFamilies(source)

            assertNull(
                resolver.composeFontFamily(
                    "google:Lobster Two",
                    WEIGHT,
                    UPRIGHT,
                    listOf(WGHT to 700f),
                ),
            )
            assertNull(
                resolver.composeFontFamily(
                    "google:Lobster Two",
                    WEIGHT,
                    UPRIGHT,
                    listOf(WGHT to 400f),
                ),
            )
            assertEquals(1, source.variableCalls)
        }

        test("an axis request with no variable file falls back to the static face") {
            // compose-preview-daemon's offline render of the Wear M3 edge button: Roboto Flex at
            // 450 with a `pnum` axis, and a cache holding only the static weight files. Returning
            // null here drew the platform default, because the downloadable-font path now needs
            // `HasFontCerts`.
            val source = FakeSource(file = null, staticFile = robotoFlex())
            val resolver = GoogleFontFamilies(source)
            val axes = listOf(PNUM to 1f)

            val first = resolver.composeFontFamily(GOOGLE_ROBOTO_FLEX, WEIGHT, UPRIGHT, axes)
            val second = resolver.composeFontFamily(GOOGLE_ROBOTO_FLEX, WEIGHT, UPRIGHT, axes)

            assertNotNull(first)
            assertSame(first, second)
            assertEquals(1, source.variableCalls)
            assertEquals(1, source.staticCalls)
        }

        test("no configured font source resolves nothing") {
            val resolver = GoogleFontFamilies(null)
            assertNull(
                resolver.composeFontFamily(
                    GOOGLE_ROBOTO_FLEX,
                    WEIGHT,
                    UPRIGHT,
                    listOf(WGHT to 700f),
                ),
            )
        }

        test("an axis request keeps the requested weight") {
            // The edge button's label: Medium, plus a `pnum` axis. Instanced at `pnum` alone the
            // file sits at its default `wght 400`, and the label drew Regular beside a device's
            // Medium.
            val axes =
                GoogleFontFamilies.variationAxes(FontWeight(500), UPRIGHT, listOf(PNUM to 1f))

            assertEquals(500f, axes.single { it.first == WGHT }.second)
            assertEquals(1f, axes.single { it.first == PNUM }.second)
        }

        test("a document wght replaces the requested weight") {
            // A specimen sweeping the axis names the value it wants; the style weight beside it
            // only picks a face for a non-variable fallback.
            val axes =
                GoogleFontFamilies.variationAxes(FontWeight(500), UPRIGHT, listOf(WGHT to 900f))

            assertEquals(listOf(900f), axes.filter { it.first == WGHT }.map { it.second })
        }

        test("an italic request keeps its slant") {
            val axes =
                GoogleFontFamilies.variationAxes(FontWeight(400), FontStyle.Italic, emptyList())

            assertEquals(1f, axes.single { it.first == "ital" }.second)
        }
    })

private class FakeSource(private val file: File?, private val staticFile: File? = null) :
    GoogleFontSource {
    var variableCalls = 0
    var staticCalls = 0

    override fun load(key: GoogleFontKey): File? {
        staticCalls++
        return staticFile
    }

    override fun loadVariable(family: String, italic: Boolean): File? {
        variableCalls++
        return file
    }
}

private const val GOOGLE_ROBOTO_FLEX = "google:Roboto Flex"

private const val WGHT = "wght"

private const val WDTH = "wdth"

private const val PNUM = "pnum"

private val WEIGHT by lazy { FontWeight(400) }

private val UPRIGHT by lazy { FontStyle.Normal }

/**
 * The catalog's own variable face, vendored for the browser lane's font manifest. Reused here
 * rather than downloaded so the test is hermetic — and it is the same file `loadVariable("Roboto
 * Flex")` fetches, byte for byte.
 */
private const val VENDORED_ROBOTO_FLEX = "../../rc-player/wasm/dist-assets/fonts/RobotoFlex.ttf"

private fun robotoFlex(): File {
    val file = File(VENDORED_ROBOTO_FLEX)
    assertTrue(file.isFile, "vendored Roboto Flex not found at $VENDORED_ROBOTO_FLEX")
    return file
}
