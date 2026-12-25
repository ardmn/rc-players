@file:OptIn(ExperimentalRcPlayerApi::class)

package ee.schimke.composeai.rcplayer.demos

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.LocalKeyedComponentIds
import ee.schimke.composeai.rccreation.compose.modifier.MaxExplicitComponentId
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.componentId
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.modifier.size
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rccreation.compose.state.rsp
import ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcLiveDocument
import ee.schimke.composeai.rcplayer.compose.RcPlayerTheme
import ee.schimke.composeai.rcplayer.compose.RcVersionTransition
import ee.schimke.composeai.rcplayer.editstream.RcChangeset
import kotlin.math.abs
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import org.jetbrains.skia.Bitmap

/**
 * A text that two versions share, with other words in each (a slide's title, a counter), morphs at
 * its own size: halfway through, the outgoing words still draw their whole line. Laid out again at
 * each width in between, as a container is, it was wrapped and cut at every width it passed and
 * read as neither text.
 */
val RcVersionTextMorphTest by testSuite {
  test("a shared text whose words change keeps its whole line while it morphs") {
    val wide = capture("MMMMMMMM")
    val live = RcLiveDocument(wide)
    val scene =
      ImageComposeScene(width, height, Density(1f)) {
        RcComposePlayer(
          live,
          RcVersionTransition(durationMillis = 400),
          Modifier.fillMaxSize(),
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
      live.applyChangeset(RcChangeset.derive(wide, capture("M", lower = true)))
      // About halfway through the 400 ms move.
      repeat(12) { frame() }
      val halfway = frame()
      val reach = redColumns(halfway)
      assertTrue(
        reach.isNotEmpty() && reach.last() >= before.last() - 4,
        "the outgoing text keeps its whole line: reaches ${reach.lastOrNull()}, was ${before.last()}",
      )
      repeat(40) { frame() }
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
   * A text only the new version has, beside a box only it has: neither has a copy to move from, so
   * both fade in with the version, together. The text's own fade (for a text that does move) is not
   * played on top of it, which would leave it fainter than the box all the way in.
   */
  test("a text only the new version has fades in with everything else") {
    val first = runBlocking {
      captureCommonRemoteDocument(RemoteCreationDisplayInfo(width, height, 160)) {
        CompositionLocalProvider(LocalKeyedComponentIds provides true) {
          RemoteColumn(RemoteModifier.fillMaxSize()) {
            RemoteText("a".rs, RemoteModifier.componentId(MaxExplicitComponentId - 1))
          }
        }
      }
    }
    val second = runBlocking {
      captureCommonRemoteDocument(RemoteCreationDisplayInfo(width, height, 160)) {
        CompositionLocalProvider(LocalKeyedComponentIds provides true) {
          RemoteColumn(RemoteModifier.fillMaxSize()) {
            RemoteText("a".rs, RemoteModifier.componentId(MaxExplicitComponentId - 1))
            RemoteBox(
              RemoteModifier.componentId(MaxExplicitComponentId - 2)
                .size(60.rdp)
                .background(RemoteColor(Color.Red)),
            )
            RemoteText(
              "\u2588\u2588".rs,
              RemoteModifier.componentId(MaxExplicitComponentId - 3),
              color = RemoteColor(Color.Red),
              fontSize = 60.rsp,
            )
          }
        }
      }
    }
    val live = RcLiveDocument(first)
    val scene =
      ImageComposeScene(width, height, Density(1f)) {
        RcComposePlayer(
          live,
          RcVersionTransition(durationMillis = 400),
          Modifier.fillMaxSize().background(Color.White),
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
      live.applyChangeset(RcChangeset.derive(first, second))
      val frames = (0 until 30).map { frame() }
      // The box is rows 20..80 or so, the text below it: compare the strongest red of each.
      val box = frames.map { ink(it, 5 until 40, 30 until 70) }
      val text = frames.map { ink(it, 5 until 40, 100 until height) }
      assertTrue(box.any { it in 40..215 }, "the box fades in: $box")
      assertTrue(
        box.indices.all { abs(box[it] - text[it]) <= 30 },
        "the new text fades in with the new box: box $box, text $text",
      )
    } finally {
      scene.close()
    }
  }
}

@OptIn(ExperimentalRcPlayerApi::class) private val width = 400

@OptIn(ExperimentalRcPlayerApi::class) private val height = 200

/** [words] at the top-left, or [lower] by 100 px: a change of layout, which a version animates. */
private fun capture(words: String, lower: Boolean = false): ByteArray = runBlocking {
  captureCommonRemoteDocument(RemoteCreationDisplayInfo(width, height, 160)) {
    CompositionLocalProvider(LocalKeyedComponentIds provides true) {
      RemoteBox(RemoteModifier.fillMaxSize()) {
        RemoteText(
          words.rs,
          RemoteModifier.componentId(MaxExplicitComponentId - 7)
            .padding(top = if (lower) 100.rf else 0.rf),
          color = RemoteColor(Color.Red),
          fontSize = 40.rsp,
        )
      }
    }
  }
}

/** How strongly the reddest pixel in [columns] x [rows] is drawn, 0 to 255, on white. */
private fun ink(bitmap: Bitmap, columns: IntRange, rows: IntRange): Int = columns.maxOf { x ->
  rows.maxOf { y -> 255 - (bitmap.getColor(x, y) ushr 8 and 0xFF) }
}

/** The columns holding any red. */
private fun redColumns(bitmap: Bitmap): List<Int> =
  (0 until width).filter { x ->
    (0 until height).any { y ->
      val c = bitmap.getColor(x, y)
      (c ushr 16 and 0xFF) > 180 && (c ushr 8 and 0xFF) < 150 && (c and 0xFF) < 150
    }
  }
