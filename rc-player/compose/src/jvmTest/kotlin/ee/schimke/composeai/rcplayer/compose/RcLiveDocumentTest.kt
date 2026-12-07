package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.edit.RcEditEncoder
import ee.schimke.composeai.rcplayer.edit.RcEditStreamScenarios
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.editstream.applyEdits
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import java.io.File
import java.util.concurrent.atomic.AtomicInteger
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import org.jetbrains.skia.Image

/**
 * [RcLiveDocument] on the edit-stream sequences `rc-player-edit` derives edits for: each version
 * the edits make is the document a full reload decodes, draws the same pixels, and costs less to
 * get to the screen. The measurements docs/design/RC_EDIT_STREAM.md quotes are printed and written
 * to `build/reports/edit-stream/cmp.md`.
 */
@OptIn(ExperimentalRcPlayerApi::class)
class RcLiveDocumentTest {
  private val scenarios = RcEditStreamScenarios.all

  private fun editsOf(frames: List<ByteArray>): List<ByteArray> {
    val encoder = RcEditEncoder()
    return frames.map(encoder::encode)
  }

  @Test
  fun eachVersionIsTheDocumentAFullReloadDecodes() {
    for ((name, frames) in scenarios) {
      val edits = editsOf(frames)
      val live = RcLiveDocument.fromEdits(edits[0])
      for (k in 1 until frames.size) {
        live.applyEdits(edits[k])
        assertContentEquals(frames[k], live.bytes, "$name/$k")
        assertEquals(RcDocumentCodec.decode(frames[k]), live.prepared.document, "$name/$k")
      }
    }
  }

  @Test
  fun aLiveDocumentDrawsWhatAFullReloadDraws() {
    for (name in listOf("toggle", "scroll", "insert-row", "mixed", "unrelated")) {
      val frames = scenarios.getValue(name)
      val edits = editsOf(frames)
      val live = RcLiveDocument.fromEdits(edits[0])
      var bytes by mutableStateOf(frames[0])
      val reload = scene { RcComposePlayer(bytes) }
      val incremental = scene { RcComposePlayer(live) }
      try {
        for (k in 1 until 12) {
          bytes = frames[k]
          live.applyEdits(edits[k])
          val expected = reload.render(k * FRAME_NANOS).pixels()
          val actual = incremental.render(k * FRAME_NANOS).pixels()
          assertContentEquals(expected, actual, "$name/$k: pixels differ")
        }
      } finally {
        reload.close()
        incremental.close()
      }
    }
  }

  @Test
  fun aUrlImageWhoseIdMovedIsNotLoadedAgain() {
    val frames = scenarios.getValue("insert-row")
    val edits = editsOf(frames)
    val loads = AtomicInteger()
    val loader =
      object : RcImageLoader {
        override suspend fun load(bitmap: RcBitmapData): ImageBitmap? {
          loads.incrementAndGet()
          return solid(Color.Red)
        }
      }
    val live = RcLiveDocument.fromEdits(edits[0])
    val scene = scene(loader) { RcComposePlayer(live) }
    try {
      scene.render(0)
      scene.render(FRAME_NANOS)
      assertEquals(1, loads.get())
      for (k in 1 until frames.size) {
        live.applyEdits(edits[k])
        scene.render((k + 1) * FRAME_NANOS)
      }
      // The avatar's id moved with every inserted row; its URL did not.
      assertEquals(1, loads.get(), "the avatar was loaded again")
    } finally {
      scene.close()
    }
  }

  /** The numbers the design doc quotes: an update to the screen, incremental against a reload. */
  @Test
  fun measure() {
    // The first pass warms the JIT for every scenario; the second is reported.
    var report = ""
    repeat(2) { report = table() }
    println(report)
    File("build/reports/edit-stream").apply { mkdirs() }.resolve("cmp.md").writeText(report)
  }

  private fun table(): String {
    return buildString {
      appendLine(
        "| scenario | reload: decode+prepare µs | live: replay+prepare µs | ops reused | " +
          "reload frame µs | live frame µs |",
      )
      appendLine("|---|---:|---:|---:|---:|---:|")
      for ((name, frames) in scenarios) {
        val edits = editsOf(frames)
        val pairs = frames.size - 1
        val reloadPrepare =
          time {
            for (k in 1..pairs) RcPreparedDocument(RcDocumentCodec.decode(frames[k]))
          } / pairs
        val livePrepare =
          time {
            var index = RcWireIndex.of(frames[0])
            var prepared = RcPreparedDocument(index.document())
            for (k in 1..pairs) {
              index = index.applyEdits(edits[k])
              prepared = RcPreparedDocument(index.document(), prepared)
            }
          } / pairs
        // How many of each version's operations are the previous version's decoded instances.
        var reused = 0L
        var total = 0L
        var index = RcWireIndex.of(frames[0])
        for (k in 1..pairs) {
          val before =
            java.util.Collections.newSetFromMap(java.util.IdentityHashMap<Any, Boolean>())
          before.addAll(index.document().operations)
          index = index.applyEdits(edits[k])
          reused += index.document().operations.count { it in before }
          total += index.document().operations.size
        }
        val reloadFrame = frameTime(frames)
        val liveFrame = liveFrameTime(frames, edits)
        appendLine(
          "| $name | ${"%.0f".format(reloadPrepare)} | ${"%.0f".format(livePrepare)} | " +
            "${100 * reused / total}% | ${"%.0f".format(reloadFrame)} | " +
            "${"%.0f".format(liveFrame)} |",
        )
      }
    }
  }

  /** Microseconds a frame takes to reach pixels when the player is handed whole documents. */
  private fun frameTime(frames: List<ByteArray>): Double {
    var bytes by mutableStateOf(frames[0])
    val scene = scene { RcComposePlayer(bytes) }
    try {
      var t = 0L
      return median {
        for (k in 1 until frames.size) {
          bytes = frames[k]
          scene.render(++t * FRAME_NANOS).close()
        }
      } / (frames.size - 1)
    } finally {
      scene.close()
    }
  }

  private fun liveFrameTime(frames: List<ByteArray>, edits: List<ByteArray>): Double {
    val scene = scene {
      // A new live document each run, created outside the timed part.
      RcComposePlayer(currentLive)
    }
    try {
      var t = 0L
      return median(
        before = {
          currentLive = RcLiveDocument.fromEdits(edits[0])
          scene.render(++t * FRAME_NANOS).close()
        },
      ) {
        for (k in 1 until frames.size) {
          currentLive.applyEdits(edits[k])
          scene.render(++t * FRAME_NANOS).close()
        }
      } / (frames.size - 1)
    } finally {
      scene.close()
    }
  }

  private var currentLive by mutableStateOf(RcLiveDocument(scenarios.values.first()[0]))

  private fun scene(
    loader: RcImageLoader = SOLID,
    content: @androidx.compose.runtime.Composable () -> Unit,
  ): ImageComposeScene =
    ImageComposeScene(width = 540, height = 1200, density = Density(1f)) {
      CompositionLocalProvider(LocalRcImageLoader provides loader) { content() }
    }

  private fun Image.pixels(): ByteArray = use {
    org.jetbrains.skia.Bitmap.makeFromImage(it).readPixels()!!
  }

  private fun median(before: () -> Unit = {}, block: () -> Unit): Double {
    repeat(5) {
      before()
      block()
    }
    val runs =
      DoubleArray(9) {
        before()
        val start = System.nanoTime()
        block()
        (System.nanoTime() - start) / 1_000.0
      }
    runs.sort()
    return runs[runs.size / 2]
  }

  private fun time(block: () -> Unit): Double = median(block = block)

  private companion object {
    const val FRAME_NANOS = 16_666_667L

    fun solid(color: Color): ImageBitmap =
      ImageBitmap(96, 96).also {
        Canvas(it).drawRect(Rect(0f, 0f, 96f, 96f), Paint().apply { this.color = color })
      }

    val SOLID_IMAGE = solid(Color.Blue)

    val SOLID =
      object : RcImageLoader {
        override suspend fun load(bitmap: RcBitmapData): ImageBitmap = SOLID_IMAGE

        override fun cached(bitmap: RcBitmapData): ImageBitmap = SOLID_IMAGE
      }
  }
}
