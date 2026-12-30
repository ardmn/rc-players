package ee.schimke.composeai.rcsamples

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.singleWindowApplication
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensityBehavior
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcdata.RcJson
import ee.schimke.composeai.rcdata.compose.RcDataDocument
import ee.schimke.composeai.rcdata.compose.RcDataPlayer
import ee.schimke.composeai.rcdata.creation.RemoteForEach
import ee.schimke.composeai.rcdata.creation.get
import ee.schimke.composeai.rcdata.creation.rememberDataSource
import ee.schimke.composeai.rcdata.creation.value
import ee.schimke.composeai.rcdata.creation.valueChangeAction
import kotlinx.coroutines.runBlocking

// A document that reads the app's JSON itself. The app hands it the JSON as it is, and hands it
// again when it changes. A tap in the document writes back into the JSON.
// ./gradlew :rc-feature-samples:run -Psample=StructuredData

// 1. The app's own data. These classes only say what is in the JSON: nothing makes one here.

private class ShoppingList(val shop: String, val items: List<Item>)

private class Item(val id: Int, val name: String, val done: Boolean)

private val Groceries =
  """
  {
    "shop": "Corner shop",
    "items": [
      { "id": 1, "name": "Apples", "done": false },
      { "id": 2, "name": "Bread", "done": true }
    ]
  }
  """

private val Tools =
  """
  {
    "shop": "Hardware store",
    "items": [
      { "id": 7, "name": "Hammer", "done": false },
      { "id": 8, "name": "Nails", "done": false },
      { "id": 9, "name": "Tape", "done": true }
    ]
  }
  """

// 2. Creating the document. It is made once, for any shopping list.

private suspend fun shoppingDocument(): ByteArray =
  captureCommonRemoteDocument(
    RemoteCreationDisplayInfo(320, 240, 160, densityBehavior = RemoteDensityBehavior.Dp),
    profile = RcPlatformProfiles.ANDROIDX.withVendorExtensions(),
  ) {
    val list = rememberDataSource<ShoppingList>("shopping", RcJson)
    RemoteColumn(RemoteModifier.fillMaxSize().padding(16.rdp)) {
      RemoteText(list[ShoppingList::shop].value)
      RemoteForEach(list[ShoppingList::items], key = Item::id) { item ->
        val done = item[Item::done]
        RemoteText(
          done.value.select("[x] ".rs, "[  ] ".rs) + item[Item::name].value,
          RemoteModifier.clickable(valueChangeAction(done, !done.value)).padding(8.rdp),
        )
      }
    }
  }

// 3. Playing it over the JSON.

@Composable
fun StructuredData() {
  val document = remember {
    RcDataDocument(
      runBlocking { shoppingDocument() },
      mapOf("shopping" to Groceries.encodeToByteArray()),
    )
  }
  Column {
    RcDataPlayer(document, Modifier.fillMaxWidth().weight(1f))
    BasicText(
      "Go to the hardware store",
      Modifier.clickable { document.update("shopping", Tools.encodeToByteArray()) }.padding(16.dp),
    )
    // The JSON as it is now, with what taps wrote.
    val json = document.data("shopping")?.encode()?.decodeToString().orEmpty()
    BasicText(json.replace(Regex("\\s+"), " "), Modifier.padding(16.dp))
  }
}

fun main() = singleWindowApplication(title = "Structured data") { StructuredData() }
