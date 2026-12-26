package ee.schimke.composeai.rcdata.sample

import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import ee.schimke.composeai.rccreation.compose.layout.RemoteAlignment
import ee.schimke.composeai.rccreation.compose.layout.RemoteArrangement
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteRow
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.clip
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxWidth
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.modifier.size
import ee.schimke.composeai.rccreation.compose.shapes.RemoteRoundedCornerShape
import ee.schimke.composeai.rccreation.compose.state.rc
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.ri
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rccreation.compose.state.rsp
import ee.schimke.composeai.rccreation.compose.text.RemoteFontWeight
import ee.schimke.composeai.rcdata.creation.RemoteData
import ee.schimke.composeai.rcdata.creation.RemoteForEach
import ee.schimke.composeai.rcdata.creation.get
import ee.schimke.composeai.rcdata.creation.hostAction
import ee.schimke.composeai.rcdata.creation.size
import ee.schimke.composeai.rcdata.creation.value
import ee.schimke.composeai.rcdata.creation.valueChangeAction

/**
 * An order, whichever format holds it. A tap on an item's box packs it, one on its quantity adds
 * one (both write back into the order), and one on its title hands the whole item to the host.
 */
@Composable
@RemoteComposable
fun OrderCard(order: RemoteData<Order>) {
  val items = order[Order::items]
  RemoteColumn(
    RemoteModifier.fillMaxSize().background(Color(0xFFFFFBFE).rc).padding(16.rdp),
    verticalArrangement = RemoteArrangement.spacedBy(8.rdp),
  ) {
    RemoteText(
      order[Order::customer][Customer::name].value,
      color = Color.Black.rc,
      fontSize = 20.rsp,
      fontWeight = RemoteFontWeight.Bold,
    )
    RemoteText(
      items.size.toRemoteString() + " items".rs,
      color = Color.DarkGray.rc,
      fontSize = 14.rsp,
    )
    RemoteForEach(items, key = Item::sku, RemoteModifier.fillMaxWidth()) { item, _ ->
      ItemRow(item)
    }
  }
}

@Composable
@RemoteComposable
private fun ItemRow(item: RemoteData<Item>) {
  val packed = item[Item::packed]
  val quantity = item[Item::quantity]
  RemoteRow(
    RemoteModifier.fillMaxWidth()
      .clip(RemoteRoundedCornerShape(12.rdp))
      .background(packed.value.select(Color(0xFFD7F5DD).rc, Color(0xFFEDE7F6).rc))
      .padding(10.rdp),
    horizontalArrangement = RemoteArrangement.spacedBy(12.rdp),
    verticalAlignment = RemoteAlignment.CenterVertically,
  ) {
    RemoteBox(
      RemoteModifier.size(24.rdp)
        .clip(RemoteRoundedCornerShape(6.rdp))
        .background(packed.value.select(Color(0xFF2E7D32).rc, Color(0xFFB39DDB).rc))
        .clickable(valueChangeAction(packed, !packed.value)),
    )
    RemoteText(
      quantity.value.toRemoteString() + " ×".rs,
      RemoteModifier.clickable(valueChangeAction(quantity, quantity.value + 1.ri)),
      color = Color.Black.rc,
      fontSize = 16.rsp,
    )
    RemoteText(
      item[Item::title].value,
      RemoteModifier.weight(1f.rf).clickable(hostAction("open", item)),
      color = Color.Black.rc,
      fontSize = 16.rsp,
    )
    // Computed in the document, for each item, from two of its values.
    RemoteText(
      (item[Item::price].value * quantity.value.toRemoteFloat()).toRemoteString(),
      color = Color.DarkGray.rc,
      fontSize = 16.rsp,
    )
  }
}
