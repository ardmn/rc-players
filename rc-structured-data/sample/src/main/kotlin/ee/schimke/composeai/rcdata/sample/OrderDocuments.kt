package ee.schimke.composeai.rcdata.sample

import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rcdata.RcDataFormat
import ee.schimke.composeai.rcdata.RcJson
import ee.schimke.composeai.rcdata.RcProtobuf
import ee.schimke.composeai.rcdata.RcXml
import ee.schimke.composeai.rcdata.creation.RcDataNames
import ee.schimke.composeai.rcdata.creation.rememberDataSource
import kotlinx.serialization.protobuf.ProtoBuf

/** A format the card is played over: how to find a property in it, and how to write an order. */
class OrderFormat(
  val format: RcDataFormat,
  val names: RcDataNames,
  val encode: (Order) -> ByteArray,
  val decodeItem: (ByteArray) -> Item,
)

private val orders = moshi.adapter(Order::class.java)
private val items = moshi.adapter(Item::class.java)

val OrderFormats: List<OrderFormat> =
  listOf(
    OrderFormat(
      RcJson,
      MoshiNames,
      { orders.toJson(it).encodeToByteArray() },
      { checkNotNull(items.fromJson(it.decodeToString())) },
    ),
    OrderFormat(
      RcProtobuf,
      ProtobufNames,
      { ProtoBuf.encodeToByteArray(Order.serializer(), it) },
      { ProtoBuf.decodeFromByteArray(Item.serializer(), it) },
    ),
    OrderFormat(RcXml, XmlNames, { orderXml(it).encodeToByteArray() }, ::itemFromXml),
  )

/** The order card, for an order in [format]. It holds no order: the host supplies one. */
suspend fun orderCardDocument(format: OrderFormat): ByteArray =
  captureCommonRemoteDocument(DISPLAY, profile = PROFILE) {
    OrderCard(rememberDataSource("order", format.format, format.names))
  }

val DISPLAY: RemoteCreationDisplayInfo = RemoteCreationDisplayInfo(360, 260, 160)

/** AndroidX's profile, for a document that may also hold structured data's operations. */
val PROFILE = RcPlatformProfiles.ANDROIDX.withVendorExtensions()
