/// The values a document computes when it loads, before any host write: what the writer measures
/// a computed text by.
extension RemoteInt.Node {
  /// The value, or `nil` when the player supplies an input (the time, a scroll offset).
  var valueBeforeHostWrites: Int? {
    switch self {
    case .constant(let value): value
    case .variable(_, .int(let value)), .variable(_, .state(_, let value)): value
    case .variable(_, .bool(let value)): value ? 1 : 0
    case .variable(_, .visibility(let visibility)): Int(visibility.wire)
    case .floatView(let float):
      float.valueBeforeHostWrites.flatMap { Int(exactly: $0.rounded(.towardZero)) }
    case .unary(let operation, let operand):
      operand.valueBeforeHostWrites.flatMap { operation.evaluate($0, 0) }
    case .binary(let operation, let lhs, let rhs):
      lhs.valueBeforeHostWrites.flatMap { left in
        rhs.valueBeforeHostWrites.flatMap { right in operation.evaluate(left, right) }
      }
    }
  }
}

extension RemoteFloat.Node {
  /// The value of a constant, a variable or an integer's float view; `nil` for anything else.
  var valueBeforeHostWrites: Float? {
    switch self {
    case .constant(let value), .variable(_, let value): value
    case .integerView(let integer): integer.valueBeforeHostWrites.map(Float.init)
    case .system, .declared, .canvasSize, .canvasPixels, .scroll, .unary, .binary: nil
    }
  }
}

extension RemoteString {
  /// The length of `value` as `TextFromFloat` formats it with zeros after the point
  /// (`StringUtils.floatToString` and `tochars`, StringUtils.java:131-226,265-310 at eea249910d72):
  /// a sign, the integer's digits cut to `integerDigits` (padded to it when `zeroPadded`), then the
  /// point and `decimals` digits. The longest such text when `value` is not known.
  static func formattedLength(
    of value: Float?, integerDigits: Int, decimals: Int, zeroPadded: Bool
  ) -> Int {
    let fractionLength = decimals > 0 ? 1 + decimals : 0
    guard let value else { return 1 + integerDigits + fractionLength }

    // `(long) value` saturates, and reads a NaN as 0.
    let whole = value.magnitude
    let wholeDigits =
      whole.isNaN ? 1 : whole < 0x1p63 ? String(Int64(whole)).count : String(Int64.max).count
    let integerLength = zeroPadded ? integerDigits : min(wholeDigits, integerDigits)
    return (value < 0 ? 1 : 0) + integerLength + fractionLength
  }
}
