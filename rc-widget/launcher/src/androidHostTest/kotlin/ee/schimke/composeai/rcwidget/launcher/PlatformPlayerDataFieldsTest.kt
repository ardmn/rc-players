@file:Suppress("RestrictedApi", "RestrictedApiAndroidX")

package ee.schimke.composeai.rcwidget.launcher

import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.RobolectricTestSuiteContent
import de.infix.testBalloon.integration.robolectric.robolectric
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import android.app.Activity
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.os.Build
import android.os.Looper
import android.view.View
import android.widget.FrameLayout
import androidx.compose.runtime.Composable
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxHeight
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxWidth
import ee.schimke.composeai.rccreation.compose.modifier.height
import ee.schimke.composeai.rccreation.compose.modifier.width
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rccreation.compose.state.rsp
import ee.schimke.composeai.rcplayer.edit.RcHardcodedValue
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import ee.schimke.composeai.rcwidget.RcWidgetDocuments
import ee.schimke.composeai.rcwidget.creation.RcCaptureProfiles
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import org.robolectric.Robolectric
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/**
 * Fields a widget takes from its data that the platform's player reads only as literals: a
 * `fillMaxWidth` fraction (API 37) and a text colour (API 36). [RcLauncherWidgets.remoteViews]
 * writes each as its value, bound by the host or left at its default. API 36 has no fraction: its
 * player fills the whole parent even for a literal one, which `adaptTo` reports as a notice.
 */
val PlatformPlayerDataFieldsTest by testSuite {
robolectricTestSuite<PlatformPlayerDataFieldsTestContent>("API 37", testConfig = TestConfig.robolectric { sdk = 37; qualifiers = "mdpi" })
robolectricTestSuite<PlatformPlayerDataFieldsTestContent2>("API 36 (2)", testConfig = TestConfig.robolectric { sdk = 36; qualifiers = "mdpi" })
robolectricTestSuite<PlatformPlayerDataFieldsTestContent3>("API 36 (3)", testConfig = TestConfig.robolectric { sdk = 36; qualifiers = "mdpi" })
robolectricTestSuite<PlatformPlayerDataFieldsTestContent3>("API 37 (3)", testConfig = TestConfig.robolectric { sdk = 37; qualifiers = "mdpi" })
}

internal class PlatformPlayerDataFieldsTestContent : RobolectricTestSuiteContent({

test("a bar is as wide as its data") {
    val content: @Composable () -> Unit = {
      val share = RemoteFloat.createNamedRemoteFloat("share", 0.25f)
      RemoteColumn(RemoteModifier.fillMaxSize()) {
        RemoteBox(RemoteModifier.fillMaxWidth(share).height(10.rdp).background(redPaint))
      }
    }
    fun bar(share: Float?) =
      play(content, share?.let { mapOf("share" to RcHardcodedValue.FloatValue(it)) }, "bar-$share")
        .count { it == red }
    assertEquals(WIDTH / 4 * 10, bar(null), "the default")
    assertEquals(WIDTH / 2 * 10, bar(0.5f))
    assertEquals(WIDTH * 10, bar(1f))
    assertEquals(0, bar(0f))
  }

test("a column is as tall as its data") {
    val pixels =
      play(
        {
          val share = RemoteFloat.createNamedRemoteFloat("share", 1f)
          RemoteBox(RemoteModifier.fillMaxSize()) {
            RemoteBox(RemoteModifier.width(10.rdp).fillMaxHeight(share).background(redPaint))
          }
        },
        mapOf("share" to RcHardcodedValue.FloatValue(0.5f)),
        "column",
      )
    assertEquals(HEIGHT / 2 * 10, pixels.count { it == red })
  }
})

internal class PlatformPlayerDataFieldsTestContent2 : RobolectricTestSuiteContent({

test("android sixteen fills the parent whatever the fraction") {
    val pixels =
      play(
        {
          RemoteColumn(RemoteModifier.fillMaxSize()) {
            RemoteBox(RemoteModifier.fillMaxWidth(0.5f).height(10.rdp).background(redPaint))
          }
        },
        null,
        "bar-literal",
      )
    assertEquals(WIDTH * 10, pixels.count { it == red })
  }
})

internal class PlatformPlayerDataFieldsTestContent3 : RobolectricTestSuiteContent({

test("text is drawn in its named colour") {
    val content: @Composable () -> Unit = {
      val accent = RemoteColor.createNamedRemoteColor("accent", red)
      RemoteColumn(RemoteModifier.fillMaxSize()) {
        RemoteText("Hello".rs, color = accent, fontSize = 30.rsp)
      }
    }
    val unbound = play(content, null, "text-default")
    val bound = play(content, mapOf("accent" to RcHardcodedValue.Color(blue)), "text-bound")
    assertTrue(unbound.count { it == red } > 100, "the default: ${unbound.count { it == red }}")
    assertEquals(unbound.count { it == red }, bound.count { it == blue })
  }
})

    private const val WIDTH = 200


    private const val HEIGHT = 60


    private const val MAIN_THREAD_TASKS = 50
  

  private val red by lazy { Color.rgb(0xE5, 0x39, 0x35) }


  private val blue by lazy { Color.rgb(0x1E, 0x58, 0xD8) }


  private val redPaint by lazy { RemoteColor(androidx.compose.ui.graphics.Color(red)) }


  private fun play(
    content: @Composable () -> Unit,
    values: Map<String, RcHardcodedValue>?,
    name: String,
  ): IntArray {
    val template = runBlocking {
      captureCommonRemoteDocument(
        creationDisplayInfo = RemoteCreationDisplayInfo(WIDTH, HEIGHT, 160),
        profile = RcCaptureProfiles.launcherWidgets,
      ) {
        content()
      }
    }
    val document =
      if (values == null) template
      else
        RcDocumentCodec.encode(
          RcWidgetDocuments.bake(RcDocumentCodec.decode(template, RcWireLimits()), values)
        )
    val controller = Robolectric.buildActivity(Activity::class.java).setup()
    val activity = controller.get()
    val frame = FrameLayout(activity)
    frame.setBackgroundColor(Color.WHITE)
    frame.addView(RcLauncherWidgets.remoteViews(document).apply(activity, frame))
    activity.setContentView(frame, FrameLayout.LayoutParams(WIDTH, HEIGHT))
    val looper = shadowOf(Looper.getMainLooper())
    repeat(MAIN_THREAD_TASKS) { looper.runOneTask() }
    fun exactly(px: Int) = View.MeasureSpec.makeMeasureSpec(px, View.MeasureSpec.EXACTLY)
    frame.measure(exactly(WIDTH), exactly(HEIGHT))
    frame.layout(0, 0, WIDTH, HEIGHT)
    repeat(MAIN_THREAD_TASKS) { looper.runOneTask() }
    val image = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
    repeat(2) { frame.draw(Canvas(image)) }
    frame.removeAllViews()
    controller.pause().stop().destroy()
    System.getProperty("rc.render.out")?.let { directory ->
      val file = File(directory, "data-$name-sdk${Build.VERSION.SDK_INT}.png")
      file.parentFile?.mkdirs()
      file.outputStream().use { image.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }
    return IntArray(WIDTH * HEIGHT).also { image.getPixels(it, 0, WIDTH, 0, 0, WIDTH, HEIGHT) }
  }



