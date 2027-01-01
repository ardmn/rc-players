@file:Suppress("RestrictedApi")

package ee.schimke.composeai.rccreation.coexistence

import androidx.compose.remote.creation.compose.layout.RemoteBox
import androidx.compose.remote.creation.compose.layout.RemoteCanvas
import androidx.compose.remote.creation.compose.layout.RemoteOffset
import androidx.compose.remote.creation.compose.layout.RemoteRow
import androidx.compose.remote.creation.compose.layout.RemoteSize
import androidx.compose.remote.creation.compose.modifier.RemoteModifier
import androidx.compose.remote.creation.compose.modifier.clickable
import androidx.compose.remote.creation.compose.modifier.fillMaxHeight
import androidx.compose.remote.creation.compose.modifier.fillMaxSize
import androidx.compose.remote.creation.compose.modifier.width
import androidx.compose.remote.creation.compose.shaders.RemoteBrush
import androidx.compose.remote.creation.compose.state.RemoteColor
import androidx.compose.remote.creation.compose.state.RemoteFloat
import androidx.compose.remote.creation.compose.state.RemotePaint
import androidx.compose.remote.creation.compose.state.RemoteTimeVariables
import androidx.compose.remote.creation.compose.state.cos
import androidx.compose.remote.creation.compose.state.rdp
import androidx.compose.remote.creation.compose.state.rf
import androidx.compose.remote.creation.compose.state.sin
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Color
import ee.schimke.composeai.rccreation.androidx.layout.RemoteParticleData
import ee.schimke.composeai.rccreation.androidx.layout.RemoteParticleEmitter
import ee.schimke.composeai.rccreation.androidx.layout.RemoteParticlesState
import ee.schimke.composeai.rccreation.androidx.layout.RemoteTextureAtlas
import ee.schimke.composeai.rccreation.androidx.layout.color
import ee.schimke.composeai.rccreation.androidx.layout.drawMesh2D
import ee.schimke.composeai.rccreation.androidx.layout.drawParticles
import ee.schimke.composeai.rccreation.androidx.layout.particles
import ee.schimke.composeai.rccreation.androidx.shaders.runtimeShader

/** What rc-players adds to creation, on AndroidX's library. [RcExtras] is the same text. */
internal object AndroidxExtras {
  private class Spark : RemoteParticleData() {
    var velocityX by remoteFloat()
    var velocityY by remoteFloat()
    var age by remoteFloat()
  }

  /** Two halves, each a button that sends up its own sparks. */
  @Composable
  fun Bursts() {
    // Named, and first read inside the first burst.
    val accent = remember { RemoteColor.createNamedRemoteColor("accent", 0xFF0044CC.toInt()) }
    RemoteRow(RemoteModifier.fillMaxSize()) {
      Burst(accent)
      Burst(accent)
    }
  }

  @Composable
  private fun Burst(accent: RemoteColor) {
    val state = remember { RemoteParticlesState(maxParticles = 24) { Spark() } }
    val burst = remember {
      state.spawn(12, lifetimeSeconds = 1.5f) { particle, spark ->
        val angle = random(0f, 6.28f)
        particle.centerX = containerSize.width / 2f
        particle.centerY = containerSize.height / 2f
        particle.width = random(16f, 28f)
        particle.height = particle.width / 2f
        particle.spriteIndex = spawnIndex % 2f.rf
        particle.color = RemoteColor.hsv(random(), 0.8f.rf, 0.9f.rf)
        spark.velocityX = cos(angle) * 90f.rf
        spark.velocityY = sin(angle) * 90f.rf
      }
    }
    val atlas = remember {
      RemoteTextureAtlas {
        addSprite(RemoteSize(16.rdp.toPx(), 16.rdp.toPx())) { drawRect(tint) }
        addSprite(RemoteSize(20f.rf, 20f.rf)) {
          drawRect(tint)
          drawRect(
            RemotePaint { color = accent },
            topLeft = RemoteOffset(5f.rf, 5f.rf),
            size = RemoteSize(10f.rf, 10f.rf),
          )
        }
      }
    }
    RemoteBox(
      RemoteModifier.width(150.rdp).fillMaxHeight().clickable(burst).particles(state, atlas) {
        particle,
        spark ->
        spark.age += deltaTime
        spark.velocityY += 120f.rf * deltaTime
        particle.centerX += spark.velocityX * deltaTime
        particle.centerY += spark.velocityY * deltaTime
        particle.rotationDegrees += 180f.rf * deltaTime
        particle.alpha = 1f.rf - spark.age / 1.5f
        val low = particle.centerY.isGreaterThan(containerSize.height - 20f.rf)
        val old = spark.age.isGreaterThan(0.6f.rf)
        val still = spark.velocityX.isLessThan(10f.rf) and !spark.velocityX.isLessThan(0f.rf)
        deactivateIf((low and old) or still)
      },
    )
  }

  /** Rain, between two bars drawn with one paint. */
  @Composable
  fun Rain() {
    val state = remember { RemoteParticlesState(maxParticles = 20) }
    val emitter = remember {
      RemoteParticleEmitter<RemoteParticleData>(particlesPerSecond = 20f) { particle, _ ->
        particle.centerX = random() * containerSize.width
        particle.width = 4f.rf
        particle.height = 14f.rf
        particle.color = RemoteColor(Color.Blue)
      }
    }
    val atlas = remember {
      RemoteTextureAtlas { addSprite(RemoteSize(4f.rf, 14f.rf)) { drawRect(tint) } }
    }
    RemoteCanvas(RemoteModifier.fillMaxSize()) {
      val bar = RemotePaint { color = RemoteColor(Color.Red) }
      drawRect(bar, size = RemoteSize(width, 6f.rf))
      drawParticles(state, atlas, emitter = emitter) { particle, _ ->
        particle.centerY += 140f.rf * deltaTime
        deactivateIf(particle.centerY.isGreaterThan(containerSize.height))
      }
      drawRect(bar, topLeft = RemoteOffset(0f.rf, height - 6f), size = RemoteSize(width, 6f.rf))
    }
  }

  @Composable
  fun Meshes() {
    RemoteCanvas(RemoteModifier.fillMaxSize()) {
      val time = RemoteTimeVariables.animationTime
      drawRect(RemotePaint { color = RemoteColor(Color.Yellow) })
      drawMesh2D(uCount = 6, vCount = 5) {
        xy(u * width / 2f, v * height + sin(u * 6f + time * 2f) * 10f)
        rgb(red = u, green = 0.3f.rf, blue = 1f.rf - v)
      }
      drawMesh2D(uCount = 4, vCount = 3, antialiasWidth = 3f.rf) {
        xy(width / 2f + u * width / 3f, 30f.rf + v * 60f)
        color(Color.Red)
      }
    }
  }

  @Composable
  fun Shader() {
    RemoteCanvas(RemoteModifier.fillMaxSize()) {
      val brush =
        RemoteBrush.runtimeShader(
          Stripes,
          floatUniforms = mapOf("time" to listOf(RemoteTimeVariables.animationTime)),
        )
      drawRect(RemotePaint().apply { with(brush) { applyTo(this@apply, RemoteSize(width, height)) } })
    }
  }

  /** An equation longer than AndroidX's library keeps inline, and within a comparison's 46 words. */
  @Composable
  fun LongEquation() {
    Update { particle, _ -> waves(particle, 8) }
  }

  /** A particle's value through an integer, which no equation can work out. */
  @Composable
  fun ThroughAnInteger() {
    Update { x, _ -> x.toRemoteInt().toRemoteFloat() }
  }

  /** An equation longer than a comparison may have. */
  @Composable
  fun TooLong() {
    Update { particle, _ -> waves(particle, 12) }
  }

  /** Five words for each of [count]. */
  private fun waves(x: RemoteFloat, count: Int) =
    (1..count).fold(x) { wave, i -> sin(wave) * (0.5f + i).rf + (0.1f * i).rf }

  @Composable
  private fun Update(next: (RemoteFloat, RemoteFloat) -> RemoteFloat) {
    val state = RemoteParticlesState(maxParticles = 4)
    val burst =
      state.spawn(4, lifetimeSeconds = 1f) { particle, _ -> particle.centerX = random() }
    val atlas = RemoteTextureAtlas { addSprite { drawRect(tint) } }
    RemoteBox(
      RemoteModifier.fillMaxSize().clickable(burst).particles(state, atlas) { particle, _ ->
        particle.centerX = next(particle.centerX, containerSize.width)
      },
    )
  }

  private const val Stripes =
    "uniform float2 size; uniform float time; half4 main(float2 p) { " +
      "return half4(fract(p.x / size.x * 4.0 + time), p.y / size.y, 0.5, 1.0); }"
}
