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
import androidx.compose.remote.player.compose.ExperimentalRemotePlayerApi
import androidx.compose.remote.player.compose.RemoteComposePlayerFlags
import androidx.compose.remote.player.compose.embedded.ExperimentalRemoteDocumentPlayer
import androidx.compose.remote.player.compose.embedded.resources.RemoteImageSupport
import androidx.compose.remote.player.core.RemoteDocument
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite

/**
 * The androidx.dev counterpart to [RcEmbeddedRenderHarness]. It runs the same [RenderLaneContent]
 * while importing the upstream package, so a diff page compares the exact same bytes, density,
 * bounds, settling, and Robolectric canvas through two independently compiled players: the vendored
 * `ee.schimke...` artifact and AndroidX's snapshot `androidx.compose...` artifact.
 */
val RcAndroidxEmbeddedRenderHarness by
    testSuite(
        testConfig =
            RenderLane(input = "rc.androidx.embedded.input", output = "rc.androidx.embedded.output")
                .requested,
    ) {
        robolectricTestSuite<RcAndroidxEmbeddedRenderHarnessContent>(
            "API 34",
            testConfig = RenderLane.device,
        )
    }

@OptIn(ExperimentalRemotePlayerApi::class)
internal class RcAndroidxEmbeddedRenderHarnessContent :
    RenderLaneContent(
        RenderLane(input = "rc.androidx.embedded.input", output = "rc.androidx.embedded.output"),
        prepare = {
            // AndroidX ships the embedded player behind a flag that is OFF by default, so
            // `ExperimentalRemoteDocumentPlayer` throws `IllegalStateException: Embedded player is
            // disabled` for every document until it is set. The vendored player next door has no
            // such gate, and a lane without this publishes nothing at all while its twin publishes
            // a full column: every document fails identically, the harness writes only `.error`
            // files, and `design-artifacts-reusable.yml` drops the column.
            RemoteComposePlayerFlags.isEmbeddedPlayerEnabled = true
        },
        player = { _, bytes ->
            RemoteImageSupport.enableEncodedImageReferences()
            val document = remember { RemoteDocument(bytes) }
            ExperimentalRemoteDocumentPlayer(document = document, modifier = Modifier.fillMaxSize())
        },
    )
