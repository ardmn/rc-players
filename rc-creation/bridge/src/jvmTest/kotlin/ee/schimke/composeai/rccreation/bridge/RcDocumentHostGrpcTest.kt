@file:OptIn(ExperimentalRcCreationApi::class)

package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.editstream.grpc.RcStreamGrpcService
import ee.schimke.composeai.rcplayer.editstream.grpc.playRcStream
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import io.grpc.ManagedChannel
import io.grpc.Server
import io.grpc.netty.shaded.io.grpc.netty.NettyChannelBuilder
import io.grpc.netty.shaded.io.grpc.netty.NettyServerBuilder
import java.net.InetSocketAddress
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicInteger
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.onCompletion
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout

/**
 * An [rcDocumentHost] served as the gRPC `RcStream` service over HTTP/2, the way a server or an
 * Android `Service` exposes one: players subscribe with `Follow` (`playRcStream`) and unsubscribe
 * by cancelling the call, which frees its place on the server at once; a player that subscribes
 * again with the version it holds gets one changeset. Content that fails ends the call with
 * `End(error)`, which the player does not retry; a creator that restarts from what it saved is
 * followed again by changeset, the player reconnecting on its own.
 */
val RcDocumentHostGrpcTest by testSuite {
  testFixture {
    object {
      val hosts = ConcurrentHashMap<String, RcDocumentHost>()

      /** Calls the server is serving now. */
      val following = AtomicInteger()

      /** Per call, the kinds of message the server sent. */
      val calls = CopyOnWriteArrayList<CopyOnWriteArrayList<String>>()

      val service = RcStreamGrpcService { name, upstream ->
        val host = hosts[name] ?: return@RcStreamGrpcService null
        val sent = CopyOnWriteArrayList<String>().also { calls += it }
        host
          .connect(upstream)
          .onStart { following.incrementAndGet() }
          .onEach { sent += it::class.simpleName!! }
          .onCompletion { following.decrementAndGet() }
      }

      val server: Server =
        NettyServerBuilder.forAddress(InetSocketAddress("127.0.0.1", 0))
          .addService(service)
          .build()
          .start()

      val channel: ManagedChannel =
        NettyChannelBuilder.forAddress("127.0.0.1", server.port).usePlaintext().build()

      fun shutDown() {
        channel.shutdownNow()
        server.shutdownNow()
      }
    }
  } closeWith
    {
      shutDown()
    } asContextForEach
    {
      test("a player subscribes unsubscribes and subscribes again for one changeset") {
        runBlocking {
          withTimeout(60_000) {
            val count = MutableStateFlow(0)
            val scope = CoroutineScope(coroutineContext + Job())
            hosts["counter"] =
              scope.rcDocumentHost(display) {
                val n by count.collectAsState()
                RemoteColumn {
                  RemoteText("Counter".rs)
                  RemoteText("Count $n".rs)
                }
              }
            val receiver = RcStreamReceiver()

            // Subscribe.
            var playing = launch { channel.playRcStream("counter", receiver).collect {} }
            receiver.awaitText("Count 0")
            count.value = 1
            receiver.awaitText("Count 1")
            assertEquals(1, following.get())

            // Unsubscribe: cancelling the call ends it on the server too.
            playing.cancel()
            playing.join()
            while (following.get() != 0) delay(5)

            // Five versions are made while nobody follows.
            for (n in 2..6) {
              count.value = n
              while (
                hosts.getValue("counter").latest()?.texts()?.contains("Count $n") != true
              ) delay(5)
            }

            // Subscribe again, holding "Count 1": one changeset for the five versions.
            playing = launch { channel.playRcStream("counter", receiver).collect {} }
            receiver.awaitText("Count 6")
            assertEquals(listOf("Start", "Changeset"), calls.last())

            // The document is closed: the call completes, and the player does not reconnect.
            hosts.getValue("counter").close()
            playing.join()
            assertEquals(RcStreamMessage.END_DONE, receiver.endReason)
            assertEquals("End", calls.last().last())
            assertEquals(2, calls.size)
            scope.cancel()
          }
        }
      }

      test("content that fails ends the call and the player does not retry") {
        runBlocking {
          withTimeout(60_000) {
            val fail = Channel<Unit>(1)
            val scope = CoroutineScope(coroutineContext + Job())
            hosts["fails"] =
              scope.rcDocumentHost(display) {
                LaunchedEffect(Unit) {
                  fail.receive()
                  error("the creator's effect failed")
                }
                RemoteText("Working".rs)
              }
            val receiver = RcStreamReceiver()
            val playing = launch { channel.playRcStream("fails", receiver).collect {} }
            receiver.awaitText("Working")
            fail.send(Unit)
            playing.join()
            assertEquals(RcStreamMessage.END_ERROR, receiver.endReason)
            assertEquals(listOf(listOf("Start", "Document", "End")), calls)
            scope.cancel()
          }
        }
      }

      test("a creator that restarts from what it saved is followed again by changeset") {
        runBlocking {
          withTimeout(60_000) {
            val count = MutableStateFlow(1)
            val content: @androidx.compose.runtime.Composable () -> Unit = {
              val n by count.collectAsState()
              RemoteColumn {
                RemoteText("Counter".rs)
                RemoteText("Count $n".rs)
              }
            }
            val first = CoroutineScope(coroutineContext + Job())
            val before = first.rcDocumentHost(display, content = content)
            hosts["counter"] = before
            val receiver = RcStreamReceiver()
            val playing = launch {
              channel.playRcStream("counter", receiver, retryDelayMillis = { 20L }).collect {}
            }
            receiver.awaitText("Count 1")

            // The creator goes away (its process restarted, say): the call fails with UNAVAILABLE
            // and
            // the player keeps trying. What it saved before it went is given to the new one.
            hosts.remove("counter")
            first.cancel()
            while (following.get() != 0) delay(5)
            val saved = before.save()
            count.value = 2

            val second = CoroutineScope(coroutineContext + Job())
            hosts["counter"] = second.rcDocumentHost(display, resume = saved, content = content)
            receiver.awaitText("Count 2")

            // The player resumed the same stream from the version it held: no whole document.
            val resumed = calls.last()
            assertEquals(listOf("Start", "Changeset"), resumed, "after the restart: $calls")
            assertTrue(calls.drop(1).flatten().none { it == "Document" }, "$calls")

            hosts.getValue("counter").close()
            playing.join()
            assertEquals(RcStreamMessage.END_DONE, receiver.endReason)
            second.cancel()
          }
        }
      }
    }
}

private val display = RemoteCreationDisplayInfo(400, 300, 160)

private suspend fun RcStreamReceiver.awaitText(text: String) {
  while (current?.texts()?.contains(text) != true) {
    check(endReason == null) { "ended ($endReason)" }
    delay(5)
  }
}

private fun ByteArray.texts(): List<String> = RcWireIndex.of(this).texts()

private fun RcWireIndex.texts(): List<String> =
  document().operations.filterIsInstance<RcTextData>().map { it.text }
