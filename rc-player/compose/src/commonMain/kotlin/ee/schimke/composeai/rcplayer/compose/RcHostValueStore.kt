package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.fitsWireType

/**
 * The named values an Apple host has set, by declared name: what `RcComposePlayerController` holds
 * and hands the player, and what the named-value differential's Kotlin side drives.
 */
internal class RcHostValueStore(val values: MutableMap<String, RcNamedValue>) {
  /** The attached document's declared names and wire types. */
  var declaredTypes: Map<String, Int> = emptyMap()
    private set

  /** Stores [value] under the name [name] resolves to; false when undeclared or of another type. */
  fun set(name: String, value: RcNamedValue): Boolean {
    val declaredName = declaredTypes.acceptedHostName(name, value) ?: return false
    values[declaredName] = value
    return true
  }

  /** Removes the value set for [name]; false when the attached document does not declare it. */
  fun clear(name: String): Boolean {
    val declaredName = declaredTypes.declaredHostName(name) ?: return false
    values.remove(declaredName)
    return true
  }

  /**
   * Attaches a new document's [declaredTypes]. Each stored value is re-keyed under the name the new
   * document resolves its key to, and dropped when that variable is undeclared or of another type:
   * checking the key as written let a bare `count` reach a new `USER:count` of another type.
   */
  fun attach(declaredTypes: Map<String, Int>) {
    this.declaredTypes = declaredTypes
    for ((key, value) in values.toMap()) {
      when (val resolved = declaredTypes.acceptedHostName(key, value)) {
        key -> Unit
        null -> values.remove(key)
        else -> {
          values.remove(key)
          values[resolved] = value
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
