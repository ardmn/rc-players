package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcDrawTweenPath
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcIdOperation
import ee.schimke.composeai.rcplayer.protocol.RcMatrixFromPath
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPathCommands
import ee.schimke.composeai.rcplayer.protocol.RcPathData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals
import org.jetbrains.skia.Bitmap

/**
 * Paths a document names but does not define, or defines with words that are not commands, play the
 * way AndroidPaintContext plays them instead of failing the document.
 */
class RcPathReferenceRenderTest {
  /**
   * AndroidX reads a path command with `idFromNan` and stops making progress at one it does not
   * know, so the square before the stray word is drawn and the document keeps playing.
   */
  @Test
  fun aPathEndsAtTheFirstWordThatIsNotACommand() {
    val square =
      RcPathData(
        1,
        listOf(command(RcPathCommands.MOVE), lit(0f), lit(0f)) +
          line(8f, 0f) +
          line(8f, 8f) +
          line(0f, 8f) +
          listOf(command(RcPathCommands.CLOSE), lit(0f), lit(10f), lit(10f)),
      )
    // Three literal zeros: a word that is not a command from the first one.
    val noCommands = RcPathData(2, listOf(lit(0f), lit(0f), lit(0f)))

    val pixels =
      render(
        square,
        noCommands,
        RcIdOperation(RcOpcodes.DRAW_PATH, 2),
        RcIdOperation(RcOpcodes.DRAW_PATH, 1),
      )

    assertEquals(BLACK, pixels.getColor(4, 4))
  }

  /** `DrawTweenPath` over two paths of plain numbers tweens them word by word and draws nothing. */
  @Test
  fun aTweenOfPathsWithoutCommandsDrawsNothing() {
    val pixels =
      render(
        RcPathData(1, listOf(lit(0f), lit(0f), lit(0f))),
        RcPathData(2, listOf(lit(0f), lit(20f), lit(20f))),
        RcDrawTweenPath(1, 2, lit(0.5f), lit(0f), lit(1f)),
      )

    assertEquals(0, pixels.getColor(4, 4) ushr 24)
  }

  /** AndroidPaintContext's `getPath` answers an undefined id with an empty path. */
  @Test
  fun aClipToAnUndefinedPathClipsEverythingAway() {
    val pixels = render(RcIdOperation(RcOpcodes.CLIP_PATH, 80), rect())

    assertEquals(0, pixels.getColor(4, 4) ushr 24)
  }

  /** An empty path has no length, so `MatrixFromPath` leaves the matrix as it was. */
  @Test
  fun aMatrixFromAnUndefinedPathLeavesTheMatrixAlone() {
    val pixels = render(RcMatrixFromPath(80, lit(0.5f), lit(0f), 3), rect())

    assertEquals(BLACK, pixels.getColor(4, 4))
  }

  private fun command(id: Int) = RcFloatWord(0x7fc00000 or id)

  private fun lit(value: Float) = RcFloatWord.literal(value)

  /** AndroidX's `LINE`: the command, two padding words, then the end point. */
  private fun line(x: Float, y: Float) =
    listOf(command(RcPathCommands.LINE), lit(0f), lit(0f), lit(x), lit(y))

  private fun rect() = RcDraw4(RcOpcodes.DRAW_RECT, lit(0f), lit(0f), lit(8f), lit(8f))

  private fun render(vararg operations: RcOperation): Bitmap {
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 8, legacyHeight = 8, modern = false),
        operations.toList(),
      )
    val scene =
      ImageComposeScene(width = 8, height = 8, density = Density(1f)) { RcComposePlayer(document) }
    return try {
      Bitmap().apply {
        allocN32Pixels(8, 8)
        check(scene.render(0L).readPixels(this))
      }
    } finally {
      scene.close()
    }
  }

  private companion object {
    const val BLACK = 0xff000000.toInt()
  }
}
