package ee.schimke.composeai.rcplayer.aot.sample

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import ee.schimke.composeai.rcplayer.aot.sample.lottie.compose.LocalRcAotAnimationClock
import ee.schimke.composeai.rcplayer.aot.sample.lottie.compose.RcAotDocuments as ComposeLottie
import ee.schimke.composeai.rcplayer.aot.sample.lottie.player.RcAotDocuments as PlayerLottie
import ee.schimke.composeai.rcplayer.compose.LocalRcAnimationClock
import ee.schimke.composeai.rcplayer.compose.RcAnimationClock
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.Image
import org.jetbrains.skia.Paint
import org.jetbrains.skia.Surface

/**
 * Lottie animations compiled to `.rc` by Horologist's Lottie compiler (`fixtures/lottie/`) play
 * through both ahead-of-time modes: the compose mode draws what the player draws at each point of
 * the animation, and the animation moves.
 */
class RcAotLottieTest {
  private val size = 200
  private val times = listOf(0f, 0.25f, 0.5f, 1f, 1.5f)

  @Test
  fun bothModesCompiledEveryLottieFixture() {
    val fixtures =
      File("fixtures/lottie").listFiles { f -> f.extension == "rc" }!!.map { it.name }.toSet()
    assertEquals(fixtures, PlayerLottie.players.keys)
    assertEquals(fixtures, ComposeLottie.players.keys)
  }

  @Test
  fun composeModeDrawsWhatThePlayerDrawsAtEachTime() {
    val strips = ArrayList<Pair<List<Image>, List<Image>>>()
    for (name in PlayerLottie.players.keys.sorted()) {
      val player = times.map { t -> renderPlayer(name, t) }
      val direct = times.map { t -> renderDirect(name, t) }
      strips += player to direct
      times.indices.forEach { i ->
        val differing = RcAotCompare.differing(player[i], direct[i])
        assertTrue(differing < 1.0, "$name at ${times[i]}s: $differing% of pixels differ")
      }
      val moved = times.indices.drop(1).maxOf { RcAotCompare.differing(direct[0], direct[it]) }
      assertTrue(moved > 1.0, "$name does not animate: at most $moved% of pixels change")
    }
    File("build/compare").apply { mkdirs() }.resolve("lottie.png").writeBytes(contactSheet(strips))
  }

  private fun renderPlayer(name: String, seconds: Float): Image =
    RcAotCompare.render(size, size) {
      CompositionLocalProvider(LocalRcAnimationClock provides RcAnimationClock { seconds }) {
        PlayerLottie.players.getValue(name)(Modifier.fillMaxSize())
      }
    }

  private fun renderDirect(name: String, seconds: Float): Image =
    RcAotCompare.render(size, size) {
      CompositionLocalProvider(LocalRcAotAnimationClock provides { seconds }) {
        ComposeLottie.players.getValue(name)(Modifier.fillMaxSize())
      }
    }

  /** One row per document: the player's frames, then the compose mode's, at [times]. */
  private fun contactSheet(rows: List<Pair<List<Image>, List<Image>>>): ByteArray {
    val gap = 8
    val columns = times.size * 2
    val surface =
      Surface.makeRasterN32Premul(columns * (size + gap) + gap, rows.size * (size + gap) + gap)
    surface.canvas.clear(0xffff00ff.toInt())
    rows.forEachIndexed { row, (player, direct) ->
      (player + direct).forEachIndexed { column, image ->
        val x = gap + column * (size + gap) + if (column >= times.size) gap else 0
        surface.canvas.drawImage(image, x.toFloat(), (gap + row * (size + gap)).toFloat(), Paint())
      }
    }
    return surface.makeImageSnapshot().encodeToData(EncodedImageFormat.PNG)!!.bytes
  }
}
