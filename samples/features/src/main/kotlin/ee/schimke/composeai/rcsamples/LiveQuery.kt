package ee.schimke.composeai.rcsamples

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.singleWindowApplication
import ee.schimke.composeai.rccreation.bridge.rcDocumentHost
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensityBehavior
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.ri
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcdata.RcDataEvent
import ee.schimke.composeai.rcdata.RcDataFeed
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.RcJson
import ee.schimke.composeai.rcdata.RcStructuredData
import ee.schimke.composeai.rcdata.creation.RemoteForEach
import ee.schimke.composeai.rcdata.creation.get
import ee.schimke.composeai.rcdata.creation.rememberDataSource
import ee.schimke.composeai.rcdata.creation.value
import ee.schimke.composeai.rcdata.creation.valueChangeAction
import ee.schimke.composeai.rcdata.rcDataPath
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcplayer.compose.RcStreamPlayer
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamOptions
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcreactive.RcRow
import ee.schimke.composeai.rcreactive.compose.RcReactivePlayer
import ee.schimke.composeai.rcreactive.creation.RcMutationRefused
import ee.schimke.composeai.rcreactive.creation.RcReactiveFeeds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

// Talks from a database, most votes first. A tap votes: it shows at once, and stays or goes back
// when the database has answered. The database here is a list in memory; rc-reactive-data/sample
// has the same over Room.
// ./gradlew :rc-feature-samples:run -Psample=LiveQuery

// 1. A row, and the document that shows them all.

private data class Talk(val id: Int, val title: String, val votes: Int, val open: Boolean)

private class Talks(val rows: List<Talk>)

@Composable
@RemoteComposable
private fun TalkList() {
  val talks = rememberDataSource<Talks>("talks", RcJson)
  RemoteColumn(RemoteModifier.fillMaxSize().padding(16.rdp)) {
    RemoteForEach(talks[Talks::rows], key = Talk::id) { talk ->
      val votes = talk[Talk::votes]
      RemoteText(
        talk[Talk::title].value + ": ".rs + votes.value.toRemoteString(),
        RemoteModifier.clickable(valueChangeAction(votes, votes.value + 1.ri)).padding(8.rdp),
      )
    }
  }
}

// 2. The server. It gives the list the query's whole result each time, and the players are sent
// what changed in it.

private class TalkServer(private val scope: CoroutineScope) {
  private var table =
    listOf(
      Talk(1, "Compose everywhere", votes = 2, open = true),
      Talk(2, "Tiny documents", votes = 1, open = true),
      Talk(3, "Keynote", votes = 0, open = false),
    )
  private val using = Mutex()

  private val feeds =
    RcReactiveFeeds(
      listOf(RcDataFeed("talks", RcJson, RcJson.parse("""{"rows":[]}""".encodeToByteArray()))),
      scope,
    ) { mutation ->
      delay(500) // A database that is not in memory takes a while.
      vote(votedFor(mutation.event))
    }
  private val list = feeds.list("talks", rcDataPath(".rows"), by = RcDataStep.Field("id"))

  val host =
    scope.rcDocumentHost(
      RemoteCreationDisplayInfo(320, 200, 160, densityBehavior = RemoteDensityBehavior.Dp),
      options = RcStreamOptions(extensions = RcWireExtensions(RcStructuredData)),
      profile = RcPlatformProfiles.ANDROIDX.withVendorExtensions(),
      extensions = feeds.extensions,
    ) {
      TalkList()
    }

  init {
    query()
  }

  fun someoneElseVotes() {
    scope.launch { vote(id = 2) }
  }

  /** Returns once the list has the vote, or throws for a talk that takes none. */
  private suspend fun vote(id: Int) = using.withLock {
    val talk = table.first { it.id == id }
    if (!talk.open) throw RcMutationRefused("Voting is closed")
    table = table - talk + talk.copy(votes = talk.votes + 1)
    query()
  }

  /** `SELECT * FROM talks ORDER BY votes DESC, id` */
  private fun query() {
    val result = table.sortedWith(compareByDescending(Talk::votes).thenBy(Talk::id))
    list.show(result.map { RcRow("${it.id}", it.toJson().encodeToByteArray()) })
  }

  private fun Talk.toJson() = """{"id":$id,"title":"$title","votes":$votes}"""

  /** A player says what it wants written, not what to do: only a vote for a talk is taken. */
  private fun votedFor(event: RcDataEvent): Int {
    val (row, column) = event.path.takeLast(2)
    if (column != RcDataStep.Field("votes")) throw RcMutationRefused("Only votes can change")
    return (row as RcDataStep.Key).value.toInt()
  }
}

// 3. The player, which knows how the last vote is doing.

@Composable
fun LiveQuery() {
  val scope = rememberCoroutineScope()
  val server = remember { TalkServer(scope) }
  val live = remember { RcReactivePlayer() }
  val upstream = remember { Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED) }
  Column {
    RcStreamPlayer(
      remember { server.host.connect(upstream.receiveAsFlow()) },
      onUpstream = { upstream.trySend(it) },
      remember { RcPlayerExtensions(*live.extensions.toTypedArray()) },
      Modifier.fillMaxWidth().weight(1f),
    )
    val status = live.status
    BasicText(
      when {
        !status.connected -> "Connecting"
        status.pending > 0 -> "Voting"
        else -> status.refused ?: "Up to date"
      },
      Modifier.padding(16.dp),
    )
    BasicText(
      "Someone else votes",
      Modifier.clickable { server.someoneElseVotes() }.padding(16.dp),
    )
  }
}

fun main() = singleWindowApplication(title = "A live query") { LiveQuery() }
