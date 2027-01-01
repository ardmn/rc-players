package ee.schimke.composeai.rcsamples

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.window.singleWindowApplication
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensity
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensityBehavior
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteParticleData
import ee.schimke.composeai.rccreation.compose.layout.RemoteParticleEmitter
import ee.schimke.composeai.rccreation.compose.layout.RemoteParticlesState
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.layout.RemoteTextureAtlas
import ee.schimke.composeai.rccreation.compose.layout.particles
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.height
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.modifier.width
import ee.schimke.composeai.rccreation.compose.state.RemoteBlendMode
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemoteDp
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.cos
import ee.schimke.composeai.rccreation.compose.state.lerp
import ee.schimke.composeai.rccreation.compose.state.rc
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rccreation.compose.state.rsp
import ee.schimke.composeai.rccreation.compose.state.sin
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import kotlinx.coroutines.runBlocking

// Particles as in Compose Foundation (`Modifier.particles`), written into a document: snow that
// settles on a card, a fire, and fireworks at a tap. The player moves them; no app code runs.
// ./gradlew :rc-feature-samples:run -Psample=Particles

private val CardLeft = 110.rdp
private val CardTop = 220.rdp
private val CardWidth = 210.rdp

/** Particles move in pixels, of whatever screen shows the document. */
private fun RemoteDp.toHostPx() = toPx(RemoteDensity.Host)

private fun RemoteFloat.dpToPx() = RemoteDp(this).toHostPx()

// 1. What a particle is drawn as. The tint is the particle's color and alpha.

private val dots = RemoteTextureAtlas { addSprite { drawOval(tint) } }

// 2. Snow: an emitter spawns flakes all the time. What a flake keeps besides its place and size is
// its own data.

private class Flake : RemoteParticleData() {
  var speed by remoteFloat()
  var settlesAt by remoteFloat()
  var rested by remoteFloat()
}

private fun RemoteModifier.snow(): RemoteModifier {
  val falling =
    RemoteParticleEmitter<Flake>(particlesPerSecond = 32f) { flake, data ->
      val size = random(3f, 6f).dpToPx()
      flake.centerX = random() * containerSize.width
      flake.centerY = (-6).rdp.toHostPx()
      flake.width = size
      flake.height = size
      data.speed = random(45f, 80f).dpToPx()
      val overCard =
        flake.centerX.isGreaterThan(CardLeft.toHostPx()) and
          flake.centerX.isLessThan((CardLeft + CardWidth).toHostPx())
      // Flakes don't know of each other, so each settles somewhere in the layer.
      data.settlesAt =
        overCard.select(CardTop.toHostPx(), containerSize.height) - random(0f, 5f).dpToPx()
    }
  return particles(RemoteParticlesState(400) { Flake() }, dots, emitter = falling) { flake, data ->
    val settled = flake.centerY.isGreaterThan(data.settlesAt)
    flake.centerY += settled.select(0f.rf, data.speed * deltaTime)
    data.rested += settled.select(deltaTime, 0f.rf)
    flake.alpha = 6f.rf - data.rested
    deactivateIf(data.rested.isGreaterThan(6f.rf))
  }
}

// 3. Fire: the colors add up where flames overlap, and each cools down as it rises.

private class Flame : RemoteParticleData() {
  var age by remoteFloat()
  var sway by remoteFloat()
}

private fun RemoteModifier.fire(): RemoteModifier {
  val burning =
    RemoteParticleEmitter<Flame>(particlesPerSecond = 70f) { flame, data ->
      flame.centerX = random(34f, 66f).dpToPx()
      flame.centerY = containerSize.height - 24.rdp.toHostPx()
      data.sway = random(-14f, 14f).dpToPx()
    }
  return particles(
    RemoteParticlesState(80) { Flame() },
    dots,
    blendMode = RemoteBlendMode.Plus,
    emitter = burning,
  ) { flame, data ->
    data.age += deltaTime
    flame.centerX += data.sway * deltaTime
    flame.centerY -= 80.rdp.toHostPx() * deltaTime
    flame.width = (26f.rf - data.age * 22f).dpToPx()
    flame.height = flame.width
    flame.color = lerp(Color(0xFFFF9800).rc, Color(0xFFD50000).rc, data.age)
    flame.alpha = (1f.rf - data.age) * 0.3f
    deactivateIf(data.age.isGreaterThan(1f.rf))
  }
}

// 4. Fireworks: `spawn` is the action a tap runs.

private class Spark : RemoteParticleData() {
  var velocityX by remoteFloat()
  var velocityY by remoteFloat()
  var age by remoteFloat()
}

private fun RemoteModifier.fireworks(): RemoteModifier {
  val state = RemoteParticlesState(maxParticles = 240) { Spark() }
  val burst =
    state.spawn(particleCount = 80, lifetimeSeconds = 1.5f) { spark, data ->
      val angle = random(0f, 6.283f)
      val speed = random(40f, 190f).dpToPx()
      spark.centerX = containerSize.width / 2f
      spark.centerY = 100.rdp.toHostPx()
      spark.width = 5.rdp.toHostPx()
      spark.height = 5.rdp.toHostPx()
      spark.color = RemoteColor.hsv(random(), 0.6f.rf, 1f.rf)
      data.velocityX = cos(angle) * speed
      data.velocityY = sin(angle) * speed
    }
  return clickable(burst).particles(state, dots) { spark, data ->
    data.velocityY += 120.rdp.toHostPx() * deltaTime
    spark.centerX += data.velocityX * deltaTime
    spark.centerY += data.velocityY * deltaTime
    data.age += deltaTime
    spark.alpha = (1.5f.rf - data.age) * 2f
  }
}

// 5. The document, and the player that shows it.

@Composable
@RemoteComposable
private fun WinterNight() {
  RemoteBox(
    RemoteModifier.fillMaxSize().background(Color(0xFF101A33).rc).fireworks().fire().snow(),
  ) {
    RemoteBox(RemoteModifier.padding(start = CardLeft, top = CardTop)) {
      RemoteBox(
        RemoteModifier.width(CardWidth)
          .height(72.rdp)
          .background(Color(0xFF35508C).rc)
          .padding(16.rdp),
      ) {
        RemoteText("Happy new year".rs, color = Color.White.rc, fontSize = 20.rsp)
      }
    }
  }
}

@Composable
fun Particles() {
  val document = remember {
    runBlocking {
      captureCommonRemoteDocument(
        RemoteCreationDisplayInfo(360, 360, 160, densityBehavior = RemoteDensityBehavior.Dp),
      ) {
        WinterNight()
      }
    }
  }
  RcComposePlayer(document, Modifier.fillMaxSize())
}

fun main() = singleWindowApplication(title = "Particles") { Particles() }
