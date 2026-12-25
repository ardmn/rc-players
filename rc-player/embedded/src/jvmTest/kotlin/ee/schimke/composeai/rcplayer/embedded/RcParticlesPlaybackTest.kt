@file:OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)

package ee.schimke.composeai.rcplayer.embedded

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PixelMap
import androidx.compose.ui.graphics.toAwtImage
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.action.valueChangeAction
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteDrawScope
import ee.schimke.composeai.rccreation.compose.layout.RemoteOffset
import ee.schimke.composeai.rccreation.compose.layout.RemoteSize
import ee.schimke.composeai.rccreation.compose.layout.createParticles
import ee.schimke.composeai.rccreation.compose.layout.impulse
import ee.schimke.composeai.rccreation.compose.layout.particlesComparison
import ee.schimke.composeai.rccreation.compose.layout.particlesLoop
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.onTouchDown
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteFloatArray
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.RemoteTimeVariables
import ee.schimke.composeai.rccreation.compose.state.cos
import ee.schimke.composeai.rccreation.compose.state.floor
import ee.schimke.composeai.rccreation.compose.state.max
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.sin
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcImpulseProcess
import ee.schimke.composeai.rcplayer.protocol.RcImpulseStart
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcParticleDefine
import ee.schimke.composeai.rcplayer.protocol.RcParticleLoop
import ee.schimke.composeai.rcplayer.protocol.RcProfileOperations
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import java.io.File
import javax.imageio.ImageIO
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking

/**
 * Particle systems authored with `createParticles` / `particlesLoop` / `impulse` play in the CMP
 * player: a system seeded from its index draws each particle where its variables put it, a system
 * stepped in an impulse accumulates, and a confetti burst on a press flies up and is gone.
 */
val RcParticlesPlaybackTest by testSuite {
  /**
   * A system outside an impulse, seeded from each particle's index: the player seeds it every
   * frame, and a loop that leaves its variables as they are draws every particle where its index
   * put it. (Played on a stopped clock: a particle loop asks for the next frame.)
   */
  test("each particle is drawn where its variables put it") {
    playerTest {
      val bytes =
        captureCanvas(100, 20) {
          val dots = createParticles(4) { listOf(index * 20f + 10f) }
          particlesLoop(dots) { drawCircle(red, 4f.rf, RemoteOffset(dots[0], 10f.rf)) }
        }
      mainClock.autoAdvance = false
      setContent { RcComposePlayer(RcDocumentCodec.decode(bytes), Modifier.fillMaxSize()) }
      repeat(3) {
        mainClock.advanceTimeByFrame()
        waitForIdle()
      }
      val pixels = onRoot().captureToImage().toPixelMap()
      for (i in 0 until 4) assertColor(Color.Red, pixels[10 + 20 * i, 10], "particle $i")
      for (i in 0 until 4) assertColor(Color.Transparent, pixels[20 + 20 * i, 10], "gap $i")
      assertColor(Color.Transparent, pixels[90, 10], "no fifth particle")
    }
  }

  /**
   * An expression two particle bodies share reads the particle each draws: it is worked out in each
   * body, not hoisted ahead of them where no particle is bound.
   */
  test("an expression two particle bodies share is worked out in each") {
    playerTest {
      val bytes =
        captureCanvas(100, 60) {
          val dots = createParticles(4) { listOf(index * 10f) }
          val x = dots[0] * 2f + 10f
          particlesLoop(dots) { drawCircle(red, 4f.rf, RemoteOffset(x, 10f.rf)) }
          particlesLoop(dots) { drawCircle(red, 4f.rf, RemoteOffset(x, 30f.rf)) }
          particlesComparison(dots, condition = 1f.rf, then = dots.variables) {
            drawCircle(red, 4f.rf, RemoteOffset(x, 50f.rf))
          }
        }
      mainClock.autoAdvance = false
      setContent { RcComposePlayer(RcDocumentCodec.decode(bytes), Modifier.fillMaxSize()) }
      repeat(3) {
        mainClock.advanceTimeByFrame()
        waitForIdle()
      }
      val pixels = onRoot().captureToImage().toPixelMap()
      for (y in listOf(10, 30, 50)) {
        for (i in 0 until 4) assertColor(Color.Red, pixels[10 + 20 * i, y], "particle $i at $y")
        for (i in 0 until 4) assertColor(Color.Transparent, pixels[20 + 20 * i, y], "gap $i at $y")
      }
    }
  }

  /**
   * Written with the creation API, read back with `rc-player-protocol`, and stepped by
   * `rc-player-runtime`: a system an impulse defines carries its state from frame to frame.
   */
  test("an impulse system decodes and accumulates in the runtime") {
    val bytes = captureCanvas(100, 100) { steppingSystem() }
    val document = RcDocumentCodec.decode(bytes)
    val operations = document.operations
    val define = operations.filterIsInstance<RcParticleDefine>().single()
    val loop = operations.filterIsInstance<RcParticleLoop>().single()
    assertEquals(3, define.particleCount)
    assertTrue(operations.any { it is RcImpulseStart } && operations.any { it == RcImpulseProcess })
    // In the level 7 base set, which every AndroidX player and rc-players' players read.
    assertTrue(
      RcProfileOperations.of(7, 0)
        .containsAll(
          setOf(
            RcOpcodes.PARTICLE_DEFINE,
            RcOpcodes.PARTICLE_LOOP,
            RcOpcodes.IMPULSE_START,
            RcOpcodes.IMPULSE_PROCESS,
          ),
        ),
    )

    val state = RcPlayerState(document)
    state.seedParticles(define)
    assertEquals(listOf(0f, 10f, 20f), state.particleSnapshot(define.id).map { it[0] })
    repeat(3) { state.forEachParticle(loop) {} }
    assertEquals(listOf(6f, 16f, 26f), state.particleSnapshot(define.id).map { it[0] })
  }

  test("a system stepped in an impulse moves frame by frame") {
    playerTest {
      val document = RcDocumentCodec.decode(captureCanvas(100, 100) { steppingSystem() })
      mainClock.autoAdvance = false
      setContent { RcComposePlayer(document, Modifier.fillMaxSize()) }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      val first = onRoot().captureToImage().toPixelMap()
      repeat(3) {
        mainClock.advanceTimeByFrame()
        waitForIdle()
      }
      val later = onRoot().captureToImage().toPixelMap()
      // Three 4 x 4 squares, each frame further right than the one before.
      assertEquals(48, coloured(first))
      assertEquals(48, coloured(later))
      assertTrue(leftmost(later) > leftmost(first), "${leftmost(first)} -> ${leftmost(later)}")
    }
  }

  /**
   * An expression an impulse's initial values and its process share is worked out again in the
   * process: each frame's update sees that frame's time, not the time the particles were seeded.
   */
  test("a time expression shared by an impulses passes is current in its process") {
    playerTest {
      val document =
        RcDocumentCodec.decode(
          captureCanvas(100, 20) {
            impulse(duration = 100f.rf, start = 0f.rf) {
              val x = RemoteTimeVariables.animationTime * 20f + 10f
              val system = createParticles(1) { listOf(x) }
              process {
                particlesLoop(system, update = listOf(x)) {
                  drawRect(red, RemoteOffset(system[0], 8f.rf), RemoteSize(4f.rf, 4f.rf))
                }
              }
            }
          },
        )
      mainClock.autoAdvance = false
      setContent { RcComposePlayer(document, Modifier.fillMaxSize()) }
      repeat(3) {
        mainClock.advanceTimeByFrame()
        waitForIdle()
      }
      val first = leftmost(onRoot().captureToImage().toPixelMap())
      mainClock.advanceTimeBy(1_000)
      waitForIdle()
      val later = leftmost(onRoot().captureToImage().toPixelMap())
      // 20 px a second.
      assertTrue(later - first in 15..25, "$first -> $later")
    }
  }

  /**
   * The confetti burst: a press stores the animation time; from it, sixty pieces fly up within 70°
   * of vertical, fall back under gravity and spin, in six colours, for 1.6 s.
   */
  test("a press bursts confetti that flies up and is gone") {
    playerTest {
      val document = RcDocumentCodec.decode(captureConfetti(200, 200))
      mainClock.autoAdvance = false
      setContent { RcComposePlayer(document, Modifier.fillMaxSize()) }
      mainClock.advanceTimeBy(100)
      waitForIdle()
      assertEquals(0, coloured(onRoot().captureToImage().toPixelMap()), "nothing before a press")

      onRoot().performTouchInput { down(center) }
      mainClock.advanceTimeBy(300)
      waitForIdle()
      val burst = onRoot().captureToImage().toPixelMap()
      assertTrue(coloured(burst) > 100, "the burst is drawn: ${coloured(burst)} pixels")
      assertTrue(highest(burst) < 150, "pieces have flown up from y = 190: ${highest(burst)}")
      assertTrue(colours(burst) >= 3, "in several colours: ${colours(burst)}")

      mainClock.advanceTimeBy(2_000)
      waitForIdle()
      assertEquals(0, coloured(onRoot().captureToImage().toPixelMap()), "gone after 1.6 s")
    }
  }

  /**
   * Evidence for the pull request, written only when `RC_LAYOUT_EVIDENCE_DIR` is set: the confetti
   * burst 0.15, 0.4, 0.8 and 1.3 s after a press.
   */
  test("write confetti evidence") {
    val directory = System.getenv("RC_LAYOUT_EVIDENCE_DIR")?.let(::File) ?: return@test
    directory.mkdirs()
    val document = RcDocumentCodec.decode(captureConfetti(320, 320))
    runSkikoComposeUiTest(Size(320f, 320f), Density(1f)) {
      mainClock.autoAdvance = false
      setContent { RcComposePlayer(document, Modifier.fillMaxSize()) }
      mainClock.advanceTimeBy(100)
      onRoot().performTouchInput { down(center) }
      var elapsed = 0L
      for (at in listOf(150L, 400L, 800L, 1_300L)) {
        mainClock.advanceTimeBy(at - elapsed)
        elapsed = at
        waitForIdle()
        ImageIO.write(
          onRoot().captureToImage().toAwtImage(),
          "png",
          directory.resolve("confetti-burst-${at}ms.png"),
        )
      }
    }
  }
}

private val red = RemotePaint { color = RemoteColor(Color.Red) }

private fun playerTest(block: SkikoComposeUiTest.() -> Unit) =
  runSkikoComposeUiTest(Size(200f, 200f), Density(1f), block = block)

/** Three particles at x = 0, 10, 20 moving 2 px a frame, defined and stepped in an impulse. */
private fun RemoteDrawScope.steppingSystem() {
  impulse(duration = 100f.rf, start = 0f.rf) {
    val system = createParticles(3) { listOf(index * 10f, 2f.rf) }
    val (x, vx) = system
    process {
      particlesLoop(system, update = listOf(x + vx, vx)) {
        drawRect(red, RemoteOffset(x, 40f.rf), RemoteSize(4f.rf, 4f.rf))
      }
    }
  }
}

private fun captureConfetti(width: Int, height: Int): ByteArray = runBlocking {
  captureCommonRemoteDocument(
    RemoteCreationDisplayInfo(width, height, 160),
    profile = RcEmbeddedPlayerProfile,
  ) {
    val pressedAt = MutableRemoteFloat(-100f)
    RemoteCanvas(
      RemoteModifier.fillMaxSize()
        .onTouchDown(valueChangeAction(pressedAt, max(RemoteTimeVariables.animationTime, 0f))),
    ) {
      confettiBurst(pressedAt)
    }
  }
}

/** Six colours, as red, green and blue lists a piece's colour index looks up. */
private val ConfettiReds = RemoteFloatArray(0.96f, 0.13f, 1f, 0.30f, 0.61f, 1f)
private val ConfettiGreens = RemoteFloatArray(0.26f, 0.59f, 0.76f, 0.69f, 0.15f, 0.34f)
private val ConfettiBlues = RemoteFloatArray(0.21f, 0.95f, 0.03f, 0.31f, 0.69f, 0.70f)

/**
 * A burst of confetti from the bottom centre that starts at [pressedAt] (animation seconds): each
 * piece flies up within 70° of vertical at 250-450 px/s, falls back at 600 px/s², spins, and has
 * one of six colours; after 1.6 s the burst is over. A function of the time since the press: the
 * particles only hold what was drawn for them when the impulse began.
 */
internal fun RemoteDrawScope.confettiBurst(pressedAt: RemoteFloat, pieces: Int = 60) {
  impulse(duration = 1.6f.rf, start = pressedAt) {
    val confetti =
      createParticles(pieces) {
        listOf(
          // Direction, in radians from vertical: ±70°.
          (random() * 140f - 70f) * (Math.PI.toFloat() / 180f),
          // Speed, px/s.
          random() * 200f + 250f,
          // Spin, degrees/s, either way.
          random() * 1440f - 720f,
          // Colour index, 0..5.
          floor(random() * 5.999f),
        )
      }
    val (direction, speed, spin, colour) = confetti
    process {
      particlesLoop(confetti) {
        val t = RemoteTimeVariables.animationTime - pressedAt
        val x = width * 0.5f + sin(direction) * speed * t
        val y = height - 10f + (cos(direction) * speed * -1f) * t + t * t * 300f
        val paint = RemotePaint {
          color =
            RemoteColor.rgb(ConfettiReds[colour], ConfettiGreens[colour], ConfettiBlues[colour])
        }
        rotate(spin * t, RemoteOffset(x, y)) {
          drawRect(paint, RemoteOffset(x - 4f, y - 2.5f), RemoteSize(8f.rf, 5f.rf))
        }
      }
    }
  }
}

private fun coloured(pixels: PixelMap): Int {
  var count = 0
  for (x in 0 until pixels.width) for (y in 0 until pixels.height) {
    if (pixels[x, y].alpha > 0.5f) count++
  }
  return count
}

/** The smallest y that has a coloured pixel, or the height when there is none. */
private fun highest(pixels: PixelMap): Int {
  for (y in 0 until pixels.height) for (x in 0 until pixels.width) {
    if (pixels[x, y].alpha > 0.5f) return y
  }
  return pixels.height
}

/** The smallest x that has a coloured pixel, or the width when there is none. */
private fun leftmost(pixels: PixelMap): Int {
  for (x in 0 until pixels.width) for (y in 0 until pixels.height) {
    if (pixels[x, y].alpha > 0.5f) return x
  }
  return pixels.width
}

/** How many distinct opaque colours there are, rounded to a 1/8 step per channel. */
private fun colours(pixels: PixelMap): Int {
  val seen = mutableSetOf<Int>()
  for (x in 0 until pixels.width) for (y in 0 until pixels.height) {
    val c = pixels[x, y]
    if (c.alpha > 0.99f) {
      seen += ((c.red * 8).toInt() shl 8) or ((c.green * 8).toInt() shl 4) or (c.blue * 8).toInt()
    }
  }
  return seen.size
}
