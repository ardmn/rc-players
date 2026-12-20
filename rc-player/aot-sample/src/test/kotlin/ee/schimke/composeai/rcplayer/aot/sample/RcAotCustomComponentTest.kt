package ee.schimke.composeai.rcplayer.aot.sample

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import ee.schimke.composeai.rcplayer.aot.sample.custom.direct.CustomComponentRc as DirectCustom
import ee.schimke.composeai.rcplayer.aot.sample.custom.player.CustomComponentRc as PlayerCustom
import ee.schimke.composeai.rcplayer.aot.sample.custom.player.CustomComponentRcDocument
import ee.schimke.composeai.rcplayer.compose.RcCustomComponentRegistry
import java.io.File
import kotlin.test.Test
import kotlin.test.assertTrue

/**
 * One host renderer, written once, draws the fixture's custom components through the compiled
 * player and through the direct Compose output alike: the properties each mode hands the renderer
 * and the remote children it places are the same.
 */
class RcAotCustomComponentTest {
  private val width = CustomComponentRcDocument.WIDTH
  private val height = CustomComponentRcDocument.HEIGHT

  @Test
  fun bothModesDrawTheSameHostRenderer() {
    val player =
      RcAotCompare.render(width, height) {
        PlayerCustom(
          Modifier.fillMaxSize(),
          customComponents =
            RcCustomComponentRegistry(
              CustomComponentRcDocument.Components.SAMPLE_CARD to
                { c, modifier ->
                  Card(
                    c.text(TITLE),
                    c.float(VALUE),
                    c.color(COLOR),
                    c.integer(COUNT),
                    modifier,
                  ) {
                    c.Children()
                  }
                },
              CustomComponentRcDocument.Components.SAMPLE_BADGE to
                { c, modifier ->
                  Badge(c.text(TITLE), modifier)
                },
            ),
        )
      }
    val direct =
      RcAotCompare.render(width, height) {
        DirectCustom(
          Modifier.fillMaxSize(),
          card = { c, modifier ->
            Card(c.text(TITLE), c.float(VALUE), c.color(COLOR), c.integer(COUNT), modifier) {
              c.Children()
            }
          },
          badge = { c, modifier -> Badge(c.text(TITLE), modifier) },
        )
      }
    val unregistered = RcAotCompare.render(width, height) { DirectCustom(Modifier.fillMaxSize()) }
    // The renderer drew something, so the comparison below compares more than two blank frames.
    assertTrue(RcAotCompare.differing(direct, unregistered) > 10.0)
    // Player on the left, direct on the right: build/compare/custom-component.png.
    File("build/compare")
      .apply { mkdirs() }
      .resolve("custom-component.png")
      .writeBytes(RcAotCompare.sideBySide(player, direct))
    val differing = RcAotCompare.differing(player, direct)
    assertTrue(differing < 1.0, "the modes draw the same renderer differently: $differing%")
  }

  @Composable
  private fun Card(
    title: String,
    value: Float,
    color: Int,
    count: Int,
    modifier: Modifier,
    children: @Composable () -> Unit,
  ) {
    Column(modifier.background(Color(color))) {
      Row {
        BasicText("$title $count")
        Box(Modifier.fillMaxWidth(value).height(6.dp).background(Color.White))
      }
      children()
    }
  }

  @Composable
  private fun Badge(text: String, modifier: Modifier) {
    BasicText(text, modifier.background(Color.Yellow))
  }

  private companion object {
    const val TITLE = 1
    const val VALUE = 2
    const val COLOR = 3
    const val COUNT = 4
  }
}
