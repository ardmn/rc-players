@file:Suppress("RestrictedApi", "RestrictedApiAndroidX")

package ee.schimke.composeai.rcwidget.launcher

import android.app.Activity
import android.app.PendingIntent
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.os.Looper
import android.os.SystemClock
import android.view.MotionEvent
import android.view.View
import android.widget.FrameLayout
import androidx.compose.runtime.Composable
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.RobolectricTestSuiteContent
import de.infix.testBalloon.integration.robolectric.robolectric
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteRow
import ee.schimke.composeai.rccreation.compose.action.hostAction
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.clip
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxWidth
import ee.schimke.composeai.rccreation.compose.modifier.height
import ee.schimke.composeai.rccreation.compose.modifier.offset
import ee.schimke.composeai.rccreation.compose.modifier.size
import ee.schimke.composeai.rccreation.compose.shapes.RemoteCircleShape
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.edit.RcApproximation
import ee.schimke.composeai.rcplayer.edit.RcDisplay
import ee.schimke.composeai.rcplayer.edit.adaptTo
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import ee.schimke.composeai.rcwidget.creation.RcCaptureProfiles
import kotlin.test.assertEquals
import kotlinx.coroutines.runBlocking
import org.robolectric.Robolectric
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf

/**
 * What Android 16's widget player reads another way than its successors, played after `adaptTo` in
 * the platform's own player: a circle's clip, an offset, content taller than its widget, and a tap
 * on a control inside a clickable card. API 37 is the reference, which needs none of the rewrites.
 */
val PlatformPlayerAndroid16FormsTest by testSuite {
  for (api in 36..37) {
    robolectricTestSuite<PlatformPlayerAndroid16FormsTestContent>(
      "API $api",
      testConfig =
        TestConfig.robolectric {
          sdk = api
          qualifiers = "mdpi"
        },
    )
  }
}

internal class PlatformPlayerAndroid16FormsTestContent :
  RobolectricTestSuiteContent({
    test("a circle clips its background to a circle") {
      val image =
        draw(launch(adapted { Block(red, RemoteModifier.size(40.rdp).clip(RemoteCircleShape)) }))
      assertEquals(red, image.getPixel(20, 20), "the centre")
      assertEquals(Color.WHITE, image.getPixel(2, 2), "the corner")
    }

    test("an offset moves its component by its own amount") {
      val image =
        draw(
          launch(
            adapted {
              // Android 17's view is as large as the root, and draws nothing outside it.
              RemoteBox(RemoteModifier.fillMaxSize()) {
                Block(red, RemoteModifier.offset(30.rdp, 10.rdp).size(20.rdp))
              }
            },
          ),
        )
      assertEquals(Color.WHITE, image.getPixel(29, 15), "left of it")
      assertEquals(red, image.getPixel(31, 11), "its top left")
      assertEquals(red, image.getPixel(49, 29), "its bottom right")
      assertEquals(Color.WHITE, image.getPixel(51, 15), "right of it")
    }

    test("content taller than the widget starts at its top") {
      val content = adapted {
        RemoteColumn(RemoteModifier.fillMaxSize()) {
          RemoteBox(RemoteModifier.fillMaxWidth().weight(1f.rf))
          RemoteColumn(RemoteModifier.fillMaxWidth()) {
            Block(red, RemoteModifier.fillMaxWidth().height(10.rdp))
            Block(blue, RemoteModifier.fillMaxWidth().height(90.rdp))
          }
          RemoteBox(RemoteModifier.fillMaxWidth().weight(1f.rf))
        }
      }
      val image = draw(launch(content))
      assertEquals(red, image.getPixel(50, 5), "the title")
      assertEquals(blue, image.getPixel(50, HEIGHT - 5), "what follows it")
    }

    test("a tap runs one action") {
      val document = adapted {
        RemoteRow(RemoteModifier.fillMaxSize().clickable(hostAction(CARD, "card".rs))) {
          Block(red, RemoteModifier.size(40.rdp))
          Block(
            blue,
            RemoteModifier.size(40.rdp).clickable(hostAction(BUTTON, "button".rs)),
          )
        }
      }
      val view = launch(document, listOf(CARD, BUTTON))
      draw(view)
      // The first tap after the view is made reads as the second of a double tap.
      SystemClock.sleep(1000)
      assertEquals(listOf(CARD), view.tap(20f, 20f), "a tap on the card")
      SystemClock.sleep(1000)
      assertEquals(listOf(BUTTON), view.tap(60f, 20f), "a tap on the button")
    }
  })

private const val CARD = 1

private const val BUTTON = 2

private const val WIDTH = 100

private const val HEIGHT = 60

private const val MAIN_THREAD_TASKS = 50

private val red by lazy { Color.rgb(0xE5, 0x39, 0x35) }

private val blue by lazy { Color.rgb(0x1E, 0x58, 0xD8) }

@Composable
private fun Block(color: Int, modifier: RemoteModifier) {
  RemoteBox(modifier.background(RemoteColor(androidx.compose.ui.graphics.Color(color))))
}

/** [content] written for AndroidX's player and rewritten for this API level's launcher. */
private fun adapted(content: @Composable () -> Unit): RcDocument {
  val bytes = runBlocking {
    captureCommonRemoteDocument(
      creationDisplayInfo = RemoteCreationDisplayInfo(WIDTH, HEIGHT, 160),
      profile = RcCaptureProfiles.androidXExperimental,
    ) {
      content()
    }
  }
  val target = RcLauncherWidgets.widgetTargetFor()
  val adaptation =
    RcDocumentCodec.decode(bytes, RcWireLimits())
      .adaptTo(
        target.profile,
        target.approximations + RcApproximation.INNERMOST_CLICK,
        RcDisplay(1f),
      )
  assertEquals(emptyList(), adaptation.violations)
  return adaptation.document
}

/** [document] in a window, as a launcher shows it: each of [actions] a broadcast that names it. */
private fun launch(document: RcDocument, actions: List<Int> = emptyList()): View {
  val context = RuntimeEnvironment.getApplication()
  val taps = actions.associateWith { id ->
    val intent = Intent("tap.$id").setPackage(context.packageName).putExtra("id", id)
    PendingIntent.getBroadcast(context, id, intent, PendingIntent.FLAG_MUTABLE)
  }
  val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
  val frame = FrameLayout(activity)
  frame.setBackgroundColor(Color.WHITE)
  val views = RcLauncherWidgets.remoteViews(RcDocumentCodec.encode(document), taps)
  frame.addView(views.apply(activity, frame))
  activity.setContentView(frame, FrameLayout.LayoutParams(WIDTH, HEIGHT))
  runMainThread()
  return frame
}

/** A few of the main thread's tasks: a player that animates always has another. */
private fun runMainThread() {
  val looper = shadowOf(Looper.getMainLooper())
  repeat(MAIN_THREAD_TASKS) { looper.runOneTask() }
}

private fun exactly(px: Int) = View.MeasureSpec.makeMeasureSpec(px, View.MeasureSpec.EXACTLY)

private fun draw(view: View): Bitmap {
  view.measure(exactly(WIDTH), exactly(HEIGHT))
  view.layout(0, 0, WIDTH, HEIGHT)
  val image = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
  repeat(2) { view.draw(Canvas(image)) }
  return image
}

/** The actions a tap at [x], [y] runs. */
private fun View.tap(x: Float, y: Float): List<Int> {
  val application = shadowOf(RuntimeEnvironment.getApplication())
  application.clearBroadcastIntents()
  val at = SystemClock.uptimeMillis()
  for ((action, time) in listOf(MotionEvent.ACTION_DOWN to at, MotionEvent.ACTION_UP to at + 50)) {
    val event = MotionEvent.obtain(at, time, action, x, y, 0)
    dispatchTouchEvent(event)
    event.recycle()
  }
  runMainThread()
  return application.broadcastIntents.map { it.getIntExtra("id", -1) }
}
