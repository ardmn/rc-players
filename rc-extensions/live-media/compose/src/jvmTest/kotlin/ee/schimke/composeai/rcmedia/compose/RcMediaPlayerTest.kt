@file:OptIn(ExperimentalTestApi::class)

package ee.schimke.composeai.rcmedia.compose

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.asSkiaBitmap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.click
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.v2.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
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
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteInt
import ee.schimke.composeai.rccreation.compose.state.RemoteString
import ee.schimke.composeai.rccreation.compose.state.rb
import ee.schimke.composeai.rccreation.compose.state.rc
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.ri
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rclowering.RcLoweredDocument
import ee.schimke.composeai.rclowering.lowerExtensions
import ee.schimke.composeai.rcmedia.RcLiveMedia
import ee.schimke.composeai.rcmedia.RcMediaCommand
import ee.schimke.composeai.rcmedia.RcMediaPlaybackState
import ee.schimke.composeai.rcmedia.RcMediaSource
import ee.schimke.composeai.rcmedia.creation.RemoteMediaButton
import ee.schimke.composeai.rcmedia.creation.RemoteMediaPicture
import ee.schimke.composeai.rcmedia.creation.rememberRemoteMedia
import ee.schimke.composeai.rcmedia.creation.rememberRemoteMediaControls
import ee.schimke.composeai.rcmedia.edit.RcLiveMediaLowering
import ee.schimke.composeai.rcmedia.edit.RcLoweredMediaNames
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcExtensionSession
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtension
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcplayer.edit.RcTargetProfiles
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.runtime.RcExtensionValues
import ee.schimke.composeai.rcplayer.runtime.RcHostActionValue
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.test.assertEquals
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.runBlocking
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.Image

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

  test("a camera stops while it is scrolled off the screen, and plays when it is back") {
    val scroll = ScrollState(0)
    played(below = 600.dp, scroll = scroll) { camera ->
      camera.show(Color.Red)
      assertEquals(Color.Red, pixel(50, 150))
      scroll.dispatchRawDelta(300f)
      waitForIdle()
      mainClock.advanceTimeBy(6_000)
      waitForIdle()
      assertEquals(0, camera.playing)
      scroll.dispatchRawDelta(-300f)
      waitForIdle()
      camera.show(Color.Green)
      assertEquals(Color.Green, pixel(50, 150))
      assertEquals(2, camera.plays)
    }
  }

  test("a camera that starts off the screen is not played until it is on it") {
    val scroll = ScrollState(0)
    played(above = 500.dp, scroll = scroll) { camera ->
      assertEquals(0, camera.plays)
      scroll.dispatchRawDelta(300f)
      waitForIdle()
      assertEquals(1, camera.plays)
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

  for ((button, performed) in
    mapOf(
      "pause on" to listOf(RcMediaCommand.PlayPause to 0f),
      "next off" to emptyList(),
      "half on" to listOf(RcMediaCommand.SeekInCurrentMediaItem to 30f),
    )) {
    test("a tap on '$button' gives the player $performed") {
      val talk = TestTalk()
      controls(talk) {
        tap(button)
        assertEquals(performed, talk.performed)
      }
    }
  }

  test("a tap works the player of a source whose name the document computes") {
    val talk = TestTalk()
    controls(talk, name = { MutableRemoteInt(7).toRemoteString() + " talk".rs }) {
      // The document is composed again, which works its texts out again.
      talk.update(talk.first.copy(title = "Another"))
      waitForIdle()
      tap("pause on")
      assertEquals(listOf(RcMediaCommand.PlayPause to 0f), talk.performed)
    }
  }

  test("a document shows what its player says of itself") {
    controls(TestTalk()) { onNodeWithText("A talk of 60").assertExists() }
  }

  test("a button is off once the player stops taking its command") {
    val talk = TestTalk()
    controls(talk) {
      talk.update(talk.first.copy(playWhenReady = false, availableCommands = emptySet()))
      waitForIdle()
      tap("play off")
      assertEquals(emptyList(), talk.performed)
    }
  }

  test("a document reads the app's own state, and gives its own command with arguments") {
    val talk = TestTalk()
    ownControls(talk) {
      onNodeWithText("liked by 3, 9 half stars by Ann").assertExists()
      tap("rate on")
      assertEquals(
        listOf(
          "rate" to
            mapOf(
              "stars" to RcMediaCustomValue.Integer(5),
              "weight" to RcMediaCustomValue.Float(0.5f),
              "public" to RcMediaCustomValue.Boolean(true),
              "note" to RcMediaCustomValue.Text("Good"),
            ),
        ),
        talk.performedCustom,
      )
    }
  }

  test("a command of the app's own that it doesn't take is off, and not given") {
    val talk = TestTalk()
    ownControls(talk) {
      talk.update(talk.first.copy(customCommands = setOf("other")))
      waitForIdle()
      tap("rate off")
      assertEquals(emptyList(), talk.performedCustom)
    }
  }

  test("state of the app's own reads as nothing without the extension") {
    ownControls(null) { onNodeWithText("not liked by 0, 0 half stars by ").assertExists() }
  }

  test("without the extension the buttons are off") {
    controls(null) { tap("play off") }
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

  override suspend fun play(source: String, output: RcMediaOutput) {
    if (source != "camera.door") throw RcMediaUnavailableException("No $source")
    plays++
    playing++
    try {
      for (picture in pictures) output.show(picture)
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
  above: Dp = 0.dp,
  below: Dp = 0.dp,
  scroll: ScrollState = ScrollState(0),
  check: suspend SkikoComposeUiTest.(TestCamera) -> Unit,
) =
  runSkikoComposeUiTest(Size(200f, 400f), Density(1f)) {
    val document = document()
    val camera = TestCamera()
    setContent {
      val scope = rememberCoroutineScope()
      val players = remember { RcMediaPlayers(scope, provider = camera) }
      Column(Modifier.fillMaxSize().background(Color.White).verticalScroll(scroll)) {
        Spacer(Modifier.height(above))
        repeat(count()) {
          val extensions = remember { RcPlayerExtensions(extension(RcMediaExtension(players))) }
          RcComposePlayer(document, extensions, Modifier.size(200.dp))
        }
        Spacer(Modifier.height(below))
      }
    }
    waitForIdle()
    check(camera)
  }

/** A player with nothing to go on to next, that notes what it is asked for. */
private class TestTalk : RcMediaProvider {
  val performed = mutableListOf<Pair<RcMediaCommand, Float>>()
  val first =
    RcMediaPlayback(
      RcMediaPlaybackState.Ready,
      playWhenReady = true,
      setOf(RcMediaCommand.PlayPause, RcMediaCommand.SeekInCurrentMediaItem),
      duration = 60.seconds,
      title = "A talk",
      customCommands = setOf("rate"),
      customState =
        mapOf(
          "liked" to RcMediaCustomValue.Boolean(true),
          "likes" to RcMediaCustomValue.Integer(3),
          "stars" to RcMediaCustomValue.Float(4.5f),
          "by" to RcMediaCustomValue.Text("Ann"),
        ),
    )
  val performedCustom = mutableListOf<Pair<String, Map<String, RcMediaCustomValue>>>()
  private lateinit var output: RcMediaOutput

  fun update(playback: RcMediaPlayback) =
    output.update(playback, { action, with -> performedCustom += action to with }) { command, value
      ->
      performed += command to value
    }

  override suspend fun play(source: String, output: RcMediaOutput) {
    this.output = output
    update(first)
    awaitCancellation()
  }
}

/** Plays a document of [content], with [provider]'s player if there is one. */
private fun shown(
  provider: RcMediaProvider?,
  content: @Composable @RemoteComposable () -> Unit,
  check: SkikoComposeUiTest.() -> Unit,
) =
  runSkikoComposeUiTest(Size(200f, 200f), Density(1f)) {
    val document = runBlocking {
      captureCommonRemoteDocument(
        RemoteCreationDisplayInfo(200, 200, 160),
        profile = RcPlatformProfiles.ANDROIDX.withVendorExtensions(),
      ) {
        content()
      }
    }
    setContent {
      val scope = rememberCoroutineScope()
      val extensions = remember {
        if (provider == null) RcPlayerExtensions.None
        else RcPlayerExtensions(RcMediaExtension(RcMediaPlayers(scope, provider = provider)))
      }
      RcComposePlayer(document, extensions, Modifier.size(200.dp))
    }
    waitForIdle()
    check()
  }

private fun controls(
  provider: RcMediaProvider?,
  name: () -> RemoteString = { "talk".rs },
  check: SkikoComposeUiTest.() -> Unit,
) =
  shown(
    provider,
    {
      val talk = rememberRemoteMedia(remember { name() })
      val player = rememberRemoteMediaControls(talk)
      RemoteColumn(RemoteModifier.fillMaxSize()) {
        RemoteMediaPicture(talk, RemoteModifier.fillMaxWidth().height(40.rdp))
        RemoteText(
          player.title + " of ".rs + player.durationSeconds.toRemoteInt().toRemoteString(),
        )
        ControlText(player.playPause, player.showPlay.select("play".rs, "pause".rs))
        ControlText(player.next, "next".rs)
        val half =
          RemoteMediaButton(
            remember { player.isEnabled(RcMediaCommand.SeekInCurrentMediaItem) },
            player.seekTo(player.durationSeconds / 2f.rf),
          )
        ControlText(half, "half".rs)
      }
    },
    check,
  )

/** As [controls], with what is the app's own. */
private fun ownControls(provider: RcMediaProvider?, check: SkikoComposeUiTest.() -> Unit) =
  shown(provider, { OwnControls() }, check)

@Composable
@RemoteComposable
private fun OwnControls() {
  val talk = rememberRemoteMedia("talk".rs)
  val player = rememberRemoteMediaControls(talk)
  val liked = remember { player.customBoolean("liked") }
  val likes = remember { player.customInt("likes") }
  val stars = remember { player.customFloat("stars") }
  val by = remember { player.customString("by") }
  val rate = remember {
    player.customButton(
      "rate",
      mapOf("stars" to 5.ri, "weight" to 0.5f.rf, "public" to true.rb, "note" to "Good".rs),
    )
  }
  RemoteColumn(RemoteModifier.fillMaxSize()) {
    RemoteText(
      liked.select("liked by ".rs, "not liked by ".rs) +
        likes.toRemoteString() +
        ", ".rs +
        (stars * 2f.rf).toRemoteInt().toRemoteString() +
        " half stars by ".rs +
        by,
    )
    ControlText(rate, "rate".rs)
    RemoteMediaPicture(talk, RemoteModifier.fillMaxWidth().height(40.rdp))
  }
}

@Composable
@RemoteComposable
private fun ControlText(button: RemoteMediaButton, name: RemoteString) {
  RemoteText(
    name + button.isEnabled.select(" on".rs, " off".rs),
    RemoteModifier.clickable(button.onClick),
  )
}

private fun SkikoComposeUiTest.tap(text: String) {
  onNodeWithText(text).performTouchInput { click() }
  waitForIdle()
}

private fun TestCamera.show(color: Color) {
  pictures.trySend(picture(color))
}

private fun SkikoComposeUiTest.pixel(x: Int, y: Int): Color {
  waitForIdle()
  return captureToImage().toPixelMap()[x, y]
}

/** Documents with live media lowered to built-in operations, in a player without the extension. */
val LoweredMediaTest by testSuite {
  test("the still shows until the app sets a picture") {
    lowered({ DoorCard() }) { app ->
      assertEquals(STILL, pixel(50, 150))
      onNodeWithText("status 0, age -1").assertExists()
      val door = RcLoweredMediaNames("camera.door")
      app.values[door.picture] = RcNamedValue.Image(picture(Color.Red).png())
      app.values[door.status] = RcNamedValue.Integer(2)
      app.values[door.age] = RcNamedValue.Integer(0)
      waitUntil(timeoutMillis = 5_000) { pixel(50, 150) == Color.Red }
      onNodeWithText("status 2, age 0").assertExists()
    }
  }

  test("the app sets its own state, and gets its commands after their arguments") {
    lowered({ OwnControls() }) { app ->
      onNodeWithText("not liked by 0, 0 half stars by ").assertExists()
      val talk = RcLoweredMediaNames("talk")
      app.values[talk.customState("liked")] = RcNamedValue.Integer(1)
      app.values[talk.customState("likes")] = RcNamedValue.Integer(3)
      app.values[talk.customState("stars")] = RcNamedValue.FloatValue(4.5f)
      app.values[talk.customState("by")] = RcNamedValue.Text("Ada")
      app.values[talk.isCustomEnabled("rate")] = RcNamedValue.Integer(1)
      waitForIdle()
      onNodeWithText("liked by 3, 9 half stars by Ada").assertExists()
      tap("rate on")
      assertEquals(
        listOf<Pair<String, RcHostActionValue>>(
          talk.customArgument("rate", "stars") to RcHostActionValue.IntegerValue(5),
          talk.customArgument("rate", "weight") to RcHostActionValue.FloatValue(0.5f),
          talk.customArgument("rate", "public") to RcHostActionValue.IntegerValue(1),
          talk.customArgument("rate", "note") to RcHostActionValue.TextValue("Good"),
          talk.customAction("rate") to RcHostActionValue.None,
        ),
        app.actions,
      )
    }
  }

  test("a command is a named action with its value, and two readers of a value both have it") {
    lowered({ Commands() }) { app ->
      val talk = RcLoweredMediaNames("talk")
      app.values[talk.isEnabled(RcMediaCommand.PlayPause)] = RcNamedValue.Integer(1)
      waitForIdle()
      tap("play on")
      tap("again on")
      tap("minute")
      assertEquals(
        listOf<Pair<String, RcHostActionValue>>(
          talk.action(RcMediaCommand.PlayPause) to RcHostActionValue.None,
          talk.action(RcMediaCommand.PlayPause) to RcHostActionValue.None,
          talk.action(RcMediaCommand.SeekInCurrentMediaItem) to RcHostActionValue.FloatValue(60f),
        ),
        app.actions,
      )
    }
  }

  for ((name, content) in CARDS) {
    test("what $name is lowered to is all in one of API 36's widgets") {
      val before = document(content).operations.map { it.opcode }.toSet()
      val after = document(content).lowered().document.operations.map { it.opcode }.toSet()
      assertEquals(emptySet(), after - before - RcTargetProfiles.WIDGETS_V6.supportedOpcodes)
    }
  }
}

private val CARDS: Map<String, @Composable @RemoteComposable () -> Unit> =
  mapOf("a camera" to { DoorCard() }, "an app's own controls" to { OwnControls() })

/** What an app has to do for a lowered document: set values, and take actions. */
private class App {
  val values = mutableStateMapOf<String, RcNamedValue>()
  val actions = mutableListOf<Pair<String, RcHostActionValue>>()
}

@Composable
@RemoteComposable
private fun Commands() {
  val player = rememberRemoteMediaControls(rememberRemoteMedia("talk".rs))
  val again = rememberRemoteMediaControls(rememberRemoteMedia("talk".rs))
  RemoteColumn {
    ControlText(player.playPause, "play".rs)
    ControlText(again.playPause, "again".rs)
    RemoteText(
      "minute".rs,
      RemoteModifier.clickable(
        player.seekTo(60f.rf),
      ),
    )
  }
}

private fun document(content: @Composable @RemoteComposable () -> Unit) =
  RcDocumentCodec.decode(
    runBlocking {
      captureCommonRemoteDocument(
        RemoteCreationDisplayInfo(200, 200, 160),
        profile = RcPlatformProfiles.ANDROIDX.withVendorExtensions(),
      ) {
        content()
      }
    },
    RcWireExtensions(RcLiveMedia),
  )

private fun RcDocument.lowered(): RcLoweredDocument = lowerExtensions(listOf(RcLiveMediaLowering))

private fun lowered(
  content: @Composable @RemoteComposable () -> Unit,
  check: SkikoComposeUiTest.(App) -> Unit,
) =
  runSkikoComposeUiTest(Size(200f, 400f), Density(1f)) {
    val bytes = RcDocumentCodec.encode(document(content).lowered().document)
    val app = App()
    setContent {
      RcComposePlayer(
        bytes,
        Modifier.size(200.dp),
        namedValues = app.values,
        onEvent = { if (it is RcPlayerEvent.HostNamedAction) app.actions += it.name to it.value },
      )
    }
    waitForIdle()
    check(app)
  }

private fun ImageBitmap.png(): ByteArray =
  checkNotNull(Image.makeFromBitmap(asSkiaBitmap()).encodeToData(EncodedImageFormat.PNG)).bytes
