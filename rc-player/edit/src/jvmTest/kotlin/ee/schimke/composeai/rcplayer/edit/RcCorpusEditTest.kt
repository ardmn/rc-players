package ee.schimke.composeai.rcplayer.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcLayoutTree
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.junit.jupiter.api.Assumptions.assumeTrue

/**
 * Every edit, over every document in the catalog corpus: the result must still encode, decode to
 * itself, and build the layout tree the player would build — whenever the original did.
 *
 * The corpus is what real writers emit, which the hand-built documents in `commonTest` only
 * approximate: id orders, nesting, the 1,500-odd named theme colours.
 */
val RcCorpusEditTest by testSuite {
  testSuite("every edit keeps every corpus document playable") {
    test("the corpus is there") {
      assertTrue(corpus.size > 100, "Corpus not found at ${File(".").absolutePath}")
    }
    for (file in corpus) {
      test(file.name) {
        val original = RcDocumentCodec.decode(file.readBytes())
        val playable = runCatching { RcLayoutTree.build(RcDocumentLinker.link(original)) }.isSuccess

        val edited =
          original.hardcodeUnboundNamedValues().collapseConstantStateLayouts().embedBitmapUrls {
            null
          }

        assertTrue(edited.namedVariables.isEmpty())
        val reread = RcDocumentCodec.decode(RcDocumentCodec.encode(edited))
        assertEquals(edited, reread)
        if (playable) RcLayoutTree.build(RcDocumentLinker.link(reread))
      }
    }
  }

  testSuite("edits that find nothing to do leave the bytes exactly as they were") {
    for (file in corpus) {
      test(file.name) {
        val bytes = file.readBytes()
        val original = RcDocumentCodec.decode(bytes)
        assumeTrue(original.operations.none { it is RcNamedVariable }, "has named values")
        val edited = original.hardcodeUnboundNamedValues().embedBitmapUrls(emptyMap())
        assertTrue(RcDocumentCodec.encode(edited).contentEquals(bytes))
      }
    }
  }

  testSuite("adapting to every profile never adds a violation and keeps the document playable") {
    val profiles =
      listOf(
        RcTargetProfiles.WIDGETS_V6,
        RcTargetProfiles.WIDGETS_V7,
        RcTargetProfiles.ANDROIDX,
        RcTargetProfiles.ANDROIDX_EXPERIMENTAL,
        RcTargetProfiles.WEAR_WIDGETS,
      )
    for (profile in profiles) {
      for (approximations in listOf(emptySet(), RcApproximation.entries.toSet())) {
        testSuite(
          "${profile.name}, ${if (approximations.isEmpty()) "exact" else "approximated"}",
        ) {
          testFixture { AdaptReport() }
            .closeWith { print() }
            .asParameterForAll {
              for (file in corpus) {
                test(file.name) { report ->
                  val original = RcDocumentCodec.decode(file.readBytes())
                  val playable = runCatching {
                    RcLayoutTree.build(RcDocumentLinker.link(original))
                  }
                    .isSuccess
                  val before = original.validateFor(profile)
                  val adaptation = original.adaptTo(profile, approximations)

                  assertTrue(
                    adaptation.violations.size <= before.size,
                    "$before -> ${adaptation.violations}",
                  )
                  val reread = RcDocumentCodec.decode(RcDocumentCodec.encode(adaptation.document))
                  assertEquals(adaptation.document, reread)
                  if (playable) RcLayoutTree.build(RcDocumentLinker.link(reread))
                  report.add(before.isEmpty(), adaptation)
                }
              }
            }
        }
      }
    }
  }
}

/** How much of the corpus a profile takes, printed once every document has been adapted to it. */
private class AdaptReport {
  private var documents = 0
  private var validBefore = 0
  private var validAfter = 0
  private val remaining = mutableMapOf<String, Int>()

  fun add(wasValid: Boolean, adaptation: RcProfileAdaptation) {
    documents++
    if (wasValid) validBefore++
    if (adaptation.isPlayable) validAfter++
    adaptation.violations
      .map { it.opcode?.let(::operationName) ?: it.kind.name }
      .distinct()
      .forEach { remaining[it] = (remaining[it] ?: 0) + 1 }
  }

  fun print() {
    println(
      "$validBefore of $documents valid, $validAfter after; still blocking: " +
        remaining.entries
          .sortedByDescending { it.value }
          .joinToString { "${it.key} (${it.value})" },
    )
  }
}

private val corpus =
  File("../../scripts/rc-catalog-corpus/corpus")
    .listFiles { file -> file.extension == "rc" }!!
    .sortedBy { it.name }
