package ee.schimke.composeai.rcplayer.demos

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.LocalKeyedComponentIds
import ee.schimke.composeai.rccreation.compose.modifier.MaxExplicitComponentId
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.componentId
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rccreation.compose.state.rsp
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcPlayerTheme
import ee.schimke.composeai.rcplayer.edit.combineAsStates
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import kotlin.test.Test
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import org.jetbrains.skia.Bitmap

/**
 * A text two screens share, with other words on each, morphs at its own size when a `StateLayout`
 * switches between them (`combineAsStates`): halfway through, the outgoing words still draw their
 * whole line rather than being cut to the narrowing box.
 */
class RcStateTextMorphTest {
  private val width = 400
  private val height = 200
  private val id = MaxExplicitComponentId - 7

  private fun capture(words: String, lower: Boolean = false): ByteArray = runBlocking {
    captureCommonRemoteDocument(RemoteCreationDisplayInfo(width, height, 160)) {
      CompositionLocalProvider(LocalKeyedComponentIds provides true) {
        RemoteBox(RemoteModifier.fillMaxSize()) {
          RemoteText(
            words.rs,
            RemoteModifier.componentId(id).padding(top = if (lower) 100.rf else 0.rf),
            color = RemoteColor(Color.Red),
            fontSize = 40.rsp,
          )
        }
      }
    }
  }

  @Test
  fun aSharedTextWhoseWordsChangeKeepsItsWholeLineAsTheStateSwitches() {
    val combined =
      RcDocumentCodec.decode(capture("MMMMMMMM"))
        .combineAsStates(
          RcDocumentCodec.decode(capture("I", lower = true)),
          matches = listOf(id to id),
        )
    assertTrue(
      combined.sharedElements.size == 1,
      "the text is one element: ${combined.sharedElements}",
    )
    val values = mutableStateMapOf<String, RcNamedValue>("rcState" to RcNamedValue.Integer(0))
    val scene =
      ImageComposeScene(width, height, Density(1f)) {
        RcComposePlayer(
          combined.document,
          Modifier.fillMaxSize().background(Color.White),
          namedValues = values,
          theme = RcPlayerTheme.Light,
        )
      }
    var t = 0L
    fun frame(): Bitmap {
      val image = scene.render(t)
      t += 16_666_667L
      return Bitmap.makeFromImage(image).also { image.close() }
    }
    try {
      repeat(10) { frame() }
      val before = redColumns(frame())
      assertTrue(
        before.isNotEmpty() && before.last() > 200,
        "the first text is wide: ${before.lastOrNull()}",
      )
      values["rcState"] = RcNamedValue.Integer(1)
      val frames = (0 until 30).map { frame() }
      val reaches = frames.map { redColumns(it).lastOrNull() ?: -1 }
      // Past where the incoming text reaches, only the outgoing words draw: opaque as the switch
      // starts, and faded out by the end of the move rather than drawn on top until it lands.
      val inkAtTheEnd = frames.map { ink(it, 200 until 280) }
      assertTrue(inkAtTheEnd.first() > 200, "the outgoing words start opaque: $inkAtTheEnd")
      assertTrue(inkAtTheEnd[16] < 100, "and have faded by the end of the move: $inkAtTheEnd")
      // Over the first half of the move the outgoing words, fading, still reach the wide line's
      // end:
      // they are drawn whole, not cut to the narrowing box. (A frame where they have faded past
      // the threshold reads as -1 or the incoming text's reach.)
      assertTrue(
        reaches.take(8).all { it >= before.last() - 4 },
        "the outgoing text keeps its whole line: reaches $reaches, was ${before.last()}",
      )
      repeat(60) { frame() }
      val after = redColumns(frame())
      assertTrue(
        after.isNotEmpty() && after.last() < 60,
        "and it settles narrow: ${after.lastOrNull()}",
      )
    } finally {
      scene.close()
    }
  }

  /**
   * How strongly the reddest pixel in [columns] is drawn, 0 (none) to 255 (opaque red on white).
   */
  private fun ink(bitmap: Bitmap, columns: IntRange): Int = columns.maxOf { x ->
    (0 until height).maxOf { y -> 255 - (bitmap.getColor(x, y) ushr 8 and 0xFF) }
  }

  /** The columns holding any red. */
  private fun redColumns(bitmap: Bitmap): List<Int> =
    (0 until width).filter { x ->
      (0 until height).any { y ->
        val c = bitmap.getColor(x, y)
        (c ushr 16 and 0xFF) > 180 && (c ushr 8 and 0xFF) < 150 && (c and 0xFF) < 150
      }
    }
}
