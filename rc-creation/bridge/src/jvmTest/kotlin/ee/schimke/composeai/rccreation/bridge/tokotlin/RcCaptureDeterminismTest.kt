package ee.schimke.composeai.rccreation.bridge.tokotlin

import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asSkiaBitmap
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.bridge.ExperimentalProfile
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensityBehavior
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rcplayer.edit.structuralDiff
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import java.io.File
import java.nio.file.Files
import kotlin.test.fail
import kotlinx.coroutines.runBlocking
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.Image

/**
 * A capture is a pure function of its content and its display: the same composable captures to the
 * same bytes, down to the bit, every time — in one JVM after other captures have run, and in a JVM
 * of its own. A build that commits or publishes captures (Livery's sample catalogs, a catalog's
 * blobs, content-addressed by hash) depends on it: a capture that differs from run to run is a
 * spurious change in every review and a cache miss on every build.
 *
 * On a mismatch the failure explains the difference structurally (`structuralDiff`).
 */
val RcCaptureDeterminismTest by testSuite {
  testSuite("a capture is the same bytes every time in one jvm") {
    // Interleaved, so that what one capture leaves behind (a cache, a counter, a hash seed) is
    // there for the next capture of another sample.
    val captures = testFixture {
      object {
        val first = SAMPLES.mapValues { (_, content) -> capture(content) }
        val second = SAMPLES.mapValues { (_, content) -> capture(content) }
        val reversed =
          SAMPLES.entries.reversed().associate { (name, content) -> name to capture(content) }
      }
    }
    for (name in SAMPLES.keys) {
      test(name) {
        val first = captures().first.getValue(name)
        assertSameCapture(first, captures().second.getValue(name), "second capture")
        assertSameCapture(first, captures().reversed.getValue(name), "third, in reversed order")
      }
    }
  }

  testSuite("a capture is the same bytes in another jvm") {
    val forked = testFixture { captureInAnotherJvm() } closeWith { deleteRecursively() }
    for ((name, content) in SAMPLES) {
      test(name) {
        assertSameCapture(capture(content), File(forked(), "$name.rc").readBytes(), "forked JVM")
      }
    }
  }
}

private val SAMPLES: Map<String, @Composable @RemoteComposable () -> Unit> =
  linkedMapOf(
    "LayoutSample" to { LayoutSample() },
    "TextSample" to { TextSample() },
    "NamedValuesSample" to { NamedValuesSample() },
    "InteractionSample" to { InteractionSample() },
    "ImageSample" to { ImageSample() },
    "VariableLengthsSample" to { VariableLengthsSample() },
  )

private fun capture(content: @Composable @RemoteComposable () -> Unit): ByteArray = runBlocking {
  captureCommonRemoteDocument(
    RemoteCreationDisplayInfo(360, 480, 320, densityBehavior = RemoteDensityBehavior.Dp),
    profile = ExperimentalProfile,
    encodePng = ::encodePng,
    content = content,
  )
}

internal fun encodePng(bitmap: ImageBitmap): ByteArray? =
  Image.makeFromBitmap(bitmap.asSkiaBitmap()).encodeToData(EncodedImageFormat.PNG)?.bytes

internal fun assertSameCapture(expected: ByteArray, actual: ByteArray, label: String) {
  if (expected.contentEquals(actual)) return
  val diff = runCatching {
    RcDocumentCodec.decode(expected)
      .structuralDiff(RcDocumentCodec.decode(actual), "first", "again")
      .toString()
  }
    .getOrElse { "(could not decode: $it)" }
  fail("$label: ${expected.size} bytes, then ${actual.size}\n$diff")
}

/** Every sample captured by [RcCaptureDeterminismMain] in a JVM of its own, as `<name>.rc`. */
private fun captureInAnotherJvm(): File {
  val out = Files.createTempDirectory("rc-determinism").toFile()
  val process =
    ProcessBuilder(
        File(System.getProperty("java.home"), "bin/java").path,
        "-cp",
        System.getProperty("java.class.path"),
        // Another hash seed, locale and time zone than the test JVM's defaults.
        "-Duser.language=ar",
        "-Duser.country=EG",
        "-Duser.timezone=Pacific/Kiritimati",
        "-Dfile.encoding=ISO-8859-1",
        RcCaptureDeterminismMain::class.java.name,
        out.path,
      )
      .redirectErrorStream(true)
      .start()
  val log = process.inputStream.bufferedReader().readText()
  check(process.waitFor() == 0) { "the forked capture failed:\n$log" }
  return out
}

/**
 * The forked half of [RcCaptureDeterminismTest]: captures every sample into the directory given.
 */
object RcCaptureDeterminismMain {
  @JvmStatic
  fun main(args: Array<String>) {
    val out = File(args.single())
    SAMPLES.forEach { (name, content) ->
      File(out, "$name.rc").writeBytes(capture(content))
    }
  }
}
