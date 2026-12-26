package ee.schimke.composeai.rccreation.livesample

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.editstream.RcStreamEvent
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.editstream.RcStreamValue
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import io.ktor.client.HttpClient
import io.ktor.client.engine.cio.CIO
import io.ktor.client.plugins.websocket.WebSockets
import io.ktor.client.plugins.websocket.webSocket
import io.ktor.client.request.get
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.readRawBytes
import io.ktor.http.HttpStatusCode
import io.ktor.websocket.Frame
import io.ktor.websocket.readBytes
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.withContext

/** The server over HTTP and WebSockets, its database kept in memory. */
val SessionsServerTest by testSuite {
  testFixture { Served() } closeWith
    {
      close()
    } asContextForEach
    {
      test("GET answers with the document as it is now") {
        assertEquals(
          listOf("Compose", "Keynote", "Main · 0 votes", "Side · 3 votes"),
          texts(get("/sessions").readRawBytes()),
        )
        assertEquals(
          listOf("Compose", "Side · 3 votes"),
          texts(get("/sessions/Side").readRawBytes()),
        )
      }

      test("a room with no sessions is not found") {
        assertEquals(HttpStatusCode.NotFound, get("/sessions/Attic").status)
      }

      test("a tap votes in the database, and the vote comes back as a changeset") {
        withContext(Dispatchers.Default) {
          val receiver = RcStreamReceiver()
          val shown = ArrayList<List<String>>()
          var last: RcStreamMessage? = null
          client.webSocket("ws://127.0.0.1:${port()}/sessions/Main") {
            suspend fun say(message: RcStreamMessage.Upstream) =
              outgoing.send(Frame.Binary(true, message.encode()))
            for (frame in incoming) {
              if (frame !is Frame.Binary) continue
              val message = checkNotNull(RcStreamMessage.decodeDownstream(frame.readBytes()))
              last = message
              val update = receiver.receive(message)
              update.upstream.forEach { say(it) }
              receiver.ack(update)?.let { say(it) }
              val version = update.version ?: continue
              shown += texts(version.bytes)
              if (shown.size == 2) break
              say(
                RcStreamMessage.Event(RcStreamEvent.HostNamedAction("vote-1", RcStreamValue.None)),
              )
            }
          }
          assertEquals(
            listOf(listOf("Keynote", "Main · 0 votes"), listOf("Keynote", "Main · 1 votes")),
            shown,
          )
          assertIs<RcStreamMessage.Changeset>(last)
        }
      }
    }
}

/** Messages as SpacetimeDB 2.19 sends them. */
val SpacetimeMessagesTest by testSuite {
  val first =
    """{"SubscribeMultiApplied":{"update":{"tables":[{"table_name":"session","updates":[{"deletes":[],"inserts":["{\"id\":1,\"title\":\"Keynote\",\"room\":\"Main\",\"votes\":0,\"live\":true}","{\"id\":2,\"title\":\"Compose\",\"room\":\"Side\",\"votes\":3,\"live\":false}"]}]}]}}}"""

  test("the first result, then a transaction that changes one row and deletes another") {
    val rows = LiveRows<UInt, Session>()
    rows.take("""{"IdentityToken":{}}""")
    assertEquals(false, rows.loaded)
    rows.take(first)
    assertEquals(setOf(1u, 2u), rows.rows.keys.toSet())
    rows.take(
      """{"TransactionUpdate":{"status":{"Committed":{"tables":[{"table_name":"session","updates":[{"deletes":["[1,\"Keynote\",\"Main\",0,true]","[2,\"Compose\",\"Side\",3,false]"],"inserts":["[1,\"Keynote\",\"Main\",1,true]"]}]}]}}}}""",
    )
    assertEquals(mapOf(1u to Session(1u, "Keynote", "Main", 1u, true)), rows.rows.toMap())
  }

  test("an id past a signed integer's range") {
    val rows = LiveRows<UInt, Session>()
    rows.take(first.replace("\\\"id\\\":1,", "\\\"id\\\":4294967295,"))
    assertEquals(setOf(UInt.MAX_VALUE, 2u), rows.rows.keys.toSet())
  }

  test("a refused subscription is an error") {
    assertFailsWith<IllegalStateException> {
      LiveRows<UInt, Session>().take("""{"SubscriptionError":{"error":"no such table"}}""")
    }
  }
}

private class Served : SessionStore {
  private val all =
    listOf(Session(1u, "Keynote", "Main", 0u, true), Session(2u, "Compose", "Side", 3u, false))
  private val scope = CoroutineScope(Dispatchers.Default + SupervisorJob())
  private val server = sessionsServer(scope.sessionDocuments(this), port = 0).start(wait = false)
  val client = HttpClient(CIO) { install(WebSockets) }

  override fun sessions(scope: CoroutineScope, room: String?): LiveSessions {
    val rows = LiveRows<UInt, Session>()
    rows.replace(all.filter { room == null || it.room == room }.associateBy { it.id })
    return LiveSessions(rows) { id ->
      val session = rows.rows.getValue(id)
      rows.update(mapOf(id to session.copy(votes = session.votes + 1u)))
    }
  }

  suspend fun port(): Int = server.engine.resolvedConnectors().first().port

  suspend fun get(path: String): HttpResponse = client.get("http://127.0.0.1:${port()}$path")

  fun close() {
    client.close()
    server.stop(0, 0)
    scope.cancel()
  }
}

/** The texts a document shows, without the names of its actions. */
private fun texts(document: ByteArray): List<String> =
  RcDocumentCodec.decode(document)
    .operations
    .filterIsInstance<RcTextData>()
    .map { it.text }
    .filter { !it.startsWith("vote-") }
    .sorted()
