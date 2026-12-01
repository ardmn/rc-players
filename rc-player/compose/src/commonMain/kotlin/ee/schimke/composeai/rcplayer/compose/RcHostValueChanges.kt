package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState

/**
 * Brings this state from the host values it was last handed, [applied], to [current]: a removed
 * value is cleared, and only a changed one is set, so a document action's newer value stands.
 */
internal fun RcPlayerState.applyHostValueChanges(
  applied: Map<String, RcNamedValue>,
  current: Map<String, RcNamedValue>,
) {
  (applied.keys - current.keys).forEach(::clearNamedValue)
  current.forEach { (name, value) ->
    if (applied[name] != value) setNamedValue(hostName = name, value = value)
  }
}
