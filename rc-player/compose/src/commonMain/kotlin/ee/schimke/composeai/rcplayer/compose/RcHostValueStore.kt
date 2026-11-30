package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcFloatList
import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.fitsWireType

/**
 * The named values an Apple host has set: what `RcComposePlayerController` holds and hands the
 * player. [valuesByDeclaredName] is the map the player observes, so it is the caller's own.
 */
internal class RcHostValueStore(val valuesByDeclaredName: MutableMap<String, RcNamedValue>) {
  /** The attached document's declared names and wire types. */
  var declaredTypes: Map<String, Int> = emptyMap()
    private set

  /**
   * Stores [value] under the name [name] resolves to; false when undeclared, of another type, or a
   * float array no float list can hold ([RcFloatList.canHold]).
   */
  fun set(name: String, value: RcNamedValue): Boolean {
    if (value is RcNamedValue.FloatArrayValue && !RcFloatList.canHold(value.values)) return false
    val declaredName = declaredTypes.acceptedHostName(name = name, value = value) ?: return false
    valuesByDeclaredName[declaredName] = value
    return true
  }

  /** Removes the value set for [name]; false when the attached document does not declare it. */
  fun clear(name: String): Boolean {
    val declaredName = declaredTypes.declaredHostName(name) ?: return false
    valuesByDeclaredName.remove(declaredName)
    return true
  }

  /**
   * Attaches a new document's [declaredTypes]: each stored value is re-keyed under the name the new
   * document resolves its key to, and dropped when that variable is undeclared or of another type.
   */
  fun attach(declaredTypes: Map<String, Int>) {
    this.declaredTypes = declaredTypes
    // Built afresh in name order, as the native backend re-keys, so when two stored names reach one
    // variable the later name wins on both. O(n log n) in stored values, once per attach.
    val reKeyed = buildMap {
      for ((key, value) in valuesByDeclaredName.entries.sortedBy { it.key }) { // lint-ok: cost
        declaredTypes.acceptedHostName(name = key, value = value)?.let {
          put(key = it, value = value)
        }
      }
    }
    // Readers observe the map: an attach that re-keys nothing leaves it unwritten.
    if (reKeyed != valuesByDeclaredName) {
      valuesByDeclaredName.clear()
      valuesByDeclaredName.putAll(from = reKeyed)
    }
  }
}

/** The declared name a host [name] addresses in these declared types; null when undeclared. */
internal fun Map<String, Int>.declaredHostName(name: String): String? =
  RcHostNames.declaredName(name = name, declaredNames = keys)

/** The declared name a host write of [value] to [name] is stored under; null when it is refused. */
internal fun Map<String, Int>.acceptedHostName(name: String, value: RcNamedValue): String? =
  declaredHostName(name)?.takeIf { value.fitsWireType(this[it]) }
