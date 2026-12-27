package ee.schimke.composeai.rctools

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.editstream.RcStreamEvent
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.editstream.RcStreamRecorder
import ee.schimke.composeai.rcplayer.editstream.RcStreamRecording
import io.ktor.client.HttpClient
import io.ktor.client.engine.cio.CIO
import io.ktor.client.plugins.websocket.WebSockets
import io.ktor.client.plugins.websocket.webSocket
import io.ktor.client.request.get
import io.ktor.client.statement.readRawBytes
import io.ktor.network.selector.SelectorManager
import io.ktor.network.sockets.InetSocketAddress
import io.ktor.network.sockets.aSocket
import io.ktor.network.sockets.openReadChannel
import io.ktor.network.sockets.openWriteChannel
import io.ktor.utils.io.readByte
import io.ktor.utils.io.writeFully
import io.ktor.websocket.Frame
import io.ktor.websocket.readBytes
import kotlin.test.assertContains
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

private fun CoroutineScope.socat(io: FakeIo, vararg arguments: String): Deferred<Int> =
  async(blocking) { run("rcsocat", arguments.toList(), io) }

/** The port a listening tool got, once it says so. */
private suspend fun FakeIo.port(): Int {
  val said = errors.first { PORT.containsMatchIn(it) }
  return PORT.find(said)!!.groupValues[1].toInt()
}

private val PORT = Regex("""(?:LISTEN|127\.0\.0\.1):(\d+)""")

val StreamToolsTest by testSuite {
  test("rctar lists the versions, and takes each out whole") {
    val files = mapOf("s.rcrec" to SESSION)
    assertEquals(
      listOf("1-0001-0.000.rc", "1-0002-0.100.rc", "1-0003-0.200.rc"),
      ok("rctar", "tf", "s.rcrec", files = files).lines.map { it.substringAfterLast(' ') },
    )
    assertContentEquals(HI, ok("rctar", "-xO", "-a", "0.15", "-f", "s.rcrec", files = files).bytes)
    val io = FakeIo("s.rcrec" to SESSION)
    assertEquals(0, run("rctar", listOf("xf", "s.rcrec", "-C", "out"), io))
    assertContentEquals(BYE, io.files["out/1-0003-0.200.rc"])
  }

  test("rctar makes a recording of documents on standard input") {
    val film = ok("rctar", "-c", "-n", "0.5", input = CARD + HI + BYE).bytes
    assertEquals(
      listOf("0.000.rc", "0.500.rc", "1.000.rc"),
      ok("rctar", "t", input = film).lines.map { it.substringAfterLast('-') },
    )
  }

  testSuite("rcsocat") {
    test("addresses") {
      val watch = Endpoint.parse("watch:a,b.rc,speed=2")
      assertEquals(listOf("WATCH", "a,b.rc", "2"), listOf(watch.kind, watch.where, watch["speed"]))
      val url = Endpoint.parse("ws://host:80/card?w=1,h=2")
      assertEquals("WS" to "ws://host:80/card?w=1,h=2", url.kind to url.where)
      assertEquals("::1" to 80, Endpoint.parse("TCP:[::1]:80").let { it.host to it.port })
      assertEquals("FILE", Endpoint.parse("card.rc").kind)
    }

    test("a stream becomes the newest document, or a recording of them all") {
      val io = FakeIo("s.rcrec" to SESSION)
      assertEquals(0, run("rcsocat", listOf("s.rcrec,speed=0", "now.rc"), io))
      assertContentEquals(BYE, io.files["now.rc"])
      assertEquals(0, run("rcsocat", listOf("s.rcrec,speed=0", "copy.rcrec"), io))
      assertEquals(3, ok("rctar", "tf", "copy.rcrec", files = io.files).lines.size)
    }

    test("a recording from standard input takes options") {
      val stream = ok("rcsocat", "-,speed=0,track=1", "-", input = SESSION).bytes
      assertEquals(3, ok("rctar", "t", input = stream).lines.size)
      assertEquals(2, tool("rcsocat", "-,speed=fast", "-", input = SESSION).status)
    }

    test("a document from standard input is a stream of one version") {
      assertContains(
        ok("rccat", input = ok("rcsocat", "-", "-", input = CARD).bytes).lines.last(),
        "1 version,",
      )
    }

    test("documents one after another are versions, however their bytes are cut") {
      val chunks = (CARD + HI + HI + BYE).toList().chunked(7).map { it.toByteArray() }
      val reader = DocumentReader()
      val read = chunks.flatMap(reader::take) + listOf(reader.rest())
      assertEquals(listOf(CARD, HI, HI, BYE).map { it.toList() }, read.map { it.toList() })
      val stream = ok("rcsocat", "-", "-", input = CARD + HI + HI + BYE).bytes
      assertEquals(3, ok("rctar", "t", input = stream).lines.size)
    }

    test("a document that is cut short is not one") {
      assertEquals(2, tool("rcsocat", "-", "-", input = CARD.copyOf(CARD.size - 3)).status)
      val reader = DocumentReader()
      reader.take(CARD.copyOf(CARD.size - 1))
      assertEquals(null, reader.settled())
      reader.take(CARD.copyOfRange(CARD.size - 1, CARD.size))
      assertContentEquals(CARD, reader.settled())
    }

    test("a recording can be written over itself, and is left alone when there is no source") {
      val io = FakeIo("s.rcrec" to SESSION)
      assertEquals(2, run("rcsocat", listOf("missing.rc", "s.rcrec"), io))
      assertContentEquals(SESSION, io.files["s.rcrec"])
      assertEquals(0, run("rcsocat", listOf("s.rcrec,speed=100", "s.rcrec"), io))
      val quick = RcStreamRecording.read(io.files.getValue("s.rcrec"))
      assertEquals(listOf(0L, 1000L, 2000L), quick.tracks.single().versions().map { it.micros })
    }

    test("the last version is shown as long as it was") {
      val chunks = ArrayList<ByteArray>()
      val recorder = RcStreamRecorder(chunks::add)
      val track = recorder.track(0)
      track.version(0, CARD)
      track.end(10_000_000)
      recorder.finish(20_000_000)
      val copy = ok("rcsocat", "-,speed=0", "-", input = joined(chunks)).bytes
      assertContentEquals(CARD, ok("rctar", "-xO", "-a", "9", input = copy).bytes)
      assertEquals(2, tool("rctar", "-xO", "-a", "11", input = copy).status)
      val quick = ok("rcsocat", "-,speed=1000", "-", input = joined(chunks)).bytes
      assertEquals(10_000, RcStreamRecording.read(quick).durationMicros)
    }

    test("a stream is done when it ends, though its connection is open") {
      val client = FakeIo()
      withContext(blocking) {
        val selector = SelectorManager(blocking)
        val server = aSocket(selector).tcp().bind("127.0.0.1", 0)
        val port = (server.localAddress as InetSocketAddress).port
        val following = socat(client, "TCP:127.0.0.1:$port", "now.rc")
        val socket = server.accept()
        val output = socket.openWriteChannel()
        output.writeFully(SESSION)
        output.flush()
        assertEquals(0, following.await())
        socket.close()
        server.close()
        selector.close()
      }
      assertContentEquals(BYE, client.files["now.rc"])
    }

    test("a stream goes over TCP whole") {
      val server = FakeIo("s.rcrec" to SESSION)
      val client = FakeIo()
      withContext(blocking) {
        val serving = socat(server, "-1", "s.rcrec,speed=0", "TCP-LISTEN:0")
        val port = server.port()
        assertEquals(0, socat(client, "TCP:127.0.0.1:$port", "copy.rcrec").await())
        assertEquals(0, serving.await())
      }
      assertEquals(3, ok("rctar", "tf", "copy.rcrec", files = client.files).lines.size)
    }

    test("serving once ends when the one it serves leaves, though no version comes") {
      val server = FakeIo("card.rc" to CARD)
      withContext(blocking) {
        val serving = socat(server, "-1", "WATCH:card.rc", "TCP-LISTEN:0")
        val selector = SelectorManager(blocking)
        val socket = aSocket(selector).tcp().connect("127.0.0.1", server.port())
        assertEquals(0x89.toByte(), socket.openReadChannel().readByte())
        socket.close()
        assertEquals(0, serving.await())
        selector.close()
      }
    }

    test("serving once ends with the first player, not with one that came later") {
      val server = FakeIo("card.rc" to CARD)
      withContext(blocking) {
        val serving = socat(server, "-v1", "WATCH:card.rc", "WS-LISTEN:0")
        val url = "ws://127.0.0.1:${server.port()}/"
        val client = HttpClient(CIO) { install(WebSockets) }
        client.webSocket(url) {
          incoming.receive()
          client.webSocket(url) { incoming.receive() }
          server.errors.first { "a player left" in it }
          assertEquals(null, withTimeoutOrNull(1000) { serving.await() })
        }
        assertEquals(0, serving.await())
        client.close()
      }
    }

    test("a tap goes back through a relay to the server it came from") {
      val origin = FakeIo("card.rc" to CARD)
      val relay = FakeIo()
      withContext(blocking) {
        val serving = socat(origin, "-v1", "card.rc", "WS-LISTEN:0")
        val port = origin.port()
        val relaying = socat(relay, "-1", "ws://127.0.0.1:$port/", "WS-LISTEN:0,path=/card")
        val url = "127.0.0.1:${relay.port()}/card"
        val client = HttpClient(CIO) { install(WebSockets) }
        client.webSocket("ws://$url") {
          val receiver = RcStreamReceiver()
          while (true) {
            val frame = incoming.receive() as? Frame.Binary ?: continue
            val message = RcStreamMessage.decodeDownstream(frame.readBytes()) ?: continue
            val update = receiver.receive(message)
            update.upstream.forEach { outgoing.send(Frame.Binary(true, it.encode())) }
            val version = update.version ?: continue
            assertContentEquals(CARD, version.bytes)
            break
          }
          val tap = RcStreamMessage.Event(RcStreamEvent.HostAction(7))
          outgoing.send(Frame.Binary(true, tap.encode()))
          origin.errors.first { "< HostAction" in it }
          assertContentEquals(CARD, client.get("http://$url").readRawBytes())
        }
        assertEquals(listOf(0, 0), listOf(relaying.await(), serving.await()))
        client.close()
      }
      assertContains(origin.errors.value, "actionId=7")
    }

    test("what cannot be reached is an error") {
      assertEquals(2, tool("rcsocat", "missing.rc", "now.rc").status)
      assertEquals(2, tool("rcsocat", "TCP-LISTEN:0", "now.rc").status)
      assertEquals(2, tool("rcsocat", "card.rc").status)
    }
  }
}
