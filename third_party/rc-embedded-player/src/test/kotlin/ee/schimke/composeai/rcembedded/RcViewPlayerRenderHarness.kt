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

import androidx.compose.remote.player.compose.RemoteDocumentPlayer
import androidx.compose.remote.player.core.RemoteDocument
import androidx.compose.runtime.remember
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import ee.schimke.composeai.rcembedded.player.resources.RemoteImageSupport

/**
 * The **control** for [RcEmbeddedRenderHarness]: rasterizes the same documents through the
 * `remote-player-view`-backed [RemoteDocumentPlayer] in the same [RenderLaneContent] — same
 * Robolectric config, same density, same `waitForIdle()` + software-canvas capture.
 *
 * This exists to make divergences *attributable*. A row where the embedded player disagrees with
 * the baked PNG has at least three possible causes:
 *
 * 1. the embedded player renders it differently (a real finding),
 * 2. software-canvas rasterization can't reproduce it — AGSL `RuntimeShader` in particular needs a
 *    hardware-accelerated canvas, and this harness draws into `Canvas(Bitmap)`,
 * 3. Robolectric's graphics support differs from a device.
 *
 * Causes 2 and 3 hit *both* players equally. So: if the View player matches the baked PNG on a row
 * where the embedded player doesn't, the difference is the embedded player and belongs upstream. If
 * both players diverge the same way, it's the environment and belongs in our harness notes, not in
 * a bug report against the player.
 *
 * Output goes to its own directory (`rc.view.output`) so a run can produce both sets side by side.
 */
val RcViewPlayerRenderHarness by
    testSuite(
        testConfig = RenderLane(input = "rc.embedded.input", output = "rc.view.output").requested,
    ) {
        robolectricTestSuite<RcViewPlayerRenderHarnessContent>(
            "API 34",
            testConfig = RenderLane.device,
        )
    }

internal class RcViewPlayerRenderHarnessContent :
    RenderLaneContent(
        RenderLane(input = "rc.embedded.input", output = "rc.view.output"),
        player = { entry, bytes ->
            // As in `RcEmbeddedRenderHarness`: `RemoteDocument(bytes)` parses in its constructor,
            // so the globals have to be set before it or a URL-encoded bitmap fails the whole
            // document.
            RemoteImageSupport.enableEncodedImageReferences()
            val document = remember { RemoteDocument(bytes) }
            // The View player takes the document's pixel size directly rather than filling its
            // parent.
            RemoteDocumentPlayer(
                document = document.document,
                documentWidth = entry.width,
                documentHeight = entry.height,
            )
        },
    )
