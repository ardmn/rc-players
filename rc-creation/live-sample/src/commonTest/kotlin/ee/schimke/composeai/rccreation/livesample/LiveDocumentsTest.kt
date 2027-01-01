package ee.schimke.composeai.rccreation.livesample

import androidx.compose.runtime.key
import androidx.compose.runtime.snapshots.Snapshot
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.bridge.rcDocumentHost
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

val LiveDocumentsTest by testSuite {
  testFixture { Rooms() } closeWith
    {
      scope.cancel()
    } asContextForEach
    {
      test("a whole document has the rows the source loaded") {
        assertEquals(listOf("1 Keynote", "2 Compose"), texts(documents.whole("main")))
      }

      test("a whole document asked for later has the rows as they are then") {
        documents.whole("main")
        rows.getValue("main").update(mapOf(3 to "Wear"), removed = listOf(1))
        // The document is composed again on its own thread, so not at once.
        eventually { texts(documents.whole("main")) == listOf("2 Compose", "3 Wear") }
        assertEquals(1, opened.size)
      }

      test("a stream continues with a changeset for each change") {
        val player = Player()
        val following = scope.launch { player.follow(documents, "main") }
        assertEquals(listOf("1 Keynote", "2 Compose"), player.shown.receive())
        rows.getValue("main").update(mapOf(2 to "Compose UI"))
        assertEquals(listOf("1 Keynote", "2 Compose UI"), player.shown.receive())
        assertIs<RcStreamMessage.Changeset>(player.last)
        following.cancel()
      }

      test("players and whole requests of a key share one document") {
        val players = List(3) { Player() }
        val following = players.map { scope.launch { it.follow(documents, "main") } }
        players.forEach { it.shown.receive() }
        documents.whole("main")
        assertEquals(listOf("main"), opened)
        following.forEach { it.cancel() }
      }

      test("each key has a document of its own") {
        documents.whole("main")
        assertEquals(listOf("1 Keynote side", "2 Compose side"), texts(documents.whole("side")))
        assertEquals(setOf("main", "side"), documents.composed())
      }

      test("a key with no document is null whole and gone as a stream") {
        assertNull(documents.whole("nowhere"))
        assertEquals(
          listOf<RcStreamMessage.Downstream>(RcStreamMessage.End(RcStreamMessage.END_GONE)),
          documents.stream("nowhere").toList(),
        )
        assertEquals(emptySet(), documents.composed())
      }

      test("a document nobody follows stops after its linger, and its source with it") {
        val brief = documents(lingerMillis = 50)
        brief.whole("main")
        eventually { brief.composed().isEmpty() && stopped == listOf("main") }
        assertEquals(listOf("1 Keynote", "2 Compose"), texts(brief.whole("main")))
        assertEquals(2, opened.size)
      }

      test("a source that fails ends its streams without End, and the next request opens it") {
        val player = Player()
        val following = scope.launch { player.follow(documents, "main") }
        player.shown.receive()
        lost.getValue("main").complete(Unit)
        following.join()
        assertTrue(player.last !is RcStreamMessage.End)
        eventually { failures == listOf("main: connection lost") }
        assertEquals(listOf("1 Keynote", "2 Compose"), texts(documents.whole("main")))
        assertEquals(2, opened.size)
      }

      test("a document whose source fails while nobody follows it is let go at once") {
        documents.whole("main")
        assertEquals(setOf("main"), documents.composed())
        lost.getValue("main").complete(Unit)
        eventually { documents.composed().isEmpty() }
      }

      test("a document that cannot be opened fails its request, not the caller's scope") {
        assertFailsWith<IllegalArgumentException> { documents.whole("refused") }
        assertFailsWith<IllegalStateException> { documents.whole("unreachable") }
        assertEquals(emptySet(), documents.composed())
        assertEquals(listOf("1 Keynote", "2 Compose"), texts(documents.whole("main")))
      }

      test("content that throws is opened again by the next request") {
        assertFailsWith<IllegalStateException> { documents.whole("broken") }
        repaired = true
        assertEquals(
          listOf("1 Keynote broken", "2 Compose broken"),
          texts(documents.whole("broken")),
        )
      }
    }
}

val LiveRowsTest by testSuite {
  test("replace keeps, changes, adds and removes rows") {
    val rows = LiveRows<Int, String>()
    assertEquals(false, rows.loaded)
    rows.replace(mapOf(1 to "a", 2 to "b"))
    rows.replace(mapOf(2 to "c", 3 to "d"))
    assertEquals(mapOf(2 to "c", 3 to "d"), rows.rows.toMap())
    assertEquals(true, rows.loaded)
  }

  test("no rows is loaded too") {
    val rows = LiveRows<Int, String>()
    rows.replace(emptyMap())
    rows.awaitLoaded()
    assertEquals(emptyMap(), rows.rows.toMap())
  }

  test("rows written while a reader starts to wait are not missed") {
    withContext(Dispatchers.Default) {
      repeat(5_000) {
        val rows = LiveRows<Int, String>()
        launch { rows.replace(mapOf(1 to "a")) }
        rows.awaitLoaded()
      }
    }
  }

  test("a row that did not change writes nothing") {
    val rows = LiveRows<Int, String>()
    rows.replace(mapOf(1 to "a"))
    var writes = 0
    val snapshot = Snapshot.takeMutableSnapshot(writeObserver = { writes++ })
    snapshot.enter {
      rows.replace(mapOf(1 to "a"))
      rows.update(mapOf(1 to "a"))
    }
    snapshot.dispose()
    assertEquals(0, writes)
  }

  test("two tables written in one snapshot are seen together") {
    val rooms = LiveRows<Int, String>()
    val sessions = LiveRows<Int, String>()
    Snapshot.withMutableSnapshot {
      rooms.replace(mapOf(1 to "Main"))
      Snapshot.global { assertEquals(false, rooms.loaded) }
      sessions.replace(mapOf(1 to "Keynote"))
    }
    assertTrue(rooms.loaded && sessions.loaded)
  }
}

/** A source of rooms, and the documents over it. */
private class Rooms {
  val scope = CoroutineScope(Dispatchers.Default + SupervisorJob())
  val rows = HashMap<String, LiveRows<Int, String>>()
  val lost = HashMap<String, CompletableDeferred<Unit>>()
  var opened = emptyList<String>()
  var stopped = emptyList<String>()
  var failures = emptyList<String>()
  var repaired = false
  val documents = documents()

  fun documents(lingerMillis: Long = 60_000) =
    LiveDocuments<String>(
      scope,
      lingerMillis,
      onFailure = { room, error -> failures += "$room: ${error.message}" },
    ) { room ->
      if (room == "nowhere") return@LiveDocuments null
      require(room != "refused")
      opened += room
      val sessions = LiveRows<Int, String>()
      val connection = CompletableDeferred<Unit>()
      rows[room] = sessions
      lost[room] = connection
      launch {
        if (room == "unreachable") error("no connection")
        val suffix = if (room == "main") "" else " $room"
        sessions.replace(mapOf(2 to "Compose$suffix", 1 to "Keynote$suffix"))
        connection.await()
        error("connection lost")
      }
      launch {
        try {
          awaitCancellation()
        } finally {
          stopped += room
        }
      }
      sessions.awaitLoaded()
      rcDocumentHost(RemoteCreationDisplayInfo(400, 300, 160)) {
        if (room == "broken" && !repaired) error("content failed")
        RemoteColumn {
          for ((id, title) in sessions.rows.entries.sortedBy { it.key }) key(id) {
            RemoteText("$id $title".rs)
          }
        }
      }
    }
}

/** Follows a stream as a player does, and says what each version shows. */
private class Player {
  private val receiver = RcStreamReceiver()
  val shown = Channel<List<String>>(Channel.UNLIMITED)
  var last: RcStreamMessage.Downstream? = null

  suspend fun follow(documents: LiveDocuments<String>, key: String) {
    documents.stream(key, oneWay = true).collect { message ->
      last = message
      receiver.receive(message).version?.let { shown.send(texts(it.bytes)) }
    }
  }
}

private fun texts(document: ByteArray?): List<String> =
  RcDocumentCodec.decode(checkNotNull(document))
    .operations
    .filterIsInstance<RcTextData>()
    .map { it.text }
    .sorted()

private suspend fun eventually(condition: suspend () -> Boolean) {
  // Real time: the documents are composed on real threads.
  withContext(Dispatchers.Default) { while (!condition()) delay(5) }
}
