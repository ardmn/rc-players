package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import java.io.File
import kotlin.test.Test
import kotlin.test.assertTrue
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.Image

/**
 * Every checked-in `.rc` document that declares no `FEATURE_MEASURE_VERSION`, played with
 * [LocalRcDefaultMeasureVersion] 4 and 5: what a host's choice of default changes for documents
 * written for players older than AndroidX alpha26.
 *
 * With `-Prc.measureVersion.out=<absolute dir>` each document that draws differently is written
 * there as `<name>-v4.png` and `<name>-v5.png`, and every document's verdict to `results.tsv`;
 * `renders/measure-version-default/` is built from that output. Without it, this only checks that
 * there are such documents, and renders nothing.
 */
class RcMeasureVersionDefaultEvidenceTest {
  private val sources =
    listOf(
      "../../scripts/rc-catalog-corpus/corpus",
      "src/jvmTest/resources/rc-fixtures",
      "../../third_party/rc-embedded-player/src/test/resources/rc-fixtures",
      "../../Tests/RcNativePlayerCoreTests/Fixtures",
      "../../Tests/RcNativePlayerUIKitTests/Fixtures",
      "../../samples/apple-player/Fixtures",
      "../edit/src/jvmTest/fixtures",
      "../three-d/src/jvmTest/resources/rc-fixtures",
      "../../renders",
    )

  @Test
  fun undeclaredDocumentsUnderEachDefault() {
    val out = System.getProperty("rc.measureVersion.out")?.let(::File)?.apply { mkdirs() }
    val files =
      sources
        .map(::File)
        .filter { it.isDirectory }
        .flatMap { dir -> dir.walkTopDown().filter { it.isFile && it.extension == "rc" }.toList() }
        .distinctBy { it.canonicalPath }
        .sortedBy { it.path }
    val results = StringBuilder("document\tverdict\n")
    var undeclared = 0
    for (file in files) {
      val document = runCatching { RcDocumentCodec.decode(file.readBytes()) }.getOrNull()
      val verdict =
        when {
          document == null -> "undecodable"
          document.header.declaredMeasureVersion != null ->
            "declares ${document.header.declaredMeasureVersion}"
          document.header.width !in 1..2048 || document.header.height !in 1..2048 -> "unsized"
          else -> {
            undeclared++
            if (out == null) "undeclared" else compare(document, file, out)
          }
        }
      results
        .append(file.canonicalFile.relativeTo(File("../..").canonicalFile).path)
        .append('\t')
        .append(verdict)
        .append('\n')
    }
    out?.resolve("results.tsv")?.writeText(results.toString())
    assertTrue(undeclared > 0, "no checked-in document declares no measure version")
  }

  private fun compare(document: RcDocument, file: File, out: File): String {
    val v4 = runCatching { render(document, RcHeader.MEASURE_VERSION_ENFORCE_CONSTRAINTS) }
    val v5 = runCatching { render(document, RcHeader.MEASURE_VERSION_COMPOSITIONAL) }
    val v4Pixels = v4.getOrNull() ?: return "fails under 4: ${v4.exceptionOrNull()}"
    val v5Pixels = v5.getOrNull() ?: return "fails under 5: ${v5.exceptionOrNull()}"
    if (v4Pixels.pixels.contentEquals(v5Pixels.pixels)) return "same"
    // A document that reads the clock or runs an animation draws differently twice over.
    val again = runCatching { render(document, RcHeader.MEASURE_VERSION_COMPOSITIONAL) }
    if (!v5Pixels.pixels.contentEquals(again.getOrNull()?.pixels)) return "nondeterministic"
    val differing = v4Pixels.pixels.indices.count { v4Pixels.pixels[it] != v5Pixels.pixels[it] }
    val name = file.nameWithoutExtension
    out.resolve("$name-v4.png").writeBytes(v4Pixels.png)
    out.resolve("$name-v5.png").writeBytes(v5Pixels.png)
    return "differs ($differing px)"
  }

  private class Rendered(val pixels: IntArray, val png: ByteArray)

  private fun render(document: RcDocument, hostDefault: Int): Rendered {
    val width = document.header.width
    val height = document.header.height
    val scene =
      ImageComposeScene(
        width = width,
        height = height,
        density = Density(document.header.density),
      ) {
        CompositionLocalProvider(
          LocalRcLayoutAnimations provides false,
          LocalRcDefaultMeasureVersion provides hostDefault,
        ) {
          RcComposePlayer(RcPreparedDocument(document), systemColors = { null })
        }
      }
    try {
      var time = 0L
      repeat(SETTLE_FRAMES) {
        scene.render(time).close()
        time += FRAME_NANOS
      }
      val image: Image = scene.render(time)
      val bitmap = org.jetbrains.skia.Bitmap().apply { allocN32Pixels(width, height) }
      check(image.readPixels(bitmap))
      val pixels = IntArray(width * height) { bitmap.getColor(it % width, it / width) }
      return Rendered(pixels, image.encodeToData(EncodedImageFormat.PNG)!!.bytes)
    } finally {
      scene.close()
    }
  }

  private companion object {
    const val FRAME_NANOS = 16_000_000L
    const val SETTLE_FRAMES = 8
  }
}
