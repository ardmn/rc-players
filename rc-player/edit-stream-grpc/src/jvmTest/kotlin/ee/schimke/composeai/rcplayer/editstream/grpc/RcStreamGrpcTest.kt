package ee.schimke.composeai.rcplayer.editstream.grpc

import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import io.grpc.ManagedChannel
import io.grpc.Server
import io.grpc.Status
import io.grpc.StatusException
import io.grpc.inprocess.InProcessChannelBuilder
import io.grpc.inprocess.InProcessServerBuilder
import io.grpc.netty.shaded.io.grpc.netty.NettyChannelBuilder
import io.grpc.netty.shaded.io.grpc.netty.NettyServerBuilder
import java.io.ByteArrayInputStream
import java.net.InetSocketAddress
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout

/**
 * The stream session over gRPC: a player follows a creator by changesets, a dropped call resumes
 * from the version the player holds, `End` completes the call, and an unknown document is
 * NOT_FOUND. Run in-process and over HTTP/2 (Netty); the Android binder is `RcStreamBinderTest`'s.
 */
val RcStreamGrpcTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    testFixture {
      object {
        val creator = TestCreator()

        var dropFirst = false

        val closeables = ArrayList<() -> Unit>()

        val service = RcStreamGrpcService { document, upstream ->
          if (document != "settings") null
          else
            creator.connect(
              upstream,
              dropAfter = if (dropFirst && creator.connections == 0) 2 else null,
            )
        }

        fun shutDown() = closeables.reversed().forEach { it() }

        fun inProcess(): ManagedChannel {
          val name = InProcessServerBuilder.generateName()
          val server: Server =
            InProcessServerBuilder.forName(name).addService(service).build().start()
          val channel = InProcessChannelBuilder.forName(name).build()
          closeables += { server.shutdownNow() }
          closeables += { channel.shutdownNow() }
          return channel
        }

        fun http2(): ManagedChannel {
          val server =
            NettyServerBuilder.forAddress(InetSocketAddress("127.0.0.1", 0))
              .addService(service)
              .build()
              .start()
          val channel =
            NettyChannelBuilder.forAddress("127.0.0.1", server.port).usePlaintext().build()
          closeables += { server.shutdownNow() }
          closeables += { channel.shutdownNow() }
          return channel
        }

        fun follows(channel: ManagedChannel) = runBlocking {
          withTimeout(30_000) {
            creator.publish(screen(3))
            val player = RcStreamReceiver()
            val shown = CopyOnWriteArrayList<RcStreamReceiver.Update>()
            val playing = launch {
              channel
                .playRcStream("settings", player, RcStreamMessage.Display(400, 800, 1f))
                .collect {
                  shown += it
                }
            }
            for (minute in 42..46) {
              while (shown.size < minute - 41) delay(5)
              creator.publish(screen(3, "10:$minute"))
            }
            while (player.current?.bytes?.contentEquals(screen(3, "10:46")) != true) delay(5)
            creator.awaitAcknowledged(screen(3, "10:46"))
            creator.close()
            playing.join()
            assertEquals(RcStreamMessage.END_DONE, player.endReason)
            assertContentEquals(screen(3, "10:46"), player.current!!.bytes)
            assertEquals(6, shown.size, "every version reached the player")
            // The first version was whole; every later one a changeset.
            assertEquals(1 to 5, creator.documents to creator.changesets)
          }
        }
      }
    } closeWith
      {
        shutDown()
      } asContextForEach
      {
        test("a player follows in process") {
          follows(inProcess())
        }

        test("a player follows over http2") {
          follows(http2())
        }

        test("a dropped call resumes from the version the player holds") {
          runBlocking {
            dropFirst = true
            val channel = inProcess()
            withTimeout(30_000) {
              creator.publish(screen(3))
              val player = RcStreamReceiver()
              val playing =
                launch(Dispatchers.Default) {
                  channel.playRcStream("settings", player, retryDelayMillis = { 10 }).collect {}
                }
              while (player.current == null) delay(5)
              creator.publish(screen(3, "10:42"))
              // The first call drops after two versions; the player reconnects with what it holds.
              while (creator.connections < 2) delay(5)
              creator.publish(screen(4, "10:43"))
              while (player.current?.bytes?.contentEquals(screen(4, "10:43")) != true) delay(5)
              creator.awaitAcknowledged(screen(4, "10:43"))
              creator.close()
              playing.join()
              assertEquals(RcStreamMessage.END_DONE, player.endReason)
              assertEquals(2, creator.connections)
              // The second call continued from the version the player held: no whole document.
              assertEquals(1, creator.documents)
            }
          }
        }

        test("a document the server does not have is not found") {
          val channel = inProcess()
          val failure =
            assertFailsWith<StatusException> { channel.playRcStream("nowhere").toList() }
          assertEquals(Status.Code.NOT_FOUND, failure.status.code)
        }

        test("a frame is the proto message") {
          // `Frame { bytes frame = 1; }` of three bytes: field 1, length-delimited, length 3.
          val wire = FrameMarshaller.stream(byteArrayOf(7, 8, 9)).readBytes()
          assertContentEquals(byteArrayOf(0x0A, 3, 7, 8, 9), wire)
          // Fields a later version adds are skipped: a varint field 2, then the frame.
          val later = byteArrayOf(0x10, 0x96.toByte(), 0x01, 0x0A, 2, 5, 6)
          assertContentEquals(byteArrayOf(5, 6), FrameMarshaller.parse(ByteArrayInputStream(later)))
          // A long frame's length takes more than one byte.
          val long = ByteArray(300) { it.toByte() }
          assertContentEquals(long, FrameMarshaller.parse(FrameMarshaller.stream(long)))
          assertFailsWith<IllegalArgumentException> {
            FrameMarshaller.parse(ByteArrayInputStream(byteArrayOf(0x0A, 5, 1)))
          }
        }
      }
  }
