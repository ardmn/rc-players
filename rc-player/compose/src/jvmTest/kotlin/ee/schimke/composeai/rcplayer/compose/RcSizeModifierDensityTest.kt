package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import kotlin.test.Test
import kotlin.test.assertEquals

/** [rcSize] keeps its size in px per density: a new density sizes it again. */
class RcSizeModifierDensityTest {
  @Test
  fun aNewDensitySizesItAgain() {
    var density by mutableStateOf(Density(density = 1f))
    var measured = IntSize.Zero
    val scene =
      ImageComposeScene(width = SCENE_SIDE, height = SCENE_SIDE, density = Density(density = 1f)) {
        CompositionLocalProvider(LocalDensity provides density) {
          Box(
            Modifier.rcExactWidth(SIDE).rcExactHeight(SIDE).onSizeChanged { measured = it },
          )
        }
      }
    try {
      scene.render()
      density = Density(density = DOUBLED)
      scene.render()

      val side = (SIDE.value * DOUBLED).toInt()
      assertEquals(IntSize(width = side, height = side), measured)
    } finally {
      scene.close()
    }
  }

  private companion object {
    val SIDE = 40.dp
    const val DOUBLED = 2f
    const val SCENE_SIDE = 200
  }
}
