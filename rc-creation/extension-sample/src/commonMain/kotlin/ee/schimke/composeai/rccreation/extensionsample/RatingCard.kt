package ee.schimke.composeai.rccreation.extensionsample

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteRow
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.modifier.size
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rs

/**
 * A row per speaker, their initials ahead of their name, and a star that a tap fills by a quarter.
 */
@Composable
@RemoteComposable
fun RatingCard(speakers: List<String>) {
  val rating = remember { MutableRemoteFloat(0.25f) }
  RemoteColumn(RemoteModifier.fillMaxSize().background(RemoteColor(CARD)).padding(16.rdp)) {
    EachText(speakers.map { it.rs }) { speaker ->
      RemoteRow(RemoteModifier.padding(bottom = 8.rdp)) {
        RemoteBox(RemoteModifier.background(RemoteColor(CHIP)).padding(6.rdp)) {
          RemoteText(rememberInitials(speaker), color = RemoteColor(INK))
        }
        RemoteText(speaker, RemoteModifier.padding(6.rdp), color = RemoteColor(INK))
      }
    }
    RemoteCanvas(RemoteModifier.size(72.rdp).clickable(cycle(rating, step = 0.25f, last = 1f))) {
      drawStar(points = 5, filled = rating, paint = RemotePaint { color = RemoteColor(STAR) })
    }
  }
}

val DISPLAY: RemoteCreationDisplayInfo = RemoteCreationDisplayInfo(280, 220, 160)

/** AndroidX's profile, for a document that may also hold a vendor's operations. */
val PROFILE = RcPlatformProfiles.ANDROIDX.withVendorExtensions()

suspend fun ratingCard(speakers: List<String>): ByteArray =
  captureCommonRemoteDocument(DISPLAY, profile = PROFILE) { RatingCard(speakers) }

private const val CARD = 0xFF1E2230.toInt()
private const val CHIP = 0xFF3B4A6B.toInt()
private const val INK = 0xFFF2F4FA.toInt()
private const val STAR = 0xFFFFC94D.toInt()
