package ee.schimke.composeai.rcplayer.aot.benchmark.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.ReportDrawn
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTagsAsResourceId
import androidx.compose.ui.unit.dp
import ee.schimke.composeai.rcplayer.aot.benchmark.app.compose.RcAotDocuments as ComposeDocuments
import ee.schimke.composeai.rcplayer.aot.benchmark.app.player.RcAotDocuments as PlayerDocuments
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer

/**
 * One list of documents, played the way the `mode` extra names (`runtime`, `player` or `compose`;
 * runtime by default). Each document appears [REPEAT] times so the list scrolls long enough to
 * measure frames, and every row has the same fixed height in every mode, so the three lists lay out
 * identically and differ only in how each document is played.
 */
class BenchmarkActivity : ComponentActivity() {
  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    val mode = Mode.of(intent.getStringExtra(EXTRA_MODE))
    val players = players(mode)
    val rows = (0 until REPEAT).flatMap { round -> players.keys.map { round to it } }
    setContent {
      LazyColumn(
        Modifier.fillMaxSize().semantics { testTagsAsResourceId = true }.testTag("documents"),
      ) {
        items(rows, key = { (round, name) -> "$round/$name" }) { (_, name) ->
          Box(Modifier.fillMaxWidth().height(ROW_HEIGHT.dp).padding(4.dp)) {
            players.getValue(name)(Modifier.fillMaxSize())
          }
        }
        item { BasicText("${mode.name} · ${players.size} documents × $REPEAT") }
      }
      // Fully drawn once the first frame of documents has composed: the end of a startup.
      ReportDrawn()
    }
  }

  private fun players(mode: Mode): Map<String, @Composable (Modifier) -> Unit> =
    when (mode) {
      Mode.RUNTIME ->
        PlayerDocuments.players.keys.associateWith { name ->
          { modifier ->
            val bytes = remember(name) { assets.open(name).use { it.readBytes() } }
            RcComposePlayer(bytes = bytes, modifier = modifier)
          }
        }
      Mode.PLAYER -> PlayerDocuments.players
      Mode.COMPOSE -> ComposeDocuments.players
    }

  enum class Mode {
    RUNTIME,
    PLAYER,
    COMPOSE;

    companion object {
      fun of(extra: String?): Mode =
        entries.firstOrNull { it.name.equals(extra, ignoreCase = true) } ?: RUNTIME
    }
  }

  companion object {
    const val EXTRA_MODE: String = "mode"
    const val REPEAT: Int = 8
    const val ROW_HEIGHT: Int = 220
  }
}
