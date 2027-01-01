package ee.schimke.composeai.rcplayer.embedded

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import ee.schimke.composeai.rccreation.bridge.ExperimentalRcCreationApi
import ee.schimke.composeai.rccreation.bridge.RcHostBridge
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.state.RemoteColor

/** An [RcHostBridge] whose host draws Compose UI, so it can place some in the remote layout. */
@ExperimentalRcCreationApi
public interface RcUiHostBridge : RcHostBridge {
  /**
   * Draws [content] (ordinary Compose) in a custom component slot, laid out by the remote tree.
   * Content calls the [HostContent] extension, which works with every bridge.
   */
  @Composable
  @RemoteComposable
  public fun DrawHostContent(
    name: String,
    modifier: RemoteModifier,
    content: @Composable (Modifier) -> Unit,
  )
}

/**
 * Host UI placed in the remote layout. A bridge whose host draws Compose UI ([RcUiHostBridge])
 * draws [content]; any other writes [fallback], because a document cannot carry arbitrary Compose.
 */
@ExperimentalRcCreationApi
@Composable
@RemoteComposable
public fun RcHostBridge.HostContent(
  name: String,
  modifier: RemoteModifier,
  fallback: @Composable @RemoteComposable () -> Unit,
  content: @Composable (Modifier) -> Unit,
) {
  if (this is RcUiHostBridge) DrawHostContent(name, modifier, content) else fallback()
}

/** [RcHostBridge.argb] for a Compose UI [Color]. */
@ExperimentalRcCreationApi
@Composable
public fun RcHostBridge.color(name: String, value: () -> Color): RemoteColor =
  argb(name) { value().toArgb() }
