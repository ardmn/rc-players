@file:Suppress("RestrictedApi")

package ee.schimke.composeai.rccreation.coexistence

import android.graphics.Bitmap
import android.os.SystemClock
import androidx.compose.remote.creation.profile.RcPlatformProfiles
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.asImageBitmap
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.RobolectricTestSuiteContent
import de.infix.testBalloon.integration.robolectric.robolectric
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles as RcRcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteContentScale
import ee.schimke.composeai.rccreation.compose.layout.RemoteImage
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcCanvasContent
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcStateLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTouchExpression
import java.io.ByteArrayOutputStream
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/**
 * One content, written by rc-players' creation library and by AndroidX's, compared operation for
 * operation and played by AndroidX's View player (`RemoteComposePlayer`, the player a launcher
 * widget and a notification run as the platform's copy).
 *
 * Where an operation is written is part of what it means to that player: a touch expression moves
 * only for touches on the component it is written in, text made from its value follows it only when
 * written after it there, a measured size belongs to the component its `ComponentValue` is written
 * in, and an expression of that size is evaluated with the canvas that holds it. The creation
 * library used to write every declaration ahead of the layout; these fail there.
 */
val AndroidxPlayerParityTest by testSuite {
  robolectricTestSuite<AndroidxPlayerParityTestContent>(
    "API 35",
    testConfig =
      TestConfig.robolectric {
        sdk = 35
        qualifiers = "w600dp-h800dp-mdpi"
      },
  )
}

internal class AndroidxPlayerParityTestContent :
  RobolectricTestSuiteContent({
    val writers = listOf("AndroidX", "rc-players")

    test("a slider is written as androidx writes it") {
      val ours = rcDocument { RcContent.Slider() }
      assertEquals(
        wireText(androidx { AndroidxContent.Slider() }),
        wireText(ours),
      )
      // The text made from the value where the touch-up first reads it, then the canvas with the
      // touch expression that sets the value.
      val operations = wireOperations(ours)
      val text = operations.indexOfFirst { it is RcTextFromFloat }
      val canvas = operations.indexOfFirst { it is RcCanvasLayout }
      val touch = operations.indexOfFirst { it is RcTouchExpression }
      assertTrue(text in 0 until canvas && canvas < touch, "$text $canvas $touch")
    }

    for (writer in writers) test(
      "a slider $writer wrote sends where it was dragged to",
    ) {
      val bytes =
        if (writer == "AndroidX") androidx { AndroidxContent.Slider() }
        else rcDocument { RcContent.Slider() }
      val played = Played(context, bytes)
      assertEquals(60, played.bar(), "the bar at rest")
      // 60 px at half a unit a pixel: 30 to 60.
      played.drag(100f, 160f, 20f)
      assertEquals("set= 60", played.sent.last(), "sent ${played.sent}")
    }

    test("an expression of a canvas size is in its canvas") {
      val ours = rcDocument { RcContent.MeasuredCanvas() }
      assertEquals(wireText(androidx { AndroidxContent.MeasuredCanvas() }), wireText(ours))
      val operations = wireOperations(ours)
      val canvas = operations.indexOfFirst { it is RcCanvasLayout }
      assertTrue(operations.indexOfFirst { it is RcComponentValue } > canvas)
      assertTrue(operations.indexOfFirst { it is RcFloatExpression } > canvas)

      val played = Played(context, ours)
      played.settle()
      assertEquals(Width / 2, played.bar())
    }

    /**
     * Up to API level 7, the documents of Android's platform players, a canvas's drawing is in a
     * `CanvasContent`, and the `ComponentValue` of the canvas's size names it, as AndroidX's writer
     * writes it. Android 16's platform player draws a canvas as nothing when it names the canvas
     * instead (`:rc-widget-launcher`'s `PlatformPlayerComponentValueTest`).
     */
    for (writer in writers) test(
      "a canvas size in a level7 document $writer wrote names the canvas content",
    ) {
      val bytes =
        if (writer == "AndroidX")
          androidxDocument(context, RcPlatformProfiles.WIDGETS_V7) {
            AndroidxContent.MeasuredCanvas()
          }
        else rcDocument(RcRcPlatformProfiles.WIDGETS_V7) { RcContent.MeasuredCanvas() }
      val operations = wireOperations(bytes)
      val canvas = operations.indexOfFirst { it is RcCanvasLayout }
      val content = operations.drop(canvas).filterIsInstance<RcCanvasContent>().first()
      val values = operations.drop(canvas).filterIsInstance<RcComponentValue>()
      assertTrue(values.isNotEmpty())
      assertEquals(setOf(content.componentId), values.map { it.componentId }.toSet())
      val played = Played(context, bytes)
      played.settle()
      assertEquals(Width / 2, played.bar())
    }

    test("an animated float of a measured size in a state layout branch is in its branch") {
      val ours = rcDocument { RcContent.MeasuredInStateLayout() }
      val theirs = androidx { AndroidxContent.MeasuredInStateLayout() }
      // All but the named index, which this library writes ahead of the root; see the next test.
      assertEquals(
        wireText(theirs, without = setOf("RcNamedVariable", "RcIntegerConstant")),
        wireText(ours, without = setOf("RcNamedVariable", "RcIntegerConstant")),
      )
      val operations = wireOperations(ours)
      val state = operations.indexOfFirst { it is RcStateLayout }
      val animated = operations.filterIsInstance<RcFloatExpression>().single()
      assertTrue(animated.animation != null)
      assertTrue(operations.indexOf(animated) > state)
      assertTrue(operations.indexOfFirst { it is RcComponentValue } > state)
    }

    for (writer in writers) test(
      "an animated float of a measured size $writer wrote in a state layout branch is drawn",
    ) {
      val bytes =
        if (writer == "AndroidX") androidx { AndroidxContent.MeasuredInStateLayout() }
        else rcDocument { RcContent.MeasuredInStateLayout() }
      val played = Played(context, bytes)
      played.settle()
      assertEquals(Width / 4, played.bar())
    }

    /**
     * The click and its action's name, inside the click modifier. Both write an
     * `AccessibilitySemantics` only for a `role` (AndroidX 1.0.0-alpha23 followed every click with
     * one that said nothing).
     */
    test("a clickable is written as androidx writes it") {
      val theirs = androidx { AndroidxContent.Clickable() }
      val ours = rcDocument { RcContent.Clickable() }
      assertEquals(wireText(theirs), wireText(ours))
      val click = wireOperations(ours).indexOfFirst { it is RcClickModifier }
      assertEquals("tap", (wireOperations(ours)[click + 1] as RcTextData).text)
    }

    /**
     * A named value two canvases read is one variable, and both bars follow it when the host sets
     * it. AndroidX 1.0.0-alpha24 forgot what a canvas declared when the canvas ended and declared
     * it again in the second, two variables of one name, so a host that set the name reached only
     * one bar; 1.0.0-alpha25 writes one again. This library declares it ahead of the root.
     */
    test("a named value read by two canvases is one variable") {
      val theirs = androidx { AndroidxContent.NamedInTwoCanvases() }
      val ours = rcDocument { RcContent.NamedInTwoCanvases() }
      assertEquals(1, wireOperations(theirs).count { it is RcNamedVariable }, "AndroidX")
      val operations = wireOperations(ours)
      assertEquals(1, operations.count { it is RcNamedVariable })
      assertTrue(
        operations.indexOfFirst { it is RcNamedVariable } <
          operations.indexOfFirst { it is RcRootLayout },
      )
    }

    for (writer in writers) test(
      "both canvases follow the named value $writer wrote when the host sets it",
    ) {
      val bytes =
        if (writer == "AndroidX") androidx { AndroidxContent.NamedInTwoCanvases() }
        else rcDocument { RcContent.NamedInTwoCanvases() }
      val played = Played(context, bytes)
      fun bars(): List<Int> {
        val image = played.frame()
        return listOf(10, 30).map { y -> (0 until Width).count { image.getPixel(it, y) != 0 } }
      }
      assertEquals(listOf(20, 30), bars())
      played.player.setUserLocalFloat("level", 40f)
      repeat(3) { played.frame() }
      assertEquals(listOf(80, 120), bars(), "after the host set the value")
    }

    /**
     * A bitmap carried inline is `TYPE_PNG_8888`, as AndroidX's writer stores an encoded image, and
     * AndroidX's player draws it. (This library wrote `TYPE_PNG`, the type of a URL's or a file's
     * image, which AndroidX's decoder refuses inline.)
     */
    test("an inline bitmap draws in androidxs player") {
      val colour = android.graphics.Color.rgb(183, 28, 28)
      val image =
        Bitmap.createBitmap(8, 8, Bitmap.Config.ARGB_8888)
          .apply { eraseColor(colour) }
          .asImageBitmap()
      val bytes = runBlocking {
        captureCommonRemoteDocument(
          RemoteCreationDisplayInfo(Width, Height, 160),
          encodePng = { bitmap ->
            ByteArrayOutputStream()
              .also { bitmap.asAndroidBitmap().compress(Bitmap.CompressFormat.PNG, 100, it) }
              .toByteArray()
          },
        ) {
          RemoteImage(
            remember { ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap(image) },
            contentDescription = null,
            modifier = RemoteModifier.fillMaxSize(),
            contentScale = RemoteContentScale.FillBounds,
          )
        }
      }
      val data = wireOperations(bytes).filterIsInstance<RcBitmapData>().single()
      assertEquals(RcBitmapData.TYPE_PNG_8888, data.type)
      assertEquals(colour, Played(context, bytes).frame().getPixel(Width / 2, Height / 2))
    }

    /**
     * A named state first read in a layout is one the host can set. AndroidX's player keeps only
     * text, bitmaps and `ComponentData` operations of what a layout component's content holds
     * (`LayoutComponent.inflate`), and a `NamedVariable` is none of them: where AndroidX's writer
     * writes it, in the box that holds the state layout, the player drops it and the name is
     * unknown. This library writes it ahead of the root.
     */
    test("a named state first read in a layout can be set by the host") {
      val ours = rcDocument { RcContent.MeasuredInStateLayout() }
      val operations = wireOperations(ours)
      assertTrue(
        operations.indexOfFirst { it is RcNamedVariable } <
          operations.indexOfFirst { it is RcRootLayout },
      )
      val played = Played(context, ours)
      played.settle()
      assertEquals(Width / 4, played.bar())
      played.player.setUserLocalInt("mode", 1)
      repeat(3) { played.frame() }
      assertEquals(0, played.bar(), "the other branch draws no bar")

      // AndroidX's own document: the name is not found, and the branch does not change. If this
      // starts to fail, AndroidX keeps the declaration and `RemoteDocumentWriter.inLayoutContent`
      // has no more reason to move it.
      val theirs = Played(context, androidx { AndroidxContent.MeasuredInStateLayout() })
      theirs.settle()
      theirs.player.setUserLocalInt("mode", 1)
      repeat(3) { theirs.frame() }
      assertEquals(Width / 4, theirs.bar(), "AndroidX's document now follows the named state")
    }

    /**
     * A named float whose default is its component's measured width is that width when played, in a
     * document from either writer: the text made from it and the branch chosen by it are drawn the
     * same. This library names it ahead of the root and writes its expression in the component,
     * after the `ComponentValue` it reads; the host can then set it by name, which it cannot in
     * AndroidX's document (see [aNamedStateFirstReadInALayoutCanBeSetByTheHost]).
     */
    test("a named float that starts as its components width is that width") {
      val theirs = androidx { AndroidxContent.NamedMeasuredWidth() }
      val ours = rcDocument { RcContent.NamedMeasuredWidth() }
      val operations = wireOperations(ours)
      val named = operations.filterIsInstance<RcNamedVariable>().single()
      val expression = operations.indexOfFirst { it is RcFloatExpression && it.id == named.id }
      assertTrue(operations.indexOf(named) < operations.indexOfFirst { it is RcRootLayout })
      assertTrue(operations.indexOfFirst { it is RcComponentValue } in 0 until expression)

      fun Played.drawn(): List<Int> {
        val image = frame()
        val pixels = IntArray(Width * Height)
        image.getPixels(pixels, 0, Width, 0, 0, Width, Height)
        return pixels.toList()
      }
      val wide = Played(context, theirs).also { repeat(3) { _ -> it.frame() } }.drawn()
      assertTrue(wide.any { it != 0 }, "AndroidX's document draws nothing")
      val played = Played(context, ours)
      repeat(3) { played.frame() }
      val oursWithoutMeasureV5 =
        ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec.decode(ours).let { doc ->
          ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec.encode(
            doc.copy(
              header =
                doc.header.copy(
                  properties =
                    doc.header.properties.filter {
                      it.key !=
                        ee.schimke.composeai.rcplayer.protocol.RcHeader.FEATURE_MEASURE_VERSION
                    },
                ),
            ),
          )
        }
      val playedSameMeasure =
        Played(context, oursWithoutMeasureV5).also { repeat(3) { _ -> it.frame() } }
      assertEquals(
        wide,
        playedSameMeasure.drawn(),
        "the width and the wide branch, as AndroidX's document",
      )
      // Below the threshold the other branch is drawn: the state layout follows the named value.
      played.player.setUserLocalFloat("measured", 100f)
      repeat(3) { played.frame() }
      assertTrue(played.drawn() != wide, "the host's value changed nothing")
    }

    for (clipped in listOf(false, true)) test(
      "a hidden child with clipped=$clipped takes no room as androidx plays it",
    ) {
      val theirs = androidx { AndroidxContent.HiddenClipped(clipped, 0) }
      val ours = rcDocument { RcContent.HiddenClipped(clipped, 0) }
      val rows = Played(context, theirs).drawnRows()
      assertEquals(2, rows.size, "AndroidX draws the two texts only: $rows")
      assertEquals(rows, Played(context, ours).drawnRows())
    }

    for (where in 0..2) test(
      "a circle clip under visibility at $where is kept as androidx plays it",
    ) {
      val theirs = androidx { AndroidxContent.CircleClipUnderVisibility(where) }
      val ours = rcDocument { RcContent.CircleClipUnderVisibility(where) }
      val drawn = Played(context, theirs).frame()
      assertTrue(drawn.getPixel(20, 20) != 0, "AndroidX draws the box")
      assertEquals(0, drawn.getPixel(1, 1), "AndroidX cuts the corner")
      val played = Played(context, ours).frame()
      assertTrue(played.getPixel(20, 20) != 0, "the box is drawn")
      assertEquals(0, played.getPixel(1, 1), "the corner is cut")
    }
  })

private val context
  get() = RuntimeEnvironment.getApplication()

private fun androidx(content: @Composable () -> Unit): ByteArray =
  androidxDocument(context, RcPlatformProfiles.ANDROIDX, content)

/** How many pixels of row 10 are drawn: the width of a bar drawn from the left edge. */
private fun Played.bar(): Int {
  val image = frame()
  return (0 until Width).count { image.getPixel(it, 10) != 0 }
}

/** Frames over half a second of the player's clock and of the wall clock, which eases follow. */
private fun Played.settle() {
  repeat(30) {
    SystemClock.sleep(16)
    Thread.sleep(16)
    frame()
  }
}

/** The rows of [Played]'s frame that have a pixel drawn, as ranges. */
private fun Played.drawnRows(): List<IntRange> {
  val image = frame()
  val rows = (0 until Height).filter { y -> (0 until Width).any { image.getPixel(it, y) != 0 } }
  return rows.fold(mutableListOf<IntRange>()) { runs, y ->
    if (runs.isNotEmpty() && runs.last().last == y - 1) runs[runs.lastIndex] = runs.last().first..y
    else runs.add(y..y)
    runs
  }
}
