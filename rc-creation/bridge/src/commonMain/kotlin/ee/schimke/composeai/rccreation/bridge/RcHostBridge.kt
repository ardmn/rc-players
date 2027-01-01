package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.runtime.ProvidableCompositionLocal
import androidx.compose.runtime.staticCompositionLocalOf
import ee.schimke.composeai.rccreation.compose.action.RemoteAction
import ee.schimke.composeai.rccreation.compose.action.hostAction
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteCustomComponent
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.state.RemoteBoolean
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteString
import ee.schimke.composeai.rccreation.compose.state.RemoteValue
import ee.schimke.composeai.rccreation.compose.state.rs

/**
 * How remote content reaches what its host owns: values and actions, and real UI where the host
 * draws any (`HostContent` and `RcUiHostBridge`, in `rc-player-embedded`).
 *
 * The same `@RemoteComposable` content runs in two modes, and only this interface differs between
 * them:
 * - **[RcBridgeMode.Document]**: the output is a self-contained document for some other process.
 *   Values are read during composition and written as named-variable defaults, so a change
 *   recomposes and a new document is captured. Action handlers stay with whoever plays the
 *   document; only the name is written. Host content is replaced by its remote fallback.
 * - **[RcBridgeMode.Live]**: the player is in this process. The document still declares every name,
 *   so it stays complete and playable, but values flow straight into the player's named values
 *   without recomposing the remote content or rebuilding the document. Handlers are called
 *   directly, and host content is real Compose drawn through a custom component.
 *
 * Every declaration is composable and lasts as long as its call: content that stops declaring a
 * name stops providing it.
 *
 * Names are the whole contract. Both sides already speak them: named variables in
 * `RcComposePlayer(namedValues)`, `HostNamedAction` events, and `LAYOUT_CUSTOM` config names in
 * `RcCustomComponentRegistry`. Nothing here adds a wire concept.
 */
@ExperimentalRcCreationApi
public interface RcHostBridge {
  /** Which of the two modes this bridge writes in. */
  public val mode: RcBridgeMode

  /** A float the host owns, declared in the document as the named variable [name]. */
  @Composable public fun float(name: String, value: () -> Float): RemoteFloat

  /**
   * A colour the host owns, as ARGB, declared in the document as the named variable [name].
   * `rc-player-embedded` has `color`, which takes Compose UI's.
   */
  @Composable public fun argb(name: String, value: () -> Int): RemoteColor

  /** A string the host owns, declared in the document as the named variable [name]. */
  @Composable public fun text(name: String, value: () -> String): RemoteString

  /** A boolean the host owns, declared in the document as the named variable [name]. */
  @Composable public fun boolean(name: String, value: () -> Boolean): RemoteBoolean

  /** A host action. The document carries [name]; in live mode, [handler] runs when it fires. */
  @Composable public fun action(name: String, handler: () -> Unit): RemoteAction
}

/** Where bridged values, actions and host content go: see [RcHostBridge]. */
@ExperimentalRcCreationApi
public enum class RcBridgeMode {
  /** Into a self-contained document, for another process to play. */
  Document,

  /** Straight to a player in this process; the document still declares every name. */
  Live,
}

/** The bridge the current remote content writes through. Defaults to [RcDocumentBridge]. */
@ExperimentalRcCreationApi
public val LocalRcHostBridge: ProvidableCompositionLocal<RcHostBridge> = staticCompositionLocalOf {
  RcDocumentBridge
}

/** The name a bridged value has in the document and in the player's named values. */
@ExperimentalRcCreationApi
public fun rcBridgeName(name: String): String = RemoteValue.Domain.User.prefixed(name)

/** The `LAYOUT_CUSTOM` config name a bridged host-content slot is written under. */
@ExperimentalRcCreationApi public fun rcHostContentConfig(name: String): String = "rc-host:$name"

/** Document mode: everything is written into the document. */
@ExperimentalRcCreationApi
public object RcDocumentBridge : RcHostBridge {
  override val mode: RcBridgeMode = RcBridgeMode.Document

  @Composable
  override fun float(name: String, value: () -> Float): RemoteFloat =
    RemoteFloat.createNamedRemoteFloat(name, value())

  @Composable
  override fun argb(name: String, value: () -> Int): RemoteColor =
    RemoteColor.createNamedRemoteColor(name, value())

  @Composable
  override fun text(name: String, value: () -> String): RemoteString =
    RemoteString.createNamedRemoteString(name, value())

  @Composable
  override fun boolean(name: String, value: () -> Boolean): RemoteBoolean =
    RemoteBoolean.createNamedRemoteBoolean(name, value())

  @Composable
  override fun action(name: String, handler: () -> Unit): RemoteAction = hostAction(name.rs)
}

/**
 * Live-mode helper for implementations outside this module: declares [name] in the document as a
 * host-content slot, so the player asks its custom-component registry to draw it.
 */
@ExperimentalRcCreationApi
@Composable
@RemoteComposable
@Suppress("RestrictedApi")
public fun RcHostContentSlot(name: String, modifier: RemoteModifier) {
  RemoteCustomComponent(name = rcHostContentConfig(name), modifier = modifier)
}
