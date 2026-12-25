package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.edit.RcDisplay
import ee.schimke.composeai.rcplayer.edit.RcTargetProfile
import ee.schimke.composeai.rcplayer.edit.RcTargetProfiles
import ee.schimke.composeai.rcplayer.edit.adaptTo
import ee.schimke.composeai.rcplayer.edit.forDisplay
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import java.io.File
import java.util.stream.Stream
import kotlin.test.assertTrue
import org.jetbrains.skia.Bitmap
import org.junit.jupiter.api.Assumptions.assumeTrue
import org.junit.jupiter.api.DynamicContainer
import org.junit.jupiter.api.DynamicContainer.dynamicContainer
import org.junit.jupiter.api.DynamicTest.dynamicTest
import org.junit.jupiter.api.TestFactory

/**
 * `rc-player-edit`'s whole-document rewrites, held to what this player drew before them: every
 * catalog document, drawn as decoded and as rewritten for its display (`forDisplay`) and for each
 * target (`adaptTo`), one test each.
 *
 * It is this player that draws both, not the target's own, so a failure is a fault in the rewrite
 * or in how this player reads the older forms a rewrite writes.
 */
class RcAdaptedCorpusRenderTest {
  private val corpus =
    File("../../scripts/rc-catalog-corpus/corpus")
      .listFiles { file -> file.extension == "rc" }!!
      .sortedBy { it.name }

  private class Rewrite(
    val name: String,
    /** The measure version the target lays a document out with when the document declares none. */
    val measureVersion: Int,
    /** The rewritten document, or null when the target cannot play it. */
    val apply: (RcDocument) -> RcDocument?,
  )

  private val rewrites =
    listOf(
      Rewrite("display", RcHeader.MEASURE_VERSION_DEFAULT) { it.forDisplay(DENSITY, 1f) },
      adaptation("widgets-v6", RcTargetProfiles.WIDGETS_V6),
      adaptation("widgets-v7", RcTargetProfiles.WIDGETS_V7),
      adaptation("androidx", RcTargetProfiles.ANDROIDX),
      adaptation("wear-widgets", RcTargetProfiles.WEAR_WIDGETS),
    )

  private fun adaptation(name: String, target: RcTargetProfile) =
    Rewrite(name, target.measureVersion) { document ->
      document
        .adaptTo(target, emptySet(), RcDisplay(DENSITY))
        .takeIf { it.violations.isEmpty() }
        ?.document
    }

  @TestFactory
  fun aRewrittenDocumentDrawsTheSame(): Stream<DynamicContainer> {
    assertTrue(corpus.size > 100, "only ${corpus.size} corpus documents were found")
    return corpus.stream().map { file ->
      val original = RcDocumentCodec.decode(file.readBytes())
      // The document as decoded, laid out as each target measures it.
      val pictures = mutableMapOf<Int, IntArray>()
      fun before(measureVersion: Int) =
        pictures.getOrPut(measureVersion) { render(original, measureVersion) }
      // A document that reads the clock or runs an animation draws differently twice over.
      val repeats by lazy {
        before(RcHeader.MEASURE_VERSION_DEFAULT)
          .contentEquals(render(original, RcHeader.MEASURE_VERSION_DEFAULT))
      }
      val name = file.nameWithoutExtension
      dynamicContainer(
        name,
        rewrites.mapNotNull { rewrite ->
          val rewritten = rewrite.apply(original) ?: return@mapNotNull null
          dynamicTest("$name for ${rewrite.name}") {
            assumeTrue(repeats, "draws differently each time")
            assertTrue(
              before(rewrite.measureVersion)
                .contentEquals(render(rewritten, rewrite.measureVersion)),
              "drew differently",
            )
          }
        },
      )
    }
  }

  private fun render(document: RcDocument, measureVersion: Int): IntArray {
    val width = document.header.width
    val height = document.header.height
    val scene =
      ImageComposeScene(width = width, height = height, density = Density(DENSITY)) {
        CompositionLocalProvider(LocalRcDefaultMeasureVersion provides measureVersion) {
          RcComposePlayer(RcPreparedDocument(document), systemColors = { null })
        }
      }
    return try {
      val bitmap = Bitmap().apply { allocN32Pixels(width, height) }
      check(scene.render(0L).readPixels(bitmap))
      IntArray(width * height) { bitmap.getColor(it % width, it / width) }
    } finally {
      scene.close()
    }
  }

  private companion object {
    const val DENSITY = 2f
  }
}
