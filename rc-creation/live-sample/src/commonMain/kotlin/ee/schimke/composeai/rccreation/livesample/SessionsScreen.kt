package ee.schimke.composeai.rccreation.livesample

import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import ee.schimke.composeai.rccreation.bridge.LocalRcHostBridge
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxWidth
import ee.schimke.composeai.rccreation.compose.modifier.height
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.modifier.width
import ee.schimke.composeai.rccreation.compose.state.DeclaredRemoteColor
import ee.schimke.composeai.rccreation.compose.state.DeclaredRemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rccreation.compose.state.rsp

/** The sessions as they are now. Tapping one votes for it, in the database. */
@Composable
@RemoteComposable
fun SessionsScreen(sessions: Map<UInt, Session>, vote: (id: UInt) -> Unit) {
  val bridge = LocalRcHostBridge.current
  RemoteColumn(RemoteModifier.fillMaxWidth()) {
    for (session in sessions.values.sortedBy { it.id }) key(session.id) {
      RemoteBox(RemoteModifier.fillMaxWidth().height(64.rdp).padding(4.rdp)) {
        RemoteColumn(
          RemoteModifier.fillMaxWidth()
            .background(RemoteColor(CARD))
            .clickable(bridge.action("vote-${session.id}") { vote(session.id) })
            .padding(6.rdp),
        ) {
          RemoteText(session.title.rs, color = RemoteColor(TITLE), fontSize = 16.rsp)
          RemoteText(
            "${session.room} · ${session.votes} votes".rs,
            color = RemoteColor(DETAIL),
            fontSize = 11.rsp,
          )
          RemoteBox(
            RemoteModifier.width(DeclaredRemoteFloat(session.votes.toFloat()) * 12f.rf + 4f.rf)
              .height(6.rdp)
              .background(DeclaredRemoteColor(if (session.live) LIVE else LATER)),
          )
        }
      }
    }
  }
}

private const val CARD = 0xFF1F2430.toInt()
private const val TITLE = 0xFFFFFFFF.toInt()
private const val DETAIL = 0xFFB8C0D0.toInt()
private const val LIVE = 0xFFFF5252.toInt()
private const val LATER = 0xFF4FC3F7.toInt()
