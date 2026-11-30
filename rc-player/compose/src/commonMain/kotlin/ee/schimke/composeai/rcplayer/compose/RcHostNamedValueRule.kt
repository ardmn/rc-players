package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.fitsWireType

/**
 * The declared name a host [name] addresses in these declared types, resolved as `RcPlayerState`
 * resolves a host name: a name with a namespace as written, otherwise the same name in `USER:` when
 * declared there, otherwise the bare name. Null when none of them is declared.
 */
internal fun Map<String, Int>.declaredHostName(name: String): String? {
  val resolved =
    when {
      ':' in name -> name
      "USER:$name" in this -> "USER:$name"
      else -> name
    }
  return resolved.takeIf { it in this }
}

/** The declared name a host write of [value] to [name] is stored under; null when it is refused. */
internal fun Map<String, Int>.acceptedHostName(name: String, value: RcNamedValue): String? =
  declaredHostName(name)?.takeIf { value.fitsWireType(this[it]) }
