/// Float to integer conversions as the players make them, so a document's value never traps.
public enum RcFloatConversion {
  /// `Int(Float)` traps on NaN, infinity and anything beyond `Int`'s range, and a document is free
  /// to compute any of those. NaN maps to 0 and everything else saturates, so a malformed value
  /// degrades one frame's output instead of crashing the host.
  public static func clampedInt(_ value: Float) -> Int {
    guard !value.isNaN else { return 0 }
    if value >= Float(Int.max) { return Int.max }
    if value <= Float(Int.min) { return Int.min }
    return Int(value)
  }

  /// The integer view of a float: truncated toward zero and clamped to 32 bits, NaN as 0 — Kotlin's
  /// `Float.toInt()`, which `RcPlayerState.storeFloat` publishes beside every float.
  public static func integerView(_ value: Float) -> Int {
    Int(Int32(clamping: clampedInt(value)))
  }

  /// Rounds half up: `floor(value + 0.5)` taken in Double so 0.49999997 rounds to 0, NaN as 0, and
  /// saturated to `Int32`. Java's `Math.round(float)`, which AndroidX calls; Kotlin
  /// `roundHalfUpToInt`.
  public static func roundHalfUp(_ value: Float) -> Int32 {
    guard !value.isNaN else { return 0 }

    let rounded = (Double(value) + 0.5).rounded(.down)
    if rounded >= Double(Int32.max) { return .max }
    if rounded <= Double(Int32.min) { return .min }
    return Int32(rounded)
  }
}

/// `FloatExpression` operators whose result Swift's own operators do not give.
public enum RcFloatArithmetic {
  /// Swift's `min`, except that -0 is below 0, as Java's `Math.min(float, float)` orders them.
  public static func minimum(_ first: Float, _ second: Float) -> Float {
    if first == 0, second == 0 { return first.sign == .minus ? first : second }
    return min(first, second)
  }

  /// Swift's `max`, except that 0 is above -0, as Java's `Math.max(float, float)` orders them.
  public static func maximum(_ first: Float, _ second: Float) -> Float {
    if first == 0, second == 0 { return first.sign == .minus ? second : first }
    return max(first, second)
  }

  /// -1, 0 or 1, as the value is negative, zero or positive.
  public static func sign(_ value: Float) -> Float {
    value == 0 ? 0 : (value < 0 ? -1 : 1)
  }
}

/// `IntegerExpression` operators whose result Swift's own operators do not give: AndroidX's
/// `IntegerExpressionEvaluator` (androidx 4cd983e9, IntegerExpressionEvaluator.java:185-250), in
/// Java's 32-bit arithmetic, where nothing traps.
public enum RcIntegerArithmetic {
  /// `lhs / rhs` truncated toward zero, 0 for a division by zero, and `Int32.min` for
  /// `Int32.min / -1`, as Java wraps it.
  public static func quotient(_ lhs: Int32, _ rhs: Int32) -> Int32 {
    rhs == 0 ? 0 : lhs.dividedReportingOverflow(by: rhs).partialValue
  }

  /// The remainder with the sign of `lhs`, 0 for a division by zero.
  public static func remainder(_ lhs: Int32, _ rhs: Int32) -> Int32 {
    rhs == 0 ? 0 : lhs.remainderReportingOverflow(dividingBy: rhs).partialValue
  }

  /// Java's `Math.abs`: `Int32.min` stays `Int32.min`.
  public static func magnitude(_ value: Int32) -> Int32 {
    value == .min ? .min : abs(value)
  }

  /// -1, 0 or 1: AndroidX's `(v >> 31) | (-v >>> 31)`, whose second shift is logical.
  public static func sign(_ value: Int32) -> Int32 {
    (value >> 31) | Int32(bitPattern: UInt32(bitPattern: 0 &- value) >> 31)
  }

  /// Java's `>>>` takes the low five bits of the shift distance.
  private static let shiftDistanceMask: Int32 = 31

  /// `value >>> distance`: a logical shift by the distance's low five bits.
  public static func unsignedShiftRight(_ value: Int32, by distance: Int32) -> Int32 {
    Int32(bitPattern: UInt32(bitPattern: value) >> UInt32(distance & shiftDistanceMask))
  }
}
