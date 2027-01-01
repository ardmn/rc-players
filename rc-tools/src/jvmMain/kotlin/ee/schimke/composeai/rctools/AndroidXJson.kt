package ee.schimke.composeai.rctools

import androidx.compose.remote.core.Operation
import androidx.compose.remote.core.operations.IntegerExpression
import androidx.compose.remote.core.operations.PathData
import androidx.compose.remote.core.operations.Utils
import androidx.compose.remote.core.operations.layout.Container
import androidx.compose.remote.core.operations.layout.LayoutComponent
import androidx.compose.remote.core.operations.utilities.AnimatedFloatExpression
import androidx.compose.remote.core.operations.utilities.IntegerExpressionEvaluator
import androidx.compose.remote.core.operations.utilities.NanMap
import androidx.compose.remote.core.serialize.MapSerializer
import androidx.compose.remote.core.serialize.Serializable
import androidx.compose.remote.core.serialize.SerializeTags
import java.util.Collections
import java.util.IdentityHashMap
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * Collects what AndroidX's operations say of themselves as JSON. They hand their fields to a
 * [MapSerializer], of which AndroidX publishes the interface only; the shapes of an expression, a
 * path and a variable here are those of the one its tests use (`remote-core-testutils`), so that
 * this is the same data.
 *
 * Two things that one drops are kept here. The operations in a container that does not mention
 * them, such as a click's actions, are its `list`, as they are a component's. An operation that has
 * nothing to say of itself is there by its `type`, and [silent] has its name.
 */
internal class AndroidXJson {
  val silent: MutableSet<String> = sortedSetOf()

  /** How many of each class of operation have been written. */
  val counts = HashMap<String, Int>()

  /** What has been written, by identity. */
  private val written: MutableSet<Any> = Collections.newSetFromMap(IdentityHashMap())

  fun of(value: Serializable): JsonObject {
    val fields = Fields().also(value::serialize).json()
    return JsonObject(fields + leftOut(value))
  }

  private fun of(operation: Operation): JsonObject {
    val type = operation.javaClass.simpleName
    if (written.add(operation)) counts.merge(type, 1, Int::plus)
    if (operation is Serializable) return of(operation as Serializable)
    silent += type
    return JsonObject(mapOf("type" to JsonPrimitive(type)) + leftOut(operation))
  }

  /** The operations [value] holds and has not written. */
  private fun leftOut(value: Any): Map<String, JsonElement> = buildMap {
    if (value is Container) {
      val rest = value.list.filter { it !in written }
      if (rest.isNotEmpty()) put("list", JsonArray(rest.map(::of)))
    }
    if (value is LayoutComponent) {
      value.canvasOperations?.let {
        if (it !in written) put("canvasOperations", of(it as Operation))
      }
    }
  }

  private fun of(value: Any?): JsonElement? =
    when (value) {
      null -> JsonNull
      is Operation -> of(value)
      is Serializable -> of(value)
      is IntArray -> JsonArray(value.map(::JsonPrimitive))
      is FloatArray -> JsonArray(value.map(::number))
      is Array<*> -> JsonArray(value.mapNotNull(::of))
      is List<*> -> JsonArray(value.mapNotNull(::of))
      is Map<*, *> -> fields(value)
      is String -> JsonPrimitive(value)
      is Boolean -> JsonPrimitive(value)
      is Float -> number(value)
      is Double -> number(value)
      is kotlin.Number -> JsonPrimitive(value)
      else -> {
        silent += value.javaClass.simpleName
        null
      }
    }

  private fun fields(map: Map<*, *>): JsonObject = buildMap {
    for ((key, value) in map) of(value)?.let { put(key.toString(), it) }
  }
    .let(::JsonObject)

  /** JSON has no NaN; the authoring format says it as a string too. */
  private fun number(value: Float): JsonPrimitive =
    if (value.isFinite()) JsonPrimitive(value) else JsonPrimitive(value.toString())

  private fun number(value: Double): JsonPrimitive =
    if (value.isFinite()) JsonPrimitive(value) else JsonPrimitive(value.toString())

  private fun typed(type: String, name: String, value: JsonPrimitive): JsonObject =
    JsonObject(mapOf("type" to JsonPrimitive(type), name to value))

  private fun variable(id: Int) = typed("Variable", "id", JsonPrimitive(id))

  private fun instruction(name: String?) =
    typed("Instruction", "instruction", JsonPrimitive(name.toString()))

  private fun floatExpression(values: FloatArray) =
    JsonArray(
      values.map { value ->
        when {
          !value.isNaN() -> typed("Value", "value", number(value))
          AnimatedFloatExpression.isMathOperator(value) ->
            instruction(AnimatedFloatExpression.toMathName(value)?.uppercase())
          else -> {
            val id = Utils.idFromNan(value)
            variable(if (id > NanMap.ID_REGION_ARRAY) id and 0xFFFFF else id)
          }
        }
      },
    )

  private fun integerExpression(values: IntArray, mask: Int) =
    JsonArray(
      values.mapIndexed { i, value ->
        when {
          !IntegerExpressionEvaluator.isOperation(mask, i) ->
            typed("Value", "value", JsonPrimitive(value))
          IntegerExpression.isId(mask, i, value) -> variable(value)
          else -> instruction(IntegerExpressionEvaluator.toMathName(value))
        }
      },
    )

  private fun path(values: FloatArray) =
    JsonArray(
      values.map { value ->
        val id = if (value.isNaN()) Utils.idFromNan(value) else return@map number(value)
        JsonPrimitive(
          when (id) {
            PathData.MOVE -> "M"
            PathData.LINE -> "L"
            PathData.QUADRATIC -> "Q"
            PathData.CONIC -> "R"
            PathData.CUBIC -> "C"
            PathData.CLOSE -> "Z"
            PathData.DONE -> "."
            else -> if (id < PathData.DONE) "[$id]" else "($id)"
          },
        )
      },
    )

  private inner class Fields : MapSerializer {
    private var type: String? = null
    private val fields = LinkedHashMap<String, JsonElement>()

    fun json(): JsonObject =
      JsonObject(type?.let { mapOf("type" to JsonPrimitive(it)) + fields } ?: fields)

    private fun put(key: String, value: Any?): MapSerializer = apply {
      of(value)?.let { fields[key] = it }
    }

    override fun addType(type: String): MapSerializer = apply { this.type = type }

    /** For filtering: not part of what is written. */
    override fun addTags(vararg value: SerializeTags): MapSerializer = this

    override fun addFloatExpressionSrc(key: String, value: FloatArray): MapSerializer = apply {
      fields[key] = floatExpression(value)
    }

    override fun addIntExpressionSrc(key: String, value: IntArray, mask: Int): MapSerializer =
      apply {
        fields[key] = integerExpression(value, mask)
      }

    override fun addPath(key: String, path: FloatArray): MapSerializer = apply {
      fields[key] = path(path)
    }

    override fun add(key: String, a: Float, r: Float, g: Float, b: Float): MapSerializer =
      put(key, Utils.colorInt(Utils.toARGB(a, r, g, b)))

    override fun add(key: String, id: Float, value: Float): MapSerializer = apply {
      fields[key] =
        if (id.isNaN()) JsonObject(variable(Utils.idFromNan(id)) + ("value" to number(value)))
        else typed("Value", "value", number(value))
    }

    override fun <T> add(key: String, value: List<T>?): MapSerializer = put(key, value)

    override fun <T> add(key: String, value: Map<String, T>?): MapSerializer = put(key, value)

    override fun add(key: String, value: Serializable?): MapSerializer = put(key, value)

    override fun add(key: String, value: String?): MapSerializer = put(key, value)

    override fun add(key: String, value: Byte?): MapSerializer = put(key, value)

    override fun add(key: String, value: Short?): MapSerializer = put(key, value)

    override fun add(key: String, value: Int?): MapSerializer = put(key, value)

    override fun add(key: String, value: Long?): MapSerializer = put(key, value)

    override fun add(key: String, value: Float?): MapSerializer = put(key, value)

    override fun add(key: String, value: Double?): MapSerializer = put(key, value)

    override fun add(key: String, value: Boolean?): MapSerializer = put(key, value)

    override fun <T : Enum<T>> add(key: String, value: Enum<T>?): MapSerializer =
      put(key, value?.toString())
  }
}
