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
import androidx.compose.remote.core.operations.FloatExpression
import androidx.compose.remote.core.operations.Utils
import androidx.compose.remote.core.operations.utilities.AnimatedFloatExpression
import androidx.compose.runtime.mutableFloatStateOf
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
 * An expression over a component's *measured* size must evaluate against that size.
 *
 * `ComponentValue`s are the one class of leaf that never reaches the shared store — they only exist
 * once layout has run, so the dispatch publishes them as Compose state from `onSizeChanged`.
 * Reading such an id directly always worked, because `rememberRemoteFloatAsState` consults that map
 * first. An expression *over* one did not: [GraphContext] resolved its inputs through the store,
 * found nothing, and evaluated against 0.
 *
 * The expression here is the one a switch carries — `min(width, height) / 2`, the clip radius that
 * makes the thumb round. With the inputs unreadable it came out 0 and the thumb rendered square
 * (compose-ai-tools#3992), while the track's literal-radius clip beside it was fine.
 */
// `androidx.tracing` sections in the player call `android.os.Trace`, which the plain unit-test
// android.jar does not implement.
val GraphContextComponentValueTest by testSuite {
    robolectricTestSuite<GraphContextComponentValueTestContent>(
        "API 35",
        testConfig = TestConfig.robolectric { sdk = 35 },
    )
}

internal class GraphContextComponentValueTestContent :
    RobolectricTestSuiteContent({
        test("an expression over measured size uses the measured size") {
            val width = mutableFloatStateOf(TRACK_WIDTH)
            val height = mutableFloatStateOf(TRACK_HEIGHT)
            val graph = graphOverCircleRadius(mapOf(WIDTH_ID to width, HEIGHT_ID to height))

            assertEquals(TRACK_HEIGHT / 2f, graph.getFloat(RADIUS_ID), TOLERANCE)
        }

        /**
         * The map is read through Compose state, so a component that is measured again — a resize,
         * or simply the first layout arriving after the initial composition — has to change the
         * result. A radius captured once at 0 would leave the thumb square for the life of the
         * document.
         */
        test("a resize changes the result") {
            val width = mutableFloatStateOf(0f)
            val height = mutableFloatStateOf(0f)
            val graph = graphOverCircleRadius(mapOf(WIDTH_ID to width, HEIGHT_ID to height))
            assertEquals(0f, graph.getFloat(RADIUS_ID), TOLERANCE, "before layout")

            width.floatValue = TRACK_WIDTH
            height.floatValue = TRACK_HEIGHT

            assertEquals(TRACK_HEIGHT / 2f, graph.getFloat(RADIUS_ID), TOLERANCE, "after layout")
        }

        /**
         * With no component values wired in, the inputs are unresolvable and the radius is 0 — the
         * behaviour that produced the square thumb. Kept as a test so the wiring in `RcPlayer`
         * cannot be dropped silently: without it, this is what every player gets.
         */
        test("without the component values the radius collapses to zero") {
            val graph = graphOverCircleRadius(componentValues = emptyMap())

            assertEquals(0f, graph.getFloat(RADIUS_ID), TOLERANCE)
        }
    })

private const val WIDTH_ID = 44

private const val HEIGHT_ID = 45

private const val RADIUS_ID = 46

/** The switch track's own dp size, so the expected radius is a number from a real document. */
private const val TRACK_WIDTH = 36f

private const val TRACK_HEIGHT = 22f

private const val TOLERANCE = 1e-4f

/** `min([WIDTH_ID], [HEIGHT_ID]) / 2` — the same RPN a switch's clip radius is recorded as. */
private fun graphOverCircleRadius(
    componentValues: Map<Int, androidx.compose.runtime.State<Float>>,
): GraphContext {
    val radius =
        FloatExpression(
            RADIUS_ID,
            floatArrayOf(
                Utils.asNan(WIDTH_ID),
                Utils.asNan(HEIGHT_ID),
                AnimatedFloatExpression.MIN,
                2f,
                AnimatedFloatExpression.DIV,
            ),
            null,
        )
    return GraphContext(
            SnapshotRemoteComposeState(),
            buildComputedOpIndex(listOf(radius)),
            GraphTimeState(RemoteClock.SYSTEM, TimeReadTracker()),
        )
        .also { it.componentValues = componentValues }
}
