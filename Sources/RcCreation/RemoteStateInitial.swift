import RcNumerics
import RcWireOperations

/// The constant a ``RemoteState``'s storage starts from: its initial value as the document holds
/// it when it loads, which the wire declares.
enum RemoteStateInitial: Hashable, Sendable {
  case integer(Int32)
  case float(Float)
  case string(String)

  /// The wire declaration of storage `id` holding this value.
  func declaration(id: Int32) throws(RemoteEncodingError) -> WireOperation {
    switch self {
    case .integer(let integer): .integerConstant(IntegerConstant(id: id, value: integer))
    case .float(let float):
      .floatConstant(FloatConstant(id: id, value: try RemoteWriter.finite(float)))
    case .string(let text): .textData(TextData(textId: id, text: text))
    }
  }

  /// The integer storage holds, or `nil` for storage of another kind.
  var integer: Int32? { if case .integer(let integer) = self { integer } else { nil } }
  /// The float storage holds, or `nil` for storage of another kind.
  var float: Float? { if case .float(let float) = self { float } else { nil } }
  /// The text storage holds, or `nil` for storage of another kind.
  var string: String? { if case .string(let text) = self { text } else { nil } }

  // Each value at load, as `writer` folds it, or `nil` where only the playing player knows it.

  static func atLoad(_ value: RemoteBool, in writer: RemoteWriter) throws(RemoteEncodingError)
    -> Self?
  {
    try writer.valueAtLoad(value.int.node).map(Self.integer)
  }

  static func atLoad(_ value: RemoteInt, in writer: RemoteWriter) throws(RemoteEncodingError)
    -> Self?
  {
    try writer.valueAtLoad(value.node).map(Self.integer)
  }

  static func atLoad(_ value: RemoteFloat, in writer: RemoteWriter) throws(RemoteEncodingError)
    -> Self?
  {
    try writer.valueAtLoad(value.node).map { Self.float(RemoteWriter.stored($0)) }
  }

  static func atLoad(_ value: RemoteString, in writer: RemoteWriter) throws(RemoteEncodingError)
    -> Self?
  {
    try writer.valueAtLoad(value.node).map(Self.string)
  }
}

extension RemoteWriter {
  /// The default float variable `name` holds: the first read's, once `number` is checked against it.
  func floatDefault(_ name: String, _ number: Float) throws(RemoteEncodingError) -> Float {
    guard case .float(let first) = try checkVariable(name, .float(FloatDefault(number))) else {
      throw RemoteEncodingError.conflictingVariable(name: name)
    }
    return first.number
  }

  /// The default text variable `name` holds: the first read's, once `text` is checked against it.
  func textDefault(_ name: String, _ text: String) throws(RemoteEncodingError) -> String {
    guard case .string(let first) = try checkVariable(name, .string(text)) else {
      throw RemoteEncodingError.conflictingVariable(name: name)
    }
    return first
  }

  /// `number` as AndroidX stores it at load: -0 is kept as 0, as the store starts at 0 and only
  /// writes a value unequal to it (androidx 4cd983e9, RemoteComposeState.java:294-305).
  static func stored(_ number: Float) -> Float { number == 0 ? 0 : number }
}

// What each node holds when the document loads, checked as writing it is; `nil` where only the
// playing player knows it (the clock, a canvas's size, a scroll position).
extension RemoteWriter {
  /// The integer `node` reads when the document loads.
  func valueAtLoad(_ node: RemoteInt.Node) throws(RemoteEncodingError) -> Int32? {
    switch node {
    case .constant(let literal): return try Self.int32(literal)
    case .variable(let name, let declaration):
      // Checked as a read is, but not declared: only the folded value reaches the wire.
      try checkVariable(name, declaration.variableDeclaration)
      return try declaration.wireValue()
    case .state(let slot):
      _ = try stateID(slot)
      return slot.initial.integer
    case .floatView(.integerView(let integer)):
      // The player reads the integer's own id, as `RemoteWriter.floatID` writes it, not its float.
      return try valueAtLoad(integer)
    case .floatView(let float):
      return try valueAtLoad(float).map { Int32(RcFloatConversion.integerView($0)) }
    case .unary(let operation, let operand):
      return try valueAtLoad(operand).map { operation.valueAtLoad($0, 0) }
    case .binary(let operation, let lhs, let rhs):
      let (left, right) = (try valueAtLoad(lhs), try valueAtLoad(rhs))
      guard let left, let right else { return nil }
      return operation.valueAtLoad(left, right)
    }
  }

  /// The float `node` reads when the document loads.
  func valueAtLoad(_ node: RemoteFloat.Node) throws(RemoteEncodingError) -> Float? {
    switch node {
    case .constant(let number): return try Self.finite(number)
    case .variable(let name, let number):
      return Self.stored(try floatDefault(name, number))
    case .state(let slot):
      _ = try stateID(slot)
      return slot.initial.float
    case .integerView(let integer): return try valueAtLoad(integer).map(Float.init)
    case .system, .declared, .canvasSize, .canvasPixels, .scroll: return nil
    case .unary(let operation, let operand):
      return try valueAtLoad(operand).map { operation.valueAtLoad($0, 0) }
    case .binary(let operation, let lhs, let rhs):
      let (left, right) = (try valueAtLoad(lhs), try valueAtLoad(rhs))
      guard let left, let right else { return nil }
      return operation.valueAtLoad(left, right)
    }
  }

  /// The text `node` reads when the document loads.
  func valueAtLoad(_ node: RemoteString.Node) throws(RemoteEncodingError) -> String? {
    switch node {
    case .constant(let text): return text
    case .variable(let name, let text):
      return try textDefault(name, text)
    case .state(let slot):
      _ = try stateID(slot)
      return slot.initial.string
    case .number(let number, let integerDigits, let decimals, let zeroPadded):
      let format = try RemoteNumberFormat(
        integerDigits: integerDigits, decimals: decimals, zeroPadded: zeroPadded)
      return try valueAtLoad(number).map(format.text)
    case .concatenation(let lhs, let rhs):
      let (left, right) = (try valueAtLoad(lhs), try valueAtLoad(rhs))
      guard let left, let right else { return nil }
      return left + right
    }
  }
}

extension RemoteInt.Operator {
  /// The operation as AndroidX's `IntegerExpressionEvaluator` evaluates it: 32-bit Java
  /// arithmetic, 0 for a division or remainder by zero. A unary operator reads `lhs`.
  func valueAtLoad(_ lhs: Int32, _ rhs: Int32) -> Int32 {
    switch self {
    case .add: lhs &+ rhs
    case .subtract: lhs &- rhs
    case .multiply: lhs &* rhs
    case .divide: RcIntegerArithmetic.quotient(lhs, rhs)
    case .remainder: RcIntegerArithmetic.remainder(lhs, rhs)
    case .minimum: Swift.min(lhs, rhs)
    case .maximum: Swift.max(lhs, rhs)
    case .absolute: RcIntegerArithmetic.magnitude(lhs)
    case .sign: RcIntegerArithmetic.sign(lhs)
    }
  }
}

extension RemoteFloat.Operator {
  /// The operation as AndroidX's `AnimatedFloatExpression` evaluates it with Java's `Math`: NaN
  /// passes through `min`, `max` and `signum`, and `signum` keeps a zero (androidx 4cd983e9,
  /// AnimatedFloatExpression.java:903, 907, 923). A unary operator reads `lhs`.
  func valueAtLoad(_ lhs: Float, _ rhs: Float) -> Float {
    switch self {
    case .add: lhs + rhs
    case .subtract: lhs - rhs
    case .multiply: lhs * rhs
    case .divide: lhs / rhs
    case .modulo: lhs.truncatingRemainder(dividingBy: rhs)
    case .minimum: lhs.isNaN || rhs.isNaN ? .nan : RcFloatArithmetic.minimum(lhs, rhs)
    case .maximum: lhs.isNaN || rhs.isNaN ? .nan : RcFloatArithmetic.maximum(lhs, rhs)
    case .absolute: abs(lhs)
    case .sign: lhs.isNaN || lhs == 0 ? lhs : RcFloatArithmetic.sign(lhs)
    }
  }
}
