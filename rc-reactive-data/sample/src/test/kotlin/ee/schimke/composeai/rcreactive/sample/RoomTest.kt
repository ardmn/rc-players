package ee.schimke.composeai.rcreactive.sample

import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.room3.Room
import androidx.sqlite.driver.bundled.BundledSQLiteDriver
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcdata.RcDataMessage
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcreactive.RcReactiveData
import ee.schimke.composeai.rcreactive.RcReactiveReply
import ee.schimke.composeai.rcreactive.RcReactiveRequest
import ee.schimke.composeai.rcreactive.creation.RcReactiveFeeds
import kotlin.random.Random
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/** The whole path over a real database, SQLite in memory. */
@OptIn(ExperimentalTestApi::class)
val RoomTest by testSuite {
  for (reads in listOf(true, false)) {
    test("votes go to the database and come from it, extensions: $reads") {
      room(rows = 2) { db ->
        val player = Player(db.host, reads)
        // A version for its size that also moves rows has them by place without the extensions.
        player.speaks = { it !is RcStreamMessage.Display }
        play(player) {
          shows("Session 0", "0", "0", "Session 1", "0", "0")
          vote(row = 1)
          shows("Session 1", "1", "0", "Session 0", "0", "0")
          select(row = 0)
          shows("Session 1", "1", "1", "Session 0", "0", "0")
          db.change {
            vote(0)
            vote(0)
          }
          shows("Session 0", "2", "0", "Session 1", "1", "1")
          db.change { add(Session(7, "New", 0)) }
          shows("Session 0", "2", "0", "Session 1", "1", "1", "New", "0", "0")
          db.change { remove(0) }
          shows("Session 1", "1", "1", "New", "0", "0")
        }
      }
    }
  }

  test("a vote the database does not take is refused, and the player told why") {
    room(rows = 1) { db ->
      val player = Player(db.host)
      db.change { setOpen(0, false) }
      play(player) {
        shows("Session 0", "0", "0")
        vote(row = 0)
        waitUntil(timeoutMillis = 10_000) { player.live.status.refused == "Voting is closed" }
        shows("Session 0", "0", "0")
      }
    }
  }

  test("a vote is answered once the list has it, and not made again by a new server") {
    room(rows = 2) { db ->
      assertEquals(1, db.ask(client = 5, number = 1))
      assertEquals(2, db.ask(client = 5, number = 2))
      // It has nothing but the database, and the player sends again what it had no answer to.
      db.another { again ->
        assertEquals(2, again.ask(client = 5, number = 2))
        assertEquals(3, again.ask(client = 5, number = 3))
        assertEquals(4, again.ask(client = 6, number = 3))
      }
    }
  }

  test("a vote is answered though its session is gone, and the list is empty") {
    room(rows = 1) { db ->
      assertEquals(1, db.ask(client = 5, number = 1))
      db.change { remove(0) }
      db.another { again -> assertEquals(null, again.ask(client = 5, number = 1)) }
    }
  }

  for (seed in 0 until 3) {
    test("with everybody voting at once all end with the database's rows: $seed") {
      val random = Random(seed)
      room(rows = 6) { db ->
        val players = List(3) { Player(db.host, reads = it < 2) }
        var tapped = 0
        together(players) { index, scene ->
          // Six rows, which only ever get more: from here on there is one to tap.
          scene.waitUntil(timeoutMillis = 10_000) {
            Snapshot.sendApplyNotifications()
            scene.texts().size >= 18
          }
          repeat(20) {
            when (random.nextInt(6)) {
              0 -> db.change { vote(random.nextInt(6)) }
              1 ->
                db.change { add(Session(100 + it + index * 100, "New ${random.nextInt(99)}", 0)) }
              2 -> scene.runOnIdle { players[index].connect() }
              else -> {
                scene.vote(row = random.nextInt(3))
                tapped++
              }
            }
            scene.waitForIdle()
          }
        }
        assertTrue(tapped > 5)
        val rows = db.rows()
        for (player in players.take(2)) {
          val held = player.live.sources.data(SESSIONS)?.encode()?.decodeToString()
          assertEquals(rows, sessions(held))
        }
      }
    }
  }
}

private fun sessions(json: String?): List<Session> =
  Json.parseToJsonElement(checkNotNull(json)).jsonObject.getValue("rows").jsonArray.map {
    val row = it.jsonObject
    fun column(name: String) = row.getValue(name).jsonPrimitive
    Session(
      column("id").int,
      column("title").content,
      column("votes").int,
      column("open").boolean,
    )
  }

/** The server that follows the database, and a way to the database beside it. */
internal class RoomServer(scope: CoroutineScope, private val database: SessionDatabase) {
  private val feeds: RcReactiveFeeds =
    RcReactiveFeeds(listOf(sessionFeed()), scope) { sessions.vote(it) }
  private val list = feeds.list(SESSIONS, ROWS, ID)
  private val sessions: RoomSessions =
    RoomSessions(database) {
      showing = System.nanoTime()
      list.show(it)
      shown++
    }
  val host = scope.sessionHost(feeds)

  /** When the last result came, and how many there were. */
  @Volatile var showing = 0L
  @Volatile var shown = 0

  init {
    scope.launch { sessions.follow() }
  }

  /** Has [client] vote for the first session, and returns the votes shown when it is answered. */
  fun ask(client: Long, number: Long): Int? = runBlocking {
    val vote = RcDataMessage.Action(VOTE, SESSIONS, ROWS + RcDataStep.Key(ID, "0"))
    val asked =
      flowOf(RcReactiveRequest.Hello(client), RcReactiveRequest.Mutate(number, number, vote))
    val answer =
      feeds.extensions
        .first { it.wire == RcReactiveData }
        .connect(asked.map { it.encode() })
        .mapNotNull { RcReactiveReply.decode(it) as? RcReactiveReply.Answer }
        .first()
    assertEquals(null, answer.refused)
    sessions(feeds.data[SESSIONS]?.value?.encode()?.decodeToString())
      .firstOrNull { it.id == 0 }
      ?.votes
  }

  /** A server that starts over the same database. */
  fun another(block: (RoomServer) -> Unit) {
    val scope = CoroutineScope(Dispatchers.Default)
    try {
      block(RoomServer(scope, database))
    } finally {
      scope.cancel()
    }
  }

  /** Changes the table as another part of the app does. */
  fun change(change: suspend SessionDao.() -> Unit) = runBlocking { database.sessions().change() }

  /** What the database has, most votes first. */
  fun rows(): List<Session> = runBlocking {
    database.sessions().mostVotes().first().mapNotNull { it.session }
  }
}

internal fun room(rows: Int, block: (RoomServer) -> Unit) {
  val scope = CoroutineScope(Dispatchers.Default)
  val database =
    Room.inMemoryDatabaseBuilder<SessionDatabase>().setDriver(BundledSQLiteDriver()).build()
  try {
    val server = RoomServer(scope, database)
    server.change { add(*Array(rows) { Session(it, "Session $it", 0) }) }
    block(server)
  } finally {
    scope.cancel()
    database.close()
  }
}
