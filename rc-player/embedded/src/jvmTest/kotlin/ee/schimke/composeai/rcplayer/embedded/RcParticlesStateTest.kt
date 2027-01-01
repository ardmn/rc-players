@file:OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)

package ee.schimke.composeai.rcplayer.embedded

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.PixelMap
import androidx.compose.ui.graphics.asSkiaBitmap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.click
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.action.valueChangeAction
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.capture.RemotePngImage
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteParticleData
import ee.schimke.composeai.rccreation.compose.layout.RemoteParticleEmitter
import ee.schimke.composeai.rccreation.compose.layout.RemoteParticlesState
import ee.schimke.composeai.rccreation.compose.layout.RemoteSize
import ee.schimke.composeai.rccreation.compose.layout.RemoteTextureAtlas
import ee.schimke.composeai.rccreation.compose.layout.particles
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.cos
import ee.schimke.composeai.rccreation.compose.state.floor
import ee.schimke.composeai.rccreation.compose.state.lerp
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.ri
import ee.schimke.composeai.rccreation.compose.state.sin
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcParticleCompare
import ee.schimke.composeai.rcplayer.protocol.RcParticleDefine
import kotlin.math.hypot
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.Image

/**
 * Compose Foundation's particle API written into a document (`RemoteParticlesState`,
 * `RemoteModifier.particles`) and played by the CMP player on a 200 x 200 surface.
 */
val RcParticlesStateTest by testSuite {
  test("a burst appears at the action, moves by the frame time and ends") {
    play({
      val state = RemoteParticlesState(maxParticles = 3) { Moving() }
      val burst =
        state.spawn(3, lifetimeSeconds = 1f) { particle, data ->
          particle.centerX = 5f.rf
          particle.centerY = spawnIndex * 40f + 40f
          particle.width = 10f.rf
          particle.height = 10f.rf
          data.velocityX = 100f.rf
        }
      RemoteBox(
        RemoteModifier.fillMaxSize().clickable(burst).particles(state, square) { particle, data ->
          particle.centerX += data.velocityX * deltaTime
        },
      )
    }) {
      // Long idle: the player draws no frames, and has only an old time when the action runs.
      advance(20_000)
      assertEquals(0, white(), "nothing before the action")
      onRoot().performTouchInput { click() }
      advance(300)
      val first = pixels()
      assertEquals(300, first.white(), "three 10 x 10 squares")
      advance(500)
      val later = pixels()
      val moved = later.left() - first.left()
      assertTrue(moved in 48..52, "100 px a second for half a second: $moved")
      advance(500)
      assertEquals(0, white(), "gone after its lifetime")
    }
  }

  test("runs of a burst overlap while there is room, and then wait") {
    play({
      val state = RemoteParticlesState(maxParticles = 2)
      val burst =
        state.spawn(1, lifetimeSeconds = 1f) { particle, _ ->
          particle.centerX = 20f.rf
          particle.centerY = 5f.rf
          particle.width = 10f.rf
          particle.height = 10f.rf
        }
      RemoteBox(
        RemoteModifier.fillMaxSize().clickable(burst).particles(state, square) { particle, _ ->
          particle.centerY += 100f.rf * deltaTime
        },
      )
    }) {
      repeat(3) {
        advance(300)
        onRoot().performTouchInput { click() }
      }
      advance(100)
      assertEquals(200, white(), "two of the three have room")
      advance(400)
      assertEquals(100, white(), "the first has ended")
      onRoot().performTouchInput { click() }
      advance(100)
      assertEquals(200, white(), "and leaves room for another")
    }
  }

  test("a burst made after the component that draws it is spawned too") {
    play({
      val state = RemoteParticlesState(maxParticles = 1)
      RemoteBox(RemoteModifier.fillMaxSize().particles(state, square) { _, _ -> })
      RemoteBox(
        RemoteModifier.fillMaxSize()
          .clickable(
            state.spawn(1, lifetimeSeconds = 1f) { particle, _ ->
              particle.centerX = 50f.rf
              particle.centerY = 50f.rf
              particle.width = 10f.rf
              particle.height = 10f.rf
            },
          ),
      )
    }) {
      onRoot().performTouchInput { click() }
      advance(100)
      assertEquals(100, white())
    }
  }

  /** At 20 a second and living half a second, ten are alive; without an end the 40 places fill. */
  for (seconds in listOf(1, 3, 5)) {
    test("an emitter keeps its rate and reuses what is deactivated, after $seconds s") {
      play({
        val state = RemoteParticlesState(maxParticles = 40) { Aging() }
        val emitter =
          RemoteParticleEmitter<Aging>(particlesPerSecond = 20f) { particle, _ ->
            particle.centerX = (spawnIndex % 10f.rf) * 20f + 10f
            particle.centerY = floor(spawnIndex / 10f) * 20f + 10f
            particle.width = 10f.rf
            particle.height = 10f.rf
          }
        RemoteBox(
          RemoteModifier.fillMaxSize().particles(state, square, emitter = emitter) { _, data ->
            data.age += deltaTime
            deactivateIf(data.age.isGreaterThan(0.5f.rf))
          },
        )
      }) {
        advance(seconds * 1_000L)
        assertTrue(white() / 100 in 9..11, "${white() / 100.0}")
      }
    }
  }

  test("an emitter's particles outlive the frames a player updates an idle one for") {
    play({
      val state = RemoteParticlesState(maxParticles = 100)
      // Place 99's first turn is after 100 seconds, 6,000 frames.
      val emitter =
        RemoteParticleEmitter<RemoteParticleData>(particlesPerSecond = 1f) { particle, _ ->
          particle.centerX = (spawnIndex % 10f.rf) * 20f + 10f
          particle.centerY = floor(spawnIndex / 10f) * 20f + 10f
          particle.width = 10f.rf
          particle.height = 10f.rf
        }
      RemoteBox(
        RemoteModifier.fillMaxSize().particles(state, square, emitter = emitter) { _, _ -> },
      )
    }) {
      advance(101_000)
      assertEquals(100, white() / 100)
    }
  }

  /** 3,600 frames are a minute. */
  test("a particle that lives for over a minute still moves and ends") {
    play({
      val state = RemoteParticlesState(maxParticles = 1) { Aging() }
      val burst =
        state.spawn(1, lifetimeSeconds = 100f) { particle, _ ->
          particle.centerX = 10f.rf
          particle.centerY = 50f.rf
          particle.width = 10f.rf
          particle.height = 10f.rf
        }
      RemoteBox(
        RemoteModifier.fillMaxSize().clickable(burst).particles(state, square) { particle, data ->
          data.age += deltaTime
          particle.centerX += 2f.rf * deltaTime
          deactivateIf(data.age.isGreaterThan(75f.rf))
        },
      )
    }) {
      onRoot().performTouchInput { click() }
      advance(65_000)
      val left = pixels().left()
      advance(5_000)
      assertTrue(pixels().left() - left in 9..11, "2 px a second: ${pixels().left() - left}")
      advance(10_000)
      assertEquals(0, white(), "deactivated")
    }
  }

  test("an emitter's intensity stops it, and what it spawned finishes") {
    play({
      val state = RemoteParticlesState(maxParticles = 40) { Aging() }
      val intensity = MutableRemoteFloat(1f)
      val emitter =
        RemoteParticleEmitter<Aging>(particlesPerSecond = 40f, intensity) { particle, _ ->
          particle.centerX = random(20f, 180f)
          particle.centerY = random(20f, 180f)
          particle.width = 10f.rf
          particle.height = 10f.rf
        }
      RemoteBox(
        RemoteModifier.fillMaxSize()
          .clickable(
            valueChangeAction(intensity, 0f.rf),
          )
          .particles(state, square, emitter = emitter) { _, data ->
            data.age += deltaTime
            deactivateIf(data.age.isGreaterThan(0.5f.rf))
          },
      )
    }) {
      advance(1_000)
      assertTrue(white() > 500)
      onRoot().performTouchInput { click() }
      advance(100)
      assertTrue(white() > 300, "those there are still there")
      advance(600)
      assertEquals(0, white())
    }
  }

  /** One random angle used by both velocities puts every particle on one circle. */
  test("a random number is the same wherever a spawn block uses it") {
    play({
      val state = RemoteParticlesState(maxParticles = 60) { Moving() }
      val burst =
        state.spawn(60, lifetimeSeconds = 2f) { particle, data ->
          val angle = random(0f, 6.28f)
          particle.centerX = containerSize.width / 2f
          particle.centerY = containerSize.height / 2f
          particle.width = 4f.rf
          particle.height = 4f.rf
          data.velocityX = cos(angle) * 80f
          data.velocityY = sin(angle) * 80f
        }
      RemoteBox(
        RemoteModifier.fillMaxSize().clickable(burst).particles(state, square) { particle, data ->
          particle.centerX += data.velocityX * deltaTime
          particle.centerY += data.velocityY * deltaTime
        },
      )
    }) {
      onRoot().performTouchInput { click() }
      advance(1_000)
      val map = pixels()
      val radii = map.whitePixels().map { hypot(it.x - 100f, it.y - 100f) }
      assertTrue(radii.size > 400, "spread around the circle: ${radii.size}")
      assertTrue(radii.max() - radii.min() < 8f, "${radii.min()}..${radii.max()}")
      val quarters = map.whitePixels().groupBy { (it.x > 100f) to (it.y > 100f) }
      assertEquals(4, quarters.size)
    }
  }

  test("colour, alpha, size and sprite are each particle's own") {
    play({
      val state = RemoteParticlesState(maxParticles = 4) { Aging() }
      val atlas = RemoteTextureAtlas {
        addSprite(RemoteSize(10f.rf, 10f.rf)) { drawRect(tint) }
        addSprite(RemoteSize(10f.rf, 10f.rf)) {
          drawRect(tint, size = RemoteSize(width / 2f, height))
        }
      }
      val burst =
        state.spawn(4, lifetimeSeconds = 2f) { particle, _ ->
          particle.centerX = spawnIndex * 40f + 20f
          particle.centerY = 20f.rf
          particle.width = spawnIndex * 4f + 8f
          particle.height = 20f.rf
          particle.spriteIndex = spawnIndex % 2f.rf
          particle.color = RemoteColor.hsv(spawnIndex % 3f.rf / 3f, 1f.rf, 1f.rf)
        }
      RemoteBox(
        RemoteModifier.fillMaxSize().clickable(burst).particles(state, atlas) { particle, data ->
          data.age += deltaTime
          particle.color = lerp(particle.color, RemoteColor(Color.White), floor(data.age))
          particle.alpha = data.age.isGreaterThan(1.5f.rf).select(0.5f.rf, 1f.rf)
        },
      )
    }) {
      onRoot().performTouchInput { click() }
      advance(500)
      val map = pixels()
      assertEquals(Color.Red, map[20, 20])
      assertEquals(Color.Green, map[58, 20])
      assertEquals(Color.Red, map[132, 20], "the left half of the second sprite")
      assertEquals(Color.Transparent, map[145, 20])
      assertEquals(
        listOf(8, 6, 16, 10),
        (0 until 4).map { map.widthAt(20, it * 40 until it * 40 + 40) },
      )
      advance(700)
      assertEquals(Color.White, pixels()[20, 20])
      advance(500)
      assertEquals(0.5f, pixels()[20, 20].alpha, 0.01f)
    }
  }

  test("an image has the particle's color, and its alpha once") {
    play({
      val white =
        ImageBitmap(8, 8).also {
          Canvas(it).drawRect(0f, 0f, 8f, 8f, Paint().apply { color = Color.White })
        }
      val png =
        checkNotNull(
            Image.makeFromBitmap(white.asSkiaBitmap()).encodeToData(EncodedImageFormat.PNG),
          )
          .bytes
      val atlas = RemoteTextureAtlas { addImage(RemoteImageBitmap(RemotePngImage(png, 8, 8))) }
      val state = RemoteParticlesState(maxParticles = 1)
      val burst =
        state.spawn(1, lifetimeSeconds = 2f) { particle, _ ->
          particle.centerX = 50f.rf
          particle.centerY = 50f.rf
          particle.width = 20f.rf
          particle.height = 20f.rf
          particle.alpha = 0.5f.rf
          particle.color = RemoteColor(Color.Green)
        }
      RemoteBox(
        RemoteModifier.fillMaxSize().clickable(burst).particles(state, atlas) { _, _ -> },
      )
    }) {
      onRoot().performTouchInput { click() }
      advance(300)
      val pixel = pixels()[50, 50]
      assertEquals(0.5f, pixel.alpha, 0.02f)
      assertEquals(Color.Green, pixel.copy(alpha = 1f))
    }
  }

  test("a condition of several comparisons is each particle's own") {
    play({
      val state = RemoteParticlesState(maxParticles = 4)
      val burst =
        state.spawn(4, lifetimeSeconds = 2f) { particle, _ ->
          particle.centerX = spawnIndex * 40f + 20f
          particle.centerY = 20f.rf
          particle.width = 10f.rf
          particle.height = 10f.rf
        }
      RemoteBox(
        RemoteModifier.fillMaxSize().clickable(burst).particles(state, square) { particle, _ ->
          val middle =
            particle.centerX.isGreaterThan(40f.rf) and particle.centerX.isLessThan(120f.rf)
          particle.centerY = middle.select(100f.rf, 20f.rf)
          particle.height = (!middle).select(20f.rf, 10f.rf)
          deactivateIf(
            particle.centerX.isGreaterThan(130f.rf) or particle.centerX.isLessThan(10f.rf),
          )
        },
      )
    }) {
      onRoot().performTouchInput { click() }
      advance(300)
      val map = pixels()
      assertEquals(Color.White, map[20, 28])
      assertEquals(Color.White, map[60, 100])
      assertEquals(Color.White, map[100, 100])
      assertEquals(400, map.white())
    }
  }

  test("a value the player can't work out for each particle is refused") {
    val failure =
      assertFailsWith<IllegalArgumentException> {
        capture {
          val state = RemoteParticlesState(maxParticles = 4)
          val emitter =
            RemoteParticleEmitter<RemoteParticleData>(4f) { particle, _ ->
              particle.centerX = random()
            }
          RemoteBox(
            RemoteModifier.fillMaxSize().particles(state, square, emitter = emitter) { particle, _
              ->
              particle.centerX = (particle.centerX.toRemoteInt() + 1.ri).toRemoteFloat()
            },
          )
        }
      }
    assertTrue("for each particle" in failure.message.orEmpty(), failure.message)
  }

  test("only the numbers that differ or change are kept for each particle") {
    val state = RemoteParticlesState(maxParticles = 8) { Moving() }
    val emitter =
      RemoteParticleEmitter<Moving>(particlesPerSecond = 4f) { particle, data ->
        particle.centerX = random() * containerSize.width
        particle.width = 8f.rf
        particle.height = 8f.rf
        data.velocityY = 40f.rf
      }
    val operations =
      RcDocumentCodec.decode(
          capture {
            RemoteBox(
              RemoteModifier.fillMaxSize().particles(state, square, emitter = emitter) {
                particle,
                data ->
                particle.centerY += data.velocityY * deltaTime
              },
            )
          },
        )
        .operations
    // The index, whether it is alive, its seed, centerX and centerY.
    val system = operations.filterIsInstance<RcParticleDefine>().single { it.particleCount == 8 }
    assertEquals(5, system.variableIds.size)
    // To update, to spawn and to draw.
    assertEquals(
      listOf(system.id),
      operations.filterIsInstance<RcParticleCompare>().map { it.id }.distinct(),
    )
    assertEquals(3, operations.filterIsInstance<RcParticleCompare>().size)
  }

  test("a burst larger than the state, or without an end, is refused") {
    val state = RemoteParticlesState(maxParticles = 8)
    assertFailsWith<IllegalArgumentException> { state.spawn(9, 1f) { _, _ -> } }
    assertFailsWith<IllegalArgumentException> { state.spawn(8, 0f) { _, _ -> } }
    assertFailsWith<IllegalArgumentException> { RemoteParticlesState(0) }
  }
}

private class Moving : RemoteParticleData() {
  var velocityX by remoteFloat()
  var velocityY by remoteFloat()
}

private class Aging : RemoteParticleData() {
  var age by remoteFloat()
}

private val square = RemoteTextureAtlas { addSprite { drawRect(tint) } }

private fun capture(content: @RemoteComposable @Composable () -> Unit) = runBlocking {
  captureCommonRemoteDocument(
    RemoteCreationDisplayInfo(200, 200, 160),
    profile = RcEmbeddedPlayerProfile,
    content = content,
  )
}

private fun play(
  content: @RemoteComposable @Composable () -> Unit,
  block: SkikoComposeUiTest.() -> Unit,
) {
  val document = RcDocumentCodec.decode(capture(content))
  runSkikoComposeUiTest(Size(200f, 200f), Density(1f)) {
    mainClock.autoAdvance = false
    setContent { RcComposePlayer(document, Modifier.fillMaxSize()) }
    advance(100)
    block()
  }
}

private fun SkikoComposeUiTest.advance(millis: Long) {
  mainClock.advanceTimeBy(millis)
  waitForIdle()
}

private fun SkikoComposeUiTest.pixels(): PixelMap = onRoot().captureToImage().toPixelMap()

private fun SkikoComposeUiTest.white(): Int = pixels().white()

private fun PixelMap.whitePixels(): List<Offset> = buildList {
  for (x in 0 until width) for (y in 0 until height) {
    if (this@whitePixels[x, y].alpha > 0.5f) add(Offset(x + 0.5f, y + 0.5f))
  }
}

private fun PixelMap.white(): Int = whitePixels().size

private fun PixelMap.left(): Int = whitePixels().minOf { it.x }.toInt()

private fun PixelMap.widthAt(y: Int, columns: IntRange): Int = columns.count {
  this[it, y].alpha > 0.5f
}
