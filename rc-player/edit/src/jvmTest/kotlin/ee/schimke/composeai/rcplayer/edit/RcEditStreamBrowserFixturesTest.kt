package ee.schimke.composeai.rcplayer.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamOptions
import ee.schimke.composeai.rcplayer.editstream.RcStreamSource
import java.io.File

/**
 * Writes every scenario's stream for the browser replay test (`scripts/rc-edit-stream/`), which
 * receives it with `:rc-player-edit-stream-js`'s Wasm build and checks each document comes out byte
 * for byte as it went in. Under `build/edit-stream-fixtures/<scenario>/`, message `n` is `n.frame`,
 * one downstream frame of a one-way stream as the server sends it, and `n.rc`, when that message
 * makes a version, the document the page must end up with.
 */
val RcEditStreamBrowserFixturesTest by testSuite {
  test("writes every scenario for the browser replay") {
    val root = File("build/edit-stream-fixtures").apply { deleteRecursively() }
    for ((name, frames) in RcEditStreamScenarios.all) {
      val dir = root.resolve(name).apply { mkdirs() }
      val source = RcStreamSource(RcStreamOptions(), stream = name.hashCode().toLong() or 1L)
      val sender = source.connect(oneWay = true)
      var n = 0
      fun write(messages: List<RcStreamMessage.Downstream>, document: ByteArray?) {
        for (message in messages) {
          dir.resolve("$n.frame").writeBytes(message.encode())
          if (document != null && message !is RcStreamMessage.Start) {
            dir.resolve("$n.rc").writeBytes(document)
          }
          n++
        }
      }
      source.publish(frames[0])
      write(sender.start(), frames[0])
      for (next in frames.drop(1)) write(source.publish(next)[sender].orEmpty(), next)
    }
  }
}
