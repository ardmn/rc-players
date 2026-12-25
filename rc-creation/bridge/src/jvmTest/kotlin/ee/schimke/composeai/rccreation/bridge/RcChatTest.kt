@file:OptIn(ExperimentalRcCreationApi::class)

package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.snapshots.Snapshot
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.editstream.RcStreamEvent
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamOptions
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.editstream.RcStreamValue
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import io.ktor.client.HttpClient
import io.ktor.client.engine.cio.CIO as ClientCIO
import io.ktor.client.plugins.websocket.WebSockets as ClientWebSockets
import io.ktor.client.plugins.websocket.webSocket
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.readRawBytes
import io.ktor.http.HttpStatusCode
import io.ktor.server.application.install
import io.ktor.server.cio.CIO
import io.ktor.server.engine.embeddedServer
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.response.respondBytes
import io.ktor.server.response.respondText
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.routing
import io.ktor.server.websocket.WebSockets as ServerWebSockets
import io.ktor.server.websocket.webSocket
import io.ktor.websocket.CloseReason
import io.ktor.websocket.Frame
import io.ktor.websocket.close
import io.ktor.websocket.readBytes
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout

/**
 * An AI chat app over RC streams (docs/design/RC_STREAM_CHAT.md), end to end over HTTP: each reply
 * is a document the server composes while a model writes it, and a fixed document once it is done.
 *
 * A client loads the chat's page, draws each finished reply from its bytes and the live one from
 * its snapshot, then follows the live one by long-polls from that snapshot (and another client over
 * a WebSocket) until the reply finishes: each follows changesets and ends holding the exact final
 * version the page then lists. A tap on the live reply's "Stop" posts an event that stops the
 * model. A client that comes back after the reply finished, holding an old snapshot, gets one
 * changeset to the final version and `End`.
 */
val RcChatTest by testSuite {
  test("a chat reply is followed live from its snapshot and ends fixed") {
    runBlocking {
      val scope = CoroutineScope(coroutineContext + Job())
      val chat = Chat(scope)
      val server =
        embeddedServer(CIO, port = 0) {
            install(ServerWebSockets)
            routing {
              get("/chat") { call.respondText(chat.page()) }
              get("/rc/{id}.rc") {
                val reply = chat.byId.getValue(call.parameters["id"]!!)
                val bytes = reply.final ?: reply.host.latest()
                if (bytes == null) call.respond(HttpStatusCode.NotFound)
                else call.respondBytes(bytes)
              }
              // A long-poll: the version the player holds is in the request; the answer is held
              // until there is something it does not hold, for at most a few seconds here.
              get("/rc/{id}/next") {
                val reply = chat.byId.getValue(call.parameters["id"]!!)
                val q = call.request.queryParameters
                val messages =
                  reply.host.next(
                    held = q["held"]!!.toULong().toLong(),
                    stream = q["stream"]!!.toULong().toLong(),
                    timeoutMillis = 2_000,
                  )
                if (messages.size == 1) call.respond(HttpStatusCode.NoContent)
                else call.respondBytes(RcStreamMessage.encodeFrames(messages))
              }
              post("/rc/{id}/up") {
                val reply = chat.byId.getValue(call.parameters["id"]!!)
                for (message in RcStreamMessage.decodeFrames(call.receive<ByteArray>())) {
                  if (message is RcStreamMessage.Event) reply.host.event(message.event)
                }
                call.respond(HttpStatusCode.NoContent)
              }
              webSocket("/rc/{id}") {
                val reply = chat.byId.getValue(call.parameters["id"]!!)
                val upstream =
                  kotlinx.coroutines.flow.channelFlow {
                    for (frame in incoming) {
                      if (frame is Frame.Binary) {
                        RcStreamMessage.decodeUpstream(frame.readBytes())?.let { send(it) }
                      }
                    }
                  }
                reply.host.connect(upstream).collect {
                  outgoing.send(Frame.Binary(true, it.encode()))
                }
                // Closed after what was sent: a handler that just returns may drop the last frames.
                close(CloseReason(CloseReason.Codes.NORMAL, "end"))
              }
            }
          }
          .start(wait = false)
      val port = server.engine.resolvedConnectors().first().port
      val base = "http://127.0.0.1:$port"
      val client = HttpClient(ClientCIO) { install(ClientWebSockets) }

      /** Follows reply [id] by long-polls from what [player] holds, until its stream ends. */
      suspend fun poll(
        id: String,
        player: RcStreamReceiver,
        onUpdate: () -> Unit = {},
      ): Pair<Int, Int> {
        var changesets = 0
        var documents = 0
        while (player.endReason == null) {
          val response =
            client.get(
              "$base/rc/$id/next?stream=${player.stream.toULong()}" +
                "&held=${(player.current?.contentHash64 ?: 0L).toULong()}",
            )
          if (response.status == HttpStatusCode.NoContent) continue
          for (message in RcStreamMessage.decodeFrames(response.readRawBytes())) {
            message as RcStreamMessage.Downstream
            if (message is RcStreamMessage.Changeset) changesets++
            if (message is RcStreamMessage.Document) documents++
            player.receive(message)
          }
          onUpdate()
        }
        return changesets to documents
      }

      fun texts(bytes: ByteArray) =
        RcWireIndex.of(bytes).document().operations.filterIsInstance<RcTextData>().map { it.text }

      withTimeout(120_000) {
        // Two turns already done: the page lists them as fixed documents.
        repeat(2) {
          chat.start(paragraphs = 2, words = 10, tokenMillis = 1).done.await()
        }
        // The third is being written as the client opens the chat. The model is held mid-reply
        // while the client loads the page and the snapshot, and again until the socket client is
        // following, so the reply cannot finish first however slow the host is.
        lateinit var opened: Pause
        lateinit var socketFollows: Pause
        val live =
          chat.start(paragraphs = 6, words = 40) {
            opened = pauseBefore(2)
            socketFollows = pauseBefore(3)
          }
        opened.reached.await()
        while (
          live.host.latest()?.let { bytes -> texts(bytes).any { "word1.39" in it } } != true
        ) delay(5)

        val page =
          client.get("$base/chat").readRawBytes().decodeToString().lines().filter {
            it.isNotBlank()
          }
        assertEquals(
          listOf("final", "final", "live"),
          page.map { it.split(" ")[1] },
          page.toString(),
        )
        for (line in page.filter { " final " in it }) {
          val (id, _, hash) = line.split(" ")
          val bytes = client.get("$base/rc/$id.rc").readRawBytes()
          assertEquals(hash, hash(bytes).toString(), "$id's bytes are the version the page names")
          assertTrue("Stop" !in texts(bytes), "a finished reply offers no Stop")
        }

        // The live reply: draw its snapshot, then follow it from there.
        val (id, _, stream) = page.last().split(" ")
        val snapshot = client.get("$base/rc/$id.rc").readRawBytes()
        val polling = RcStreamReceiver()
        polling.hold(stream.toULong().toLong(), snapshot)

        // Another client follows the same reply over a WebSocket, also from the snapshot.
        val socketPlayer = RcStreamReceiver().apply { hold(stream.toULong().toLong(), snapshot) }
        val socketMessages = CopyOnWriteArrayList<RcStreamMessage.Downstream>()
        val socket = launch {
          client.webSocket(host = "127.0.0.1", port = port, path = "/rc/$id") {
            for (frame in incoming) {
              if (frame !is Frame.Binary) continue
              val message = RcStreamMessage.decodeDownstream(frame.readBytes()) ?: continue
              socketMessages += message
              val update = socketPlayer.receive(message)
              // Not waited on: the server may have closed already, with what is left still to read.
              update.upstream.forEach { outgoing.trySend(Frame.Binary(true, it.encode())) }
              socketPlayer.ack(update)?.let { outgoing.trySend(Frame.Binary(true, it.encode())) }
            }
          }
        }

        // The model writes on to its next pause; the socket client, holding the snapshot, gets that
        // as a changeset once the server knows what it holds. Then the model may finish.
        opened.resume.complete(Unit)
        socketFollows.reached.await()
        while (socketMessages.none { it is RcStreamMessage.Changeset }) delay(5)
        socketFollows.resume.complete(Unit)

        val (changesets, documents) = poll(id, polling)
        socket.join()
        live.done.await()
        val final = live.final!!
        val finalTexts = texts(final)

        // Each poll names its base, so even the final poll can use a changeset.
        assertEquals(0, documents, "the polling client continued from its snapshot")
        assertTrue(changesets > 0)
        assertTrue(
          polling.current!!.bytes.contentEquals(final),
          "the polling client holds the final",
        )
        assertTrue(
          socketPlayer.current!!.bytes.contentEquals(final),
          "the socket client holds the final",
        )
        assertEquals(RcStreamMessage.END_DONE, polling.endReason)
        assertEquals(RcStreamMessage.End(RcStreamMessage.END_DONE), socketMessages.last())
        // If the last ACK is still in flight, only the terminal batch may include a keyframe.
        assertTrue(
          socketMessages.dropLast(2).none { it is RcStreamMessage.Document },
          "$socketMessages",
        )
        val terminal = socketMessages[socketMessages.lastIndex - 1]
        if (terminal is RcStreamMessage.Document) assertTrue(terminal.bytes.contentEquals(final))
        // The final version has every token the model wrote, and no Stop any more: the finish
        // rendered the model's last write before it ended the stream.
        assertEquals("word5.39", finalTexts.last { it.startsWith("word") }.split(" ").last())
        assertTrue("Stop" !in finalTexts)
        // The page now lists it as fixed, by the same hash.
        val after = client.get("$base/chat").readRawBytes().decodeToString().lines()
        assertTrue(after.any { it == "$id final ${hash(final)}" }, after.toString())

        // A client that left with the old snapshot comes back after the reply finished: one
        // changeset from it to the final version, and End.
        val late = RcStreamReceiver().apply { hold(stream.toULong().toLong(), snapshot) }
        val (lateChangesets, lateDocuments) = poll(id, late)
        assertEquals(1 to 0, lateChangesets to lateDocuments)
        assertTrue(late.current!!.bytes.contentEquals(final))
        // A socket that connects after the end, saying nothing: the final version and End at once.
        val after2 = reply(chat, id).host.connect(emptyFlow())
        val lateSocket = mutableListOf<RcStreamMessage.Downstream>()
        after2.collect { lateSocket += it }
        assertEquals(3, lateSocket.size, "$lateSocket")
        assertTrue((lateSocket[1] as RcStreamMessage.Document).bytes.contentEquals(final))

        // A reply the user stops: a tap on its Stop posts the event, and the model stops writing.
        // Held mid-reply until the tap lands, so it is still writing when the user stops it.
        lateinit var tapped: Pause
        val stopped = chat.start(paragraphs = 50, words = 40) { tapped = pauseBefore(2) }
        tapped.reached.await()
        val stopper = RcStreamReceiver()
        val following = launch { poll(stopped.id, stopper) }
        while (stopper.current?.let { "Stop" in texts(it.bytes) } != true) delay(5)
        client.post("$base/rc/${stopped.id}/up") {
          setBody(
            RcStreamMessage.encodeFrames(
              listOf(
                RcStreamMessage.Event(RcStreamEvent.HostNamedAction("stop", RcStreamValue.None)),
              ),
            ),
          )
        }
        tapped.resume.complete(Unit)
        following.join()
        stopped.done.await()
        val stoppedTexts = texts(stopper.current!!.bytes)
        assertEquals("(stopped)", stoppedTexts.last())
        assertTrue(stopped.paragraphs.size < 50)
        assertTrue(stopper.current!!.bytes.contentEquals(stopped.final!!))

        println(
          "CHAT reply ${final.size} bytes final; polled $changesets changesets, " +
            "socket ${socketMessages.count { it is RcStreamMessage.Changeset }} changesets, " +
            "${socketMessages.filterIsInstance<RcStreamMessage.Changeset>().sumOf { it.changeset.size }} bytes",
        )
      }
      client.close()
      server.stop(100, 1_000)
      scope.cancel()
    }
  }
}

/** One reply: the paragraphs the model has written so far, and whether it was told to stop. */
private class Reply(val id: String) {
  val paragraphs = mutableStateListOf<String>()
  val stopped = mutableStateOf(false)
  val writing = mutableStateOf(true)
  lateinit var host: RcDocumentHost
  @Volatile var final: ByteArray? = null
  val done = CompletableDeferred<Unit>()
  /** Where the model stops before writing a paragraph, until the test lets it go on. */
  val pauses = ConcurrentHashMap<Int, Pause>()

  fun pauseBefore(paragraph: Int) = Pause().also { pauses[paragraph] = it }
}

/** A point the model reaches, and waits at until [resume] completes. */
private class Pause {
  val reached = CompletableDeferred<Unit>()
  val resume = CompletableDeferred<Unit>()
}

private class Chat(val scope: CoroutineScope) {
  val replies = CopyOnWriteArrayList<Reply>()
  val byId = ConcurrentHashMap<String, Reply>()
}

@Composable
private fun ReplyContent(reply: Reply) {
  val stop = LocalRcHostBridge.current.action("stop") { reply.stopped.value = true }
  RemoteColumn {
    RemoteText("Assistant".rs)
    // A paragraph per keyed component: only the last one changes as the model writes.
    reply.paragraphs.forEachIndexed { i, paragraph -> key(i) { RemoteText(paragraph.rs) } }
    if (reply.writing.value && !reply.stopped.value) {
      RemoteBox(RemoteModifier.clickable(stop)) { RemoteText("Stop".rs) }
    }
  }
}

/** A model that writes [paragraphs] paragraphs of [words] words, a few tokens at a time. */
private suspend fun write(reply: Reply, paragraphs: Int, words: Int, tokenMillis: Long) {
  for (p in 0 until paragraphs) {
    reply.pauses[p]?.let {
      it.reached.complete(Unit)
      it.resume.await()
    }
    Snapshot.withMutableSnapshot { reply.paragraphs += "" }
    for (w in 0 until words) {
      if (Snapshot.withMutableSnapshot { reply.stopped.value }) {
        Snapshot.withMutableSnapshot { reply.paragraphs += "(stopped)" }
        return
      }
      Snapshot.withMutableSnapshot {
        val last = reply.paragraphs.lastIndex
        reply.paragraphs[last] = reply.paragraphs[last] + (if (w == 0) "" else " ") + "word$p.$w"
      }
      delay(tokenMillis)
    }
  }
}

private fun Chat.start(
  paragraphs: Int,
  words: Int,
  tokenMillis: Long = 3,
  pauses: Reply.() -> Unit = {},
): Reply {
  val reply = Reply("m${replies.size}").apply(pauses)
  reply.host =
    scope.rcDocumentHost(
      RemoteCreationDisplayInfo(400, 2000, 160),
      // A reply makes hundreds of small versions: keep them all, so a client holding any
      // snapshot of it gets a changeset (still bounded by historyBytes).
      options = RcStreamOptions(ringSize = 1024),
    ) {
      ReplyContent(reply)
    }
  replies += reply
  byId[reply.id] = reply
  scope.launch {
    write(reply, paragraphs, words, tokenMillis)
    Snapshot.withMutableSnapshot { reply.writing.value = false }
    // The model is done: render its last tokens, then end the stream with that version.
    reply.host.finish()
    reply.final = reply.host.latest()
    reply.done.complete(Unit)
  }
  return reply
}

/**
 * The chat's page: a line per reply, `<id> final <hash>` or `<id> live <stream> <hash>`; the bytes
 * are at `/rc/<id>.rc`.
 */
private suspend fun Chat.page(): String = buildString {
  for (reply in replies) {
    val final = reply.final
    if (final != null) appendLine("${reply.id} final ${hash(final)}")
    else {
      val latest = reply.host.latest() ?: continue
      appendLine("${reply.id} live ${reply.host.stream.toULong()} ${hash(latest)}")
    }
  }
}

private fun hash(bytes: ByteArray) = RcWireIndex.of(bytes).contentHash64.toULong()

private fun reply(chat: Chat, id: String) = chat.byId.getValue(id)
