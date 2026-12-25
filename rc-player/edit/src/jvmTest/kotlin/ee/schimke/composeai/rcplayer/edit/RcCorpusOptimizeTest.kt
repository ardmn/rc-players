package ee.schimke.composeai.rcplayer.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcLayoutTree
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.RcTimeSnapshot
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * [optimize] over the whole catalog corpus: every result must still decode to itself, still build
 * the layout tree the player would build, have no new profile violations — and, played, give every
 * value it still defines exactly what the original gave it.
 */
val RcCorpusOptimizeTest by testSuite {
  test("the corpus is there") { assertTrue(corpus.size > 100, "Corpus not found") }

  testSuite("optimizing keeps the document playing the same") {
    testFixture { OptimizeReport() }
      .closeWith { print() }
      .asParameterForAll {
        for (file in corpus) {
          test(file.name) { report ->
            val bytes = file.readBytes()
            val original = RcDocumentCodec.decode(bytes)
            val optimized = original.optimize()
            val encoded = RcDocumentCodec.encode(optimized)
            assertEquals(optimized, RcDocumentCodec.decode(encoded))

            val tree = runCatching { RcLayoutTree.build(RcDocumentLinker.link(original)) }
            if (tree.isSuccess) RcLayoutTree.build(RcDocumentLinker.link(optimized))
            assertTrue(
              optimized.validateFor(RcTargetProfiles.ANDROIDX).size <=
                original.validateFor(RcTargetProfiles.ANDROIDX).size,
            )
            if (tree.isSuccess) {
              assertSameValues(original, optimized, "optimized")
              // A widget whose host values are baked in: unbound, the original plays its defaults,
              // so hardcoding them and optimising must leave every value where it was.
              val baked = original.hardcodeUnboundNamedValues().optimize()
              RcLayoutTree.build(RcDocumentLinker.link(baked))
              assertSameValues(original, baked, "baked")
              report.bakedBytes += RcDocumentCodec.encode(baked).size
            }
            report.add(original, optimized, before = bytes.size, after = encoded.size)
          }
        }
      }
  }
}

/** What optimizing the corpus saved, printed once every document has been through it. */
private class OptimizeReport {
  private var documents = 0
  private var before = 0
  private var after = 0
  var bakedBytes = 0
  private val removedByOperation = mutableMapOf<String, Int>()
  private val sizes = mutableMapOf<String, Int>()

  fun add(original: RcDocument, optimized: RcDocument, before: Int, after: Int) {
    documents++
    this.before += before
    this.after += after
    optimized.sizeReport().byOperation.forEach { (op, size) -> sizes[op] = (sizes[op] ?: 0) + size }
    (original.sizeReport().byOperation.keys + optimized.sizeReport().byOperation.keys).forEach {
      val gone =
        original.operations.count { op -> operationName(op.opcode) == it } -
          optimized.operations.count { op -> operationName(op.opcode) == it }
      if (gone > 0) removedByOperation[it] = (removedByOperation[it] ?: 0) + gone
    }
  }

  fun print() {
    if (before == 0 || after == 0) return
    println(
      "Corpus of $documents: $before -> $after bytes (${100 - after * 100 / before}% smaller); " +
        "hardcoded and optimised: $bakedBytes bytes\n" +
        "Removed or folded: " +
        removedByOperation.entries
          .sortedByDescending { it.value }
          .joinToString { "${it.key} ${it.value}" } +
        "\nLargest after: " +
        sizes.entries
          .sortedByDescending { it.value }
          .take(10)
          .joinToString { "${it.key} ${it.value * 100 / after}%" },
    )
  }
}

private const val EPOCH = 1_760_000_000_000L

private val corpus =
  File("../../scripts/rc-catalog-corpus/corpus")
    .listFiles { file -> file.extension == "rc" }!!
    .sortedBy { it.name }

/** A clock that never moves, so two documents played side by side see the same instant. */
private val frozen =
  object : RcTimeSource {
    override fun currentTimeMillis(): Long = EPOCH

    override fun snapshot(epochMillis: Long): RcTimeSnapshot =
      RcTimeSource.System.snapshot(EPOCH).copy(offsetSeconds = 0)
  }

/** Plays both documents at one frozen instant and compares every value [optimized] defines. */
private fun assertSameValues(original: RcDocument, optimized: RcDocument, name: String) {
  fun play(document: RcDocument): RcPlayerState {
    val state = RcPlayerState(document, timeSource = frozen)
    state.applyLayoutContentStateOperations(RcDocumentLinker.link(document).operations)
    return state
  }
  val expected = play(original)
  val actual = play(optimized)
  optimized.operations
    .flatMap { it.definedIds().orEmpty() }
    .distinct()
    .forEach { id ->
      val word = RcFloatWord(0x7fc00000 or id)
      assertEquals(
        expected.resolve(word).toRawBits(),
        actual.resolve(word).toRawBits(),
        "$name float $id",
      )
      assertEquals(expected.integer(id), actual.integer(id), "$name integer $id")
      assertEquals(expected.text(id), actual.text(id), "$name text $id")
      assertEquals(expected.color(id), actual.color(id), "$name color $id")
    }
}
