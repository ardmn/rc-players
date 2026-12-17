import RcWireOperations

/// The constant a ``RemoteState``'s storage starts from: its initial value as the document holds
/// it when it loads, which the wire declares.
enum RemoteStateInitial: Hashable, Sendable {
  case integer(Int)
  case float(Float)
  case string(String)

  /// The wire declaration of storage `id` holding this value.
  func declaration(id: Int32) throws(RemoteEncodingError) -> WireOperation {
    switch self {
    case .integer(let integer):
      .integerConstant(IntegerConstant(id: id, value: try RemoteWriter.int32(integer)))
    case .float(let float):
      .floatConstant(FloatConstant(id: id, value: try RemoteWriter.finite(float)))
    case .string(let text): .textData(TextData(textId: id, text: text))
    }
  }

  /// The integer storage holds, or `nil` for storage of another kind.
  var integer: Int? { if case .integer(let integer) = self { integer } else { nil } }
  /// The float storage holds, or `nil` for storage of another kind.
  var float: Float? { if case .float(let float) = self { float } else { nil } }
  /// The text storage holds, or `nil` for storage of another kind.
  var string: String? { if case .string(let text) = self { text } else { nil } }
}

// The value each node holds when the document loads, when every state holds its initial value and
// every host variable its default; `nil` where only the playing player knows it (the clock, a
// canvas's size, a scroll position). Arithmetic goes through the operators' own constant folding.

extension RemoteInt.Node {
  /// The integer this reads when the document loads, or `nil` if only the player knows it.
  var valueAtLoad: Int? {
    switch self {
    case .constant(let value): value
    case .variable(_, let declaration): declaration.defaultValue
    case .state(let slot): slot.initial.integer
    case .floatView(let float):
      float.valueAtLoad.flatMap { RemoteInt(truncating: RemoteFloat($0)).node.constant }
    case .unary(let operation, let operand):
      operand.valueAtLoad.map { operation.valueAtLoad($0, 0) }
    case .binary(let operation, let lhs, let rhs):
      lhs.valueAtLoad.flatMap { left in
        rhs.valueAtLoad.map { right in operation.valueAtLoad(left, right) }
      }
    }
  }

  /// This node's value if it is a constant.
  var constant: Int? { if case .constant(let value) = self { value } else { nil } }
}

extension RemoteInt.Operator {
  /// The operation as the player's `IntegerExpression` evaluates it, in wrapping 32-bit
  /// arithmetic where a division or remainder by zero reads 0
  /// (Sources/RcNativePlayerCore/NativeSwiftExpressions.swift:88-124). An operand the wire cannot
  /// hold is returned as it is, for the declaration to refuse.
  func valueAtLoad(_ lhs: Int, _ rhs: Int) -> Int {
    guard let left = Int32(exactly: lhs) else { return lhs }
    guard let right = Int32(exactly: rhs) else { return rhs }

    let undefinedQuotient = right == 0 || (left == .min && right == -1)
    let result: Int32 =
      switch self {
      case .add: left &+ right
      case .subtract: left &- right
      case .multiply: left &* right
      case .divide: undefinedQuotient ? 0 : left / right
      case .remainder: undefinedQuotient ? 0 : left % right
      case .minimum: Swift.min(left, right)
      case .maximum: Swift.max(left, right)
      case .absolute: left == .min ? .min : Swift.abs(left)
      case .sign: left.signum()
      }
    return Int(result)
  }
}

extension RemoteInt.Declaration {
  /// The variable's default, as its integer slot holds it.
  var defaultValue: Int {
    switch self {
    case .int(let int): int
    case .bool(let bool): bool ? 1 : 0
    case .visibility(let visibility): Int(visibility.wire)
    case .state(_, let ordinal): ordinal
    }
  }
}

extension RemoteFloat.Node {
  /// The float this reads when the document loads, or `nil` if only the player knows it.
  var valueAtLoad: Float? {
    switch self {
    case .constant(let value): value
    case .variable(_, let defaultValue): defaultValue
    case .state(let slot): slot.initial.float
    case .integerView(let integer):
      integer.valueAtLoad.flatMap { RemoteFloat(RemoteInt($0)).constant }
    case .system, .declared, .canvasSize, .canvasPixels, .scroll: nil
    case .unary(let operation, let operand):
      operand.valueAtLoad.flatMap { RemoteFloat($0).applying(operation).constant }
    case .binary(let operation, let lhs, let rhs):
      lhs.valueAtLoad.flatMap { left in
        rhs.valueAtLoad.flatMap { right in
          RemoteFloat(left).applying(operation, RemoteFloat(right)).constant
        }
      }
    }
  }
}

extension RemoteFloat {
  /// The unary `operation` on this value, as its operator writes it.
  func applying(_ operation: Operator) -> RemoteFloat {
    operation == .sign ? sign() : magnitude
  }

  /// The binary `operation` on this value and `rhs`, as its operator writes it.
  func applying(_ operation: Operator, _ rhs: RemoteFloat) -> RemoteFloat {
    switch operation {
    case .add: self + rhs
    case .subtract: self - rhs
    case .multiply: self * rhs
    case .divide: self / rhs
    case .modulo: self % rhs
    case .minimum: .min(self, rhs)
    case .maximum: .max(self, rhs)
    case .absolute, .sign: applying(operation)
    }
  }
}

extension RemoteString.Node {
  /// The text this reads when the document loads, or `nil` if only the player knows it.
  var valueAtLoad: String? {
    switch self {
    case .constant(let text): text
    case .variable(_, let defaultValue): defaultValue
    case .state(let slot): slot.initial.string
    case .number(let number, let integerDigits, let decimals, let zeroPadded):
      number.valueAtLoad.map {
        RemoteNumberText.formatted(
          $0, integerDigits: integerDigits, decimals: decimals, zeroPadded: zeroPadded)
      }
    case .concatenation(let lhs, let rhs):
      lhs.valueAtLoad.flatMap { left in rhs.valueAtLoad.map { left + $0 } }
    }
  }
}

/// A number as the player's `TEXT_FROM_FLOAT` formats it with the flags the writer sets: padding
/// after the point with zeros, before it with zeros only when `zeroPadded`, no grouping, a period.
///
/// Mirrors the modern path of the native player's `NativeSwiftTextFormatter.format`
/// (Sources/RcNativePlayerCore/NativeSwiftSnapshots.swift:98-181, 207-292, and
/// `nativeSwiftRoundHalfUp`, NativeSwiftCore.swift:22-29), itself AndroidX's
/// `StringUtils.floatToString`; the creation library may not depend on the player.
/// `RemoteStateInitialValueTests` holds it to the player's own output.
enum RemoteNumberText {
  /// `input` with up to `integerDigits` digits before the point and `decimals` after it.
  static func formatted(_ input: Float, integerDigits: Int, decimals: Int, zeroPadded: Bool)
    -> String
  {
    let negative = input < 0
    let value = negative ? -input : input
    let wholeDigits = String(javaLong(value))
    let kept = String(wholeDigits.suffix(max(min(integerDigits, wholeDigits.count), 0)))
    let padding = zeroPadded ? max(integerDigits - kept.count, 0) : 0
    let integer = String(repeating: "0", count: padding) + kept
    let sign = negative ? "-" : ""
    if decimals == 0 { return sign + integer }
    // The player keeps nine digits in all, and at least one after the point.
    let rounded = kept.count + decimals > 9 ? max(1, 9 - kept.count) : decimals
    let fraction = fractionDigits(value, digits: rounded, keep: decimals)
    return sign + integer + "." + fraction
      + String(repeating: "0", count: max(decimals - fraction.count, 0))
  }

  /// The fraction rounded half up to `digits` places in `Float` arithmetic, printed as Java prints
  /// a float, and up to `keep` digits after its "0.".
  private static func fractionDigits(_ value: Float, digits: Int, keep: Int) -> String {
    var fraction = value.truncatingRemainder(dividingBy: 1)
    for _ in 0..<max(digits, 0) { fraction *= 10 }
    fraction = Float(roundHalfUp(fraction))
    for _ in 0..<max(digits, 0) { fraction *= 0.1 }
    let text = Array(javaFloatString(fraction))
    let end = min(text.count, keep + 2)
    guard end > 2 else { return "" }
    return String(text[2..<end])
  }

  /// Half up to an `Int32`, saturating, NaN to 0.
  private static func roundHalfUp(_ value: Float) -> Int32 {
    guard !value.isNaN else { return 0 }
    let rounded = (Double(value) + 0.5).rounded(.down)
    if rounded >= Double(Int32.max) { return .max }
    if rounded <= Double(Int32.min) { return .min }
    return Int32(rounded)
  }

  /// Java's float-to-long conversion: truncating, saturating, NaN to 0.
  private static func javaLong(_ value: Float) -> Int64 {
    guard !value.isNaN else { return 0 }
    if value >= Float(Int64.max) { return Int64.max }
    if value <= Float(Int64.min) { return Int64.min }
    return Int64(value.rounded(.towardZero))
  }

  /// Java's `Float.toString`: the shortest round-tripping digits, in fixed notation for
  /// magnitudes in [1e-3, 1e7) with a fractional digit, otherwise with an `E` exponent.
  private static func javaFloatString(_ value: Float) -> String {
    if value.isNaN { return "NaN" }
    if value.isInfinite { return value < 0 ? "-Infinity" : "Infinity" }
    if value == 0 { return value.sign == .minus ? "-0.0" : "0.0" }
    var text = "\(value.magnitude)"
    var exponent = 0
    if let marker = text.firstIndex(where: { $0 == "e" || $0 == "E" }) {
      exponent = Int(text[text.index(after: marker)...]) ?? 0
      text = String(text[..<marker])
    }
    let point = text.firstIndex(of: ".").map { text.distance(from: text.startIndex, to: $0) }
    var digits = Array(text.filter { $0 != "." })
    var decimalExponent = (point ?? digits.count) + exponent
    while digits.count > 1, digits.first == "0" {
      digits.removeFirst()
      decimalExponent -= 1
    }
    while digits.count > 1, digits.last == "0" { digits.removeLast() }
    let sign = value < 0 ? "-" : ""
    let magnitude = value.magnitude
    guard magnitude >= 1e-3, magnitude < 1e7 else {
      let fraction = digits.count > 1 ? String(digits[1...]) : "0"
      return sign + String(digits[0]) + "." + fraction + "E" + String(decimalExponent - 1)
    }
    if decimalExponent <= 0 {
      return sign + "0." + String(repeating: "0", count: -decimalExponent) + String(digits)
    }
    let integerCount = min(decimalExponent, digits.count)
    let integer =
      String(digits[..<integerCount])
      + String(repeating: "0", count: decimalExponent - integerCount)
    let fraction = integerCount < digits.count ? String(digits[integerCount...]) : "0"
    return sign + integer + "." + fraction
  }
}
