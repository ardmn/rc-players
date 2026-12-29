package ee.schimke.composeai.rcdata

import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * JSON: [RcDataStep.Field] into an object, [RcDataStep.Index] or [RcDataStep.Key] into an array.
 */
@ExperimentalRcStructuredData
public object RcJson : RcDataFormat {
  override val id: String = "json"

  override fun parse(bytes: ByteArray): RcDataNode = parse(bytes.decodeToString())

  public fun parse(text: String): RcDataNode =
    try {
      RcJsonNode(Json.parseToJsonElement(text))
    } catch (e: SerializationException) {
      throw RcDataException("Not JSON: ${e.message}", e)
    }
}

private data class RcJsonNode(val json: JsonElement) : RcDataNode {
  override val elements: List<RcDataNode>
    get() = (json as? JsonArray)?.map(::RcJsonNode).orEmpty()

  // A null is a missing value: a document shows its fallback for either.
  override fun child(step: RcDataStep): RcDataNode? =
    when (step) {
        is RcDataStep.Field -> (json as? JsonObject)?.get(step.name)
        is RcDataStep.Index,
        is RcDataStep.Key -> (json as? JsonArray)?.getOrNull(elements.positionOf(step))
        else -> null
      }
      ?.takeIf { it !is JsonNull }
      ?.let(::RcJsonNode)

  override fun scalar(type: RcDataType): RcDataScalar? =
    (json as? JsonPrimitive)?.takeIf { it !is JsonNull }?.let { textScalar(it.content, type) }

  override fun withScalar(value: RcDataScalar): RcDataNode? {
    if (json !is JsonPrimitive) return null
    return RcJsonNode(
      when (value) {
        is RcDataScalar.Text -> JsonPrimitive(value.value)
        is RcDataScalar.Integer -> JsonPrimitive(value.value)
        // JSON has no NaN or infinity.
        is RcDataScalar.Float ->
          if (value.value.isFinite()) JsonPrimitive(value.value) else return null
        is RcDataScalar.Boolean -> JsonPrimitive(value.value)
      },
    )
  }

  override fun withChild(step: RcDataStep, child: RcDataNode): RcDataNode? {
    val value = (child as RcJsonNode).json
    return when (step) {
      is RcDataStep.Field ->
        when (json) {
          is JsonNull -> JsonObject(mapOf(step.name to value))
          is JsonObject -> JsonObject(json + (step.name to value))
          else -> null
        }
      is RcDataStep.Index,
      is RcDataStep.Key -> {
        val position = elements.positionOf(step)
        if (position < 0) null
        else JsonArray((json as JsonArray).toMutableList().also { it[position] = value })
      }
      else -> null
    }?.let(::RcJsonNode)
  }

  override fun absent(step: RcDataStep): RcDataNode? =
    if (step is RcDataStep.Field && (json is JsonObject || json is JsonNull)) RcJsonNode(JsonNull)
    else null

  override fun encode(): ByteArray = json.toString().encodeToByteArray()

  override fun decode(bytes: ByteArray): RcDataNode = RcJson.parse(bytes)

  override fun withElements(elements: List<RcDataNode>): RcDataNode? =
    if (json !is JsonArray && json !is JsonNull) null
    else RcJsonNode(JsonArray(elements.map { (it as RcJsonNode).json }))

  override fun toString(): String = json.toString()
}
