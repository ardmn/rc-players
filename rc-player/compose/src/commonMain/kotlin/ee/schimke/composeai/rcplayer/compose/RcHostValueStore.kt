package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcStateData

/**
 * The named values an Apple host has set: what `RcComposePlayerController` holds and hands the
 * player. [valuesByDeclaredName] is the map the player observes, so it is the caller's own.
 */
internal class RcHostValueStore(val valuesByDeclaredName: MutableMap<String, RcNamedValue>) {
  /** The attached document's named variables by declared name, the last declaration winning. */
  var declaredVariables: Map<String, RcNamedVariable> = emptyMap()
    private set

  /**
   * Stores [value] under the name [name] resolves to; false where `RcPlayerState` would not apply
   * it ([RcStateData.acceptsHostValue]).
   */
  fun set(name: String, value: RcNamedValue): Boolean {
    val declaredName =
      declaredVariables.acceptedHostName(name = name, value = value) ?: return false
    valuesByDeclaredName[declaredName] = value
    return true
  }

  /**
   * Removes the value set for [name]; false when the attached document does not declare it, or
   * declares it at an id [RcStateData.keepsHostOverride] refuses.
   */
  fun clear(name: String): Boolean {
    val declaredName = declaredVariables.declaredHostName(name) ?: return false
    if (!RcStateData.keepsHostOverride(declaredVariables.getValue(declaredName))) return false

    valuesByDeclaredName.remove(declaredName)
    return true
  }

  /**
   * Attaches a new document's [declaredVariables]: each stored value is re-keyed under the name the
   * new document resolves its key to, and dropped where the state would not apply it.
   */
  fun attach(declaredVariables: Map<String, RcNamedVariable>) {
    this.declaredVariables = declaredVariables
    // Built afresh in name order, as the native backend re-keys, so when two stored names reach one
    // variable the later name wins on both. O(n log n) in stored values, once per attach.
    val reKeyed = buildMap {
      for ((key, value) in valuesByDeclaredName.entries.sortedBy { it.key }) { // lint-ok: cost
        declaredVariables.acceptedHostName(name = key, value = value)?.let {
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

/**
 * [document]'s named variables by name, in stream order as `RcPlayerState` loads them, so a
 * repeated name resolves to the same variable; none for a document that failed to load.
 */
internal fun declaredVariables(document: RcDocument?): Map<String, RcNamedVariable> =
  document?.operations?.filterIsInstance<RcNamedVariable>()?.associateBy { it.name }.orEmpty()

/** The declared name a host [name] addresses in these declarations; null when undeclared. */
internal fun Map<String, RcNamedVariable>.declaredHostName(name: String): String? =
  RcHostNames.declaredName(name = name, declaredNames = keys)

/** The declared name a host write of [value] to [name] is stored under; null when it is refused. */
internal fun Map<String, RcNamedVariable>.acceptedHostName(
  name: String,
  value: RcNamedValue,
): String? = declaredHostName(name)?.takeIf { RcStateData.acceptsHostValue(this[it], value) }
