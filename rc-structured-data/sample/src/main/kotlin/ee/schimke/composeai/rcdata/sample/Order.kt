package ee.schimke.composeai.rcdata.sample

import com.squareup.moshi.Json
import com.squareup.moshi.Moshi
import com.squareup.moshi.kotlin.reflect.KotlinJsonAdapterFactory
import kotlinx.serialization.Serializable
import kotlinx.serialization.protobuf.ProtoIntegerType
import kotlinx.serialization.protobuf.ProtoNumber
import kotlinx.serialization.protobuf.ProtoType

/**
 * An app's own model, with the annotations its serializers need: Moshi's `@Json` for JSON and
 * kotlinx.serialization's `@ProtoNumber` for protobuf. [XmlName] and [XmlAttribute] stand in for an
 * XML library's.
 */
@Serializable
data class Order(
  @ProtoNumber(1) val id: String,
  @ProtoNumber(2) val customer: Customer,
  @ProtoNumber(3) @Json(name = "line_items") @XmlName("item") val items: List<Item>,
  @ProtoNumber(4) val note: String? = null,
)

@Serializable
data class Customer(@ProtoNumber(1) @Json(name = "display_name") @XmlAttribute val name: String)

@Serializable
data class Item(
  @ProtoNumber(1) @XmlAttribute val sku: String,
  @ProtoNumber(2) val title: String,
  @ProtoNumber(3)
  @ProtoType(ProtoIntegerType.SIGNED)
  @Json(name = "qty")
  @XmlAttribute
  val quantity: Int,
  @ProtoNumber(4) val price: Double,
  @ProtoNumber(5) @XmlAttribute val packed: Boolean = false,
)

@Target(AnnotationTarget.PROPERTY) annotation class XmlName(val name: String)

@Target(AnnotationTarget.PROPERTY) annotation class XmlAttribute

val moshi: Moshi = Moshi.Builder().addLast(KotlinJsonAdapterFactory()).build()
