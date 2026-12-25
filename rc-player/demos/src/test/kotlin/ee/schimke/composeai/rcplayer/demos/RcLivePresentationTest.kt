@file:OptIn(ExperimentalRcPlayerApi::class)

package ee.schimke.composeai.rcplayer.demos

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.modifier.LocalKeyedComponentIds
import ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcLiveDocument
import ee.schimke.composeai.rcplayer.compose.RcPlayerTheme
import ee.schimke.composeai.rcplayer.compose.RcVersionTransition
import ee.schimke.composeai.rcplayer.editstream.RcChangeset
import java.io.File
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.Image
import org.jetbrains.skia.Surface

/**
 * [RcLivePresentation]'s slides as versions of one live document, each made by a changeset from the
 * one before, played with an [RcVersionTransition]: a slide change animates, forwards and back,
 * through frames that are neither slide. Writes a strip of each transition's frames to
 * `build/live-presentation/` to look at.
 */
val RcLivePresentationTest by testSuite {
  test("slide changes animate forward and back") {
    val versions = RcLivePresentation.slides.indices.map(::capture)
    // Forward through every slide, then back to the start: each move a changeset.
    val path = versions.indices.toList() + versions.indices.reversed().drop(1)
    val live = RcLiveDocument(versions[path.first()])
    val scene =
      ImageComposeScene(width, height, Density(1f)) {
        RcComposePlayer(
          live,
          RcVersionTransition(durationMillis = 400),
          Modifier.fillMaxSize(),
          theme = RcPlayerTheme.Light,
        )
      }
    out.mkdirs()
    var t = 0L
    fun frame(): Image {
      val image = scene.render(t)
      t += 16_666_667L
      return image
    }
    try {
      repeat(30) { frame() }
      for (step in 1 until path.size) {
        val from = path[step - 1]
        val to = path[step]
        live.applyChangeset(RcChangeset.derive(versions[from], versions[to]))
        val frames = ArrayList<Image>()
        // 0, 100, 200 … 500 ms into the move.
        for (f in 0..30) {
          val image = frame()
          if (f % 6 == 0) frames += image
        }
        val settled = frames.last()
        val middle = frames[1]
        assertTrue(
          !samePixels(middle, settled),
          "slide ${from + 1} → ${to + 1}: nothing moved between 100 ms and the end",
        )
        strip(frames, File(out, "%02d-%02d.png".format(from + 1, to + 1)))
      }
    } finally {
      scene.close()
    }
  }
}

@OptIn(ExperimentalRcPlayerApi::class) private val width = 800

@OptIn(ExperimentalRcPlayerApi::class) private val height = 450

private val out = File(System.getProperty("rc.demo.render.dir") ?: "build/live-presentation")

private fun capture(index: Int): ByteArray = runBlocking {
  captureCommonRemoteDocument(RemoteCreationDisplayInfo(width, height, 160)) {
    CompositionLocalProvider(LocalKeyedComponentIds provides true) {
      RcLivePresentation.Presentation(index)
    }
  }
}

private fun samePixels(a: Image, b: Image): Boolean =
  a.encodeToData(EncodedImageFormat.PNG)!!
    .bytes
    .contentEquals(
      b.encodeToData(EncodedImageFormat.PNG)!!.bytes,
    )

private fun strip(frames: List<Image>, file: File) {
  val scale = 0.5f
  val w = (width * scale).toInt()
  val h = (height * scale).toInt()
  val surface = Surface.makeRasterN32Premul(w * frames.size + 4 * (frames.size - 1), h)
  val canvas = surface.canvas
  canvas.clear(0xFFFFFFFF.toInt())
  frames.forEachIndexed { i, image ->
    canvas.save()
    canvas.translate(i * (w + 4f), 0f)
    canvas.scale(scale, scale)
    canvas.drawImage(image, 0f, 0f)
    canvas.restore()
  }
  file.writeBytes(surface.makeImageSnapshot().encodeToData(EncodedImageFormat.PNG)!!.bytes)
}
