package ee.schimke.composeai.rcdata.sample

import com.squareup.moshi.Json
import ee.schimke.composeai.rcdata.RcDataNumberEncoding
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.creation.RcDataNames
import kotlin.reflect.KProperty1
import kotlin.reflect.full.findAnnotation
import kotlin.reflect.full.primaryConstructor
import kotlin.reflect.jvm.javaField
import kotlin.reflect.jvm.jvmErasure
import kotlinx.serialization.protobuf.ProtoIntegerType
import kotlinx.serialization.protobuf.ProtoNumber
import kotlinx.serialization.protobuf.ProtoType

/** Where Moshi's reflective adapter reads each property: its `@Json` name, or its own. */
object MoshiNames : RcDataNames {
  override fun step(property: KProperty1<*, *>): RcDataStep {
    val json = property.findAnnotation<Json>() ?: property.parameter()?.findAnnotation<Json>()
    return RcDataStep.Field(json?.name ?: property.name)
  }

  private fun KProperty1<*, *>.parameter() =
    javaField?.declaringClass?.kotlin?.primaryConstructor?.parameters?.firstOrNull {
      it.name == name
    }
}

/** Where kotlinx.serialization writes each property in protobuf: its number, and how. */
object ProtobufNames : RcDataNames {
  override fun step(property: KProperty1<*, *>): RcDataStep {
    val number =
      requireNotNull(property.findAnnotation<ProtoNumber>()) { "$property has no @ProtoNumber" }
    val encoding =
      when (property.findAnnotation<ProtoType>()?.type) {
        ProtoIntegerType.SIGNED -> RcDataNumberEncoding.ZigZag
        ProtoIntegerType.FIXED ->
          if (property.returnType.jvmErasure == Long::class) RcDataNumberEncoding.Fixed64
          else RcDataNumberEncoding.Fixed32
        else ->
          if (property.returnType.jvmErasure == Double::class) RcDataNumberEncoding.Double
          else RcDataNumberEncoding.AsFound
      }
    return RcDataStep.Number(number.number, encoding)
  }
}

/** Where the sample's XML keeps each property: an attribute, or an element. */
object XmlNames : RcDataNames {
  override fun step(property: KProperty1<*, *>): RcDataStep =
    if (property.findAnnotation<XmlAttribute>() != null) RcDataStep.Attribute(property.name)
    else RcDataStep.Field(property.findAnnotation<XmlName>()?.name ?: property.name)
}
