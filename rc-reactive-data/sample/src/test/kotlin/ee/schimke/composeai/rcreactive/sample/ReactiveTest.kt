package ee.schimke.composeai.rcreactive.sample

import androidx.compose.runtime.Composable
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.performTouchInput
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rcdata.RcDataChange
import ee.schimke.composeai.rcdata.RcDataFeed
import ee.schimke.composeai.rcdata.RcDataMessage
import ee.schimke.composeai.rcdata.RcDataRevision
import ee.schimke.composeai.rcdata.RcDataScalar
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.RcDataUpdate
import ee.schimke.composeai.rcdata.RcJson
import ee.schimke.composeai.rcdata.RcStructuredData
import ee.schimke.composeai.rcdata.compose.RcDataSources
import ee.schimke.composeai.rcdata.creation.get
import ee.schimke.composeai.rcdata.creation.hostAction
import ee.schimke.composeai.rcdata.creation.rememberDataSource
import ee.schimke.composeai.rcdata.creation.value
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcreactive.RcReactiveData
import ee.schimke.composeai.rcreactive.RcReactiveReply
import ee.schimke.composeai.rcreactive.RcReactiveRequest
import ee.schimke.composeai.rcreactive.creation.RcMutation
import ee.schimke.composeai.rcreactive.creation.RcMutationRefused
import ee.schimke.composeai.rcreactive.creation.RcReactiveFeeds
import java.util.Collections
import kotlin.random.Random
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.take
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeout

/** The whole path over a database that does as each test says. */
@OptIn(ExperimentalTestApi::class)
val ReactiveTest by testSuite {
  for (reads in listOf(true, false)) {
    val form = if (reads) "with the extensions" else "without them"

    test("a player $form follows the database, and its votes are made in it") {
      sessions { db ->
        play(Player(db.host, reads)) {
          shows("A", "2", "0", "B", "1", "0")
          vote(row = 1)
          shows("A", "2", "0", "B", "2", "0")
          vote(row = 1)
          shows("B", "3", "0", "A", "2", "0")
          db.edit { it + Session(3, "C", 9) }
          shows("C", "9", "0", "B", "3", "0", "A", "2", "0")
          db.edit { rows -> rows.filter { it.title != "B" } }
          shows("C", "9", "0", "A", "2", "0")
        }
      }
    }

    test("a row a player $form selected stays so as votes move it") {
      sessions { db ->
        val player = Player(db.host, reads)
        // A version for its size that also moves rows has them by place without the extensions,
        // which is a limit the design note names.
        player.speaks = { it !is RcStreamMessage.Display }
        play(player) {
          shows("A", "2", "0", "B", "1", "0")
          select(row = 1)
          shows("A", "2", "0", "B", "1", "1")
          db.edit { rows -> rows.map { if (it.title == "B") it.copy(votes = 7) else it } }
          shows("B", "7", "1", "A", "2", "0")
        }
      }
    }

    test("a refused vote of a player $form is not shown in the end") {
      sessions { db ->
        db.edit { rows -> rows.map { it.copy(open = it.title != "B") } }
        val player = Player(db.host, reads)
        play(player) {
          shows("A", "2", "0", "B", "1", "0")
          vote(row = 1)
          waitUntil(timeoutMillis = 10_000) { db.refusals > 0 }
          shows("A", "2", "0", "B", "1", "0")
          if (reads) {
            waitUntil(timeoutMillis = 10_000) { player.live.status.refused == "Voting is closed" }
          }
          assertEquals(0, player.live.status.pending)
        }
      }
    }
  }

  test("a vote shows at once, and never steps back while others' come") {
    sessions { db ->
      val player = Player(db.host)
      val seen = ArrayList<Int>()
      play(player) {
        shows("A", "2", "0", "B", "1", "0")
        db.answers = false
        repeat(5) {
          vote(row = 0)
          waitForIdle()
          seen += texts()[1].toInt()
        }
        assertEquals(listOf(3, 4, 5, 6, 7), seen)
        assertEquals(5, player.live.status.pending)
        // Each is made on its own, with somebody else's change of the same row between.
        repeat(5) {
          db.edit { rows ->
            rows.map { if (it.title == "A") it.copy(votes = it.votes + 1) else it }
          }
          db.answerOne()
          val until = System.nanoTime() + 60_000_000
          while (System.nanoTime() < until) {
            waitForIdle()
            seen += texts()[1].toInt()
          }
        }
        shows("A", "12", "0", "B", "1", "0")
        seen += texts()[1].toInt()
        waitUntil(timeoutMillis = 10_000) { player.live.status.pending == 0 }
      }
      assertEquals(seen.sorted(), seen)
    }
  }

  test("what is asked while there is no connection is made once there is one") {
    sessions { db ->
      val player = Player(db.host)
      play(player) {
        shows("A", "2", "0", "B", "1", "0")
        waitUntil(timeoutMillis = 10_000) { player.live.status.connected }
        runOnIdle { player.disconnect() }
        waitUntil(timeoutMillis = 10_000) { !player.live.status.connected }
        vote(row = 1)
        shows("A", "2", "0", "B", "2", "0")
        vote(row = 0)
        shows("A", "3", "0", "B", "2", "0")
        assertEquals(2, player.live.status.pending)
        db.edit { rows -> rows.map { if (it.title == "B") it.copy(votes = 5) else it } }
        runOnIdle { player.connect() }
        shows("B", "6", "0", "A", "3", "0")
        assertEquals(2, db.made.size)
      }
    }
  }

  test("a vote for the first row, asked while there is no connection, is for the row it was") {
    sessions(content = { FirstSession() }) { db ->
      val player = Player(db.host)
      play(player) {
        shows("A", "2")
        waitUntil(timeoutMillis = 10_000) { player.live.status.connected }
        runOnIdle { player.disconnect() }
        waitUntil(timeoutMillis = 10_000) { !player.live.status.connected }
        onNode(hasClickAction()).performTouchInput { click() }
        shows("A", "3")
        db.edit { rows -> rows.map { if (it.title == "B") it.copy(votes = 9) else it } }
        runOnIdle { player.connect() }
        waitUntil(timeoutMillis = 10_000) { player.live.status.pending == 0 }
        assertEquals(null, player.live.status.refused)
        assertEquals(mapOf("A" to 3, "B" to 9), db.rows.associate { it.title to it.votes })
        shows("B", "9")
      }
    }
  }

  test("a vote for the first row shows on the row it was when the whole list comes anew") {
    sessions(content = { FirstSession() }) { db ->
      val player = Player(db.host)
      play(player) {
        shows("A", "2")
        waitUntil(timeoutMillis = 10_000) { player.live.status.connected }
        db.answers = false
        onNode(hasClickAction()).performTouchInput { click() }
        shows("A", "3")
        runOnIdle {
          player.live.sources.apply(startedAgain(Session(2, "B", 1), Session(1, "A", 2)))
          assertEquals(listOf("1", "3"), player.live.sources.allVotes())
        }
        shows("B", "1")
      }
    }
  }

  for (lost in listOf("the asking", "the answer")) {
    test("a vote is made once, though the connection went with $lost") {
      sessions { db ->
        val player = Player(db.host)
        play(player) {
          shows("A", "2", "0", "B", "1", "0")
          if (lost == "the asking") player.speaks = { !it.mutates() }
          else player.hears = { !it.answers() }
          vote(row = 0)
          shows("A", "3", "0", "B", "1", "0")
          if (lost == "the answer") waitUntil(timeoutMillis = 10_000) { db.made.size == 1 }
          player.speaks = { true }
          player.hears = { true }
          runOnIdle { player.connect() }
          waitUntil(timeoutMillis = 10_000) { player.live.status.pending == 0 }
          shows("A", "3", "0", "B", "1", "0")
          assertEquals(null, player.live.status.refused)
        }
        assertEquals(1, db.made.size)
        assertEquals(3, db.rows.first { it.title == "A" }.votes)
      }
    }
  }

  test("a vote that is answered ahead of the data still shows, until the data has it") {
    sessions { db ->
      val player = Player(db.host)
      play(player) {
        shows("A", "2", "0", "B", "1", "0")
        player.hears = { it !is RcStreamMessage.ToExtension || it.id != RcStructuredData.id }
        vote(row = 0)
        waitUntil(timeoutMillis = 10_000) { db.made.size == 1 && player.live.status.pending == 0 }
        shows("A", "3", "0", "B", "1", "0")
        db.edit { rows -> rows.map { if (it.title == "A") it.copy(votes = 8) else it } }
        player.hears = { true }
        runOnIdle { player.connect() }
        shows("A", "8", "0", "B", "1", "0")
      }
    }
  }

  for ((name, answer) in
    listOf(
      "before the new one's data" to 0,
      "after the new one's data" to 1,
      "by one that was never heard from" to 2,
    )) {
    test("a vote answered by a server that is gone does not cover what comes later: $name") {
      sessions { db ->
        val player = Player(db.host)
        val sources = player.live.sources
        val vote = ROWS + RcDataStep.Key(ID, "1") + RcDataStep.Field("votes")
        play(player) {
          shows("A", "2", "0", "B", "1", "0")
          val old = sources.revisions.getValue(SESSIONS)
          val from = if (answer == 2) sessionFeed().revision else old
          val after = from.copy(revision = old.revision + 1)
          runOnIdle {
            val hold = checkNotNull(sources.hold(SESSIONS, vote, RcDataScalar.Integer(3)))
            if (answer != 1) hold.release(after)
            assertEquals("3", sources.votes())
            sources.apply(startedAgain(Session(1, "A", 9)))
            if (answer == 1) hold.release(after)
            assertEquals("9", sources.votes())
          }
          shows("A", "9", "0")
        }
      }
    }
  }

  test("one slow mutation does not keep others from being made") {
    val scope = CoroutineScope(Dispatchers.Default)
    try {
      val slow = CompletableDeferred<Unit>()
      val feeds =
        RcReactiveFeeds(listOf(sessionFeed().changed(ONE)), scope) {
          if (it.number == 1L) slow.await()
        }
      val asking = Channel<ByteArray>(Channel.UNLIMITED)
      val answers = Channel<RcReactiveReply.Answer>(Channel.UNLIMITED)
      scope.launch {
        feeds.extensions[0].connect(asking.receiveAsFlow()).collect { payload ->
          (RcReactiveReply.decode(payload) as? RcReactiveReply.Answer)?.let { answers.send(it) }
        }
      }
      asking.send(RcReactiveRequest.Hello(1).encode())
      val vote = RcDataMessage.Action(VOTE, SESSIONS, ROWS + RcDataStep.Key(ID, "1"))
      asking.send(RcReactiveRequest.Mutate(1, 1, vote).encode())
      for (number in 2L..600L) {
        asking.send(RcReactiveRequest.Mutate(number, 1, vote).encode())
        assertEquals(number to null, answers.receive().let { it.number to it.refused })
      }
      slow.complete(Unit)
      assertEquals(1L to null, answers.receive().let { it.number to it.refused })
    } finally {
      scope.cancel()
    }
  }

  test("a mutation that runs out of its own time is answered, as is one after it") {
    val scope = CoroutineScope(Dispatchers.Default)
    try {
      val feeds =
        RcReactiveFeeds(listOf(sessionFeed().changed(ONE)), scope) {
          if (it.number == 1L) withTimeout(10) { awaitCancellation() }
        }
      val asking = Channel<ByteArray>(Channel.UNLIMITED)
      val vote = RcDataMessage.Action(VOTE, SESSIONS, ROWS + RcDataStep.Key(ID, "1"))
      asking.send(RcReactiveRequest.Hello(1).encode())
      asking.send(RcReactiveRequest.Mutate(1, 1, vote).encode())
      asking.send(RcReactiveRequest.Mutate(2, 1, vote).encode())
      val answers =
        feeds.extensions[0]
          .connect(asking.receiveAsFlow())
          .mapNotNull { RcReactiveReply.decode(it) as? RcReactiveReply.Answer }
          .take(2)
          .toList()
      assertEquals(mapOf(1L to "", 2L to null), answers.associate { it.number to it.refused })
    } finally {
      scope.cancel()
    }
  }

  test("players hear that the database is away, and that it is back") {
    sessions { db ->
      val player = Player(db.host)
      play(player) {
        waitUntil(timeoutMillis = 10_000) { player.live.status.connected }
        db.live.value = false
        waitUntil(timeoutMillis = 10_000) { !player.live.status.connected }
        db.live.value = true
        waitUntil(timeoutMillis = 10_000) { player.live.status.connected }
      }
    }
  }

  for (seed in 0 until 8) {
    test("whatever happens, every player ends with what the database has: $seed") {
      val random = Random(seed)
      sessions(delays = Random(seed)) { db ->
        val players = List(3) { Player(db.host, reads = it < 2) }
        together(players) { index, scene ->
          val player = players[index]
          var asked = 0
          repeat(25) {
            when (random.nextInt(8)) {
              0 ->
                db.edit { rows -> rows + Session(100 + it + index * 100, "N", random.nextInt(9)) }
              1 -> db.edit { rows -> if (rows.size > 3) rows - rows.random(random) else rows }
              2 -> db.edit { rows -> rows.map { row -> row.copy(open = random.nextInt(4) > 0) } }
              3 -> scene.runOnIdle { player.disconnect() }
              4,
              5 -> scene.runOnIdle { player.connect() }
              else ->
                if (scene.texts().size >= 3) {
                  scene.vote(row = 0)
                  asked++
                }
            }
            scene.waitForIdle()
            Thread.sleep(random.nextLong(12))
          }
          scene.runOnIdle { player.connect() }
        }
        for (player in players.take(2)) {
          assertEquals(db.held(), player.live.sources.data(SESSIONS)?.encode()?.decodeToString())
        }
        // None was made twice.
        val numbered = db.made.filter { it.client != null }.map { it.client to it.number }
        assertEquals(numbered.toSet().size, numbered.size)
      }
    }
  }
}

private val ONE = RcDataChange.Put(ROWS + RcDataStep.Key(ID, "1"), Session(1, "A", 0).row().bytes)

private fun RcDataSources.votes() = allVotes().firstOrNull()

private fun RcDataSources.allVotes(): List<String> =
  Regex("\"votes\":(\\d+)")
    .findAll(data(SESSIONS)!!.encode().decodeToString())
    .map { it.groupValues[1] }
    .toList()

/** What a server that started again sends first. */
private fun startedAgain(vararg rows: Session): RcDataUpdate {
  val whole = """{"rows":[${rows.joinToString(",") { it.row().bytes.decodeToString() }}]}"""
  return RcDataFeed(SESSIONS, RcJson, RcJson.parse(whole)).snapshot()
}

private fun RcStreamMessage.Upstream.mutates() =
  this is RcStreamMessage.FromExtension &&
    id == RcReactiveData.id &&
    RcReactiveRequest.decode(payload) is RcReactiveRequest.Mutate

private fun RcStreamMessage.Downstream.answers() =
  this is RcStreamMessage.ToExtension &&
    id == RcReactiveData.id &&
    RcReactiveReply.decode(payload) is RcReactiveReply.Answer

/** Rows in memory, and the server that follows them. */
internal class Database(
  scope: CoroutineScope,
  private val delays: Random?,
  content: @Composable () -> Unit,
) {
  val live = MutableStateFlow(true)
  val made = Collections.synchronizedList(ArrayList<RcMutation>())
  @Volatile var refusals = 0
  @Volatile var answers = true
  private val turns = Channel<Unit>(Channel.UNLIMITED)
  private val inOrder = Mutex()
  @Volatile var rows = listOf(Session(1, "A", 2), Session(2, "B", 1))

  private val feeds = RcReactiveFeeds(listOf(sessionFeed()), scope, live, ::mutate)
  private val list = feeds.list(SESSIONS, ROWS, ID)
  val host = scope.sessionHost(feeds, content = content)

  init {
    edit { it }
  }

  @Synchronized
  fun edit(change: (List<Session>) -> List<Session>) {
    rows = change(rows).sortedWith(compareBy({ -it.votes }, { it.id }))
    list.show(rows.map { it.row() })
  }

  fun answerOne() {
    turns.trySend(Unit)
  }

  fun revision(): RcDataRevision? = feeds.data[SESSIONS]?.revision

  fun held(): String? = feeds.data[SESSIONS]?.value?.encode()?.decodeToString()

  private suspend fun mutate(mutation: RcMutation) = inOrder.withLock {
    if (!answers) turns.receive()
    delays?.let { delay(it.nextLong(15)) }
    val id = mutation.event.sessionId()
    val session = rows.firstOrNull { it.id == id }
    if (session?.open != true) {
      refusals++
      throw RcMutationRefused("Voting is closed")
    }
    made += mutation
    edit { rows -> rows.map { if (it.id == id) it.copy(votes = it.votes + 1) else it } }
  }
}

/** Whichever session is first, whose votes can be tapped. */
@Composable
private fun FirstSession() {
  val first = rememberDataSource<Sessions>(SESSIONS, RcJson)[Sessions::rows][0]
  RemoteColumn {
    RemoteText(first[Session::title].value)
    RemoteText(
      first[Session::votes].value.toRemoteString(),
      RemoteModifier.clickable(hostAction(VOTE, first)),
    )
  }
}

private fun sessions(
  delays: Random? = null,
  content: @Composable () -> Unit = { SessionList("") },
  block: (Database) -> Unit,
) {
  val scope = CoroutineScope(Dispatchers.Default)
  try {
    block(Database(scope, delays, content))
  } finally {
    scope.cancel()
  }
}

/** Plays [players] at once, does [block] for each in turn, and waits until all show the same. */
@OptIn(ExperimentalTestApi::class)
internal fun together(
  players: List<Player>,
  block: (index: Int, ComposeUiTest) -> Unit,
) {
  fun enter(index: Int, scenes: List<ComposeUiTest>) {
    if (index < players.size) {
      play(players[index], height = 3_000f) { enter(index + 1, scenes + this) }
      return
    }
    scenes.forEachIndexed { at, scene -> block(at, scene) }
    fun shown(): List<List<String>> {
      // An app does this itself; of scenes within scenes, one that is idle does not always.
      Snapshot.sendApplyNotifications()
      return scenes.map { scene ->
        scene.waitForIdle()
        scene.texts()
      }
    }
    val until = System.nanoTime() + 15_000_000_000
    var shown = shown()
    while (
      System.nanoTime() < until &&
        (players.any { it.live.status.pending > 0 } || shown.toSet().size > 1)
    ) {
      Thread.sleep(20)
      shown = shown()
    }
    assertEquals(0, players.sumOf { it.live.status.pending })
    assertEquals(listOf(shown[0], shown[0], shown[0]), shown)
    assertTrue(shown[0].isNotEmpty())
  }
  enter(0, emptyList())
}
