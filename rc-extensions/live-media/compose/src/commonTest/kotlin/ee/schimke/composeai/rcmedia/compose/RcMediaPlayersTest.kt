package ee.schimke.composeai.rcmedia.compose

import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.unit.IntSize
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcmedia.RcMediaScale
import ee.schimke.composeai.rcmedia.RcMediaStatus
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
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

/** Something to play, that counts how often it was and how many times it is now. */
private class Camera(private val video: suspend (show: () -> Unit) -> Unit) : RcMediaProvider {
  var plays = 0
  var playing = 0

  override suspend fun play(source: String, onPicture: (ImageBitmap) -> Unit) {
    plays++
    playing++
    try {
      video { onPicture(ImageBitmap(1, 1)) }
    } finally {
      playing--
    }
  }
}

private fun TestScope.players(provider: RcMediaProvider) =
  RcMediaPlayers(backgroundScope, timeSource = testTimeSource, provider = provider)
