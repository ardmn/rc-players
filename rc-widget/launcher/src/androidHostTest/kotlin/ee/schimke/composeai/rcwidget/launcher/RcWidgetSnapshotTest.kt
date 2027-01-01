@file:Suppress("RestrictedApi", "RestrictedApiAndroidX")

package ee.schimke.composeai.rcwidget.launcher

import android.view.View
import android.widget.FrameLayout
import android.widget.ImageView
import androidx.compose.remote.creation.compose.layout.RemoteBox
import androidx.compose.remote.creation.compose.layout.RemoteColumn
import androidx.compose.remote.creation.compose.layout.RemoteText
import androidx.compose.remote.creation.compose.modifier.RemoteModifier
import androidx.compose.remote.creation.compose.modifier.clickable
import androidx.compose.remote.creation.compose.modifier.fillMaxSize
import androidx.compose.remote.creation.compose.state.rs
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.RobolectricTestSuiteContent
import de.infix.testBalloon.integration.robolectric.robolectric
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import ee.schimke.composeai.rcwidget.creation.androidx.RcWidgetCaptureSize
import ee.schimke.composeai.rcwidget.creation.androidx.rcWidgetHostAction
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf

val RcWidgetSnapshotTest by testSuite {
  robolectricTestSuite<RcWidgetSnapshotTestContent>(
    "API 35",
    testConfig =
      TestConfig.robolectric {
        sdk = 35
        qualifiers = "mdpi"
      },
  )
}

internal class RcWidgetSnapshotTestContent :
  RobolectricTestSuiteContent({
    test("snapshot replaces regions and routes each tap on an older launcher") {
      fun snapshot(width: Int, labels: List<String>): android.widget.RemoteViews {
        val captured = runBlocking {
          captureLauncherWidget(context, RcWidgetCaptureSize(width, 100), widgetsProfile) {
            RemoteColumn(RemoteModifier.fillMaxSize()) {
              for (label in labels) {
                val action = rcWidgetHostAction("open", label)
                RemoteBox(RemoteModifier.clickable(action)) { RemoteText(label.rs) }
              }
            }
          }
        }
        val bound = mutableListOf<String>()
        val views =
          widgetSnapshot(context, captured.bytes, width, 100, "Schedule") { id, metadata ->
            val label = captured.actions.getValue(id)
            bound += label
            assertEquals(label, metadata)
            RcPlatformWidgets.actionBroadcast(context, object {}.javaClass, 42, id, label) to label
          }
        assertEquals(labels, bound, "Snapshot actions in layout order")
        return views
      }
      val views = snapshot(200, listOf("First", "Second"))
      val root = views.apply(context, FrameLayout(context)) as FrameLayout
      fun layout(width: Int) {
        root.measure(
          View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
          View.MeasureSpec.makeMeasureSpec(100, View.MeasureSpec.EXACTLY),
        )
        root.layout(0, 0, width, 100)
      }
      layout(200)
      assertNotNull((root.getChildAt(0) as ImageView).drawable)
      val regions = root.getChildAt(1) as FrameLayout
      assertEquals(2, regions.childCount)
      fun target(index: Int) = (regions.getChildAt(index) as FrameLayout).getChildAt(0)
      assertTrue(target(0).height > 0 && target(0).bottom <= target(1).top)
      for ((index, label) in listOf("First", "Second").withIndex()) {
        assertTrue(target(index).performClick())
        val broadcast = shadowOf(context).broadcastIntents.last()
        assertEquals(label, RcPlatformWidgets.tapOf(broadcast)?.staticPayload)
      }
      snapshot(160, listOf("Updated")).reapply(context, root)
      layout(160)
      assertEquals(1, regions.childCount)
      assertEquals("Updated", target(0).contentDescription)
    }

    test("snapshot checks the pixel budget before decoding") {
      assertFailsWith<IllegalArgumentException> {
        widgetSnapshot(context, byteArrayOf(), 4096, 4096, "Oversized") { _, _ ->
          error("unexpected tap")
        }
      }
    }
  })

private val context
  get() = RuntimeEnvironment.getApplication()
