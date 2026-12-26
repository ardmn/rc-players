@file:OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)

package ee.schimke.composeai.rcplayer.embedded

import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.asSkiaBitmap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteImage
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.shaders.RemoteBrush
import ee.schimke.composeai.rccreation.compose.shaders.image
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.Image

private const val PLAYER_SIZE = 100
private const val DENSITY_DPI = 160
private const val CENTRE = PLAYER_SIZE / 2
private const val DRAW_TIMEOUT_MILLIS = 5_000L

private val bitmapUses: Map<String, @Composable (RemoteImageBitmap) -> Unit> =
  mapOf(
    "an image" to { RemoteImage(it, contentDescription = null, RemoteModifier.fillMaxSize()) },
    "a background" to
      {
        RemoteBox(RemoteModifier.fillMaxSize().background(RemoteBrush.image(it)))
      },
  )

/** What the host hands [RcEmbeddedPlayer] as a bitmap is what the player paints. */
val RcEmbeddedPlayerBitmapTest by testSuite {
  for ((useName, show) in bitmapUses) {
    test("a bitmap shown as $useName is painted, and so is the one that replaces it") {
      runSkikoComposeUiTest(Size(PLAYER_SIZE.toFloat(), PLAYER_SIZE.toFloat()), Density(1f)) {
        var picture by mutableStateOf(bitmapOf(Color.Red))
        setContent {
          val shown = picture
          RcEmbeddedPlayer(
            RemoteCreationDisplayInfo(PLAYER_SIZE, PLAYER_SIZE, DENSITY_DPI),
            Modifier.size(PLAYER_SIZE.dp),
            encodePng = ::png,
            key = shown,
          ) {
            show(RemoteImageBitmap(shown))
          }
        }
        waitUntilCentreIs(Color.Red)

        picture = bitmapOf(Color.Blue)

        waitUntilCentreIs(Color.Blue)
      }
    }
  }
}

private fun bitmapOf(color: Color): ImageBitmap {
  val bitmap = ImageBitmap(PLAYER_SIZE, PLAYER_SIZE)
  val bounds = Rect(0f, 0f, PLAYER_SIZE.toFloat(), PLAYER_SIZE.toFloat())
  Canvas(bitmap).drawRect(bounds, Paint().also { it.color = color })
  return bitmap
}

private fun png(bitmap: ImageBitmap): ByteArray? =
  Image.makeFromBitmap(bitmap.asSkiaBitmap()).encodeToData(EncodedImageFormat.PNG)?.bytes

/** The player draws nothing, and its root has no size, until the first document arrives. */
private fun SkikoComposeUiTest.waitUntilCentreIs(color: Color) =
  waitUntil("the centre is $color", DRAW_TIMEOUT_MILLIS) {
    val root = onRoot()
    val isLaidOut = root.fetchSemanticsNode().size.width > CENTRE
    isLaidOut && root.captureToImage().toPixelMap()[CENTRE, CENTRE] == color
  }
