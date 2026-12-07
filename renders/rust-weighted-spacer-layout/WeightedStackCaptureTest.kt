// Writes and renders the weighted-stack fixtures in androidx/ on the AndroidX View player.
// Run as an androidTest of compose/remote/remote-player-view; see README.md.
package androidx.compose.remote.player.view

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.view.Gravity
import android.view.ViewGroup.LayoutParams
import android.widget.FrameLayout
import androidx.activity.ComponentActivity
import androidx.compose.remote.core.operations.ConditionalOperations
import androidx.compose.remote.core.operations.layout.Component
import androidx.compose.remote.core.operations.layout.managers.BoxLayout
import androidx.compose.remote.core.operations.layout.managers.RowLayout
import androidx.compose.remote.creation.RemoteComposeContext
import androidx.compose.remote.creation.RemoteComposeContextAndroid
import androidx.compose.remote.creation.modifiers.RecordingModifier
import androidx.compose.remote.creation.modifiers.RectShape
import androidx.compose.remote.creation.platform.AndroidxRcPlatformServices
import androidx.compose.remote.player.core.RemoteDocument
import androidx.test.ext.junit.rules.ActivityScenarioRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.ByteArrayInputStream
import java.io.File
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** Local-only capture of weighted Row/Column fixtures on the real View player (rc-players #57). */
@RunWith(AndroidJUnit4::class)
class WeightedStackCaptureTest {
    @get:Rule val activityScenarioRule = ActivityScenarioRule(ComponentActivity::class.java)

    /** How long the player may take to lay out a document before the capture fails. */
    private val layoutTimeoutMillis = 10_000L
    /** PNG ignores the quality argument; 100 states that the capture is lossless. */
    private val losslessQuality = 100
    private val markSize = 50f
    private val stackLength = 300
    private val crossLength = 50

    private fun RemoteComposeContext.marks(first: Boolean) {
        if (first) {
            box(RecordingModifier().size(markSize).background(Color.RED))
        } else {
            box(RecordingModifier().size(markSize).background(Color.BLUE))
            box(RecordingModifier().size(markSize).background(Color.GREEN))
        }
    }

    private fun capture(
        name: String,
        horizontal: Boolean,
        stack: RemoteComposeContext.(RemoteComposeContext.() -> Unit) -> Unit,
        middle: RemoteComposeContext.() -> Unit,
    ) {
        val width = if (horizontal) stackLength else crossLength
        val height = if (horizontal) crossLength else stackLength
        val doc =
            RemoteComposeContextAndroid(width, height, name, AndroidxRcPlatformServices()) {
                root {
                    box(
                        RecordingModifier().fillMaxSize().background(Color.WHITE),
                        BoxLayout.CENTER,
                        BoxLayout.CENTER,
                    ) {
                        stack {
                            marks(first = true)
                            middle()
                            marks(first = false)
                        }
                    }
                }
            }
        val bytes = doc.buffer().copyOf(doc.bufferSize())
        File(out, "$name.rc").writeBytes(bytes)
        show(name, bytes, width, height)
    }

    private val out: File
        get() =
            File(
                    InstrumentationRegistry.getArguments().getString("additionalTestOutputDir")
                        ?: InstrumentationRegistry.getInstrumentation().targetContext.filesDir.path
                )
                .apply { mkdirs() }

    private fun show(name: String, bytes: ByteArray, width: Int, height: Int) {
        lateinit var player: RemoteComposePlayer
        activityScenarioRule.scenario.onActivity {
            val frame = FrameLayout(it)
            frame.layoutParams =
                FrameLayout.LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT)
            player =
                RemoteComposePlayer(it).apply {
                    layoutParams = FrameLayout.LayoutParams(width, height, Gravity.CENTER)
                }
            frame.addView(player)
            it.setContentView(frame)
            player.setDocument(RemoteDocument(ByteArrayInputStream(bytes)))
        }
        val deadline = System.currentTimeMillis() + layoutTimeoutMillis
        var laidOut = false
        while (!laidOut && System.currentTimeMillis() < deadline) {
            InstrumentationRegistry.getInstrumentation().waitForIdleSync()
            activityScenarioRule.scenario.onActivity {
                laidOut = player.width == width && player.height == height
            }
        }
        check(laidOut) { "$name was not laid out at ${width}x$height" }
        activityScenarioRule.scenario.onActivity {
            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            player.draw(Canvas(bitmap))
            File(out, "$name.png").outputStream().use { stream ->
                bitmap.compress(Bitmap.CompressFormat.PNG, losslessQuality, stream)
            }
        }
    }

    private val row: RemoteComposeContext.(RemoteComposeContext.() -> Unit) -> Unit =
        { content -> row(RecordingModifier(), content = content) }
    private val column: RemoteComposeContext.(RemoteComposeContext.() -> Unit) -> Unit =
        { content -> column(RecordingModifier(), content = content) }

    @Test
    fun rowWeight() =
        capture("row-weight", horizontal = true, row) {
            box(RecordingModifier().horizontalWeight(1f).height(markSize).background(Color.YELLOW))
        }

    @Test
    fun columnWeight() =
        capture("column-weight", horizontal = false, column) {
            box(RecordingModifier().verticalWeight(1f).width(markSize).background(Color.YELLOW))
        }

    @Test
    fun rowStateLayoutWeight() =
        capture("row-state-layout-weight", horizontal = true, row) {
            val index = writer.addInteger(0)
            stateLayout(RecordingModifier().horizontalWeight(1f).height(markSize), index.toInt()) {
                box(RecordingModifier().fillMaxSize().background(Color.YELLOW))
                box(RecordingModifier().fillMaxSize().background(Color.CYAN))
            }
        }

    @Test
    fun rowPaddingBeforeWeight() =
        capture("row-padding-before-weight", horizontal = true, row) {
            box(
                RecordingModifier()
                    .padding(5f)
                    .horizontalWeight(1f)
                    .height(markSize)
                    .background(Color.YELLOW)
            )
        }

    @Test
    fun rowWeightBeforePadding() =
        capture("row-weight-before-padding", horizontal = true, row) {
            box(
                RecordingModifier()
                    .horizontalWeight(1f)
                    .padding(5f)
                    .height(markSize)
                    .background(Color.YELLOW)
            )
        }

    @Test
    fun rowScrollBeforeWeight() =
        capture("row-scroll-before-weight", horizontal = true, row) {
            box(
                RecordingModifier()
                    .horizontalScroll()
                    .horizontalWeight(1f)
                    .height(markSize)
                    .background(Color.YELLOW)
            )
        }

    @Test
    fun rowGoneWeight() =
        capture("row-gone-weight", horizontal = true, row) {
            val visibility = writer.addInteger(Component.Visibility.GONE)
            box(
                RecordingModifier()
                    .horizontalWeight(1f)
                    .height(markSize)
                    .visibility(visibility.toInt())
                    .background(Color.YELLOW)
            )
        }

    @Test
    fun collapsibleRowWeight() =
        capture(
            "collapsible-row-weight",
            horizontal = true,
            { content ->
                collapsibleRow(RecordingModifier(), RowLayout.START, RowLayout.TOP) { content() }
            },
        ) {
            box(RecordingModifier().horizontalWeight(1f).height(markSize).background(Color.YELLOW))
        }

    @Test
    fun rowInvisibleWeight() =
        capture("row-invisible-weight", horizontal = true, row) {
            val visibility = writer.addInteger(Component.Visibility.INVISIBLE)
            box(
                RecordingModifier()
                    .horizontalWeight(1f)
                    .height(markSize)
                    .visibility(visibility.toInt())
                    .background(Color.YELLOW)
            )
        }

    @Test
    fun columnInvisibleWeight() =
        capture("column-invisible-weight", horizontal = false, column) {
            val visibility = writer.addInteger(Component.Visibility.INVISIBLE)
            box(
                RecordingModifier()
                    .verticalWeight(1f)
                    .width(markSize)
                    .visibility(visibility.toInt())
                    .background(Color.YELLOW)
            )
        }

    @Test
    fun rowConditionalWeightOn() = conditional("row-conditional-weight-on", 1f)

    @Test
    fun rowConditionalWeightOff() = conditional("row-conditional-weight-off", 0f)

    private fun conditional(name: String, value: Float) =
        capture(name, horizontal = true, row) {
            conditionalOperations(ConditionalOperations.TYPE_EQ, value, 1f) {
                box(
                    RecordingModifier()
                        .horizontalWeight(1f)
                        .height(markSize)
                        .background(Color.YELLOW)
                )
            }
        }

    @Test
    fun rowPaddingClipBeforeWeight() =
        capture("row-padding-clip-before-weight", horizontal = true, row) {
            box(
                RecordingModifier()
                    .padding(5f)
                    .clip(RectShape(0f, 0f, 0f, 0f))
                    .horizontalWeight(1f)
                    .height(markSize)
                    .background(Color.YELLOW)
            )
        }

    @Test
    fun columnBothWeights() =
        capture("column-both-weights", horizontal = false, column) {
            box(
                RecordingModifier()
                    .horizontalWeight(1f)
                    .verticalWeight(3f)
                    .background(Color.YELLOW)
            )
            box(RecordingModifier().size(markSize).background(Color.MAGENTA))
            box(RecordingModifier().verticalWeight(1f).width(markSize).background(Color.CYAN))
        }

    @Test
    fun rowCrossAxisWeight() =
        capture("row-cross-axis-weight", horizontal = true, row) {
            box(RecordingModifier().horizontalWeight(1f).height(markSize).background(Color.YELLOW))
            box(RecordingModifier().size(markSize).background(Color.MAGENTA))
            box(RecordingModifier().verticalWeight(1f).width(markSize / 2).background(Color.CYAN))
        }

    @Test
    fun rowBackgroundWeight() =
        capture(
            "row-background-weight",
            horizontal = true,
            { content -> row(RecordingModifier().background(Color.GRAY), content = content) },
        ) {
            box(RecordingModifier().horizontalWeight(1f).height(markSize).background(Color.YELLOW))
        }

    @Test
    fun rowPaddedWeight() =
        capture(
            "row-padded-weight",
            horizontal = true,
            { content -> row(RecordingModifier().padding(5f), content = content) },
        ) {
            box(RecordingModifier().horizontalWeight(1f).height(markSize).background(Color.YELLOW))
        }

    @Test
    fun rowMinWidthBeforeWeight() =
        capture("row-min-width-before-weight", horizontal = true, row) {
            box(
                RecordingModifier()
                    .widthIn(2 * stackLength / 3f, -1f)
                    .horizontalWeight(1f)
                    .height(markSize)
                    .background(Color.YELLOW)
            )
        }

    @Test
    fun rowWeightBeforeMinWidth() =
        capture("row-weight-before-min-width", horizontal = true, row) {
            box(
                RecordingModifier()
                    .horizontalWeight(1f)
                    .widthIn(2 * stackLength / 3f, -1f)
                    .height(markSize)
                    .background(Color.YELLOW)
            )
        }

    @Test
    fun rowExactWidthWeight() =
        capture(
            "row-exact-width-weight",
            horizontal = true,
            { content ->
                row(RecordingModifier().width(stackLength - markSize), content = content)
            },
        ) {
            box(RecordingModifier().horizontalWeight(1f).height(markSize).background(Color.YELLOW))
        }

    @Test
    fun columnPaddedWeight() =
        capture(
            "column-padded-weight",
            horizontal = false,
            { content -> column(RecordingModifier().padding(5f), content = content) },
        ) {
            box(RecordingModifier().verticalWeight(1f).width(markSize).background(Color.YELLOW))
        }

    @Test
    fun rowZeroWeight() =
        capture("row-zero-weight", horizontal = true, row) {
            box(RecordingModifier().horizontalWeight(0f).height(markSize).background(Color.YELLOW))
        }

    @Test
    fun rowDoublePaddingWeight() =
        capture(
            "row-double-padding-weight",
            horizontal = true,
            { content ->
                row(
                    RecordingModifier().padding(5f).background(Color.GRAY).padding(5f),
                    content = content,
                )
            },
        ) {
            box(RecordingModifier().horizontalWeight(1f).height(markSize).background(Color.YELLOW))
        }

    @Test
    fun rowInWrappedColumnWeight() =
        capture(
            "row-in-wrapped-column-weight",
            horizontal = true,
            { content ->
                column(RecordingModifier()) { row(RecordingModifier(), content = content) }
            },
        ) {
            box(RecordingModifier().horizontalWeight(1f).height(markSize).background(Color.YELLOW))
        }
}
