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

/// The ids a host may override a named value at, as AndroidX's `RemoteComposeState` bounds its
/// float, integer and data overrides (RemoteComposeState.java:184, 267, 295, 315, 347, 367).
///
/// Only host writes are bounded: macro expansion gives a document's own values ids past the bound
/// (`nextMacroGeneratedID`). Kotlin twin: `RcStateData`.
enum NativeSwiftStateData {
  /// AndroidX `Limits.MAX_STATE_DATA` (Limits.java:39).
  static let maxStateData = 10_000

  /// Whether a host's override of `variable` is kept: a colour or a long at any id, as AndroidX
  /// stores those unbounded; any other type only at an id in `0..<maxStateData`.
  static func keepsHostOverride(of variable: ParsedNamedVariable) -> Bool {
    switch variable.type {
    case NativeSwiftNamedVariableType.color, NativeSwiftNamedVariableType.long: true
    default: (0..<maxStateData).contains(variable.id)
    }
  }
}
