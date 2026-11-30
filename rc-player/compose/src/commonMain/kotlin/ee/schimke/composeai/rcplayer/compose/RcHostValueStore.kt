package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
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

  /** Stores [value] under the name [name] resolves to; false when undeclared or of another type. */
  fun set(name: String, value: RcNamedValue): Boolean {
    val declaredName = declaredTypes.acceptedHostName(name, value) ?: return false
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
    // A copy, as the loop re-keys the map it walks.
    for ((key, value) in valuesByDeclaredName.toMap()) {
      when (val resolved = declaredTypes.acceptedHostName(key, value)) {
        key -> Unit
        null -> valuesByDeclaredName.remove(key)
        else -> {
          valuesByDeclaredName.remove(key)
          valuesByDeclaredName[resolved] = value
        }
      }
    }
  }
}

/** The declared name a host [name] addresses in these declared types; null when undeclared. */
internal fun Map<String, Int>.declaredHostName(name: String): String? =
  RcNamedVariable.resolveHostName(name, keys).takeIf { it in this }

/** The declared name a host write of [value] to [name] is stored under; null when it is refused. */
internal fun Map<String, Int>.acceptedHostName(name: String, value: RcNamedValue): String? =
  declaredHostName(name)?.takeIf { value.fitsWireType(this[it]) }
