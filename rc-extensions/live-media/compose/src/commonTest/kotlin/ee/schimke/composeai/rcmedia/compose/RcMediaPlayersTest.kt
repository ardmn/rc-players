package ee.schimke.composeai.rcmedia.compose

import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.unit.IntSize
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcmedia.RcMediaCommand
import ee.schimke.composeai.rcmedia.RcMediaPlaybackState
import ee.schimke.composeai.rcmedia.RcMediaScale
import ee.schimke.composeai.rcmedia.RcMediaStatus
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.testTimeSource
import kotlinx.coroutines.withTimeout

val RcMediaPlayersTest by testSuite {
  test("a source is played once for all that show it, and stops a while after the last") {
    val camera = Camera { show ->
      show()
      awaitCancellation()
    }
    val players = testScope.players(camera)
    val first = players.follow("door")
    val second = players.follow("door")
    testScope.runCurrent()
    assertEquals(RcMediaStatus.Playing, players.status("door"))
    assertEquals(1, camera.plays)

    first.close()
    first.close() // Closing twice doesn't count for the other.
    testScope.advanceTimeBy(1.seconds * 60)
    assertEquals(1, camera.playing)

    second.close()
    testScope.advanceTimeBy(4.seconds)
    assertEquals(1, camera.playing)
    testScope.advanceTimeBy(2.seconds)
    assertEquals(0, camera.playing)
    assertNull(players.status("door"))
  }

  test("what is shown again soon plays on") {
    val camera = Camera { show ->
      show()
      awaitCancellation()
    }
    val players = testScope.players(camera)
    players.follow("door").close()
    testScope.advanceTimeBy(4.seconds)
    players.follow("door")
    testScope.advanceTimeBy(60.seconds)
    assertEquals(1, camera.plays)
    assertEquals(1, camera.playing)
  }

  test("a source that is lost keeps no picture, and is tried again") {
    val camera = Camera { show ->
      show()
      delay(3.seconds)
      error("Lost")
    }
    val players = testScope.players(camera)
    players.follow("door")
    testScope.runCurrent()
    assertNotNull(players.picture("door"))
    testScope.advanceTimeBy(4.seconds)
    assertEquals(RcMediaStatus.Failed, players.status("door"))
    assertNull(players.picture("door"))
    // When it was last seen.
    testScope.advanceTimeBy(10500.milliseconds)
    assertEquals(14, players.ageSeconds("door"))
    testScope.advanceTimeBy(20.seconds)
    assertEquals(RcMediaStatus.Playing, players.status("door"))
    assertEquals(2, camera.plays)
  }

  test("a timeout of the provider's own is a failure") {
    val players =
      testScope.players(Camera { withTimeout(100.milliseconds) { awaitCancellation() } })
    players.follow("door")
    testScope.advanceTimeBy(1.seconds)
    assertEquals(RcMediaStatus.Failed, players.status("door"))
  }

  test("a source with no picture in time has failed") {
    val camera = Camera { awaitCancellation() }
    val players = testScope.players(camera)
    players.follow("door")
    testScope.advanceTimeBy(19.seconds)
    assertEquals(RcMediaStatus.Connecting, players.status("door"))
    testScope.advanceTimeBy(2.seconds)
    assertEquals(RcMediaStatus.Failed, players.status("door"))
    assertEquals(0, camera.playing)
  }

  test("a source there is none of is not tried again") {
    val camera = Camera { throw RcMediaUnavailableException("None") }
    val players = testScope.players(camera)
    players.follow("door")
    testScope.advanceTimeBy(120.seconds)
    assertEquals(RcMediaStatus.Unavailable, players.status("door"))
    assertEquals(1, camera.plays)
  }

  test("a video that ends keeps its last picture until it is played again") {
    val camera = Camera { show ->
      show()
      delay(1.seconds)
    }
    val players = testScope.players(camera)
    val follower = players.follow("talk")
    testScope.advanceTimeBy(2.seconds)
    assertEquals(RcMediaStatus.Ended, players.status("talk"))
    assertNotNull(players.picture("talk"))
    testScope.advanceTimeBy(10500.milliseconds)
    assertEquals(12, players.ageSeconds("talk"))
    follower.again()
    testScope.runCurrent()
    assertEquals(RcMediaStatus.Playing, players.status("talk"))
    assertEquals(2, camera.plays)
  }

  test("the age of a picture is in whole seconds, from when it came") {
    val camera = Camera { show ->
      delay(2.seconds)
      show()
      delay(5.seconds)
      show()
      awaitCancellation()
    }
    val players = testScope.players(camera)
    players.follow("door")
    testScope.advanceTimeBy(1500.milliseconds)
    assertEquals(-1, players.ageSeconds("door"))
    testScope.advanceTimeBy(1.seconds)
    assertEquals(0, players.ageSeconds("door"))
    testScope.advanceTimeBy(3.seconds)
    assertEquals(3, players.ageSeconds("door"))
    testScope.advanceTimeBy(2.seconds)
    assertEquals(0, players.ageSeconds("door"))
  }

  test("a source that only shows pictures can be paused and played, and nothing else") {
    val camera = Camera { show ->
      show()
      awaitCancellation()
    }
    val players = testScope.players(camera)
    players.follow("door")
    testScope.runCurrent()
    val playback = checkNotNull(players.playback("door"))
    assertTrue(playback.isEnabled(RcMediaCommand.PlayPause))
    assertFalse(playback.isEnabled(RcMediaCommand.SeekBack))

    players.perform("door", RcMediaCommand.PlayPause, null)
    testScope.runCurrent()
    assertEquals(RcMediaStatus.Paused, players.status("door"))
    assertEquals(-1, players.ageSeconds("door"))
    assertEquals(0, camera.playing)
    assertNotNull(players.picture("door"))

    players.perform("door", RcMediaCommand.PlayPause, null)
    testScope.runCurrent()
    assertEquals(RcMediaStatus.Playing, players.status("door"))
    assertEquals(2, camera.plays)
  }

  test("a player's position counts on by its speed while it plays, to its end") {
    val player = TestPlayer(playing.copy(position = 10.seconds, speed = 2f))
    val players = testScope.players(player)
    players.follow("talk")
    testScope.advanceTimeBy(3100.milliseconds)
    assertEquals(16f, players.positionSeconds("talk"))

    player.update(playing.copy(playWhenReady = false, position = 16.seconds))
    testScope.advanceTimeBy(5.seconds)
    assertEquals(RcMediaStatus.Paused, players.status("talk"))
    assertEquals(16f, players.positionSeconds("talk"))

    player.update(playing.copy(position = 59.seconds))
    testScope.advanceTimeBy(5.seconds)
    assertEquals(60f, players.positionSeconds("talk"))
  }

  test("a player that shows no picture hasn't failed") {
    val players = testScope.players(TestPlayer(playing.copy(playWhenReady = false)))
    players.follow("talk")
    testScope.advanceTimeBy(60.seconds)
    assertEquals(RcMediaStatus.Paused, players.status("talk"))
  }

  test("a player gets what it has available, and is gone when its source is") {
    val player = TestPlayer(playing)
    val players = testScope.players(player)
    val follower = players.follow("talk")
    testScope.runCurrent()
    players.perform("talk", RcMediaCommand.SeekForward, null)
    players.perform("talk", RcMediaCommand.SeekToNext, null)
    players.perform("talk", RcMediaCommand.SeekInCurrentMediaItem, 30f)
    assertEquals(
      listOf(RcMediaCommand.SeekForward to 0f, RcMediaCommand.SeekInCurrentMediaItem to 30f),
      player.performed,
    )
    follower.close()
    testScope.advanceTimeBy(6.seconds)
    assertNull(players.playback("talk"))
  }

  test("a volume is unmuted to what it was") {
    val player = TestPlayer(playing.copy(volume = 0.4f))
    val players = testScope.players(player)
    players.follow("talk")
    testScope.runCurrent()
    players.perform("talk", RcMediaCommand.SetVolume, null)
    player.update(playing.copy(volume = 0f))
    testScope.runCurrent()
    players.perform("talk", RcMediaCommand.SetVolume, null)
    assertEquals(
      listOf(RcMediaCommand.SetVolume to 0f, RcMediaCommand.SetVolume to 0.4f),
      player.performed,
    )
  }

  val into = IntSize(200, 200)
  for ((scale, size) in
    mapOf(
      RcMediaScale.None to IntSize(400, 100),
      RcMediaScale.Inside to IntSize(200, 50),
      RcMediaScale.FillWidth to IntSize(200, 50),
      RcMediaScale.FillHeight to IntSize(800, 200),
      RcMediaScale.Fit to IntSize(200, 50),
      RcMediaScale.Crop to IntSize(800, 200),
      RcMediaScale.FillBounds to IntSize(200, 200),
    )) {
    test("$scale draws a wide picture at $size") {
      assertEquals(size, scaled(400, 100, into, scale))
    }
  }
}

private val playing =
  RcMediaPlayback(
    RcMediaPlaybackState.Ready,
    playWhenReady = true,
    setOf(
      RcMediaCommand.PlayPause,
      RcMediaCommand.SeekForward,
      RcMediaCommand.SeekInCurrentMediaItem,
      RcMediaCommand.SetVolume,
    ),
    duration = 60.seconds,
  )

/** A player that shows nothing and notes what it is asked for. */
private class TestPlayer(private val first: RcMediaPlayback) : RcMediaProvider {
  val performed = mutableListOf<Pair<RcMediaCommand, Float>>()
  private lateinit var output: RcMediaOutput

  fun update(playback: RcMediaPlayback) =
    output.update(playback) { command, value -> performed += command to value }

  override suspend fun play(source: String, output: RcMediaOutput) {
    this.output = output
    update(first)
    awaitCancellation()
  }
}

/** Something to play, that counts how often it was and how many times it is now. */
private class Camera(private val video: suspend (show: () -> Unit) -> Unit) : RcMediaProvider {
  var plays = 0
  var playing = 0

  override suspend fun play(source: String, output: RcMediaOutput) {
    plays++
    playing++
    try {
      video { output.show(ImageBitmap(1, 1)) }
    } finally {
      playing--
    }
  }
}

private fun TestScope.players(provider: RcMediaProvider) =
  RcMediaPlayers(backgroundScope, timeSource = testTimeSource, provider = provider)
