package ee.schimke.composeai.rcreactive.sample

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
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
import ee.schimke.composeai.rccreation.bridge.RcDocumentHost
import ee.schimke.composeai.rccreation.bridge.rcDocumentHost
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rcdata.RcStructuredData
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcplayer.compose.RcStreamPlayer
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamOptions
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcreactive.RcReactiveData
import ee.schimke.composeai.rcreactive.compose.RcReactivePlayer
import ee.schimke.composeai.rcreactive.creation.RcReactiveFeeds
import java.util.Collections
import kotlin.test.assertEquals
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.receiveAsFlow

/** The document of [feeds], [content]: the list, with [title] over it. */
internal fun CoroutineScope.sessionHost(
  feeds: RcReactiveFeeds,
  title: () -> String = { "" },
  content: @Composable () -> Unit = { SessionList(title()) },
): RcDocumentHost =
  rcDocumentHost(
    RemoteCreationDisplayInfo(360, 260, 160),
    options = RcStreamOptions(extensions = RcWireExtensions(RcStructuredData, RcReactiveData)),
    profile = RcPlatformProfiles.ANDROIDX.withVendorExtensions(),
    // The players' scenes send them, on their own thread.
    applyNotifications = false,
    extensions = feeds.extensions,
  ) {
    content()
  }

/** One player, which can lose its connection and get another. */
internal class Player(
  private val host: RcDocumentHost,
  reads: Boolean = true,
  val live: RcReactivePlayer = RcReactivePlayer(expect = ::expectVote),
  val extensions: RcPlayerExtensions =
    if (reads) RcPlayerExtensions(*live.extensions.toTypedArray()) else RcPlayerExtensions.None,
) {
  /** Kept, so the document stays while there is no connection. */
  val receiver = RcStreamReceiver(extensions.wire)
  val down: MutableList<RcStreamMessage.Downstream> = Collections.synchronizedList(ArrayList())
  val said: MutableList<RcStreamMessage.Upstream> = Collections.synchronizedList(ArrayList())
  var connection by mutableStateOf<Flow<RcStreamMessage.Downstream>>(flow { awaitCancellation() })
    private set

  /** What of the creator's gets here, and of this player's there. */
  @Volatile var hears: (RcStreamMessage.Downstream) -> Boolean = { true }
  @Volatile var speaks: (RcStreamMessage.Upstream) -> Boolean = { true }
  private var up = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)

  fun connect() {
    up = Channel(Channel.UNLIMITED)
    connection = host.connect(up.receiveAsFlow()).filter { hears(it) }.onEach { down += it }
  }

  fun disconnect() {
    up = Channel(Channel.UNLIMITED)
    connection = flow { awaitCancellation() }
  }

  fun say(message: RcStreamMessage.Upstream) {
    if (!speaks(message)) return
    said += message
    up.trySend(message)
  }
}

@OptIn(ExperimentalTestApi::class)
internal fun play(player: Player, height: Float = 520f, block: ComposeUiTest.() -> Unit) =
  runSkikoComposeUiTest(Size(720f, height), Density(2f)) {
    player.connect()
    setContent {
      RcStreamPlayer(
        player.connection,
        player::say,
        player.extensions,
        Modifier.fillMaxSize(),
        receiver = player.receiver,
      )
    }
    block()
  }

/** Waits until the rows read [texts]. */
@OptIn(ExperimentalTestApi::class)
internal fun ComposeUiTest.shows(vararg texts: String) {
  try {
    waitUntil(timeoutMillis = 15_000) { texts() == texts.toList() }
  } catch (_: ComposeTimeoutException) {
    assertEquals(texts.toList(), texts())
  }
}

@OptIn(ExperimentalTestApi::class)
internal fun ComposeUiTest.texts(): List<String> =
  onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.Text), useUnmergedTree = true)
    .fetchSemanticsNodes()
    .map { node -> node.config[SemanticsProperties.Text].joinToString("") }
    .filterNot { it.isEmpty() }

@OptIn(ExperimentalTestApi::class)
internal fun ComposeUiTest.vote(row: Int) {
  onAllNodes(hasClickAction())[row * 2 + 1].performTouchInput { click() }
}

@OptIn(ExperimentalTestApi::class)
internal fun ComposeUiTest.select(row: Int) {
  onAllNodes(hasClickAction())[row * 2].performTouchInput { click() }
}
