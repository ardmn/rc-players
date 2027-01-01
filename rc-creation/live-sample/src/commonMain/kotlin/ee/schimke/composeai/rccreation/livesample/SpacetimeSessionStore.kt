package ee.schimke.composeai.rccreation.livesample

import io.ktor.client.HttpClient
import io.ktor.client.plugins.websocket.webSocket
import io.ktor.client.request.header
import io.ktor.http.HttpHeaders
import io.ktor.websocket.Frame
import io.ktor.websocket.readText
import io.ktor.websocket.send
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject

/**
 * SpacetimeDB over its JSON WebSocket (`v1.json.spacetimedb`), which has no Kotlin client. [client]
 * needs the `WebSockets` plugin; [database] is `ws://host:port/v1/database/name`.
 */
class SpacetimeSessionStore(private val client: HttpClient, private val database: String) :
  SessionStore {
  override fun sessions(scope: CoroutineScope, room: String?): LiveSessions {
    val rows = LiveRows<UInt, Session>()
    val votes = Channel<UInt>(Channel.UNLIMITED)
    scope.launch {
      client.webSocket(
        "$database/subscribe?compression=None",
        request = { header(HttpHeaders.SecWebSocketProtocol, "v1.json.spacetimedb") },
      ) {
        send(subscribe(room))
        launch { for (id in votes) send(vote(id)) }
        for (frame in incoming) if (frame is Frame.Text) rows.take(frame.readText())
      }
      error("SpacetimeDB closed the connection")
    }
    return LiveSessions(rows) { votes.trySend(it) }
  }
}

private fun subscribe(room: String?): String = buildJsonObject {
  putJsonObject("SubscribeMulti") {
    // A quote in a SQL string is written twice: a room's name comes from the URL.
    val where = room?.let { " WHERE room = '${it.replace("'", "''")}'" }.orEmpty()
    putJsonArray("query_strings") { add(JsonPrimitive("SELECT * FROM session$where")) }
    put("request_id", 0)
    putJsonObject("query_id") { put("id", 1) }
  }
}
  .toString()

private fun vote(id: UInt): String = buildJsonObject {
  putJsonObject("CallReducer") {
    put("reducer", "vote")
    put("args", "[$id]")
    put("request_id", 0)
    put("flags", 0)
  }
}
  .toString()

/** Applies one message of the server's: the first result, or a transaction. */
internal fun LiveRows<UInt, Session>.take(text: String) {
  val message = Json.parseToJsonElement(text).jsonObject
  message["SubscriptionError"]?.let { error("SpacetimeDB refused the subscription: $it") }
  val first = message["SubscribeMultiApplied"]?.jsonObject?.get("update")
  val update =
    first
      ?: message["TransactionUpdate"]?.jsonObject?.get("status")?.jsonObject?.get("Committed")
      ?: message["TransactionUpdateLight"]?.jsonObject?.get("update")
      ?: return
  val inserted = HashMap<UInt, Session>()
  val deleted = HashSet<UInt>()
  for (table in update.jsonObject["tables"]?.jsonArray.orEmpty()) {
    for (change in table.jsonObject.getValue("updates").jsonArray) {
      change.jsonObject.sessions("inserts").associateByTo(inserted) { it.id }
      change.jsonObject.sessions("deletes").mapTo(deleted) { it.id }
    }
  }
  // A changed row is a delete and an insert.
  if (first != null) replace(inserted) else update(inserted, deleted - inserted.keys)
}

private fun JsonObject.sessions(field: String): List<Session> =
  this[field]?.jsonArray.orEmpty().map {
    session(Json.parseToJsonElement(it.jsonPrimitive.content))
  }

/** The first result's rows are objects, and a transaction's arrays, in the table's column order. */
private fun session(row: JsonElement): Session {
  val columns =
    when (row) {
      is JsonArray -> COLUMNS.zip(row).toMap()
      else -> row.jsonObject
    }
  fun column(name: String) = columns.getValue(name).jsonPrimitive
  return Session(
    column("id").content.toUInt(),
    column("title").content,
    column("room").content,
    column("votes").content.toUInt(),
    column("live").boolean,
  )
}

private val COLUMNS = listOf("id", "title", "room", "votes", "live")
