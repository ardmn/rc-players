import Foundation

/// How a session reads a float a host may have made NaN or infinite, as AndroidX's
/// `RemoteComposeState` and the Kotlin player treat host values.
///
/// AndroidX counterpart: `RemoteComposeState.updateFloat` / `overrideFloat` and their `(int) value`
/// view (remote-core androidx/compose/remote/core/RemoteComposeState.java:294-326).
extension NativeSwiftDocumentSession {
  /// A `widthIn` / `heightIn` maximum above this is no bound, as the wire's -1 is: far past any
  /// screen, so a saturated infinity lands here.
  static let maximumReadAsUnbounded: Float = 1_000_000

  /// A layout or text field's float: NaN reads 0 and an infinity saturates, as truncation toward
  /// zero and Kotlin's `roundHalfUpToInt` read it.
  static func resolvedFloat(_ word: UInt32, values: [Int: Float]) -> Float {
    nativeSwiftSaturated(NativeSwiftFloatExpression.resolve(word, values: values))
  }

  /// A `widthIn` / `heightIn` maximum: NaN is no bound (`noMaximum`), as the Kotlin player's
  /// `applyWidthRange` passes `Dp.Unspecified`, and so is one above `maximumReadAsUnbounded`.
  static func resolvedMaximum(_ word: UInt32, values: [Int: Float]) -> Float {
    let resolved = NativeSwiftFloatExpression.resolve(word, values: values)
    let saturated = nativeSwiftSaturated(resolved)
    let isUnbounded = resolved.isNaN || saturated > maximumReadAsUnbounded
    return isUnbounded ? NativeSwiftNodeSnapshot.noMaximum : saturated
  }
}

/// The ids a host may override a named value at: AndroidX `RemoteComposeState.override*`
/// (RemoteComposeState.java:267, 315, 367 at androidx-main 66ea9cc4), plus our float-array
/// extension. Kotlin twin: `RcStateData`.
enum NativeSwiftStateData {
  /// AndroidX `Limits.MAX_STATE_DATA` (Limits.java:39 at androidx-main 66ea9cc4).
  static let maxStateData = 10_000

  /// Whether a host's override of `variable` is kept: a colour or a long at any id, as AndroidX
  /// stores those unbounded; any other type only at an id in `0..<maxStateData`, except a float
  /// array. AndroidX drops that one past the bound too (`overrideData`); we keep it, since a
  /// document's float lists sit in `NativeSwiftIDRegion.array` past the bound.
  static func keepsHostOverride(of variable: ParsedNamedVariable) -> Bool {
    switch variable.type {
    case NativeSwiftNamedVariableType.color, NativeSwiftNamedVariableType.long,
      NativeSwiftNamedVariableType.floatArray:
      true
    default: (0..<maxStateData).contains(variable.id)
    }
  }
}
