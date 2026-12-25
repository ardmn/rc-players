package ee.schimke.composeai.rcplayer.embedded

import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import ee.schimke.composeai.rccreation.bridge.ExperimentalRcCreationApi
import ee.schimke.composeai.rccreation.bridge.RcBridgeMode
import ee.schimke.composeai.rccreation.bridge.RcDeclarationGate
import ee.schimke.composeai.rccreation.bridge.RcDeclarations
import ee.schimke.composeai.rccreation.bridge.RcHostBridge
import ee.schimke.composeai.rccreation.bridge.RcHostContentSlot
import ee.schimke.composeai.rccreation.bridge.rcBridgeName
import ee.schimke.composeai.rccreation.bridge.rcHostContentConfig
import ee.schimke.composeai.rccreation.compose.action.RemoteAction
import ee.schimke.composeai.rccreation.compose.action.hostAction
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.state.RemoteBoolean
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteString
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.compose.RcCustomComponentRegistry
import ee.schimke.composeai.rcplayer.compose.RcCustomContent
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent

/**
 * The [RcHostBridge] for a player in the same process.
 *
 * The document it helps write is the same document [RcDocumentBridge] would write: every value is
 * still declared as a named variable, with its value at first composition as the default. What
 * changes is the route a later value takes. The remote composition never reads a bridged value (it
 * is read here without observation), so a host-side change does not recompose the remote content,
 * re-render, or hand the player a new document. It goes straight into the player's named values
 * instead, and the player keeps its state.
 *
 * @see ee.schimke.composeai.rccreation.bridge.RcDocumentBridge
 */
@ExperimentalRcCreationApi
public class RcLiveBridge : RcHostBridge {
  override val mode: RcBridgeMode = RcBridgeMode.Live

  // Each declaration is a remembered object whose behaviour reads the call's latest arguments
  // through `rememberUpdatedState`: a recomposition that passes a new lambda (new content under a
  // new `key`, capturing a plain value) is a snapshot write the host's `snapshotFlow` sees.
  private class Binding(val read: () -> RcNamedValue)

  private class Handler(val run: () -> Unit)

  private class Content(val content: State<@Composable (Modifier) -> Unit>)

  // While the latest render has failed, declaration changes are held back: the document on screen
  // is the last good one, and it keeps the declarations it rendered with. Frozen once this bridge's
  // session is being disposed, for a document that is still on screen.
  private val gate = RcDeclarationGate()
  private val values = RcDeclarations<Binding>(gate)
  private val handlers = RcDeclarations<Handler>(gate)
  private val contents = RcDeclarations<Content>(gate)

  /** The session rendered: publish every declaration, including any held back. */
  internal fun rendered() {
    gate.release()
  }

  /** The session's render failed: hold declaration changes until the next render succeeds. */
  internal fun renderFailed() {
    gate.hold()
  }

  /** Keeps every current declaration through the session's disposal. */
  internal fun freeze() {
    gate.freeze()
  }

  /** Every bridged value, read now. Snapshot reads, so a `snapshotFlow` over it tracks the host. */
  public fun namedValues(): Map<String, RcNamedValue> = values.current.mapValues { it.value.read() }

  /** Player events for bridged actions go to their handlers; everything else is returned. */
  public fun dispatch(event: RcPlayerEvent): Boolean {
    val name = (event as? RcPlayerEvent.HostNamedAction)?.name ?: return false
    val handler = handlers.current[name] ?: return false
    handler.run()
    return true
  }

  // The registry built for the declarations last asked about, so a host recomposing for its own
  // reasons hands the player the same registry and the player can skip.
  private var registry: Pair<Map<String, Content>, RcCustomComponentRegistry>? = null

  /** Custom-component renderers for every [HostContent] slot currently declared. */
  public fun customComponents(): RcCustomComponentRegistry {
    val declared = contents.current
    registry?.let { (forDeclared, built) -> if (forDeclared === declared) return built }
    val built =
      RcCustomComponentRegistry(
        declared
          .mapKeys { rcHostContentConfig(it.key) }
          .mapValues { (_, holder) ->
            val content: RcCustomContent = { _, modifier -> holder.content.value(modifier) }
            content
          },
      )
    registry = declared to built
    return built
  }

  @Composable
  private fun bind(name: String, read: () -> RcNamedValue) {
    val latest = rememberUpdatedState(read)
    val binding = remember { Binding { latest.value() } }
    values.Declare(rcBridgeName(name), binding)
  }

  private fun <T> initial(value: () -> T): T = Snapshot.withoutReadObservation(value)

  @Composable
  override fun float(name: String, value: () -> Float): RemoteFloat {
    bind(name) { RcNamedValue.FloatValue(value()) }
    return RemoteFloat.createNamedRemoteFloat(name, initial(value))
  }

  @Composable
  override fun color(name: String, value: () -> Color): RemoteColor {
    bind(name) { RcNamedValue.Color(value().toArgb()) }
    return RemoteColor.createNamedRemoteColor(name, initial(value).toArgb())
  }

  @Composable
  override fun text(name: String, value: () -> String): RemoteString {
    bind(name) { RcNamedValue.Text(value()) }
    return RemoteString.createNamedRemoteString(name, initial(value))
  }

  @Composable
  override fun boolean(name: String, value: () -> Boolean): RemoteBoolean {
    bind(name) { RcNamedValue.BooleanValue(value()) }
    return RemoteBoolean.createNamedRemoteBoolean(name, initial(value))
  }

  @Composable
  override fun action(name: String, handler: () -> Unit): RemoteAction {
    val latest = rememberUpdatedState(handler)
    handlers.Declare(name, remember { Handler { latest.value() } })
    return hostAction(name.rs)
  }

  @Composable
  @RemoteComposable
  override fun HostContent(
    name: String,
    modifier: RemoteModifier,
    fallback: @Composable @RemoteComposable () -> Unit,
    content: @Composable (Modifier) -> Unit,
  ) {
    val latest = rememberUpdatedState(content)
    contents.Declare(name, remember { Content(latest) })
    RcHostContentSlot(name, modifier)
  }
}
