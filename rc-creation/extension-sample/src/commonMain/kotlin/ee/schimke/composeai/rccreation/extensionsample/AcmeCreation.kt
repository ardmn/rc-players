package ee.schimke.composeai.rccreation.extensionsample

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import ee.schimke.composeai.rccreation.compose.action.RemoteAction
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteDrawScope
import ee.schimke.composeai.rccreation.compose.layout.RemoteExtensionContainer
import ee.schimke.composeai.rccreation.compose.layout.drawExtension
import ee.schimke.composeai.rccreation.compose.layout.remoteExtensionAction
import ee.schimke.composeai.rccreation.compose.layout.remoteExtensionString
import ee.schimke.composeai.rccreation.compose.layout.remoteItemString
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.RemoteString

// The creation half: what content calls, in the document's own values.

/** The initials of [text], worked out by the player whenever [text] changes. */
@Composable
fun rememberInitials(text: RemoteString): RemoteString =
  remember(text) {
    remoteExtensionString { id -> RcInitials(id, id(text)) }
  }

fun RemoteDrawScope.drawStar(points: Int, filled: RemoteFloat, paint: RemotePaint) {
  drawExtension(paint) { RcDrawStar(points, float(filled)) }
}

fun cycle(value: MutableRemoteFloat, step: Float, last: Float): RemoteAction =
  remoteExtensionAction {
    RcCycle(id(value), step, last)
  }

/** [content] once for each of [texts], made by the player from the one copy in the document. */
@Composable
@RemoteComposable
fun EachText(
  texts: List<RemoteString>,
  content: @Composable @RemoteComposable (RemoteString) -> Unit,
) {
  val item = remember { remoteItemString() }
  RemoteExtensionContainer({ RcEachText(declare(item), texts.map(::id)) }) { content(item) }
}
