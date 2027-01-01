@file:Suppress("RestrictedApi", "RestrictedApiAndroidX")

package ee.schimke.composeai.rcwidget.launcher

import android.app.Activity
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Rect
import android.os.Build
import android.os.Looper
import android.util.SizeF
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.RemoteViews
import android.widget.TextView
import androidx.compose.remote.creation.compose.capture.captureSingleRemoteDocument
import androidx.compose.remote.creation.compose.capture.toRemoteProfile
import androidx.compose.remote.creation.compose.capture.RemoteCreationDisplayInfo
import androidx.compose.remote.creation.compose.layout.RemoteAlignment
import androidx.compose.remote.creation.compose.layout.RemoteArrangement
import androidx.compose.remote.creation.compose.layout.RemoteBox
import androidx.compose.remote.creation.compose.layout.RemoteColumn
import androidx.compose.remote.creation.compose.layout.RemoteRow
import androidx.compose.remote.creation.compose.layout.RemoteText
import androidx.compose.remote.creation.compose.modifier.RemoteModifier
import androidx.compose.remote.creation.compose.modifier.background
import androidx.compose.remote.creation.compose.modifier.clickable
import androidx.compose.remote.creation.compose.modifier.fillMaxSize
import androidx.compose.remote.creation.compose.modifier.fillMaxWidth
import androidx.compose.remote.creation.compose.modifier.height
import androidx.compose.remote.creation.compose.modifier.padding
import androidx.compose.remote.creation.compose.state.RemoteColor
import androidx.compose.remote.creation.compose.state.rc
import androidx.compose.remote.creation.compose.state.rdp
import androidx.compose.remote.creation.compose.state.rf
import androidx.compose.remote.creation.compose.state.rs
import androidx.compose.remote.creation.compose.state.rsp
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.RobolectricTestSuiteContent
import de.infix.testBalloon.integration.robolectric.robolectric
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import ee.schimke.composeai.rcwidget.RcWidgetCaptureSize
import ee.schimke.composeai.rcwidget.creation.androidx.rcWidgetHostAction
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import org.robolectric.Robolectric
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf

/**
 * One document with named taps and themed colours, published by the same call on launchers that
 * can't play it (Android 11 and 15), one whose player lacks its themed colours (16) and one that
 * can (17).
 */
val RcCompatWidgetsTest by testSuite {
  for (api in listOf(30, 35, 36, 37)) robolectricTestSuite<RcCompatWidgetsTestContent>(
    "API $api",
    testConfig =
      TestConfig.robolectric {
        sdk = api
        qualifiers = "w400dp-h800dp-xhdpi"
      },
  )
}

internal class RcCompatWidgetsTestContent :
  RobolectricTestSuiteContent({
    test("every tap reaches the receiver with its name and text") {
      val widget = publish(listOf(WIDE))
      assertEquals(emptyList(), widget.problems)
      if (Build.VERSION.SDK_INT >= 37) {
        assertEquals(RcCompatWidgets.Rendering.Document, widget.rendering)
        // The player sends the text itself, so both rows share the one action.
        val taps = mutableListOf<RcCompatWidgets.Tap>()
        RcCompatWidgets.remoteViews(context, document(), listOf(WIDE)) {
          taps += it
          null
        }
        assertEquals(listOf<String?>("toggle"), taps.map { it.payload })
        return@test
      }
      assertEquals(RcCompatWidgets.Rendering.Picture, widget.rendering)
      val targets = targets(show(widget.views, WIDE))
      assertEquals(listOf("Kitchen, On", "Garage, Closed"), targets.map { it.contentDescription })
      val taps = targets.map {
        assertTrue(it.performClick())
        checkNotNull(RcPlatformWidgets.tapOf(shadowOf(context).broadcastIntents.last()))
      }
      assertEquals(listOf(7, 7), taps.map { it.widgetId })
      assertEquals(listOf<String?>("toggle", "toggle"), taps.map { it.staticPayload })
      assertEquals(listOf<String?>("kitchen", "garage"), taps.map { it.metadata?.actionPayload })
    }

    test("the launcher's own theme picks the picture") {
      val views = publish(listOf(WIDE)).views
      for ((name, background, text) in listOf(Look("day", DAY, 0xFF1D1B20), Look("night", NIGHT, 0xFFE6E0E9))) {
        val image = pixels(show(views, WIDE, night = name == "night"))
        save(image, name)
        assertTrue(image.count(background) > image.width * 24, "the $name background")
        assertTrue(image.count(text) > 500, "the $name text")
      }
    }

    test("a light and dark pair of colours follows the theme in a picture") {
      val widget = publish(listOf(WIDE), document(::colorPair))
      if (widget.rendering == RcCompatWidgets.Rendering.Document) return@test
      val system = publish(listOf(WIDE))
      for (night in listOf(false, true)) {
        val image = pixels(show(widget.views, WIDE, night))
        save(image, if (night) "pair-night" else "pair-day")
        assertTrue(image.sameAs(pixels(show(system.views, WIDE, night))), "night = $night")
      }
    }

    test("each size has its own layout and tap areas") {
      val widget = publish(listOf(TALL, WIDE))
      if (widget.rendering == RcCompatWidgets.Rendering.Document) return@test
      for (size in listOf(TALL, WIDE)) {
        val root = show(widget.views, size)
        val image = pixels(root)
        save(image, "size-${size.widthDp}x${size.heightDp}")
        for (target in targets(root)) {
          assertEquals((size.widthDp - 2 * PADDING) * 2, target.width, "a row fills $size")
          // The area is the row that was drawn: its colour inside each corner, not outside.
          val at = Rect(0, 0, target.width, target.height)
          (root as ViewGroup).offsetDescendantRectToMyCoords(target, at)
          fun row(x: Int, y: Int) = image.getPixel(x, y) == ROW.toInt()
          assertTrue(row(at.left, at.top) && row(at.right - 1, at.bottom - 1), "$at of $size")
          assertFalse(row(at.left, at.top - 1) || row(at.right, at.bottom), "$at of $size")
        }
      }
    }

    test("a tap the app has no intent for is left out") {
      val widget = RcCompatWidgets.remoteViews(context, document(), listOf(WIDE)) { null }
      if (widget.rendering == RcCompatWidgets.Rendering.Document) return@test
      assertEquals(emptyList(), targets(show(widget.views, WIDE)))
    }

    test("bytes that are no document throw") {
      assertFailsWith<Exception> {
        RcCompatWidgets.remoteViews(context, byteArrayOf(1, 2, 3), listOf(WIDE)) { null }
      }
    }

    test("intents differ by what they carry") {
      val bind = RcCompatWidgets.tapBroadcast(context, Activity::class.java, 7)
      fun tap(metadata: String) =
        bind(RcCompatWidgets.Tap(3, "toggle", metadata, RcCompatWidgets.Rendering.Picture))
      assertEquals(tap("kitchen"), tap("kitchen"))
      assertNotEquals(tap("kitchen"), tap("garage"))
    }
  })

private data class Look(val name: String, val background: Long, val text: Long)

private fun Bitmap.count(color: Long): Int {
  val pixels = IntArray(width * height).also { getPixels(it, 0, width, 0, 0, width, height) }
  return pixels.count { it == color.toInt() }
}

private val WIDE = RcWidgetCaptureSize(300, 140)
private val TALL = RcWidgetCaptureSize(180, 260)
private const val PADDING = 12
private const val DAY = 0xFFF3EDF7
private const val ROW = 0xFFD0BCFF
private const val NIGHT = 0xFF2B2930

private val context
  get() = RuntimeEnvironment.getApplication()

/** As a system colour with fallbacks, which follows the theme on Android 17's player too. */
private fun systemColor(light: Color, dark: Color): RemoteColor =
  RemoteColor.createThemedRemoteColor("app", 0, 0, light.toArgb(), dark.toArgb())

/** As the two colours, which no player switches inside a layout. */
private fun colorPair(light: Color, dark: Color): RemoteColor =
  RemoteColor.createThemedRemoteColor(light.rc, dark.rc)

@Composable
private fun Rooms(themed: (Color, Color) -> RemoteColor) {
  val surface = themed(Color(DAY), Color(NIGHT))
  val content = themed(Color(0xFF1D1B20), Color(0xFFE6E0E9))
  val row = themed(Color(ROW), Color(0xFF4F378B))
  RemoteColumn(
    RemoteModifier.fillMaxSize().background(surface).padding(PADDING.rdp),
    verticalArrangement = RemoteArrangement.spacedBy(8.rdp),
  ) {
    RemoteText("Home".rs, color = content, fontSize = 18.rsp)
    for ((name, state) in listOf("Kitchen" to "On", "Garage" to "Closed")) {
      // Outside a launcher capture this is a named action with a text value, as in an app's card.
      val toggle = rcWidgetHostAction("toggle", name.lowercase())
      RemoteRow(
        RemoteModifier.fillMaxWidth()
          .height(36.rdp)
          .background(row)
          .clickable(toggle)
          .padding(horizontal = 12.rdp),
        verticalAlignment = RemoteAlignment.CenterVertically,
      ) {
        RemoteText(name.rs, color = content, fontSize = 16.rsp)
        RemoteBox(RemoteModifier.weight(1f.rf)) {}
        RemoteText(state.rs, color = content, fontSize = 16.rsp)
      }
    }
  }
}

private fun document(
  themed: (Color, Color) -> RemoteColor = ::systemColor
): ByteArray = runBlocking {
  captureSingleRemoteDocument(
      context = context,
      creationDisplayInfo = RemoteCreationDisplayInfo(600, 280, 320),
      profile = systemThemedWidgetsProfile.toRemoteProfile(),
    ) {
      Rooms(themed)
    }
    .bytes
}

private fun publish(
  sizes: List<RcWidgetCaptureSize>,
  document: ByteArray = document(),
): RcCompatWidgets.Widget =
  RcCompatWidgets.remoteViews(
    context,
    document,
    sizes,
    onTap = RcCompatWidgets.tapBroadcast(context, Activity::class.java, 7),
  )

/** [views] as a launcher in its theme and orientation inflates them, laid out at [size]. */
private fun show(views: RemoteViews, size: RcWidgetCaptureSize, night: Boolean = false): View {
  val orientation = if (size.widthDp > size.heightDp) "land" else "port"
  RuntimeEnvironment.setQualifiers("+$orientation-${if (night) "night" else "notnight"}")
  val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
  val frame = FrameLayout(activity)
  val root =
    if (Build.VERSION.SDK_INT >= 31) {
      // What AppWidgetHostView calls with the size it was given.
      RemoteViews::class
        .java
        .getMethod("apply", Context::class.java, ViewGroup::class.java, interactionHandler, SizeF::class.java)
        .invoke(
          views,
          activity,
          frame,
          null,
          SizeF(size.widthDp.toFloat(), size.heightDp.toFloat()),
        ) as View
    } else {
      views.apply(activity, frame)
    }
  frame.addView(root)
  activity.setContentView(frame, FrameLayout.LayoutParams(size.widthDp * 2, size.heightDp * 2))
  val looper = shadowOf(Looper.getMainLooper())
  repeat(50) { looper.runOneTask() }
  fun exactly(px: Int) = View.MeasureSpec.makeMeasureSpec(px, View.MeasureSpec.EXACTLY)
  frame.measure(exactly(size.widthDp * 2), exactly(size.heightDp * 2))
  frame.layout(0, 0, size.widthDp * 2, size.heightDp * 2)
  return frame
}

private val interactionHandler: Class<*>
  get() = Class.forName("android.widget.RemoteViews\$InteractionHandler")

private fun targets(view: View): List<TextView> =
  when (view) {
    is TextView -> listOf(view)
    is ViewGroup -> (0 until view.childCount).flatMap { targets(view.getChildAt(it)) }
    else -> emptyList()
  }

private fun pixels(view: View): Bitmap =
  Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888).also { image ->
    repeat(2) { view.draw(Canvas(image)) }
  }

private fun save(image: Bitmap, name: String) {
  System.getProperty("rc.render.out")?.let { directory ->
    val file = File(directory, "compat-$name-sdk${Build.VERSION.SDK_INT}.png")
    file.parentFile?.mkdirs()
    file.outputStream().use { image.compress(Bitmap.CompressFormat.PNG, 100, it) }
  }
}
