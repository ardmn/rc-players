package ee.schimke.composeai.rcplayer.compose

import android.app.Activity
import android.app.Application
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Looper
import android.view.ViewGroup.LayoutParams
import android.widget.FrameLayout
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.RobolectricTestSuiteContent
import de.infix.testBalloon.integration.robolectric.robolectric
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import java.time.Duration
import kotlin.test.assertEquals
import kotlin.test.assertFails
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import org.robolectric.Robolectric
import org.robolectric.Shadows.shadowOf

/** The player as a view of an activity that has none of Compose's owners, as Flutter's is. */
val RcAndroidPlayerViewTest by testSuite {
  robolectricTestSuite<RcAndroidPlayerViewTestContent>(
    "API 35",
    testConfig =
      TestConfig.robolectric {
        sdk = 35
        application = Application::class
      },
  )
}

// One test: Compose keeps the first Choreographer it sees, and Robolectric gives each test another.
internal class RcAndroidPlayerViewTestContent :
  RobolectricTestSuiteContent({
    test("a document plays, takes values, and plays again when its view is put back") {
      val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
      val root = FrameLayout(activity)
      activity.setContentView(root)
      val view = RcComposePlayerView(activity)
      root.addView(view, LayoutParams(SIZE, SIZE))

      view.play(document())
      assertEquals(listOf("USER:fill"), view.names)
      root.untilDrawn(RED)

      assertTrue(view.set("USER:fill", RcNamedValue.Color(GREEN)))
      root.untilDrawn(GREEN)
      assertFalse(view.set("USER:other", RcNamedValue.Color(RED)), "a name it doesn't declare")
      assertFalse(view.set("USER:fill", RcNamedValue.Text("red")), "a value of another type")

      root.removeView(view)
      root.addView(view, LayoutParams(SIZE, SIZE))
      root.untilDrawn(GREEN)

      // Another document takes the values it has names for, and may name an image to fetch.
      view.play(document(RcBitmapData(9, 1, 1, RcBitmapData.TYPE_PNG, RcBitmapData.ENCODING_URL, ByteArray(0))))
      root.untilDrawn(GREEN)
      assertTrue(view.clear("USER:fill"))
      root.untilDrawn(RED)

      assertFails { view.play(byteArrayOf(1, 2, 3)) }
      root.untilDrawn(0)
    }
  })

private const val SIZE = 16
private const val RED = 0xffff0000.toInt()
private const val GREEN = 0xff00ff00.toInt()

/** Runs the main thread, drawing each frame, until the middle of the view is [argb]. */
private fun FrameLayout.untilDrawn(argb: Int) {
  val end = System.nanoTime() + 20_000_000_000
  while (true) {
    shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(16))
    val bitmap = Bitmap.createBitmap(SIZE, SIZE, Bitmap.Config.ARGB_8888)
    draw(Canvas(bitmap))
    val drawn = bitmap.getPixel(SIZE / 2, SIZE / 2)
    if (drawn == argb) return
    check(System.nanoTime() < end) {
      "drew ${drawn.toUInt().toString(16)}, not ${argb.toUInt().toString(16)}"
    }
    Thread.sleep(5)
  }
}

private fun document(vararg more: RcOperation): ByteArray =
  RcDocumentCodec.encode(
    RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = SIZE, legacyHeight = SIZE, modern = false),
      listOf(
        *more,
        RcRootLayout(1),
        RcColorConstant(42, RED),
        RcNamedVariable(42, RcNamedVariable.COLOR_TYPE, "USER:fill"),
        RcBoxLayout(3, 30, 1, 4),
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(SIZE.toFloat())),
        RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(SIZE.toFloat())),
        RcBackgroundModifier(
          flags = RcBackgroundModifier.COLOR_REFERENCE_FLAG,
          colorId = 42,
          reserved1 = 0,
          reserved2 = 0,
          red = RcFloatWord.literal(0f),
          green = RcFloatWord.literal(0f),
          blue = RcFloatWord.literal(0f),
          alpha = RcFloatWord.literal(0f),
          shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
        ),
        RcLayoutContent(4),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
      ),
    )
  )
