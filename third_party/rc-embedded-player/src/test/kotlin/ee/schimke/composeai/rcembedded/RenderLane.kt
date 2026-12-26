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

import android.graphics.Bitmap
import android.graphics.Canvas
import android.view.View.MeasureSpec
import android.view.ViewGroup
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.test.junit4.AndroidComposeTestRule
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.JUnit4RulesContext
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.disable
import de.infix.testBalloon.integration.robolectric.RobolectricTestSuiteContent
import de.infix.testBalloon.integration.robolectric.robolectric
import java.io.File
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/** Where a render lane reads its staged documents and writes its PNGs, by system property. */
internal class RenderLane(private val input: String, private val output: String) {

    val inputDir: File?
        get() = System.getProperty(input)?.let(::File)?.takeIf { it.isDirectory }

    val outputDir: File
        get() = File(requireNotNull(System.getProperty(output)) { "$output must be set" })

    /** The lane's suite, when a driver staged documents for it and asked for its output. */
    val requested: TestConfig
        get() =
            if (inputDir != null && System.getProperty(output) != null) TestConfig
            else TestConfig.disable()

    /** One case per staged document. */
    fun documents(): List<Entry> {
        val dir = inputDir ?: return emptyList()
        val manifest = File(dir, "manifest.json").takeIf { it.isFile } ?: return emptyList()
        return Json.decodeFromString<List<Entry>>(manifest.readText()).filter {
            File(dir, "${it.id}.rc").isFile
        }
    }

    /** One document to rasterize: `<id>.rc` in the input dir, rendered at the baked PNG's size. */
    @Serializable
    data class Entry(
        val id: String,
        val width: Int,
        val height: Int,
        val density: Float = 2f,
        val embeddedSoftwareCanvasLimitation: String? = null,
    ) {
        fun classify(failure: Throwable): String {
            val details =
                generateSequence(failure) { it.cause }.joinToString(": ") { it.message.orEmpty() }
            return if (
                embeddedSoftwareCanvasLimitation != null &&
                    details.contains("Software rendering doesn't support RuntimeShader")
            ) {
                "Harness limitation: $embeddedSoftwareCanvasLimitation"
            } else {
                "${failure::class.java.simpleName}: ${failure.message?.take(500)}"
            }
        }
    }

    companion object {
        /** A suite that inspects the embedded lane's documents, when a driver staged them. */
        val staged: TestConfig
            get() {
                val lane = RenderLane(input = "rc.embedded.input", output = "")
                val manifest = lane.inputDir?.resolve("manifest.json")
                return if (manifest?.isFile == true) TestConfig else TestConfig.disable()
            }

        /** Android 14 at xhdpi, for platform resources; each document brings its own density. */
        val device: TestConfig
            get() = TestConfig.robolectric {
                sdk = 34
                qualifiers = "xhdpi"
            }
    }
}

/**
 * What the render harnesses share, so that a difference between two lanes is their players: the
 * same documents, density, bounds, settling and software canvas, a test per document.
 *
 * [prepare] runs before each document's composition, and [player] draws it.
 */
internal abstract class RenderLaneContent(
    lane: RenderLane,
    prepare: () -> Unit = {},
    player: @Composable (RenderLane.Entry, ByteArray) -> Unit,
) :
    RobolectricTestSuiteContent({
        testFixture {
            object : JUnit4RulesContext() {
                val composeRule = rule(createAndroidComposeRule<ComponentActivity>())
            }
        } asContextForEach
            {
                val documents = lane.documents()
                // A suite has to hold a test, also when the lane is disabled.
                if (documents.isEmpty())
                    test("documents are staged") {
                        error("No document is staged in ${lane.inputDir}")
                    }
                for (entry in documents) test(entry.id) {
                    val outputDir = lane.outputDir.apply { mkdirs() }
                    // A document the player cannot render is a *result*, not a reason to fail the
                    // run: the driver turns a missing PNG plus this note into an "unrendered" row
                    // on the compare page, which is exactly the signal worth surfacing.
                    val png = File(outputDir, "${entry.id}.png")
                    val err = File(outputDir, "${entry.id}.error")
                    // Clear both before rendering. Output directories get reused across runs, and a
                    // document that succeeded last time but fails now would otherwise leave its
                    // stale PNG in place — the driver checks for the PNG first, so it would diff
                    // last run's pixels and report them as a current render.
                    png.delete()
                    err.delete()

                    runCatching {
                        prepare()
                        val bytes = File(lane.inputDir, "${entry.id}.rc").readBytes()
                        composeRule.renderToBitmap(entry) { player(entry, bytes) }
                    }
                        .onSuccess { bitmap ->
                            png.outputStream().use {
                                bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)
                            }
                        }
                        .onFailure { t -> err.writeText(entry.classify(t)) }
                }
            }
    })

private fun AndroidComposeTestRule<*, ComponentActivity>.renderToBitmap(
    entry: RenderLane.Entry,
    content: @Composable () -> Unit,
): Bitmap {
    setContent {
        val documentDensity = Density(entry.density, LocalDensity.current.fontScale)
        CompositionLocalProvider(LocalDensity provides documentDensity) {
            Box(
                // Sized in px routed through the document density, so the capture is exactly the
                // baked PNG's pixel size — pixelmatch needs both sides equal, and dp rounding
                // drifts.
                Modifier.size(
                    with(documentDensity) { entry.width.toDp() },
                    with(documentDensity) { entry.height.toDp() },
                ),
            ) {
                content()
            }
        }
    }

    waitForIdle()

    val root = activity.findViewById<ViewGroup>(android.R.id.content)
    // Force measure/layout at the document's exact size before drawing, so the draw can't land at
    // the window's bounds instead of the document's.
    root.measure(
        MeasureSpec.makeMeasureSpec(entry.width, MeasureSpec.EXACTLY),
        MeasureSpec.makeMeasureSpec(entry.height, MeasureSpec.EXACTLY),
    )
    root.layout(0, 0, entry.width, entry.height)

    val bitmap = Bitmap.createBitmap(entry.width, entry.height, Bitmap.Config.ARGB_8888)
    root.draw(Canvas(bitmap))
    // Compose reports some draw failures through the test dispatcher after View.draw returns. Drain
    // it while still inside runCatching so a failed capture becomes a lane result rather than a
    // delayed test failure paired with an invalid blank PNG.
    waitForIdle()
    return bitmap
}
