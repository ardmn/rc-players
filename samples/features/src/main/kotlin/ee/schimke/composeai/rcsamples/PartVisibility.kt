package ee.schimke.composeai.rcsamples

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.singleWindowApplication
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensityBehavior
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxWidth
import ee.schimke.composeai.rccreation.compose.modifier.height
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.modifier.rememberRemoteScrollState
import ee.schimke.composeai.rccreation.compose.modifier.verticalScroll
import ee.schimke.composeai.rccreation.compose.state.rc
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcvisibility.compose.RcPartEvent
import ee.schimke.composeai.rcvisibility.compose.rememberRcPartVisibility
import ee.schimke.composeai.rcvisibility.creation.reportVisibility
import kotlinx.coroutines.runBlocking

// A whole schedule in one document, and the app still knows which talks were read.
// ./gradlew :rc-feature-samples:run -Psample=PartVisibility

// 1. What the app has.

private data class Session(val id: String, val title: String)

private val schedule =
  listOf(
    Session("keynote", "Keynote"),
    Session("compose", "Compose everywhere"),
    Session("tiny", "Tiny documents"),
    Session("wear", "Cards on a watch"),
    Session("agents", "Agents that draw"),
    Session("party", "Party"),
  )

// 2. The document: each row says which talk it is. Half of it for a second is enough to be seen,
// unless reportVisibility() is told otherwise.

private suspend fun scheduleDocument(): ByteArray =
  captureCommonRemoteDocument(
    RemoteCreationDisplayInfo(360, 240, 160, densityBehavior = RemoteDensityBehavior.Dp),
    profile = RcPlatformProfiles.ANDROIDX.withVendorExtensions(),
  ) {
    RemoteColumn(RemoteModifier.fillMaxSize().verticalScroll(rememberRemoteScrollState())) {
      for (talk in schedule) {
        RemoteBox(
          RemoteModifier.fillMaxWidth()
            .height(80.rdp)
            .reportVisibility("talk", talk.id.rs)
            .padding(8.rdp)
            .background(Color(0xFFEADDFF).rc)
            .padding(16.rdp),
        ) {
          RemoteText(talk.title.rs)
        }
      }
    }
  }

// 3. Playing it. The app says which names it wants to hear of; a document can't report any other.

@Composable
fun PartVisibility() {
  val document = remember { runBlocking { scheduleDocument() } }
  val read = remember { mutableStateListOf<String>() }
  val visibility =
    rememberRcPartVisibility(remember { setOf("talk") }) { event ->
      val talk = event.part.value
      if (event is RcPartEvent.Seen && talk != null && talk !in read) read += talk
      // RcPartEvent.Left says how long it was on the screen.
    }
  val extensions = remember(visibility) { RcPlayerExtensions(visibility) }
  Column(Modifier.fillMaxSize()) {
    RcComposePlayer(document, extensions, Modifier.fillMaxWidth().weight(1f))
    BasicText(
      "Read: " + schedule.filter { it.id in read }.joinToString { it.id },
      Modifier.padding(16.dp),
    )
  }
}

fun main() = singleWindowApplication(title = "Which parts were seen") { PartVisibility() }
