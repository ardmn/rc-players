package ee.schimke.composeai.rcplayer.edit

import java.io.File
import kotlin.test.Test

/**
 * Writes every scenario's stream for the browser replay test (`scripts/rc-edit-stream/`), which
 * replays it with `:rc-player-edit-stream-js`'s Wasm build and checks each document comes out byte
 * for byte as it went in. Under `build/edit-stream-fixtures/<scenario>/`, frame `n` is `n.edits`,
 * what the server sends, and `n.rc`, the document the page must end up with.
 */
class RcEditStreamBrowserFixturesTest {
  @Test
  fun writesEveryScenarioForTheBrowserReplay() {
    val root = File("build/edit-stream-fixtures").apply { deleteRecursively() }
    for ((name, frames) in RcEditStreamScenarios.all) {
      val dir = root.resolve(name).apply { mkdirs() }
      val encoder = RcEditEncoder()
      for ((frame, next) in frames.withIndex()) {
        dir.resolve("$frame.edits").writeBytes(encoder.encode(next))
        dir.resolve("$frame.rc").writeBytes(next)
      }
    }
  }
}
