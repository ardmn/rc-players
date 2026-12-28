package ee.schimke.composeai.rccreation.bridge.tokotlin

import androidx.compose.runtime.Composable
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.bridge.BASE_DPI
import ee.schimke.composeai.rccreation.bridge.ExperimentalProfile
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensityBehavior
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rcplayer.edit.RcKotlinOptions
import ee.schimke.composeai.rcplayer.edit.structuralDiff
import ee.schimke.composeai.rcplayer.edit.toRemoteComposeKotlin
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcCollapsibleColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcCollapsibleRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFitBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcFlowLayout
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import org.jetbrains.skia.Bitmap
import org.jetbrains.skia.Image

/**
 * The round trip `toRemoteComposeKotlin` promises: capture hand-written remote content, turn the
 * document back into Kotlin, and the generated source — committed under `generated/`, so it is
 * compiled with this test — captures to the same document, operation for operation.
 *
 * Catalog corpus documents draw through canvases the generator can only mark, so for those the
 * promise is weaker and checked as such: the source compiles, captures, and lays out the same
 * component tree.
 *
 * Regenerate the committed sources after a generator change with `./gradlew
 * :rc-creation-bridge:jvmTest -Prc.toKotlin.update=true`, then run `ktfmtFormat`; the comparison
 * ignores formatting, so the formatted file still matches.
 */
val RcToKotlinRoundTripTest by testSuite {
  testSuite("generated source captures to the document it came from") {
    for (roundTrip in roundTripCases) {
      test(roundTrip.name) {
        val original = capture(roundTrip.behavior, SAMPLE_DPI, roundTrip.source)
        val source =
          original.toRemoteComposeKotlin(options(roundTrip.name, SAMPLE_DPI.toFloat() / BASE_DPI))
        assertTrue(source.isComplete, "${source.unsupported}")
        if (updated(roundTrip.name, source.code)) return@test
        val recaptured = capture(roundTrip.behavior, SAMPLE_DPI, roundTrip.generated)
        assertEquals(pixels(original), pixels(recaptured), diff(original, recaptured))
      }
    }
  }

  testSuite("corpus documents become source that lays out the same tree") {
    for (case in corpusCases) {
      test(case.name) {
        val original = RcDocumentCodec.decode(File(corpusDir, case.file).readBytes())
        // The corpus records no capture density, so it reads back at 1.
        val source = original.toRemoteComposeKotlin(options(case.name, 1f))
        if (updated(case.name, source.code)) return@test
        assertEquals(skeleton(original), skeleton(capture(Legacy, BASE_DPI, case.generated)))
      }
    }
  }

  test("every case has a committed source") {
    assertEquals(
      (roundTripCases.map { it.name } + corpusCases.map { it.name }).map { "$it.kt" }.toSet(),
      generatedDir.listFiles()!!.map { it.name }.toSet(),
    )
  }
}

private val update = System.getProperty("rc.toKotlin.update") == "true"

private val generatedDir =
  File("src/jvmTest/kotlin/ee/schimke/composeai/rccreation/bridge/tokotlin/generated")

private val corpusDir = File("../../scripts/rc-catalog-corpus/corpus")

private fun capture(
  behavior: RemoteDensityBehavior,
  dpi: Int,
  content: @Composable @RemoteComposable () -> Unit,
): RcDocument = runBlocking {
  RcDocumentCodec.decode(
    captureCommonRemoteDocument(
      RemoteCreationDisplayInfo(SAMPLE_WIDTH, SAMPLE_HEIGHT, dpi, densityBehavior = behavior),
      // The samples use a flow row, which is one of AndroidX's experimental operations.
      profile = ExperimentalProfile,
      encodePng = ::encodePng,
      content = content,
    ),
  )
}

/**
 * Rewrites the committed file when asked to, which leaves the compiled one out of date, or checks
 * that it is still what the generator writes.
 */
private fun updated(name: String, code: String): Boolean {
  val file = File(generatedDir, "$name.kt")
  if (update) {
    file.writeText(code)
  } else {
    assertEquals(
      normalize(code),
      normalize(file.readText()),
      "generated source changed; rerun with -Prc.toKotlin.update=true",
    )
  }
  return update
}

private fun options(name: String, density: Float) =
  RcKotlinOptions(
    packageName = "ee.schimke.composeai.rccreation.bridge.tokotlin.generated",
    functionName = name,
    density = density,
  )

/**
 * [document] with each embedded PNG replaced by its pixels: a bitmap goes through a decode and
 * re-encode on the way round, which keeps every pixel but not the encoder's metadata chunks.
 */
private fun pixels(document: RcDocument): RcDocument =
  document.copy(
    operations =
      document.operations.map { operation ->
        if (operation !is RcBitmapData || operation.encoding != RcBitmapData.ENCODING_INLINE) {
          return@map operation
        }
        val bitmap = Bitmap.makeFromImage(Image.makeFromEncoded(operation.data))
        operation.copy(type = -1, data = bitmap.readPixels()!!)
      },
  )

/** The kinds of layout component a document builds, in document order. */
private fun skeleton(document: RcDocument): List<String> =
  document.operations.mapNotNull { operation ->
    when (operation) {
      is RcBoxLayout -> "Box"
      is RcRowLayout -> "Row"
      is RcColumnLayout -> "Column"
      is RcFlowLayout -> "FlowRow"
      is RcFitBoxLayout -> "FitBox"
      is RcCollapsibleRowLayout -> "CollapsibleRow"
      is RcCollapsibleColumnLayout -> "CollapsibleColumn"
      is RcCanvasLayout -> "Canvas"
      is RcImageLayout -> "Image"
      is RcCoreText,
      is RcTextLayout -> "Text"
      else -> null
    }
  }

/**
 * Whitespace, trailing commas, statement semicolons and where a long comment wraps are ktfmt's, not
 * the generator's.
 */
private fun normalize(code: String): String =
  code
    .replace(Regex("\\s+"), "")
    .replace("//", "")
    .replace(";", "")
    .replace(",)", ")")
    .replace(",]", "]")

/** What differs, by content and then line by line: ids renumber, so an index-wise diff misleads. */
private fun diff(expected: RcDocument, actual: RcDocument): String =
  expected.structuralDiff(actual, "captured", "recaptured").toString()
