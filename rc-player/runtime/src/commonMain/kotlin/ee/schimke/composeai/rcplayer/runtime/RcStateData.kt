package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable

/**
 * The ids a host may override a named value at: AndroidX `RemoteComposeState.override*`
 * (RemoteComposeState.java:267, 315, 367 at androidx-main 66ea9cc4), plus our float-array
 * extension. Swift twin: `NativeSwiftStateData`.
 */
public object RcStateData {
  /** AndroidX `Limits.MAX_STATE_DATA` (Limits.java:39 at androidx-main 66ea9cc4). */
  public const val MAX_STATE_DATA: Int = 10_000

  /**
   * Whether a host's override of [variable] is kept: a colour or a long at any id, as AndroidX
   * stores those unbounded; any other type only at an id in `0 until MAX_STATE_DATA`, except a
   * float array. AndroidX drops that one past the bound too (`overrideData`); we keep it, since a
   * document's float lists sit in `NanMap`'s array region past the bound.
   */
  public fun keepsHostOverride(variable: RcNamedVariable): Boolean =
    when (variable.type) {
      RcNamedVariable.COLOR_TYPE,
      RcNamedVariable.LONG_TYPE,
      RcNamedVariable.FLOAT_ARRAY_TYPE -> true
      else -> variable.id in 0 until MAX_STATE_DATA
    }

  /**
   * Whether a host's [value] for [variable] is applied: the variable is declared (non-null), its
   * type takes the value, and [keepsHostOverride] keeps it. What `RcPlayerState.setNamedValue`
   * applies, for a host that must answer before it writes.
   */
  public fun acceptsHostValue(variable: RcNamedVariable?, value: RcNamedValue): Boolean =
    variable != null && value.fitsWireType(variable.type) && keepsHostOverride(variable)
}
