package ee.schimke.composeai.rcplayer.edit

import ee.schimke.composeai.rcplayer.editstream.RcEdits
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.editstream.applyEdits
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import java.io.File
import java.util.zip.Deflater
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Edit streams over realistic sequences: every pair replays to exactly the next document, an
 * unrelated document costs at most one byte over itself, and the edits for the small changes a
 * simulator screen makes are a small fraction of a document. The measurements the design doc quotes
 * (docs/design/RC_EDIT_STREAM.md) are printed here and written to
 * `build/reports/edit-stream/metrics.md`.
 */
class RcEditStreamTest {
  @Test
  fun everyScenarioPairReplaysToExactlyTheNextDocument() {
    for ((name, frames) in RcEditStreamScenarios.all) {
      val encoder = RcEditEncoder()
      var player: RcWireIndex? = null
      for ((frame, next) in frames.withIndex()) {
        val edits = encoder.encode(next)
        assertTrue(edits.size <= next.size + 1, "$name/$frame: ${edits.size} > ${next.size} + 1")
        // The receiving end holds only its index and applies each frame's edits to it.
        player = player?.applyEdits(edits) ?: RcWireIndex.of(RcEdits.apply(ByteArray(0), edits))
        assertContentEquals(next, player.bytes, "$name/$frame")
        assertEquals(RcDocumentCodec.decode(next), player.document(), "$name/$frame")
        // And with nothing kept: the previous bytes alone.
        if (frame > 0) assertContentEquals(next, RcEdits.apply(frames[frame - 1], edits))
      }
    }
  }

  @Test
  fun smallChangesCostASmallFractionOfTheDocument() {
    val stats = RcEditStreamScenarios.all.mapValues { (_, frames) -> sizes(frames) }
    fun average(name: String) = stats.getValue(name).let { it.edits.toDouble() / it.pairs }
    assertTrue(average("clock") < 24, "clock: ${average("clock")} bytes a frame")
    assertTrue(average("toggle") < 40, "toggle: ${average("toggle")} bytes a frame")
    assertTrue(average("typing") < 64, "typing: ${average("typing")} bytes a frame")
    for (name in listOf("clock", "toggle", "scroll", "insert-row", "typing", "mixed")) {
      val s = stats.getValue(name)
      assertTrue(s.edits * 4 < s.documents, "$name: ${s.edits} edit bytes for ${s.documents}")
    }
    val unrelated = stats.getValue("unrelated")
    assertTrue(unrelated.edits <= unrelated.documents + unrelated.pairs, "unrelated: $unrelated")
  }

  @Test
  fun anInsertedRowIsARemapNotAChangeToEverythingAfterIt() {
    val frames = RcEditStreamScenarios.insertRow()
    val edits = rcEdits(frames[1], frames[2])
    val summary = RcEdits.summarize(edits)
    assertTrue(summary.remapSteps in 1..3, "$summary")
    assertTrue(summary.remappedOperations > 50, "$summary")
    // The new row's own operations (about 420 bytes) and the rows below it, whose alternating
    // background swapped: nothing for the operations that only name later ids.
    assertTrue(edits.size < frames[2].size / 8, "${edits.size} bytes: $summary")
    assertContentEquals(frames[2], RcEdits.apply(frames[1], edits))
  }

  @Test
  fun everyAdjacentCorpusPairReplaysExactly() {
    val corpus =
      File("../../scripts/rc-catalog-corpus/corpus")
        .listFiles { file -> file.extension == "rc" }!!
        .sortedBy { it.name }
        .map { it.readBytes() } +
        listOf("cadence-headphone-0.1.19.rc", "cadence-headphone-fixed.rc").map {
          File("src/jvmTest/fixtures/$it").readBytes()
        }
    assertTrue(corpus.size > 100)
    var edits = 0L
    var documents = 0L
    for (k in 1 until corpus.size) {
      val previous = corpus[k - 1]
      val next = corpus[k]
      val list = rcEdits(previous, next)
      assertTrue(list.size <= next.size + 1, "pair $k: ${list.size} > ${next.size} + 1")
      assertContentEquals(next, RcEdits.apply(previous, list), "pair $k")
      edits += list.size
      documents += next.size
    }
    println("corpus: ${corpus.size - 1} adjacent pairs, $edits edit bytes for $documents")
  }

  @Test
  fun aScanTilesTheDocumentAndDecodesAsDecodeDoes() {
    val corpus =
      File("../../scripts/rc-catalog-corpus/corpus").listFiles { file -> file.extension == "rc" }!!
    for (file in corpus) {
      val bytes = file.readBytes()
      val index = RcWireIndex.of(bytes)
      assertEquals(0, index.start(0))
      for (i in 0 until index.operationCount - 1) assertEquals(index.end(i), index.start(i + 1))
      assertEquals(bytes.size, index.end(index.operationCount - 1))
      assertEquals(RcDocumentCodec.decode(bytes), index.document(), file.name)
    }
  }

  /** The numbers docs/design/RC_EDIT_STREAM.md quotes. */
  @Test
  fun measure() {
    // The first pass warms the JIT for every scenario; the second is reported.
    var report = ""
    repeat(2) { report = table() }
    println(report)
    File("build/reports/edit-stream").apply { mkdirs() }.resolve("metrics.md").writeText(report)
  }

  private fun table(): String {
    return buildString {
      appendLine(
        "| scenario | doc bytes (avg) | doc deflated | edit bytes (avg) | edits deflated | " +
          "derive µs | replay µs | full decode µs |",
      )
      appendLine("|---|---:|---:|---:|---:|---:|---:|---:|")
      for ((name, frames) in RcEditStreamScenarios.all) {
        val pairs = frames.size - 1
        val indexes = frames.map { RcWireIndex.of(it) }
        val edits = (1..pairs).map { indexes[it - 1].editsTo(indexes[it]) }
        val documentBytes = frames.drop(1).sumOf { it.size } / pairs
        val documentDeflated = frames.drop(1).sumOf { deflated(it) } / pairs
        val editBytes = edits.sumOf { it.size } / pairs.toDouble()
        val editsDeflated = edits.sumOf { minOf(it.size, deflated(it)) } / pairs.toDouble()
        // Derive: from the previous document's index (kept from the last frame) and the next
        // document's bytes, which the sender scans once.
        val derive =
          time {
            var previous = indexes[0]
            for (k in 1..pairs) {
              val next = RcWireIndex.of(frames[k])
              previous.editsTo(next)
              previous = next
            }
          } / pairs
        // Replay: onto the receiver's index, carried from frame to frame.
        val replay =
          time {
            var index = indexes[0]
            for (k in 1..pairs) index = index.applyEdits(edits[k - 1])
          } / pairs
        val decode = time { for (k in 1..pairs) RcDocumentCodec.decode(frames[k]) } / pairs
        appendLine(
          "| $name | $documentBytes | $documentDeflated | ${"%.1f".format(editBytes)} | " +
            "${"%.1f".format(editsDeflated)} | ${"%.1f".format(derive)} | " +
            "${"%.1f".format(replay)} | ${"%.1f".format(decode)} |",
        )
      }
    }
  }

  private data class Sizes(val pairs: Int, val documents: Long, val edits: Long)

  private fun sizes(frames: List<ByteArray>): Sizes {
    var edits = 0L
    var documents = 0L
    for (k in 1 until frames.size) {
      edits += rcEdits(frames[k - 1], frames[k]).size
      documents += frames[k].size
    }
    return Sizes(frames.size - 1, documents, edits)
  }

  private fun deflated(bytes: ByteArray): Int {
    val deflater = Deflater(Deflater.BEST_COMPRESSION, true)
    deflater.setInput(bytes)
    deflater.finish()
    val buffer = ByteArray(bytes.size + 64)
    val size = deflater.deflate(buffer)
    deflater.end()
    return size
  }

  /** Microseconds [block] takes, the median of repeated runs after a warm-up. */
  private fun time(block: () -> Unit): Double {
    repeat(30) { block() }
    val runs =
      DoubleArray(41) {
        val start = System.nanoTime()
        block()
        (System.nanoTime() - start) / 1_000.0
      }
    runs.sort()
    return runs[runs.size / 2]
  }
}
