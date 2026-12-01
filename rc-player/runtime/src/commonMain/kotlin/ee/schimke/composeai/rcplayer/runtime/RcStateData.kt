package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcFloatList
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable

/**
 * The ids a host may override a named value at: AndroidX `RemoteComposeState.override*`
 * (RemoteComposeState.java:267, 315, 367 at androidx-main 66ea9cc4), plus our float-array
 * extension.
 */
public object RcStateData {
  /** AndroidX `Limits.MAX_STATE_DATA` (Limits.java:39 at androidx-main 66ea9cc4). */
  public const val MAX_STATE_DATA: Int = 10_000

  /**
   * Whether a host's override of [variable] is kept: colours and longs at any id, as in AndroidX;
   * float arrays at any id too, our extension for `NanMap`'s array region (AndroidX drops them);
   * any other type only in `0 until MAX_STATE_DATA`.
   */
  public fun keepsHostOverride(variable: RcNamedVariable): Boolean =
    when (variable.type) {
      RcNamedVariable.COLOR_TYPE,
      RcNamedVariable.LONG_TYPE,
      RcNamedVariable.FLOAT_ARRAY_TYPE -> true
      else -> variable.id in 0 until MAX_STATE_DATA
    }

  /**
   * Whether writing [written] over [held] changes the float `RcPlayerState` stores: AndroidX writes
   * only a value `!=` the held one (RemoteComposeState.java:300), so -0 over 0 changes nothing.
   */
  public fun changesFloat(held: Float?, written: Float): Boolean =
    held == null || (held != written && held.toRawBits() != written.toRawBits())

  /**
   * Whether `RcPlayerState.setNamedValue` applies a host's [value] for [variable]: it is declared,
   * takes the value, [RcFloatList.canHold] an array, and [keepsHostOverride] keeps it.
   */
  public fun acceptsHostValue(variable: RcNamedVariable?, value: RcNamedValue): Boolean =
    variable != null &&
      value.fitsWireType(variable.type) &&
      (value !is RcNamedValue.FloatArrayValue || RcFloatList.canHold(value.values)) &&
      keepsHostOverride(variable)
}
