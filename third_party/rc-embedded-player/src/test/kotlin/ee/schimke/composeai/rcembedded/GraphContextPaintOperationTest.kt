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

import androidx.compose.remote.core.RemoteClock
import androidx.compose.remote.core.operations.ColorAttribute
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.RobolectricTestSuiteContent
import de.infix.testBalloon.integration.robolectric.robolectric
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import ee.schimke.composeai.rcembedded.player.doc.GraphContext
import ee.schimke.composeai.rcembedded.player.doc.GraphTimeState
import ee.schimke.composeai.rcembedded.player.doc.SnapshotRemoteComposeState
import ee.schimke.composeai.rcembedded.player.doc.TimeReadTracker
import ee.schimke.composeai.rcembedded.player.doc.buildComputedOpIndex
import kotlin.test.assertEquals

/**
 * The embedded player's graph must be able to evaluate an operation that publishes its value from
 * `paint(PaintContext)` rather than from `apply(RemoteContext)`.
 *
 * `ColorAttribute` is that operation: it decomposes a colour into one channel, and it does so in
 * `paint`. `PaintOperation.apply` forwards there only during a real draw pass, so a graph that
 * evaluated ops by calling `apply` got nothing back and resolved the channel to `0` — a colour
 * built on that came out fully transparent, which is why a state-driven tint vanished from this
 * player while the literal one beside it drew (compose-ai-tools#3936, defect 1).
 *
 * Asserted at the graph rather than in pixels on purpose: a render would also pass if the shape
 * happened to land on a same-coloured background, and would say nothing about *which* of the two
 * value channels ran.
 */
// `androidx.tracing` sections in the player call `android.os.Trace`, which the plain unit-test
// android.jar does not implement.
val GraphContextPaintOperationTest by testSuite {
    robolectricTestSuite<GraphContextPaintOperationTestContent>(
        "API 35",
        testConfig = TestConfig.robolectric { sdk = 35 },
    )
}

internal class GraphContextPaintOperationTestContent :
    RobolectricTestSuiteContent({
        // A test per channel because the op switches on the type, and a fix that reached only the
        // channel a fixture happens to use would look like a fix.
        for ((channel, type, expected) in
            listOf(
                Triple("alpha", ColorAttribute.COLOR_ALPHA, 0xff / 255f),
                Triple("red", ColorAttribute.COLOR_RED, 0x3f / 255f),
                Triple("green", ColorAttribute.COLOR_GREEN, 0x51 / 255f),
                Triple("blue", ColorAttribute.COLOR_BLUE, 0xb5 / 255f),
            )) {
            test("the $channel channel reads off the source colour") {
                val graph = graphOver(ColorAttribute(CHANNEL_ID, SOURCE_ID, type))
                assertEquals(expected, graph.getFloat(CHANNEL_ID), TOLERANCE)
            }
        }

        /**
         * Evaluating through the paint channel must stay a *read*: the graph captures the op's
         * write as the value of a `derivedStateOf`, and a write that reached the shared store
         * instead would be a snapshot mutation during a snapshot read — and would let one op's
         * evaluation clobber another's value.
         */
        test("evaluating through paint does not write to the store") {
            val state = SnapshotRemoteComposeState().apply { updateColor(SOURCE_ID, SOURCE_COLOR) }
            val graph =
                graphOver(ColorAttribute(CHANNEL_ID, SOURCE_ID, ColorAttribute.COLOR_RED), state)

            assertEquals(0x3f / 255f, graph.getFloat(CHANNEL_ID), TOLERANCE)
            assertEquals(
                0f,
                state.getFloat(CHANNEL_ID),
                TOLERANCE,
                "store was written during evaluation",
            )
        }
    })

/** Distinct in every channel, so a channel read off the wrong byte cannot pass. */
private const val SOURCE_COLOR = 0xff3f51b5.toInt()

private const val SOURCE_ID = 42

private const val CHANNEL_ID = 43

private const val TOLERANCE = 1e-4f

private fun graphOver(
    attribute: ColorAttribute,
    state: SnapshotRemoteComposeState =
        SnapshotRemoteComposeState().apply { updateColor(SOURCE_ID, SOURCE_COLOR) },
): GraphContext =
    GraphContext(
        state,
        buildComputedOpIndex(listOf(attribute)),
        GraphTimeState(RemoteClock.SYSTEM, TimeReadTracker()),
    )
