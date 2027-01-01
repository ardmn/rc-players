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
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.remote.core.operations.Theme
import androidx.compose.remote.core.operations.layout.managers.BoxLayout
import androidx.compose.remote.creation.Rc
import androidx.compose.remote.creation.RemoteComposeWriter
import androidx.compose.remote.creation.modifiers.RecordingModifier
import androidx.compose.remote.creation.profile.RcPlatformProfiles
import androidx.compose.remote.player.compose.RemoteDocumentPlayer
import androidx.compose.remote.player.core.RemoteDocument
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import de.infix.testBalloon.framework.core.JUnit4RulesContext
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.RobolectricTestSuiteContent
import de.infix.testBalloon.integration.robolectric.robolectric
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import ee.schimke.composeai.rcembedded.player.ExperimentalRemoteDocumentPlayer
import kotlin.test.assertEquals

/** Cold-start coverage for ColorTheme's indexed Android system-color form. */
val RcColorThemePlayerTest by testSuite {
    robolectricTestSuite<RcColorThemePlayerTestContent>(
        "API 34",
        testConfig =
            TestConfig.robolectric {
                sdk = 34
                qualifiers = "night-xhdpi"
            },
    )
}

internal class RcColorThemePlayerTestContent :
    RobolectricTestSuiteContent({
        testFixture {
            object : JUnit4RulesContext() {
                val composeRule = rule(createAndroidComposeRule<ComponentActivity>())

                fun assertThemeColorResolved(result: RenderResult) {
                    val expected = expectedDarkColor()
                    assertEquals(expected, result.mappedDarkColor, "mapped dark system color")
                    assertEquals(expected, result.resolvedColor, "color loaded into player state")
                }

                fun render(player: Player): RenderResult {
                    val fixture = colorThemeDocument()
                    lateinit var remoteDocument: RemoteDocument
                    composeRule.setContent {
                        val density = LocalDensity.current
                        Box(
                            Modifier.size(
                                with(density) { WIDTH.toDp() },
                                with(density) { HEIGHT.toDp() },
                            ),
                        ) {
                            val document = remember { RemoteDocument(fixture.bytes) }
                            remoteDocument = document
                            when (player) {
                                Player.VIEW ->
                                    RemoteDocumentPlayer(
                                        document = document.document,
                                        documentWidth = WIDTH,
                                        documentHeight = HEIGHT,
                                    )
                                Player.EMBEDDED ->
                                    ExperimentalRemoteDocumentPlayer(
                                        document = document,
                                        modifier = Modifier.fillMaxSize(),
                                        theme = Theme.DARK,
                                    )
                            }
                        }
                    }
                    composeRule.waitForIdle()

                    val root = composeRule.activity.findViewById<ViewGroup>(android.R.id.content)
                    root.measure(
                        MeasureSpec.makeMeasureSpec(WIDTH, MeasureSpec.EXACTLY),
                        MeasureSpec.makeMeasureSpec(HEIGHT, MeasureSpec.EXACTLY),
                    )
                    root.layout(0, 0, WIDTH, HEIGHT)
                    Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888).also {
                        root.draw(Canvas(it))
                    }
                    val coreDocument = remoteDocument.document
                    return RenderResult(
                        mappedDarkColor =
                            checkNotNull(coreDocument.themedColors).single().mDarkMode,
                        resolvedColor =
                            coreDocument.remoteComposeState.getColor(fixture.colorId.toInt()),
                    )
                }

                fun expectedDarkColor(): Int =
                    composeRule.activity.getColor(android.R.color.system_accent2_800)
            }
        } asContextForEach
            {
                test("view player cold start dark theme resolves system colors") {
                    assertThemeColorResolved(render(Player.VIEW))
                }

                test("embedded player cold start dark theme resolves system colors") {
                    assertThemeColorResolved(render(Player.EMBEDDED))
                }
            }
    })

private data class DocumentFixture(val bytes: ByteArray, val colorId: Short)

private data class RenderResult(
    val mappedDarkColor: Int,
    val resolvedColor: Int,
)

private enum class Player {
    VIEW,
    EMBEDDED,
}

private const val WIDTH = 100

private const val HEIGHT = 100

private fun colorThemeDocument(): DocumentFixture {
    val writer = RemoteComposeWriter.obtain(WIDTH, HEIGHT, RcPlatformProfiles.ANDROIDX)
    val fallbackColor = 0xffff00ff.toInt()
    val colorId =
        writer.addThemedColor(
            Rc.AndroidColors.GROUP,
            Rc.AndroidColors.SYSTEM_ACCENT2_50,
            Rc.AndroidColors.SYSTEM_ACCENT2_800,
            fallbackColor,
            fallbackColor,
        )
    writer.root {
        writer.box(
            RecordingModifier().backgroundId(colorId).fillMaxSize(),
            BoxLayout.CENTER,
            BoxLayout.CENTER,
        ) {}
    }
    return DocumentFixture(writer.encodeToByteArray(), colorId)
}
