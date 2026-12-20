package ee.schimke.composeai.rcplayer.aot.sample

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import ee.schimke.composeai.rcplayer.compose.RcPreparedDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocument

/** One way of compiling the sample documents, as the benchmark and the tests see it. */
class RcAotVariant(
  val name: String,
  val optimized: Boolean,
  val build: Map<String, () -> RcDocument>,
  val prepared: Map<String, () -> RcPreparedDocument>,
  val players: Map<String, @Composable (Modifier) -> Unit>,
)

object RcAotVariants {
  val compiled: List<RcAotVariant> =
    listOf(
      RcAotVariant(
        "bytes",
        optimized = false,
        ee.schimke.composeai.rcplayer.aot.sample.bytes.RcAotDocuments.build,
        ee.schimke.composeai.rcplayer.aot.sample.bytes.RcAotDocuments.prepared,
        ee.schimke.composeai.rcplayer.aot.sample.bytes.RcAotDocuments.players,
      ),
      RcAotVariant(
        "bytesopt",
        optimized = true,
        ee.schimke.composeai.rcplayer.aot.sample.bytesopt.RcAotDocuments.build,
        ee.schimke.composeai.rcplayer.aot.sample.bytesopt.RcAotDocuments.prepared,
        ee.schimke.composeai.rcplayer.aot.sample.bytesopt.RcAotDocuments.players,
      ),
      RcAotVariant(
        "document",
        optimized = false,
        ee.schimke.composeai.rcplayer.aot.sample.document.RcAotDocuments.build,
        ee.schimke.composeai.rcplayer.aot.sample.document.RcAotDocuments.prepared,
        ee.schimke.composeai.rcplayer.aot.sample.document.RcAotDocuments.players,
      ),
      RcAotVariant(
        "optimized",
        optimized = true,
        ee.schimke.composeai.rcplayer.aot.sample.optimized.RcAotDocuments.build,
        ee.schimke.composeai.rcplayer.aot.sample.optimized.RcAotDocuments.prepared,
        ee.schimke.composeai.rcplayer.aot.sample.optimized.RcAotDocuments.players,
      ),
    )

  fun named(name: String): RcAotVariant = compiled.first { it.name == name }
}

/** The second proof of concept: documents compiled straight to Compose, with no player. */
object RcAotDirect {
  val players: Map<String, @Composable (Modifier) -> Unit> =
    ee.schimke.composeai.rcplayer.aot.sample.direct.RcAotDocuments.players

  /** Each document's width and height, which the direct compiler knows at build time. */
  val sizes: Map<String, Pair<Int, Int>> =
    ee.schimke.composeai.rcplayer.aot.sample.direct.RcAotDocuments.sizes
}
