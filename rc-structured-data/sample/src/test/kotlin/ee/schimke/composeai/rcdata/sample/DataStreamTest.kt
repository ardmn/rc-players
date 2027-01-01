package ee.schimke.composeai.rcdata.sample

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ComposeTimeoutException
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.v2.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.bridge.ExperimentalRcCreationApi
import ee.schimke.composeai.rccreation.bridge.RcDocumentHost
import ee.schimke.composeai.rccreation.bridge.RcExtensionForm
import ee.schimke.composeai.rccreation.bridge.rcDocumentHost
import ee.schimke.composeai.rccreation.compose.action.valueChangeAction
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteInt
import ee.schimke.composeai.rccreation.compose.state.ri
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcdata.RcDataChange
import ee.schimke.composeai.rcdata.RcDataEvent
import ee.schimke.composeai.rcdata.RcDataFeed
import ee.schimke.composeai.rcdata.RcDataScalar
import ee.schimke.composeai.rcdata.RcDataUpdate
import ee.schimke.composeai.rcdata.RcDataUpdateResult
import ee.schimke.composeai.rcdata.RcJson
import ee.schimke.composeai.rcdata.RcStructuredData
import ee.schimke.composeai.rcdata.compose.RcDataExtension
import ee.schimke.composeai.rcdata.compose.RcDataSources
import ee.schimke.composeai.rcdata.creation.RcDataFeeds
import ee.schimke.composeai.rcdata.creation.RemoteForEach
import ee.schimke.composeai.rcdata.creation.get
import ee.schimke.composeai.rcdata.creation.hostAction
import ee.schimke.composeai.rcdata.creation.rememberDataSource
import ee.schimke.composeai.rcdata.creation.value
import ee.schimke.composeai.rcdata.creation.valueChangeAction
import ee.schimke.composeai.rcdata.rcDataPath
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcplayer.compose.RcStreamPlayer
import ee.schimke.composeai.rcplayer.editstream.RcStreamEvent
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamOptions
import ee.schimke.composeai.rcplayer.editstream.RcStreamValue
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import java.util.Collections
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.filterIsInstance
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.runBlocking

/** Titles with votes, whose data a creator changes while players of either form follow them. */
@OptIn(ExperimentalTestApi::class, ExperimentalRcCreationApi::class)
val DataStreamTest by testSuite {
  for (reads in listOf(true, false)) {
    val form = if (reads) "the extension's operations" else "the flattened document"
    test("a player of $form follows each change of the data") {
      votes { creator ->
        val player = creator.player(reads)
        play(player) {
          shows("A", "1", "0", "B", "2", "0")
          creator.feeds.change(VOTES, set("b", 5))
          shows("A", "1", "0", "B", "5", "0")
          creator.feeds.change(VOTES, put("c", "C", 3, before = "a"), RcDataChange.Remove(row("b")))
          shows("C", "3", "0", "A", "1", "0")
          creator.feeds.change(VOTES, RcDataChange.Move(row("c")))
          shows("A", "1", "0", "C", "3", "0")
          creator.title = "Talks"
          shows("A", "1", "0", "C", "3", "0", title = "Talks")
        }
        assertEquals(reads, player.down.any { it is RcStreamMessage.ToExtension })
        assertEquals(!reads, player.documents().none { it is RcExtensionOperation })
      }
    }

    test("a row of $form keeps its own state as it moves") {
      votes { creator ->
        val player = creator.player(reads)
        // A version for its size that also moves rows has them by place without the extension.
        player.speaks = { it !is RcStreamMessage.Display }
        play(player) {
          shows("A", "1", "0", "B", "2", "0")
          tap(row = 1, target = SELECT)
          shows("A", "1", "0", "B", "2", "1")
          creator.feeds.change(VOTES, RcDataChange.Move(row("b"), before = "a"))
          shows("B", "2", "1", "A", "1", "0")
          creator.feeds.change(VOTES, put("c", "C", 3, before = "b"))
          shows("C", "3", "0", "B", "2", "1", "A", "1", "0")
        }
      }
    }

    test("the creator hears what a player of $form did, and every player sees it") {
      votes { creator ->
        val other = creator.player(!reads)
        play(creator.player(reads)) {
          shows("A", "1", "0", "B", "2", "0")
          tap(row = 1, target = VOTE)
          shows("A", "1", "0", "B", "3", "0")
          tap(row = 0, target = OPEN)
          waitUntil(timeoutMillis = 10_000) { creator.events.size == 2 }
        }
        val (write, action) = creator.events.toList()
        assertEquals(
          Triple(VOTES, row("b") + rcDataPath(".n"), RcDataScalar.Integer(3)),
          (write as RcDataEvent.Write).let { Triple(it.source, it.path, it.value) },
        )
        assertEquals("open" to row("a"), (action as RcDataEvent.Action).let { it.name to it.path })
        assertEquals(TITLE_A, action.data?.encode()?.decodeToString())
        play(other) { shows("A", "1", "0", "B", "3", "0") }
      }
    }
  }

  test("an update that comes both ways is applied once, whichever is first") {
    votes { creator ->
      val player = creator.player(reads = true)
      play(player) {
        shows("A", "1", "0", "B", "2", "0")
        // The stream first.
        val first = creator.feeds.change(VOTES, set("a", 7))
        shows("A", "7", "0", "B", "2", "0")
        assertEquals(RcDataUpdateResult.AlreadyHeld, runOnUiThread { player.sources.apply(first) })
        // Then the other way, twice, with the stream held up behind it.
        player.held = true
        val second = creator.feeds.change(VOTES, RcDataChange.Remove(row("b")))
        assertEquals(RcDataUpdateResult.Applied, runOnUiThread { player.sources.apply(second) })
        assertEquals(RcDataUpdateResult.AlreadyHeld, runOnUiThread { player.sources.apply(second) })
        shows("A", "7", "0")
        player.held = false
        creator.feeds.change(VOTES, set("a", 8))
        shows("A", "8", "0")
      }
      assertEquals(creator.feeds[VOTES]?.revision, player.sources.revisions[VOTES])
    }
  }

  test("a player that missed updates asks for them, and gets those alone") {
    votes { creator ->
      val player = creator.player(reads = true)
      play(player) {
        shows("A", "1", "0", "B", "2", "0")
        player.dropping = true
        creator.feeds.change(VOTES, set("a", 3))
        waitUntil(timeoutMillis = 10_000) { player.dropped > 0 }
        player.dropping = false
        player.held = true
        val later = creator.feeds.change(VOTES, set("b", 4))
        // Another way it is as much of a gap, while the stream has not filled it.
        assertEquals(RcDataUpdateResult.Missing, runOnUiThread { player.sources.apply(later) })
        player.held = false
        shows("A", "3", "0", "B", "4", "0")
      }
      val sent = player.updates()
      assertEquals(listOf(null, 1L, 0L), sent.map { it.from })
    }
  }

  test("a player that comes back is sent the changes since, not the whole value") {
    votes { creator ->
      val sources = RcDataSources()
      play(creator.player(reads = true, sources)) { shows("A", "1", "0", "B", "2", "0") }
      creator.feeds.change(VOTES, set("a", 3))
      creator.feeds.change(VOTES, set("a", 4))
      val back = creator.player(reads = true, sources)
      play(back) { shows("A", "4", "0", "B", "2", "0") }
      assertEquals(listOf<Long?>(0L), back.updates().map { it.from })
    }
  }

  test("every player gets the flattened document when the creator says so") {
    votes(RcExtensionForm.Flattened) { creator ->
      val player = creator.player(reads = true)
      play(player) {
        shows("A", "1", "0", "B", "2", "0")
        creator.feeds.change(VOTES, set("b", 5))
        shows("A", "1", "0", "B", "5", "0")
      }
      assertTrue(player.documents().none { it is RcExtensionOperation })
      assertTrue(player.down.none { it is RcStreamMessage.ToExtension })
    }
  }

  for ((versions, extended) in
    listOf(
      mapOf(RcStructuredData.id to RcStructuredData.version - 1) to false,
      mapOf(RcStructuredData.id to RcStructuredData.version) to true,
      mapOf(RcStructuredData.id to RcStructuredData.version + 1) to true,
      mapOf("com.example.other" to 9) to false,
    )) {
    test("a player that reads $versions gets the extension's operations: $extended") {
      votes { creator ->
        runBlocking {
          val said =
            Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED).also {
              it.trySend(RcStreamMessage.Extensions(versions))
              it.trySend(RcStreamMessage.Hello(0, 0))
            }
          val received = creator.host.connect(said.receiveAsFlow()).firstDocument()
          assertEquals(extended, received.any { it is RcExtensionOperation })
          // The same, of a request that says it at once: a long-poll, or a one-way player.
          val polled = creator.host.next(held = 0, extensions = versions)
          assertEquals(extended, polled.document().any { it is RcExtensionOperation })
        }
      }
    }
  }

  val reads = mapOf(RcStructuredData.id to RcStructuredData.version)
  for ((name, versions) in
    listOf("without the extension" to emptyMap(), "with the extension" to reads)) {
    test("a finished document is flattened for a one-way player $name that comes later") {
      votes { creator ->
        runBlocking {
          creator.feeds.change(VOTES, set("b", 9))
          creator.host.finish()
          val late = creator.host.connect(oneWay = true, extensions = versions).toList()
          assertTrue(late.document().none { it is RcExtensionOperation })
          assertEquals(RcStreamMessage.End(RcStreamMessage.END_DONE), late.last())
        }
      }
    }
  }

  test("a finished document is flattened for a long-polling player with the extension") {
    votes { creator ->
      runBlocking {
        creator.feeds.change(VOTES, set("b", 9))
        creator.host.finish()
        val polled = creator.host.next(held = 0, extensions = reads)
        assertTrue(polled.document().none { it is RcExtensionOperation })
        assertEquals(RcStreamMessage.End(RcStreamMessage.END_DONE), polled.last())
      }
    }
  }

  test("a host action that is not about the data is left to the app") {
    val events = ArrayList<RcDataEvent>()
    val feeds = RcDataFeeds(listOf(RcDataFeed(VOTES, RcJson, RcJson.parse("{}"))), events::add)
    val action = RcStreamEvent.HostNamedAction("navigate", RcStreamValue.TextValue(VOTES))
    assertEquals(false, feeds.onEvent(action))
    assertTrue(events.isEmpty())
  }

  for ((value, written) in listOf(1 to "true", 0 to "false")) {
    test("a flattened document's write of $written to a missing field is a boolean") {
      val events = ArrayList<RcDataEvent>()
      val feeds = RcDataFeeds(listOf(RcDataFeed(VOTES, RcJson, RcJson.parse("{}"))), events::add)
      val action =
        RcStreamEvent.HostNamedAction("setb $VOTES.done", RcStreamValue.IntegerValue(value))
      assertTrue(feeds.onEvent(action))
      val write = events.single() as RcDataEvent.Write
      assertEquals("""{"done":$written}""", write.data.encode().decodeToString())
    }
  }

  for (extended in listOf(false, true)) {
    test("a player that comes to a finished document shows its last data, extension: $extended") {
      votes { creator ->
        creator.feeds.change(VOTES, set("b", 9))
        runBlocking { creator.host.finish() }
        play(creator.player(extended)) { shows("A", "1", "0", "B", "9", "0") }
      }
    }
  }
}

private const val VOTES = "talks"
private const val TITLE_A = """{"id":"a","title":"A","n":1}"""
private const val SELECT = 0
private const val VOTE = 1
private const val OPEN = 2
private const val ROW_TARGETS = 3

private class Talk(val id: String, val title: String, val n: Int)

private class Talks(val rows: List<Talk>)

private fun row(id: String) = rcDataPath(".rows[id=$id]")

private fun set(id: String, n: Int) =
  RcDataChange.Set(row(id) + rcDataPath(".n"), RcDataScalar.Integer(n))

private fun put(id: String, title: String, n: Int, before: String? = null) =
  RcDataChange.Put(
    row(id),
    """{"id":"$id","title":"$title","n":$n}""".encodeToByteArray(),
    before,
  )

/** A server's side: the data, and the design that shows it. */
@OptIn(ExperimentalRcCreationApi::class)
private class Creator(scope: CoroutineScope, form: RcExtensionForm) {
  val events: MutableList<RcDataEvent> = Collections.synchronizedList(ArrayList())
  var title by mutableStateOf("")
  val feeds: RcDataFeeds =
    RcDataFeeds(
      listOf(
        RcDataFeed(
          VOTES,
          RcJson,
          RcJson.parse("""{"rows":[$TITLE_A,{"id":"b","title":"B","n":2}]}""".encodeToByteArray()),
          feed = 1,
        ),
      ),
      ::onEvent,
    )

  private fun onEvent(event: RcDataEvent) {
    events += event
    if (event is RcDataEvent.Write) {
      feeds.change(event.source, RcDataChange.Set(event.path, event.value))
    }
  }

  val host: RcDocumentHost =
    scope.rcDocumentHost(
      DISPLAY,
      options = RcStreamOptions(extensions = RcWireExtensions(RcStructuredData)),
      profile = PROFILE,
      // The players' scenes send them, on their own thread.
      applyNotifications = false,
      extensions = listOf(feeds),
      extensionForm = form,
    ) {
      val talks = rememberDataSource<Talks>(VOTES, RcJson)
      RemoteColumn {
        RemoteText(title.rs)
        RemoteForEach(talks[Talks::rows], key = Talk::id) { talk, _ ->
          val selected = remember { MutableRemoteInt(0) }
          val votes = talk[Talk::n]
          RemoteText(
            talk[Talk::title].value,
            RemoteModifier.clickable(valueChangeAction(selected, 1.ri)),
          )
          RemoteText(
            votes.value.toRemoteString(),
            RemoteModifier.clickable(valueChangeAction(votes, votes.value + 1.ri)),
          )
          RemoteText(
            selected.toRemoteString(),
            RemoteModifier.clickable(hostAction("open", talk)),
          )
        }
      }
    }

  fun player(reads: Boolean, sources: RcDataSources = RcDataSources()) =
    Player(host, reads, sources)
}

/** One player's connection, which can lose or hold up what is for the extension. */
@OptIn(ExperimentalRcCreationApi::class)
private class Player(host: RcDocumentHost, reads: Boolean, val sources: RcDataSources) {
  val down: MutableList<RcStreamMessage.Downstream> = Collections.synchronizedList(ArrayList())
  val up = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
  val extensions =
    if (reads) RcPlayerExtensions(RcDataExtension(sources)) else RcPlayerExtensions.None

  @Volatile var speaks: (RcStreamMessage.Upstream) -> Boolean = { true }
  @Volatile var held = false
  @Volatile var dropping = false
  @Volatile var dropped = 0

  val stream: Flow<RcStreamMessage.Downstream> =
    host
      .connect(up.receiveAsFlow())
      .onEach { if (it is RcStreamMessage.ToExtension) while (held) delay(5) }
      .filter { message ->
        val lost = dropping && message is RcStreamMessage.ToExtension
        if (lost) dropped++ else down += message
        !lost
      }

  fun documents() = down.toList().filterIsInstance<RcStreamMessage.Document>().flatMap { it.read() }

  fun updates() =
    down.toList().filterIsInstance<RcStreamMessage.ToExtension>().map {
      RcDataUpdate.decode(it.payload)
    }
}

private fun RcStreamMessage.Document.read() =
  RcDocumentCodec.decode(bytes, RcWireExtensions(RcStructuredData)).operations

private fun List<RcStreamMessage>.document() =
  filterIsInstance<RcStreamMessage.Document>().first().read()

private suspend fun Flow<RcStreamMessage.Downstream>.firstDocument() =
  filterIsInstance<RcStreamMessage.Document>().first().read()

@OptIn(ExperimentalRcCreationApi::class)
private fun votes(
  form: RcExtensionForm = RcExtensionForm.Negotiated,
  block: (Creator) -> Unit,
) {
  val scope = CoroutineScope(Dispatchers.Default)
  try {
    block(Creator(scope, form))
  } finally {
    scope.cancel()
  }
}

@OptIn(ExperimentalTestApi::class)
private fun play(player: Player, block: ComposeUiTest.() -> Unit) =
  runSkikoComposeUiTest(Size(720f, 520f), Density(2f)) {
    setContent {
      RcStreamPlayer(
        player.stream,
        { if (player.speaks(it)) player.up.trySend(it) },
        player.extensions,
        Modifier.fillMaxSize(),
      )
    }
    block()
  }

/** Waits until the rows read [texts], under [title]. */
@OptIn(ExperimentalTestApi::class)
private fun ComposeUiTest.shows(vararg texts: String, title: String = "") {
  val wanted = listOf(title).filter { it.isNotEmpty() } + texts
  try {
    waitUntil(timeoutMillis = 10_000) { texts() == wanted }
  } catch (_: ComposeTimeoutException) {
    assertEquals(wanted, texts())
  }
}

@OptIn(ExperimentalTestApi::class)
private fun ComposeUiTest.texts(): List<String> =
  onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.Text), useUnmergedTree = true)
    .fetchSemanticsNodes()
    .map { node -> node.config[SemanticsProperties.Text].joinToString("") }
    .filterNot { it.isEmpty() }

@OptIn(ExperimentalTestApi::class)
private fun ComposeUiTest.tap(row: Int, target: Int) {
  onAllNodes(hasClickAction())[row * ROW_TARGETS + target].performTouchInput { click() }
}
