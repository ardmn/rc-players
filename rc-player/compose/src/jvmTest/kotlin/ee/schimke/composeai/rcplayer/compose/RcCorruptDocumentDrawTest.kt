package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import java.io.File
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertTrue

/**
 * Corrupt documents a host may be handed (a damaged download, a careless or hostile catalog): each
 * must be refused as it is decoded or prepared, or drawn, never fail the host's composition or
 * draw. A document that decodes and prepares has passed every check a host can make before it plays
 * it.
 */
class RcCorruptDocumentDrawTest {
  private val corpus = File("../../scripts/rc-catalog-corpus/corpus")

  @Test
  fun corruptDocumentsThatPrepareDrawWithoutFailingTheHost() {
    val originals = CORPUS_DOCUMENTS.map { name -> File(corpus, name).readBytes() }
    val random = Random(20261219)
    val failures = mutableListOf<Pair<String, Throwable>>()
    var drawn = 0
    for ((index, original) in originals.withIndex()) {
      repeat(CORRUPTIONS_PER_DOCUMENT) { i ->
        val bytes = original.copyOf()
        repeat(1 + random.nextInt(3)) {
          val at = HEADER_BYTES + random.nextInt(bytes.size - HEADER_BYTES)
          bytes[at] = random.nextInt(256).toByte()
        }
        val prepared =
          try {
            RcPreparedDocument(RcDocumentCodec.decode(bytes))
          } catch (_: Exception) {
            return@repeat // Refused before play: what a host wants.
          }
        drawn++
        var scene: ImageComposeScene? = null
        try {
          scene =
            ImageComposeScene(SIZE, SIZE, Density(1f)) {
              RcComposePlayer(prepared, namedValues = mutableStateMapOf<String, RcNamedValue>())
            }
          repeat(2) { frame -> scene.render(frame * NEXT_FRAME).close() }
        } catch (error: Throwable) {
          failures += "${CORPUS_DOCUMENTS[index]}#$i" to error
        } finally {
          runCatching { scene?.close() }
        }
      }
    }
    val signatures = failures.groupBy { (_, e) ->
      val root = generateSequence(e) { it.cause?.takeIf { c -> c !== it } }.last()
      "${root::class.simpleName}: ${root.message?.take(90)} @ ${root.stackTrace.firstOrNull { it.className.startsWith("ee.schimke") }}"
    }
    println("drew $drawn corrupt documents that prepared; ${failures.size} failed the host")
    signatures.forEach { (k, v) -> println("  ${v.size}x $k (e.g. ${v.first().first})") }
    assertTrue(failures.isEmpty(), "${failures.size} of $drawn failed the host: ${signatures.keys}")
  }

  private companion object {
    val CORPUS_DOCUMENTS =
      listOf(
        "button-compact__ideal__outlined__compact.rc",
        "stepper__ideal__icon__compact.rc",
        "shape-materialshapes__ideal__soft-boom__compact.rc",
        "levelindicator__ideal__low__225dp.rc",
        "pageindicator-horizontal__ideal__many-pages__192dp.rc",
        "iconbutton-tonal__ideal__large__compact.rc",
      )
    const val CORRUPTIONS_PER_DOCUMENT = 150
    const val HEADER_BYTES = 16
    const val SIZE = 240
    const val NEXT_FRAME = 16_000_000L
  }
}
