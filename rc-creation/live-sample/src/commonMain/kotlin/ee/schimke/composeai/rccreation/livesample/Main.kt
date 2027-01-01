package ee.schimke.composeai.rccreation.livesample

import io.ktor.client.HttpClient
import io.ktor.client.engine.cio.CIO
import io.ktor.client.plugins.websocket.WebSockets
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.runBlocking

/** `live-sample [database] [port]`: see README.md. */
fun main(args: Array<String>): Unit = runBlocking {
  val database = args.getOrElse(0) { "ws://127.0.0.1:3000/v1/database/live-sessions" }
  val port = args.getOrElse(1) { "8080" }.toInt()
  val client = HttpClient(CIO) { install(WebSockets) }
  sessionsServer(sessionDocuments(SpacetimeSessionStore(client, database)), port = port)
    .start(wait = false)
  println("http://127.0.0.1:$port/sessions, from $database")
  awaitCancellation()
}
