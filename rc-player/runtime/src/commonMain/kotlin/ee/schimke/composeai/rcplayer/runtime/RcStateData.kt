package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable

/**
 * The ids a host may override a named value at, as AndroidX's `RemoteComposeState` bounds its
 * float, integer and data overrides (RemoteComposeState.java:184, 267, 295, 315, 347, 367).
 *
 * Only host writes are bounded: a document's own writes are not, since a player expanding a macro
 * may give its values ids past the bound. Swift twin: `NativeSwiftStateData`.
 */
public object RcStateData {
  /** AndroidX `Limits.MAX_STATE_DATA` (Limits.java:39). */
  public const val MAX_STATE_DATA: Int = 10_000

  /**
   * Whether a host's override of [variable] is kept: a colour or a long at any id, as AndroidX
   * stores those unbounded; any other type only at an id in `0 until MAX_STATE_DATA`.
   */
  public fun keepsHostOverride(variable: RcNamedVariable): Boolean =
    when (variable.type) {
      RcNamedVariable.COLOR_TYPE,
      RcNamedVariable.LONG_TYPE -> true
      else -> variable.id in 0 until MAX_STATE_DATA
    }
}
