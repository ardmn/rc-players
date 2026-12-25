package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.edit.RcDisplay
import ee.schimke.composeai.rcplayer.edit.RcTargetProfile
import ee.schimke.composeai.rcplayer.edit.RcTargetProfiles
import ee.schimke.composeai.rcplayer.edit.adaptTo
import ee.schimke.composeai.rcplayer.edit.forDisplay
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import java.io.File
import kotlin.test.assertTrue
import org.jetbrains.skia.Bitmap
import org.junit.jupiter.api.Assumptions.assumeTrue

/**
 * `rc-player-edit`'s whole-document rewrites, held to what this player drew before them: every
 * catalog document, drawn as decoded and as rewritten for its display (`forDisplay`) and for each
 * target (`adaptTo`), one test each.
 *
 * It is this player that draws both, not the target's own, so a failure is a fault in the rewrite
 * or in how this player reads the older forms a rewrite writes.
 */
val RcAdaptedCorpusRenderTest by testSuite {
  test("the corpus is there") {
    assertTrue(corpus.size > 100, "only ${corpus.size} corpus documents were found")
  }

  for (file in corpus) {
    testSuite(file.nameWithoutExtension) {
      val document = testFixture { Original(RcDocumentCodec.decode(file.readBytes())) }
      for (rewrite in rewrites) {
        test("${file.nameWithoutExtension} for ${rewrite.name}") {
          val original = document()
          val rewritten = rewrite.apply(original.document)
          assumeTrue(rewritten != null, "the target cannot play it")
          assumeTrue(original.repeats, "draws differently each time")
          assertTrue(
            original
              .picture(rewrite.measureVersion)
              .contentEquals(render(rewritten!!, rewrite.measureVersion)),
            "drew differently",
          )
        }
      }
    }
  }
}

private const val DENSITY = 2f

private val corpus =
  File("../../scripts/rc-catalog-corpus/corpus")
    .listFiles { file -> file.extension == "rc" }!!
    .sortedBy { it.name }

/** A document as decoded, and as this player draws it laid out as each target measures it. */
private class Original(val document: RcDocument) {
  private val pictures = mutableMapOf<Int, IntArray>()

  /** False for one that reads the clock or runs an animation, and draws differently each time. */
  val repeats by lazy {
    picture(RcHeader.MEASURE_VERSION_DEFAULT)
      .contentEquals(render(document, RcHeader.MEASURE_VERSION_DEFAULT))
  }

  fun picture(measureVersion: Int) =
    pictures.getOrPut(measureVersion) { render(document, measureVersion) }
}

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
