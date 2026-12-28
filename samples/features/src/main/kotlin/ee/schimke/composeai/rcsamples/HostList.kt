package ee.schimke.composeai.rcsamples

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.singleWindowApplication
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.action.valueChangeAction
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensityBehavior
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteExtensionContainer
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.layout.remoteItemString
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteInt
import ee.schimke.composeai.rccreation.compose.state.RemoteString
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.ri
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcexpansion.RcExpansionBody
import ee.schimke.composeai.rcexpansion.RcExpansionRewriter
import ee.schimke.composeai.rcexpansion.RcExtensionExpansion
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcExtensionSession
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtension
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperationSpec
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlinx.coroutines.runBlocking

// A document with one row in it, played once for each contact the app has. The app adds, removes
// and moves contacts while it plays, and each row keeps its own state: how often it was tapped.
// ./gradlew :rc-feature-samples:run -Psample=HostList

// 1. The operation: a container whose content reads the contact's name as text [nameId].

private data class EachContact(val nameId: Int) : RcExtensionOperation {
  override val extensionId = Contacts.id
  override val opcode = EachContactCodec.spec.opcode
  override val codec = EachContactCodec
  override val declaredIds = setOf(nameId)
  override val opensContainer = true
}

private object EachContactCodec : RcOperationCodec<EachContact> {
  // AndroidX gives each vendor an id. This one is made up.
  override val spec = RcOperationSpec(RcExtendedOpcode.of(0x5A5C, 1), "EachContact")

  override fun encode(output: RcWireWriter, value: EachContact) = output.writeInt(value.nameId)

  override fun decode(input: RcWireReader) = EachContact(input.readDeclaredId("nameId"))
}

private object Contacts : RcWireExtension {
  override val id = "com.example.contacts"
  override val codecs = listOf(EachContactCodec)
}

// 2. Creating the document. It is made once, and never knows who the contacts are.

@Composable
@RemoteComposable
private fun ForEachContact(content: @Composable @RemoteComposable (name: RemoteString) -> Unit) {
  val name = remember { remoteItemString() }
  RemoteExtensionContainer({ EachContact(declare(name)) }) { content(name) }
}

private suspend fun contactsDocument(): ByteArray =
  captureCommonRemoteDocument(
    RemoteCreationDisplayInfo(320, 240, 160, densityBehavior = RemoteDensityBehavior.Dp),
    profile = RcPlatformProfiles.ANDROIDX.withVendorExtensions(),
  ) {
    RemoteColumn(RemoteModifier.fillMaxSize().padding(16.rdp)) {
      ForEachContact { name ->
        val taps = remember { MutableRemoteInt(0) }
        RemoteText(
          name + ": ".rs + taps.toRemoteString(),
          RemoteModifier.clickable(valueChangeAction(taps, taps + 1.ri)).padding(8.rdp),
        )
      }
    }
  }

// 3. Playing it: the rewriter puts a copy of the row in the document for each contact. It reads
// Compose state, so the player asks it again when the list changes. The key is what a row's state
// stays with.

private class ContactsPlayer(private val names: List<String>) : RcPlayerExtension {
  override val wire = Contacts

  override fun createRewriter(extensions: RcWireExtensions) =
    RcExpansionRewriter(Contacts.id, extensions) {
      object : RcExtensionExpansion {
        override fun expand(operation: RcExtensionOperation, body: RcExpansionBody) {
          val nameId = (operation as EachContact).nameId
          for (name in names) {
            body.repeat(declarations = listOf(RcTextData(nameId, name)), key = name)
          }
        }
      }
    }

  override fun createSession(document: RcDocument, state: RcPlayerState) =
    object : RcExtensionSession {}
}

@Composable
fun HostList() {
  val names = remember { mutableStateListOf("Ada", "Grace", "Mary") }
  val document = remember { runBlocking { contactsDocument() } }
  val extensions = remember { RcPlayerExtensions(ContactsPlayer(names)) }
  Column {
    RcComposePlayer(document, extensions, Modifier.fillMaxWidth().weight(1f))
    BasicText(
      "Add Joan",
      Modifier.clickable { if ("Joan" !in names) names += "Joan" }.padding(16.dp),
    )
    BasicText("Reverse", Modifier.clickable { names.reverse() }.padding(16.dp))
  }
}

fun main() = singleWindowApplication(title = "A list the app holds") { HostList() }
