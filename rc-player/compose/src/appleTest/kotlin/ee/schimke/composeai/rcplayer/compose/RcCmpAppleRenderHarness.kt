package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.InternalComposeUiApi
import androidx.compose.ui.graphics.asComposeCanvas
import androidx.compose.ui.platform.FrameRecomposer
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.scene.CanvasLayersComposeScene
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import kotlin.test.Test
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.coroutines.Dispatchers
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.Surface
import org.jetbrains.skia.impl.use
import platform.Foundation.NSFileManager
import platform.Foundation.NSProcessInfo

/** Captures the input manifest through the same Compose renderer on macOS and iOS Simulator. */
@OptIn(ExperimentalForeignApi::class, InternalComposeUiApi::class)
class RcCmpAppleRenderHarness {
  private data class Entry(val identifier: String, val size: IntSize, val density: Float)

  private val files: NSFileManager = NSFileManager.defaultManager

  @Test
  fun render() {
    val environment = NSProcessInfo.processInfo.environment
    val input = environment[INPUT_ENV] as? String
    val output = environment[OUTPUT_ENV] as? String
    if (input == null && output == null) return
    val inputDir = requireNotNull(input) { "Set $INPUT_ENV to the capture input directory" }
    val outputDir = requireNotNull(output) { "Set $OUTPUT_ENV to the capture output directory" }
    check(files.createDirectoryAtPath(outputDir, true, null, null)) {
      "Cannot create capture output directory $outputDir"
    }
    for (entry in entries(inputDir)) {
      val path = "$outputDir/${entry.identifier}"
      val png = "$path.png"
      val failure = "$path.error"
      val unsupported = "$path.unsupported"
      for (capturePath in listOf(png, failure, unsupported)) {
        if (files.fileExistsAtPath(capturePath)) {
          check(files.removeItemAtPath(capturePath, null)) { "Cannot remove $capturePath" }
        }
      }
      runCatching {
        val document = RcDocumentCodec.decode(readBytes("$inputDir/${entry.identifier}.rc"))
        val issues = document.composeSupportReport().issues
        if (issues.isNotEmpty()) {
          val details =
            issues.joinToString("\n") { "${it.operation}[${it.operationIndex}]: ${it.detail}" }
          writeBytes(unsupported, details.encodeToByteArray())
        }
        renderPng(document, entry)
      }
        .onSuccess { writeBytes(png, it) }
        .onFailure { error ->
          writeBytes(failure, "${error::class.simpleName}: ${error.message}".encodeToByteArray())
        }
    }
  }

  private fun renderPng(document: RcDocument, entry: Entry): ByteArray {
    FrameRecomposer(Dispatchers.Main.immediate).use { recomposer ->
      CanvasLayersComposeScene(recomposer, density = Density(entry.density), size = entry.size)
        .use { scene ->
          scene.setContent {
            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
              RcComposePlayer(document, theme = RcPlayerTheme.Light)
            }
          }
          Surface.makeRasterN32Premul(entry.size.width, entry.size.height).use { surface ->
            repeat(SETTLING_FRAMES) { frame ->
              recomposer.performFrame(frame * FRAME_INTERVAL_NANOS)
              scene.measureAndLayout()
              surface.canvas.clear(0)
              scene.draw(surface.canvas.asComposeCanvas())
            }
            surface.makeImageSnapshot().use { image ->
              checkNotNull(image.encodeToData(EncodedImageFormat.PNG)).use { png ->
                return png.bytes
              }
            }
          }
        }
    }
  }

  private fun entries(inputDir: String): List<Entry> {
    val manifest = rcParseJson(readBytes("$inputDir/manifest.json").decodeToString())
    val items = (manifest as? RcJsonValue.Arr)?.items ?: error("manifest.json is not an array")
    require(items.isNotEmpty()) { "manifest.json has no entries" }
    val identifiers = mutableSetOf<String>()
    return items.map { item ->
      val fields = (item as? RcJsonValue.Obj)?.entries ?: error("Manifest entry is not an object")
      val identifier =
        (fields["id"] as? RcJsonValue.Str)?.value ?: error("Manifest entry has no id")
      require(IDENTIFIER.matches(identifier) && identifiers.add(identifier)) {
        "Invalid or repeated capture id $identifier"
      }
      fun dimension(name: String): Int {
        val number = (fields[name] as? RcJsonValue.Num)?.value ?: error("$identifier has no $name")
        val pixels = number.toInt()
        require(pixels > 0 && pixels.toDouble() == number) {
          "$identifier has invalid $name $number"
        }
        return pixels
      }
      val density =
        when (val field = fields["density"]) {
          null -> DEFAULT_DENSITY
          is RcJsonValue.Num -> field.value.toFloat()
          else -> error("$identifier has invalid density")
        }
      require(density.isFinite() && density > 0) { "$identifier has invalid density $density" }
      Entry(identifier, IntSize(dimension("width"), dimension("height")), density)
    }
  }

  private fun readBytes(path: String): ByteArray =
    rcByteArray(checkNotNull(files.contentsAtPath(path)) { "Cannot read $path" })

  private fun writeBytes(path: String, bytes: ByteArray) {
    check(files.createFileAtPath(path, rcData(bytes), null)) { "Cannot write $path" }
  }

  private companion object {
    const val INPUT_ENV = "RC_CMP_APPLE_INPUT"
    const val OUTPUT_ENV = "RC_CMP_APPLE_OUTPUT"
    const val DEFAULT_DENSITY = 2f
    const val SETTLING_FRAMES = 3
    const val FRAME_INTERVAL_NANOS = 16_000_000L
    val IDENTIFIER = Regex("[a-z][a-z0-9-]*")
  }
}
