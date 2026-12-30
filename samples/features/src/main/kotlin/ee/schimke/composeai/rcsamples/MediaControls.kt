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
import ee.schimke.composeai.rccreation.common.RemoteContext
import ee.schimke.composeai.rccreation.compose.action.combinedAction
import ee.schimke.composeai.rccreation.compose.action.valueChangeAction
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensityBehavior
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteRow
import ee.schimke.composeai.rccreation.compose.layout.RemoteSize
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.layout.remoteComponent
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxWidth
import ee.schimke.composeai.rccreation.compose.modifier.height
import ee.schimke.composeai.rccreation.compose.modifier.onTouchCancel
import ee.schimke.composeai.rccreation.compose.modifier.onTouchDown
import ee.schimke.composeai.rccreation.compose.modifier.onTouchUp
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteBoolean
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.RemoteString
import ee.schimke.composeai.rccreation.compose.state.rb
import ee.schimke.composeai.rccreation.compose.state.rc
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcmedia.RcMediaCommand
import ee.schimke.composeai.rcmedia.RcMediaPlaybackState
import ee.schimke.composeai.rcmedia.compose.RcMediaCustomValue
import ee.schimke.composeai.rcmedia.compose.RcMediaExtension
import ee.schimke.composeai.rcmedia.compose.RcMediaOutput
import ee.schimke.composeai.rcmedia.compose.RcMediaPlayback
import ee.schimke.composeai.rcmedia.compose.RcMediaPlayers
import ee.schimke.composeai.rcmedia.compose.RcMediaProvider
import ee.schimke.composeai.rcmedia.creation.RemoteMediaButton
import ee.schimke.composeai.rcmedia.creation.RemoteMediaControls
import ee.schimke.composeai.rcmedia.creation.RemoteMediaPicture
import ee.schimke.composeai.rcmedia.creation.rememberRemoteMedia
import ee.schimke.composeai.rcmedia.creation.rememberRemoteMediaControls
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking

// A video with controls the card draws itself: buttons that dim when the player won't take them, a
// bar to drag, and a "like" of the app's own.
// ./gradlew :rc-feature-samples:run -Psample=MediaControls

// 1. Creating the card. Each button has what Media3's button states have: whether it is enabled,
// and what a click does.

private suspend fun videoDocument(): ByteArray =
  captureCommonRemoteDocument(
    RemoteCreationDisplayInfo(320, 200, 160, densityBehavior = RemoteDensityBehavior.Dp),
    profile = RcPlatformProfiles.ANDROIDX.withVendorExtensions(),
  ) {
    val video = rememberRemoteMedia("video.talk".rs)
    val player = rememberRemoteMediaControls(video)
    RemoteBox(RemoteModifier.fillMaxSize()) {
      RemoteMediaPicture(video, RemoteModifier.fillMaxSize())
      RemoteColumn(RemoteModifier.fillMaxSize()) {
        RemoteText(player.title, RemoteModifier.padding(16.rdp), color = Color.White.rc)
        RemoteRow {
          ControlButton(player.previous, "Previous".rs)
          ControlButton(player.seekBack, "Back".rs)
          ControlButton(player.playPause, player.showPlay.select("Play".rs, "Pause".rs))
          ControlButton(player.seekForward, "Forward".rs)
        }
        SeekBar(player)
        // The app's own command and state, by names that the card and the app agree on.
        val like = remember { player.customButton("like") }
        val liked = remember { player.customBoolean("liked") }
        ControlButton(like, liked.select("Liked".rs, "Like".rs))
      }
    }
  }

@Composable
@RemoteComposable
private fun ControlButton(button: RemoteMediaButton, label: RemoteString) {
  RemoteText(
    label,
    RemoteModifier.clickable(button.onClick).padding(8.rdp),
    color = button.isEnabled.select(Color.White.rc, Color(0x66FFFFFF).rc),
  )
}

/** While it is dragged it shows where the finger is, and it seeks there when that is lifted. */
@Composable
@RemoteComposable
private fun SeekBar(player: RemoteMediaControls) {
  RemoteBox(RemoteModifier.fillMaxWidth().height(32.rdp)) {
    // The bar starts at the card's left edge, which touches are measured from.
    val touched = RemoteFloat(RemoteContext.FLOAT_TOUCH_POS_X) / remoteComponent().width
    val dragging = remember { MutableRemoteBoolean(false) }
    val drop = valueChangeAction(dragging, false.rb)
    RemoteCanvas(
      RemoteModifier.fillMaxSize()
        .onTouchDown(valueChangeAction(dragging, true.rb))
        .onTouchUp(combinedAction(player.seekTo(touched * player.durationSeconds), drop))
        .onTouchCancel(drop),
    ) {
      val played = dragging.select(touched, player.positionSeconds / player.durationSeconds)
      drawRect(RemotePaint { color = Color(0x66FFFFFF).rc })
      drawRect(
        RemotePaint { color = Color(0xFFE53935).rc },
        size = RemoteSize(size.width * played, size.height),
      )
    }
  }
}

// 2. The app's player. With Media3 it is an ExoPlayer; this one draws the time it has got to.

private val talks = RcMediaProvider { _, output -> TalkPlayer(output).run() }

private class TalkPlayer(private val output: RcMediaOutput) {
  private var position = 0
  private var playing = true
  private var liked = false

  suspend fun run() {
    changed()
    while (true) {
      output.show(slide(position))
      delay(1_000)
      if (playing && position < 60) position++
    }
  }

  // Called at each change, as a Media3 host does at each of its player's events.
  private fun changed() {
    val playback =
      RcMediaPlayback(
        RcMediaPlaybackState.Ready,
        playWhenReady = playing,
        // There is nothing before this one, so that button is dimmed.
        availableCommands =
          setOf(
            RcMediaCommand.PlayPause,
            RcMediaCommand.SeekBack,
            RcMediaCommand.SeekForward,
            RcMediaCommand.SeekInCurrentMediaItem,
          ),
        position = position.seconds,
        duration = 60.seconds,
        title = "Remote Compose in a minute",
        customCommands = setOf("like"),
        customState = mapOf("liked" to RcMediaCustomValue.Boolean(liked)),
      )
    output.update(playback, { command, _ -> performCustom(command) }, ::perform)
  }

  private fun performCustom(command: String) {
    if (command == "like") liked = !liked
    changed()
  }

  private fun perform(command: RcMediaCommand, value: Float) {
    when (command) {
      RcMediaCommand.PlayPause -> playing = value != 0f
      RcMediaCommand.SeekBack -> position = (position - 10).coerceAtLeast(0)
      RcMediaCommand.SeekForward -> position = (position + 10).coerceAtMost(60)
      RcMediaCommand.SeekInCurrentMediaItem -> position = value.toInt()
    }
    output.show(slide(position))
    changed()
  }
}

private fun slide(second: Int): ImageBitmap {
  val picture = ImageBitmap(320, 200)
  val size = Size(320f, 200f)
  CanvasDrawScope().draw(Density(1f), LayoutDirection.Ltr, Canvas(picture), size) {
    drawRect(Color(0xFF1A237E))
    drawCircle(Color(0xFF7986CB), radius = 10f + second, center = Offset(250f, 60f))
  }
  return picture
}

// 3. Playing it, as any live media.

@Composable
fun MediaControls() {
  val document = remember { runBlocking { videoDocument() } }
  val scope = rememberCoroutineScope()
  val extensions = remember {
    RcPlayerExtensions(RcMediaExtension(RcMediaPlayers(scope, provider = talks)))
  }
  RcComposePlayer(document, extensions, Modifier.fillMaxSize())
}

fun main() = singleWindowApplication(title = "Media controls") { MediaControls() }
