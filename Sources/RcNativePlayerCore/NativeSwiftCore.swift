import Foundation

/// `Int(Float)` traps on NaN, infinity and anything beyond `Int`'s range, and a document is free to
/// compute any of those. NaN maps to 0 and everything else saturates, so a malformed value degrades
/// one frame's output instead of crashing the host.
func nativeSwiftClampedInt(_ value: Float) -> Int {
  guard !value.isNaN else { return 0 }
  if value >= Float(Int.max) { return Int.max }
  if value <= Float(Int.min) { return Int.min }
  return Int(value)
}

/// The integer view of a float: truncated toward zero and clamped to 32 bits, NaN as 0 — Kotlin's
/// `Float.toInt()`, which `RcPlayerState.storeFloat` publishes beside every float.
func nativeSwiftIntegerView(_ value: Float) -> Int {
  Int(Int32(clamping: nativeSwiftClampedInt(value)))
}

/// `value` with NaN as 0 and each infinity as the largest finite float of its sign, as truncation
/// toward zero and Kotlin's `roundHalfUpToInt` read it, so a host's NaN or infinity lays out as a
/// number.
func nativeSwiftSaturated(_ value: Float) -> Float {
  if value.isNaN { return 0 }
  return min(max(value, -.greatestFiniteMagnitude), .greatestFiniteMagnitude)
}

/// Rounds half up: `floor(value + 0.5)` taken in Double so 0.49999997 rounds to 0, NaN as 0, and
/// saturated to `Int32`. Java's `Math.round(float)`, which AndroidX calls; Kotlin's
/// `roundHalfUpToInt`.
func nativeSwiftRoundHalfUp(_ value: Float) -> Int32 {
  guard !value.isNaN else { return 0 }
  let rounded = (Double(value) + 0.5).rounded(.down)
  if rounded >= Double(Int32.max) { return .max }
  if rounded <= Double(Int32.min) { return .min }
  return Int32(rounded)
}
