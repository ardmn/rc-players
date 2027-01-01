@file:Suppress("RestrictedApiAndroidX")

package ee.schimke.composeai.rcplayer.compat

import androidx.compose.remote.core.CoreDocument
import androidx.compose.remote.core.RemoteComposeBuffer
import androidx.compose.remote.core.RemoteComposeState
import androidx.compose.remote.core.RemoteContext
import androidx.compose.remote.core.operations.Theme
import androidx.compose.runtime.Composable
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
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
import ee.schimke.composeai.rccreation.compose.state.rf
import java.io.ByteArrayInputStream
import kotlin.math.abs
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking

/** `RemoteParticlesState` in AndroidX's own player, frame by frame. */
val RemoteParticlesStateTest by testSuite {
  test("a burst spawns at a tap, moves, and is gone one by one") {
    val player = AndroidxFrames {
      val state = RemoteParticlesState(maxParticles = 4) { Falling() }
      val burst =
        state.spawn(4, lifetimeSeconds = 2f) { particle, data ->
          particle.centerX = spawnIndex * 40f + 20f
          particle.centerY = 50f.rf
          particle.width = 10f.rf
          particle.height = 10f.rf
          data.speed = spawnIndex * 20f + 40f
        }
      RemoteBox(
        RemoteModifier.fillMaxSize().clickable(burst).particles(state, square) { particle, data ->
          particle.centerY += data.speed * deltaTime
          deactivateIf(particle.centerY.isGreaterThan(99f.rf))
        },
      )
    }

    player.play(seconds = 1f)
    assertEquals(emptyList(), player.drawn, "before the tap")

    player.tap()
    player.play(seconds = 0.25f)
    val early = player.drawn
    assertEquals(listOf(20f, 60f, 100f, 140f), early.map { it.first })
    early.forEachIndexed { index, (_, y) -> assertNear(50f + (40f + index * 20f) * 0.2f, y, 5f) }

    player.play(seconds = 0.5f)
    assertEquals(listOf(20f, 60f), player.drawn.map { it.first }, "the fast ones have landed")

    player.play(seconds = 2f)
    assertEquals(emptyList(), player.drawn)

    // Idle for a while: the action must not take the time of the last frame drawn.
    player.skip(seconds = 30f)
    player.tap()
    player.play(seconds = 0.25f)
    assertEquals(4, player.drawn.size, "a second burst")
  }

  test("an emitter spawns at its rate and reuses its places") {
    val player = AndroidxFrames {
      val state = RemoteParticlesState(maxParticles = 10)
      val emitter =
        RemoteParticleEmitter<RemoteParticleData>(particlesPerSecond = 10f) { particle, _ ->
          particle.centerX = 0f.rf
          particle.centerY = random() * containerSize.height
          particle.width = 10f.rf
          particle.height = 10f.rf
        }
      RemoteBox(
        RemoteModifier.fillMaxSize().particles(state, square, emitter = emitter) { particle, _ ->
          particle.centerX += 100f.rf * deltaTime
          deactivateIf(particle.centerX.isGreaterThan(80f.rf))
        },
      )
    }

    player.play(seconds = 0.55f)
    assertEquals(5, player.drawn.size)
    player.play(seconds = 3f)
    assertTrue(player.drawn.size in 7..9, "eight tenths of a second of them: ${player.drawn}")
    assertTrue(player.drawn.map { it.second }.distinct().size > 6, "each has its own height")
  }
}

private class Falling : RemoteParticleData() {
  var speed by remoteFloat()
}

private val square = RemoteTextureAtlas {
  addSprite(RemoteSize(20f.rf, 20f.rf)) { drawRect(tint) }
}

private fun assertNear(expected: Float, actual: Float, tolerance: Float) =
  assertTrue(abs(expected - actual) <= tolerance, "expected about $expected, was $actual")

/** A document played by AndroidX's core at 60 frames a second, as its view does it. */
private class AndroidxFrames(content: @RemoteComposable @Composable () -> Unit) {
  /** The center of each rectangle the last frame drew. */
  val drawn: List<Pair<Float, Float>>
    get() = canvas.centers

  private val context = StateContext(RemoteComposeState())
  private val canvas = MatrixPaintContext(context)
  private val document = CoreDocument()
  private var time = 0f

  init {
    val bytes = runBlocking {
      captureCommonRemoteDocument(
        RemoteCreationDisplayInfo(200, 200, 160),
        content = content,
      )
    }
    context.mWidth = 200f
    context.mHeight = 200f
    context.setPaintContext(canvas)
    document.initFromBuffer(RemoteComposeBuffer.fromInputStream(ByteArrayInputStream(bytes)))
    document.initializeContext(context)
    frame(0f)
  }

  fun play(seconds: Float) = repeat((seconds * 60).toInt()) { frame(1 / 60f) }

  /** Time in which the player draws nothing. */
  fun skip(seconds: Float) {
    time += seconds
  }

  fun tap() = document.onClick(context, 100f, 100f)

  private fun frame(delta: Float) {
    time += delta
    context.setAnimationTime(time)
    context.loadFloat(RemoteContext.ID_ANIMATION_TIME, time)
    context.loadFloat(RemoteContext.ID_ANIMATION_DELTA_TIME, delta)
    canvas.centers.clear()
    document.paint(context, Theme.UNSPECIFIED)
  }
}

private class MatrixPaintContext(context: RemoteContext) : RecordingPaintContext(context) {
  val centers = mutableListOf<Pair<Float, Float>>()
  private var matrix = Matrix()
  private val saved = ArrayDeque<Matrix>()

  override fun drawRect(left: Float, top: Float, right: Float, bottom: Float) {
    centers +=
      (matrix.x + matrix.scaleX * (left + right) / 2) to
        (matrix.y + matrix.scaleY * (top + bottom) / 2)
  }

  override fun matrixSave() = saved.addLast(matrix)

  override fun matrixRestore() {
    matrix = saved.removeLast()
  }

  override fun matrixTranslate(translateX: Float, translateY: Float) {
    matrix =
      matrix.copy(
        x = matrix.x + matrix.scaleX * translateX,
        y = matrix.y + matrix.scaleY * translateY,
      )
  }

  override fun matrixScale(scaleX: Float, scaleY: Float, centerX: Float, centerY: Float) {
    if (!centerX.isNaN()) matrixTranslate(centerX, centerY)
    matrix = matrix.copy(scaleX = matrix.scaleX * scaleX, scaleY = matrix.scaleY * scaleY)
    if (!centerX.isNaN()) matrixTranslate(-centerX, -centerY)
  }

  private data class Matrix(
    val x: Float = 0f,
    val y: Float = 0f,
    val scaleX: Float = 1f,
    val scaleY: Float = 1f,
  )
}
