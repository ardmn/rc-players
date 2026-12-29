package ee.schimke.composeai.rcsamples

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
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
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcdata.RcDataChange
import ee.schimke.composeai.rcdata.RcDataFeed
import ee.schimke.composeai.rcdata.RcDataScalar
import ee.schimke.composeai.rcdata.RcJson
import ee.schimke.composeai.rcdata.RcStructuredData
import ee.schimke.composeai.rcdata.compose.RcDataExtension
import ee.schimke.composeai.rcdata.compose.RcDataSources
import ee.schimke.composeai.rcdata.creation.RcDataFeeds
import ee.schimke.composeai.rcdata.creation.RemoteForEach
import ee.schimke.composeai.rcdata.creation.get
import ee.schimke.composeai.rcdata.creation.rememberDataSource
import ee.schimke.composeai.rcdata.creation.value
import ee.schimke.composeai.rcdata.rcDataPath
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcplayer.compose.RcStreamPlayer
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamOptions
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.receiveAsFlow

// A departures board on a server. When a train is late its players are sent that one number, not
// the board. A player that can't read structured data gets an ordinary document that says the same.
// ./gradlew :rc-feature-samples:run -Psample=StreamedData

// 1. The data, and the document that shows it.

private class Board(val trains: List<Train>)

private class Train(val id: String, val to: String, val minutes: Int)

private val Departures =
  """
  {
    "trains": [
      { "id": "a", "to": "Leeds", "minutes": 4 },
      { "id": "b", "to": "York", "minutes": 9 }
    ]
  }
  """

@Composable
@RemoteComposable
private fun DeparturesBoard() {
  val board = rememberDataSource<Board>("board", RcJson)
  RemoteColumn(RemoteModifier.fillMaxSize().padding(16.rdp)) {
    RemoteForEach(board[Board::trains], key = Train::id) { train ->
      RemoteText(train[Train::to].value + " ".rs + train[Train::minutes].value.toRemoteString())
    }
  }
}

// 2. The server: it hosts the document, and changes its data. A path names a train by its id.

private class BoardServer(scope: CoroutineScope) {
  private val feeds =
    RcDataFeeds(
      listOf(RcDataFeed("board", RcJson, RcJson.parse(Departures.encodeToByteArray()))),
    )

  val host =
    scope.rcDocumentHost(
      RemoteCreationDisplayInfo(320, 160, 160, densityBehavior = RemoteDensityBehavior.Dp),
      options = RcStreamOptions(extensions = RcWireExtensions(RcStructuredData)),
      profile = RcPlatformProfiles.ANDROIDX.withVendorExtensions(),
      extensions = listOf(feeds),
    ) {
      DeparturesBoard()
    }

  fun delayYork() {
    val minutes = rcDataPath(".trains[id=b].minutes")
    feeds.change("board", RcDataChange.Set(minutes, RcDataScalar.Integer(15)))
  }

  fun addHull() {
    val train = """{ "id": "c", "to": "Hull", "minutes": 7 }""".encodeToByteArray()
    feeds.change("board", RcDataChange.Put(rcDataPath(".trains[id=c]"), train, before = "b"))
  }
}

// 3. The players. Both follow the same document; here the connection is a flow each way.

@Composable
private fun BoardPlayer(
  title: String,
  server: BoardServer,
  extensions: RcPlayerExtensions,
  modifier: Modifier,
) {
  val upstream = remember { Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED) }
  val downstream = remember { server.host.connect(upstream.receiveAsFlow()) }
  Column(modifier) {
    BasicText(title)
    RcStreamPlayer(
      downstream,
      onUpstream = { upstream.trySend(it) },
      extensions,
      Modifier.fillMaxWidth().weight(1f),
    )
  }
}

@Composable
fun StreamedData() {
  val scope = rememberCoroutineScope()
  val server = remember { BoardServer(scope) }
  val structured = remember { RcPlayerExtensions(RcDataExtension(RcDataSources())) }
  Column(Modifier.fillMaxSize().padding(16.dp)) {
    Row(Modifier.weight(1f)) {
      BoardPlayer("Reads the data", server, structured, Modifier.weight(1f))
      BoardPlayer("Any other player", server, RcPlayerExtensions.None, Modifier.weight(1f))
    }
    BasicText("Delay York", Modifier.clickable { server.delayYork() }.padding(16.dp))
    BasicText("Add Hull", Modifier.clickable { server.addHull() }.padding(16.dp))
  }
}

fun main() = singleWindowApplication(title = "Data over a stream") { StreamedData() }
