package ee.schimke.composeai.rcsamples

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.drawscope.CanvasDrawScope
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.window.singleWindowApplication
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.action.valueChangeAction
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensityBehavior
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteBoolean
import ee.schimke.composeai.rccreation.compose.state.rc
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcmedia.RcMediaStatus
import ee.schimke.composeai.rcmedia.compose.RcMediaExtension
import ee.schimke.composeai.rcmedia.compose.RcMediaPlayers
import ee.schimke.composeai.rcmedia.compose.RcMediaProvider
import ee.schimke.composeai.rcmedia.compose.RcMediaUnavailableException
import ee.schimke.composeai.rcmedia.creation.RemoteMediaPicture
import ee.schimke.composeai.rcmedia.creation.rememberRemoteMedia
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking

// A camera that plays inside a card, with the card's own text and button over it.
// ./gradlew :rc-feature-samples:run -Psample=LiveMedia

// 1. Creating the card. It names the camera; it holds no address and no picture of it.

private suspend fun doorbellDocument(): ByteArray =
  captureCommonRemoteDocument(
    RemoteCreationDisplayInfo(320, 200, 160, densityBehavior = RemoteDensityBehavior.Dp),
    profile = RcPlatformProfiles.ANDROIDX.withVendorExtensions(),
  ) {
    val play = remember { MutableRemoteBoolean(true) }
    val camera = rememberRemoteMedia("camera.front_door".rs, play)
    RemoteBox(RemoteModifier.fillMaxSize()) {
      RemoteMediaPicture(camera, RemoteModifier.fillMaxSize()) {
        // Seen until the camera has a picture, and in a player that can't play it.
        RemoteBox(RemoteModifier.fillMaxSize().background(Color(0xFF37474F).rc))
      }
      RemoteColumn(RemoteModifier.padding(16.rdp)) {
        RemoteText("Front door".rs, color = Color.White.rc)
        val status =
          camera
            .isStatus(RcMediaStatus.Playing)
            .select(
              "Live".rs,
              camera
                .isStatus(RcMediaStatus.Connecting)
                .select(
                  "Connecting".rs,
                  camera.isStatus(RcMediaStatus.Paused).select("Paused".rs, "No picture".rs),
                ),
            )
        RemoteText(status, color = Color.White.rc)
        RemoteText(
          play.select("Pause".rs, "Play".rs),
          RemoteModifier.clickable(valueChangeAction(play, !play)).padding(8.rdp),
          color = Color.White.rc,
        )
      }
    }
  }

// 2. What the app has to play. This camera is drawn here; a real one is decoded video.

private val cameras = RcMediaProvider { source, onPicture ->
  if (source != "camera.front_door") throw RcMediaUnavailableException("No camera $source")
  delay(500) // Connecting to it.
  var frame = 0
  while (true) {
    onPicture(street(frame++))
    delay(33)
  }
}

private fun street(frame: Int): ImageBitmap {
  val picture = ImageBitmap(320, 180)
  val size = Size(320f, 180f)
  CanvasDrawScope().draw(Density(1f), LayoutDirection.Ltr, Canvas(picture), size) {
    drawRect(Color(0xFF90CAF9))
    drawRect(Color(0xFF616161), topLeft = Offset(0f, 120f))
    // Someone walks by.
    val x = 40f + frame * 2 % 240
    drawCircle(Color(0xFFFFCC80), radius = 12f, center = Offset(x, 80f))
    drawRect(Color(0xFFE53935), topLeft = Offset(x - 12, 92f), size = Size(24f, 50f))
  }
  return picture
}

// 3. Playing it. An app keeps one RcMediaPlayers, so two cards of a camera connect to it once.

@Composable
fun LiveMedia() {
  val document = remember { runBlocking { doorbellDocument() } }
  val scope = rememberCoroutineScope()
  val extensions = remember {
    RcPlayerExtensions(RcMediaExtension(RcMediaPlayers(scope, provider = cameras)))
  }
  RcComposePlayer(document, extensions, Modifier.fillMaxSize())
}

fun main() = singleWindowApplication(title = "Live media") { LiveMedia() }
