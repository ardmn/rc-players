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

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.remote.player.core.RemoteDocument
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import ee.schimke.composeai.rcembedded.player.ExperimentalRemoteDocumentPlayer
import ee.schimke.composeai.rcembedded.player.resources.RemoteImageSupport

/**
 * Rasterizes captured Remote Compose documents through the **embedded** player (`RcPlayer`) so the
 * `rc-compare` page can diff them against the baked PNG next to the TypeScript player's render.
 *
 * A harness, not an assertion test: it renders whatever the driver points it at and writes PNGs.
 * `rc-compare.mjs --stage-embedded` writes the input directory (`<id>.rc` + `manifest.json`), this
 * fills the output directory, and `rc-compare.mjs --embedded` reads it back. With nothing staged
 * the suite is disabled, so `check` stays green without a catalog.
 *
 * **One document per test case, deliberately.** Two independent reasons:
 *
 * 1. `RcPlayer` installs its runtime state *onto* the `CoreDocument` and is documented as
 *    one-player-per-document, so sharing a composition risks one row's state bleeding into the
 *    next.
 * 2. Swapping documents inside a single composition produced **stale captures** — a document's PNG
 *    came back holding the previous document's pixels. On a compare page that is indistinguishable
 *    from a renderer bug, so the failure mode is removed rather than waited out.
 *
 * **Robolectric is a stopgap.** The CMP android/jvm split exists so this lane can rasterize on a
 * plain JVM through Compose Desktop's Skia backend with no Android runtime. Until then the native
 * graphics mode gives real pixels.
 *
 * **Why the capture still draws the view by hand.** Every harness here settles with `waitForIdle()`
 * now that the player's frame loop lets the composition reach idle ([RcIdleProbeTest]), but the
 * rasterization itself stays a direct `View.draw(Canvas(bitmap))` rather than `captureToImage()`.
 * Older Compose versions timed out waiting for Robolectric's draw pass. With Compose 1.12.1,
 * [RobolectricCaptureToImageProbeTest] verifies that capture succeeds and returns real pixels. Keep
 * the existing capture path to preserve the reference images; migrating it requires a separate
 * rendered comparison.
 *
 * Density comes from each document's `DOC_DENSITY_AT_GENERATION` header property, staged in the
 * manifest by `rc-compare.mjs`. The Robolectric device remains xhdpi for platform resources, while
 * `LocalDensity` matches the document so dp-denominated modifiers rasterize at the same geometry as
 * the baked reference. Legacy manifests retain the historical 2.0 fallback.
 */
val RcEmbeddedRenderHarness by
    testSuite(
        testConfig =
            RenderLane(input = "rc.embedded.input", output = "rc.embedded.output").requested,
    ) {
        robolectricTestSuite<RcEmbeddedRenderHarnessContent>(
            "API 34",
            testConfig = RenderLane.device,
        )
    }

internal class RcEmbeddedRenderHarnessContent :
    RenderLaneContent(
        RenderLane(input = "rc.embedded.input", output = "rc.embedded.output"),
        player = { _, bytes ->
            // Before the constructor, not after: `RemoteDocument(bytes)` parses inside it, so a
            // document carrying a URL-encoded bitmap fails here — and takes the whole document with
            // it — unless the globals are already set. This lane never enters the
            // `RcPlayer(CapturedDocument)` overload, so it has to opt in for itself.
            RemoteImageSupport.enableEncodedImageReferences()
            val document = remember { RemoteDocument(bytes) }
            // A still comparison against a still baked PNG.
            ExperimentalRemoteDocumentPlayer(document = document, modifier = Modifier.fillMaxSize())
        },
    )
