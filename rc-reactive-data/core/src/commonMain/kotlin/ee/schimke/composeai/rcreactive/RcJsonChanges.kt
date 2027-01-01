package ee.schimke.composeai.rcreactive

import ee.schimke.composeai.rcdata.RcDataChange
import ee.schimke.composeai.rcdata.RcDataScalar
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.RcJson
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull

/**
 * The changes that make [before] into [after], two whole values of a JSON source, for a host that
 * is only given whole ones: nothing for what is the same, and each field that differs alone.
 *
 * [keys] has where the key of an element is, by the path of the list. The elements of such a list
 * change on their own, as in [rcRowChanges]. Any other list that differs is put whole, and so is
 * one with an element that has no key, or the key of another. An element is not looked into beyond
 * its own scalars, so a list inside one has no use for a key.
 *
 * A field that is gone is put as null, which is a missing value to a document.
 */
@ExperimentalRcReactiveData
public fun rcJsonChanges(
  before: JsonElement,
  after: JsonElement,
  keys: Map<List<RcDataStep>, RcDataStep.Field> = emptyMap(),
): List<RcDataChange> = buildList { addChanges(emptyList(), before, after, keys) }

private fun MutableList<RcDataChange>.addChanges(
  path: List<RcDataStep>,
  before: JsonElement,
  after: JsonElement,
  keys: Map<List<RcDataStep>, RcDataStep.Field>,
) {
  if (before == after) return
  if (before is JsonObject && after is JsonObject) {
    for (name in before.keys + after.keys) {
      val field = path + RcDataStep.Field(name)
      addChanges(field, before[name] ?: JsonNull, after[name] ?: JsonNull, keys)
    }
    return
  }
  val by = keys[path]
  val rows = if (by == null) null else rows(before, after, by)
  if (by == null || rows == null) add(RcDataChange.Put(path, after.bytes()))
  else addAll(rcRowChanges(path, by, rows.first, rows.second, RcJson))
}

/** The elements of two lists as rows; null when they aren't lists, or a key doesn't tell which. */
private fun rows(
  before: JsonElement,
  after: JsonElement,
  by: RcDataStep.Field,
): Pair<List<RcRow>, List<RcRow>>? {
  if (before !is JsonArray || after !is JsonArray) return null
  val were = before.byKey(by) ?: return null
  val are = after.byKey(by) ?: return null
  // One that is the same is one instance in both, which is all that is asked of it: not its bytes.
  val same = are.filter { (key, element) -> were[key] == element }.keys.associateWith(::unchanged)
  fun Map<String, JsonElement>.rows() = map { (key, element) ->
    same[key] ?: RcRow(key, element.bytes(), element.scalars())
  }
  return were.rows() to are.rows()
}

private fun unchanged(key: String) = RcRow(key, ByteArray(0))

private fun JsonArray.byKey(by: RcDataStep.Field): Map<String, JsonElement>? {
  val found = LinkedHashMap<String, JsonElement>(size * 2)
  for (element in this) {
    val key = (element as? JsonObject)?.get(by.name) as? JsonPrimitive ?: return null
    if (key is JsonNull || found.put(key.content, element) != null) return null
  }
  return found
}

/** What a change can carry alone. The row is put again for any other: a null, a long, a list. */
private fun JsonElement.scalars(): Map<RcDataStep, RcDataScalar> = buildMap {
  for ((name, value) in this@scalars as JsonObject) {
    if (value !is JsonPrimitive || value is JsonNull) continue
    val scalar =
      if (value.isString) RcDataScalar.Text(value.content)
      else
        value.booleanOrNull?.let(RcDataScalar::Boolean)
          ?: value.content.toIntOrNull()?.let(RcDataScalar::Integer)
          ?: continue
    put(RcDataStep.Field(name), scalar)
  }
}

private fun JsonElement.bytes() = toString().encodeToByteArray()
