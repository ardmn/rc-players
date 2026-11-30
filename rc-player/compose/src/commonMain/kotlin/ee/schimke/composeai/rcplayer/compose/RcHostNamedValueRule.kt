package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.fitsWireType

/**
 * The declared name a host [name] addresses in these declared types, resolved as `RcPlayerState`
 * resolves a host name: a name with a namespace as written, otherwise the same name in `USER:` when
 * declared there, otherwise the bare name. Null when none of them is declared.
 */
internal fun Map<String, Int>.declaredHostName(name: String): String? {
  val userName = "$USER_NAMESPACE:$name"
  val resolved =
    when {
      ':' in name -> name
      userName in this -> userName
      else -> name
    }
  return resolved.takeIf { it in this }
}

/** The declared name a host write of [value] to [name] is stored under; null when it is refused. */
internal fun Map<String, Int>.acceptedHostName(name: String, value: RcNamedValue): String? =
  declaredHostName(name)?.takeIf { value.fitsWireType(this[it]) }

/** The namespace of a document's user variables, as `RcPlayerState`'s `USER_PREFIX`. */
private const val USER_NAMESPACE = "USER"
