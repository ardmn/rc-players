@file:OptIn(ExperimentalTestApi::class)

package ee.schimke.composeai.rcmedia.compose

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.click
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.v2.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.action.valueChangeAction
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxWidth
import ee.schimke.composeai.rccreation.compose.modifier.height
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteBoolean
import ee.schimke.composeai.rccreation.compose.state.rc
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcmedia.RcMediaSource
import ee.schimke.composeai.rcmedia.creation.RemoteMediaPicture
import ee.schimke.composeai.rcmedia.creation.rememberRemoteMedia
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcExtensionSession
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtension
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.runtime.RcExtensionValues
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.test.assertEquals
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.runBlocking

/** A camera in documents that are made, encoded and played. */
val RcMediaPlayerTest by testSuite {
  test("the still shows until there is a picture, which each new one replaces") {
    played { camera ->
      assertEquals(STILL, pixel(50, 150))
      onNodeWithText("status 1, age -1").assertExists()
      camera.show(Color.Red)
      assertEquals(Color.Red, pixel(50, 150))
      onNodeWithText("status 2, age 0").assertExists()
      camera.show(Color.Green)
      assertEquals(Color.Green, pixel(50, 150))
    }
  }

  test("a bitmap that is handed over again is drawn again") {
    played { camera ->
      val bitmap = picture(Color.Red)
      camera.pictures.trySend(bitmap)
      waitForIdle()
      assertEquals(Color.Red, pixel(50, 150))
      Canvas(bitmap).drawRect(0f, 0f, 16f, 9f, Paint().apply { color = Color.Blue })
      camera.pictures.trySend(bitmap)
      waitForIdle()
      assertEquals(Color.Blue, pixel(50, 150))
    }
  }

  test("a tap in the document pauses it at its picture, and plays it again") {
    played { camera ->
      camera.show(Color.Red)
      onNodeWithText("status 2, age 0").performTouchInput { click() }
      waitForIdle()
      onNodeWithText("status 3", substring = true).assertExists()
      mainClock.advanceTimeBy(6_000)
      waitForIdle()
      assertEquals(0, camera.playing)
      assertEquals(Color.Red, pixel(50, 150))

      onNodeWithText("status 3", substring = true).performTouchInput { click() }
      waitForIdle()
      camera.show(Color.Green)
      assertEquals(Color.Green, pixel(50, 150))
      assertEquals(2, camera.plays)
    }
  }

  test("one document stays paused while another plays on in the same bitmap") {
    played({ 2 }) { camera ->
      val bitmap = picture(Color.Red)
      camera.pictures.trySend(bitmap)
      waitForIdle()
      onAllNodesWithText("status 2, age 0")[0].performTouchInput { click() }
      waitForIdle()
      Canvas(bitmap).drawRect(0f, 0f, 16f, 9f, Paint().apply { color = Color.Blue })
      camera.pictures.trySend(bitmap)
      waitForIdle()
      assertEquals(Color.Red, pixel(50, 150))
      assertEquals(Color.Blue, pixel(50, 350))
      onNodeWithText("status 3, age -1").assertExists()
    }
  }

  test("two documents play a camera once, and it stops when both have gone") {
    val shown = mutableStateOf(2)
    played({ shown.value }) { camera ->
      camera.show(Color.Red)
      assertEquals(Color.Red, pixel(50, 150))
      assertEquals(Color.Red, pixel(50, 350))
      assertEquals(1, camera.plays)
      shown.value = 1
      mainClock.advanceTimeBy(6_000)
      waitForIdle()
      assertEquals(1, camera.playing)
      shown.value = 0
      mainClock.advanceTimeBy(6_000)
      waitForIdle()
      assertEquals(0, camera.playing)
    }
  }

  test("a player without the extension shows the still") {
    runSkikoComposeUiTest(Size(200f, 200f), Density(1f)) {
      val document = document()
      setContent { RcComposePlayer(document, Modifier.size(200.dp)) }
      waitForIdle()
      assertEquals(STILL, pixel(50, 150))
      onNodeWithText("status 0, age 0").assertExists()
    }
  }

  test("a new picture is drawn without composing the document again") {
    val counted = CountedExtension()
    played(extension = counted::over) { camera ->
      camera.show(Color.Red)
      assertEquals(Color.Red, pixel(50, 150))
      val composed = counted.sources
      for (color in listOf(Color.Green, Color.Blue, Color.Red)) {
        camera.show(color)
        assertEquals(color, pixel(50, 150))
      }
      assertEquals(composed, counted.sources)
    }
  }
}

/** Counts how often the media source is evaluated, which is each time the document is composed. */
private class CountedExtension {
  var sources = 0

  fun over(extension: RcMediaExtension): RcPlayerExtension =
    object : RcPlayerExtension by extension {
      override fun createSession(document: RcDocument, state: RcPlayerState) =
        counted(extension.createSession(document, state))
    }

  private fun counted(session: RcExtensionSession) =
    object : RcExtensionSession by session {
      override fun evaluate(operation: RcExtensionOperation, values: RcExtensionValues) {
        if (operation is RcMediaSource) sources++
        session.evaluate(operation, values)
      }
    }
}

private val STILL = Color(0xFF37474F)

private class TestCamera : RcMediaProvider {
  val pictures = Channel<ImageBitmap>(Channel.UNLIMITED)
  var plays = 0
  var playing = 0

  override suspend fun play(source: String, onPicture: (ImageBitmap) -> Unit) {
    if (source != "camera.door") throw RcMediaUnavailableException("No $source")
    plays++
    playing++
    try {
      for (picture in pictures) onPicture(picture)
    } finally {
      playing--
    }
  }
}

private fun picture(color: Color) =
  ImageBitmap(16, 9).also {
    Canvas(it).drawRect(0f, 0f, 16f, 9f, Paint().apply { this.color = color })
  }

private fun document(): ByteArray = runBlocking {
  captureCommonRemoteDocument(
    RemoteCreationDisplayInfo(200, 200, 160),
    profile = RcPlatformProfiles.ANDROIDX.withVendorExtensions(),
  ) {
    DoorCard()
  }
}

@Composable
@RemoteComposable
private fun DoorCard() {
  val play = remember { MutableRemoteBoolean(true) }
  val camera = rememberRemoteMedia("camera.door".rs, play)
  RemoteColumn(RemoteModifier.fillMaxSize()) {
    RemoteText(
      "status ".rs +
        camera.status.toRemoteString() +
        ", age ".rs +
        camera.pictureAgeSeconds.toRemoteString(),
      RemoteModifier.clickable(valueChangeAction(play, !play)),
    )
    RemoteMediaPicture(camera, RemoteModifier.fillMaxWidth().height(160.rdp)) {
      RemoteBox(RemoteModifier.fillMaxSize().background(STILL.rc))
    }
  }
}

private fun played(
  count: () -> Int = { 1 },
  extension: (RcMediaExtension) -> RcPlayerExtension = { it },
  check: suspend SkikoComposeUiTest.(TestCamera) -> Unit,
) =
  runSkikoComposeUiTest(Size(200f, 400f), Density(1f)) {
    val document = document()
    val camera = TestCamera()
    setContent {
      val scope = rememberCoroutineScope()
      val players = remember { RcMediaPlayers(scope, provider = camera) }
      Column(Modifier.fillMaxSize().background(Color.White)) {
        repeat(count()) {
          val extensions = remember { RcPlayerExtensions(extension(RcMediaExtension(players))) }
          RcComposePlayer(document, extensions, Modifier.size(200.dp))
        }
      }
    }
    waitForIdle()
    check(camera)
  }

private fun TestCamera.show(color: Color) {
  pictures.trySend(picture(color))
}

private fun SkikoComposeUiTest.pixel(x: Int, y: Int): Color {
  waitForIdle()
  return captureToImage().toPixelMap()[x, y]
}
