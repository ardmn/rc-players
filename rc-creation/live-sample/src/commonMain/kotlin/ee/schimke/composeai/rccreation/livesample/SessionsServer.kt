package ee.schimke.composeai.rccreation.livesample

import ee.schimke.composeai.rccreation.bridge.rcDocumentHost
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import io.ktor.http.ContentType
import io.ktor.http.HttpStatusCode
import io.ktor.server.application.install
import io.ktor.server.cio.CIO
import io.ktor.server.engine.EmbeddedServer
import io.ktor.server.engine.embeddedServer
import io.ktor.server.response.respond
import io.ktor.server.response.respondBytes
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.routing
import io.ktor.server.websocket.WebSockets
import io.ktor.server.websocket.webSocket
import io.ktor.websocket.Frame
import io.ktor.websocket.readBytes
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.consumeAsFlow
import kotlinx.coroutines.flow.mapNotNull

/** Which sessions a document shows: one room's, or all of them. */
data class Screen(val room: String?)

/** A document per [Screen], composed from [store]'s rows while anyone follows it. */
fun CoroutineScope.sessionDocuments(
  store: SessionStore,
  lingerMillis: Long = 60_000,
): LiveDocuments<Screen> =
  LiveDocuments(
    this,
    lingerMillis,
    onFailure = { screen, error -> println("$screen: ${error.message}") },
  ) { screen ->
    val sessions = store.sessions(this, screen.room)
    sessions.rows.awaitLoaded()
    // A room is known by its sessions.
    if (screen.room != null && sessions.rows.rows.isEmpty()) null
    else
      rcDocumentHost(RemoteCreationDisplayInfo(400, 600, 160)) {
        SessionsScreen(sessions.rows.rows, sessions.vote)
      }
  }

/**
 * Serves [documents] at `/sessions` and `/sessions/{room}`: a `GET` gets the document as it is now,
 * and a WebSocket follows it, in the messages of `docs/design/RC_STREAM.md`.
 */
fun sessionsServer(
  documents: LiveDocuments<Screen>,
  host: String = "127.0.0.1",
  port: Int = 8080,
): EmbeddedServer<*, *> =
  embeddedServer(CIO, port = port, host = host) {
    install(WebSockets)
    routing {
      document("/sessions", documents)
      document("/sessions/{room}", documents)
    }
  }

private fun Route.document(path: String, documents: LiveDocuments<Screen>) {
  get(path) {
    val document = documents.whole(Screen(call.parameters["room"]))
    if (document == null) call.respond(HttpStatusCode.NotFound)
    else call.respondBytes(document, ContentType.Application.OctetStream)
  }
  webSocket(path) {
    val upstream =
      incoming.consumeAsFlow().mapNotNull {
        if (it is Frame.Binary) RcStreamMessage.decodeUpstream(it.readBytes()) else null
      }
    documents.stream(Screen(call.parameters["room"]), upstream).collect {
      outgoing.send(Frame.Binary(true, it.encode()))
    }
  }
}
