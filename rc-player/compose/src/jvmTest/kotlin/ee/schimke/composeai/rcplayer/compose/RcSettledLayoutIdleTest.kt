package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.SubcomposeLayout
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * A player whose first layout settled goes idle, and disposes the trees it settled with, however it
 * arrived on screen.
 *
 * The case that did not: a placeholder that gives way to the player inside a `SubcomposeLayout` (a
 * `BoxWithConstraints`, a lazy list, a scaffold). Removing the placeholder in the middle of the
 * measure makes Compose lose every state read of that measure, and the player placed itself again
 * on every frame while it waited for a re-measure that never came. See
 * [RcSettledLayoutNode.remeasureWithoutProbes].
 */
class RcSettledLayoutIdleTest {

  @Test fun aPlayerShownFromTheStartGoesIdle() = assertSettlesAndIdles(placeholderFirst = false)

  @Test
  fun aPlayerThatReplacesAPlaceholderGoesIdle() = assertSettlesAndIdles(placeholderFirst = true)

  /**
   * The settling trees are gone by the end of the frame that composed them. Kept for one more, they
   * put every text of the document in the semantics tree once per pass beside the kept one.
   */
  @Test
  fun theSettlingTreesAreGoneOnTheFirstFrame() {
    var probes = 0
    var probesComposed = 0
    val settle = RcFirstLayoutSettle()
    val scene =
      ImageComposeScene(width = 80, height = 40, density = Density(1f)) {
        RcSettledLayout(Modifier, IntSize(80, 40), settle, onSettled = {}) { probe ->
          if (probe != null) {
            DisposableEffect(Unit) {
              probes++
              probesComposed++
              onDispose { probes-- }
            }
          }
          Spacer(Modifier.size(20.dp))
        }
      }
    try {
      scene.render(0)
      assertTrue(probesComposed > 0, "nothing settled, so this tests nothing")
      assertEquals(0, probes, "a settling tree outlived the first frame")
    } finally {
      scene.close()
    }
  }

  private fun assertSettlesAndIdles(placeholderFirst: Boolean) {
    var shown by mutableStateOf(!placeholderFirst)
    var probes = 0
    var probesComposed = 0
    val settle = RcFirstLayoutSettle()
    val scene =
      ImageComposeScene(width = 80, height = 40, density = Density(1f)) {
        // The swap is in the measure pass: what is shown depends on the width there is.
        PlaceholderOr(Modifier.width(if (shown) 60.dp else 30.dp)) {
          RcSettledLayout(Modifier, IntSize(80, 40), settle, onSettled = {}) { probe ->
            if (probe != null) {
              DisposableEffect(Unit) {
                probes++
                probesComposed++
                onDispose { probes-- }
              }
            }
            Spacer(Modifier.size(20.dp))
          }
        }
      }
    try {
      var frame = 0L
      fun render() = scene.render(FRAME_NANOS * frame++)
      repeat(3) { render() }
      shown = true
      Snapshot.sendApplyNotifications()
      var busy = 0
      repeat(FRAMES) {
        render()
        if (scene.hasInvalidations()) busy++
      }
      assertTrue(probesComposed > 0, "nothing settled, so this tests nothing")
      assertEquals(0, probes, "a settling tree was kept")
      assertTrue(busy <= 3, "the player kept asking for frames: $busy of $FRAMES")
    } finally {
      scene.close()
    }
  }

  /** [content] once there are 50 dp of width, and until then a placeholder, which leaves first. */
  @Composable
  private fun PlaceholderOr(modifier: Modifier, content: @Composable () -> Unit) {
    SubcomposeLayout(modifier) { constraints ->
      val wide = constraints.maxWidth >= 50
      val placeholder =
        subcompose("placeholder") { if (!wide) Spacer(Modifier.size(10.dp)) }
          .map { it.measure(constraints) }
      val shown = subcompose("content") { if (wide) content() }.map { it.measure(constraints) }
      layout(constraints.maxWidth, constraints.maxHeight) {
        (placeholder + shown).forEach { it.place(0, 0) }
      }
    }
  }

  private companion object {
    const val FRAMES = 30
    const val FRAME_NANOS = 16_666_667L
  }
}
