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

/// A node of any kind the fold reads.
private enum FoldNode {
  case integer(RemoteInt.Node)
  case float(RemoteFloat.Node)
  case string(RemoteString.Node)
}

/// A node's value when the document loads, `nil` where only the playing player knows it (the
/// clock, a canvas's size, a scroll position).
private enum FoldValue {
  case integer(Int32?)
  case float(Float?)
  case string(String?)
  /// Text past the text limit, kept as its UTF-8 length only, so joining it again copies nothing.
  case oversizedText(byteCount: Int)

  /// The UTF-8 length of known or oversized text, `nil` where the text is unknown until play.
  var textByteCount: Int? {
    if case .oversizedText(let byteCount) = self { return byteCount }
    return string?.utf8.count
  }

  var integer: Int32? { if case .integer(let integer) = self { integer } else { nil } }
  var float: Float? { if case .float(let float) = self { float } else { nil } }
  var string: String? { if case .string(let text) = self { text } else { nil } }
}

// What each node holds when the document loads, checked as writing it is.
extension RemoteWriter {
  /// The integer `node` reads when the document loads.
  func valueAtLoad(_ node: RemoteInt.Node) throws(RemoteEncodingError) -> Int32? {
    try fold(.integer(node)).integer
  }

  /// The float `node` reads when the document loads.
  func valueAtLoad(_ node: RemoteFloat.Node) throws(RemoteEncodingError) -> Float? {
    try fold(.float(node)).float
  }

  /// The text `node` reads when the document loads.
  func valueAtLoad(_ node: RemoteString.Node) throws(RemoteEncodingError) -> String? {
    let text = try fold(.string(node))
    if case .oversizedText(let byteCount) = text {
      throw RemoteEncodingError.wire(
        .lengthOutOfRange(
          field: "utf8", length: byteCount, min: nil, max: WireLimits.maxStringSize))
    }
    return text.string
  }

  /// The UTF-8 length of two texts joined, saturating at `Int.max`: doubling oversized text
  /// passes `Int.max` on a 32-bit platform such as watchOS, where `+` would trap.
  static func joinedTextByteCount(_ left: Int, _ right: Int) -> Int {
    let (byteCount, overflow) = left.addingReportingOverflow(right)
    return overflow ? .max : byteCount
  }

  /// `root`'s value at load. An explicit stack in place of recursion, so an expression of any
  /// depth folds; each node's operands fold left to right before it, as they are written.
  private func fold(_ root: FoldNode) throws(RemoteEncodingError) -> FoldValue {
    enum Step {
      case read(FoldNode)
      case combine(FoldNode, operandCount: Int)
    }
    var steps = [Step.read(root)]
    var values: [FoldValue] = []
    while let step = steps.popLast() {
      switch step {
      case .read(let node):
        let operands = try operands(of: node)
        steps.append(.combine(node, operandCount: operands.count))
        steps.append(contentsOf: operands.reversed().map(Step.read))
      case .combine(let node, let operandCount):
        let operandValues = Array(values.suffix(operandCount))
        values.removeLast(operandCount)
        values.append(try value(of: node, operands: operandValues))
      }
    }
    return values[0]
  }

  /// The nodes `node` reads, none for a leaf; a number's format is checked before its value.
  private func operands(of node: FoldNode) throws(RemoteEncodingError) -> [FoldNode] {
    switch node {
    case .integer(.floatView(.integerView(let integer))): return [.integer(integer)]
    case .integer(.floatView(let float)): return [.float(float)]
    case .integer(.unary(_, let operand)): return [.integer(operand)]
    case .integer(.binary(_, let lhs, let rhs)): return [.integer(lhs), .integer(rhs)]
    case .float(.integerView(let integer)): return [.integer(integer)]
    case .float(.unary(_, let operand)): return [.float(operand)]
    case .float(.binary(_, let lhs, let rhs)): return [.float(lhs), .float(rhs)]
    case .string(.number(let number, let integerDigits, let decimals, let zeroPadded)):
      _ = try RemoteNumberFormat(
        integerDigits: integerDigits, decimals: decimals, zeroPadded: zeroPadded)
      return [.float(number)]
    case .string(.concatenation(let lhs, let rhs)): return [.string(lhs), .string(rhs)]
    case .integer, .float, .string: return []
    }
  }

  /// `node`'s value from its operands' values, in the order `operands(of:)` lists them.
  private func value(of node: FoldNode, operands: [FoldValue]) throws(RemoteEncodingError)
    -> FoldValue
  {
    switch node {
    case .integer(.constant(let literal)): return .integer(try Self.int32(literal))
    case .integer(.variable(let name, let declaration)):
      // Checked as a read is, but not declared: only the folded value reaches the wire.
      try checkVariable(name, declaration.variableDeclaration)
      return .integer(try declaration.wireValue())
    case .integer(.state(let slot)):
      _ = try stateID(slot)
      return .integer(slot.initial.integer)
    case .integer(.floatView(.integerView)):
      // The player reads the integer's own id, as `RemoteWriter.floatID` writes it, not its float.
      return operands[0]
    case .integer(.floatView):
      return .integer(operands[0].float.map { Int32(RcFloatConversion.integerView($0)) })
    case .integer(.unary(let operation, _)):
      return .integer(operands[0].integer.map { operation.valueAtLoad($0, 0) })
    case .integer(.binary(let operation, _, _)):
      guard let left = operands[0].integer, let right = operands[1].integer else {
        return .integer(nil)
      }
      return .integer(operation.valueAtLoad(left, right))
    case .float(.constant(let number)): return .float(try Self.finite(number))
    case .float(.variable(let name, let number)):
      return .float(Self.stored(try floatDefault(name, number)))
    case .float(.state(let slot)):
      _ = try stateID(slot)
      return .float(slot.initial.float)
    case .float(.integerView): return .float(operands[0].integer.map(Float.init))
    case .float(.system), .float(.declared), .float(.canvasSize), .float(.canvasPixels),
      .float(.scroll):
      return .float(nil)
    case .float(.unary(let operation, _)):
      return .float(operands[0].float.map { operation.valueAtLoad($0, 0) })
    case .float(.binary(let operation, _, _)):
      guard let left = operands[0].float, let right = operands[1].float else { return .float(nil) }
      return .float(operation.valueAtLoad(left, right))
    case .string(.constant(let text)): return .string(text)
    case .string(.variable(let name, let text)): return .string(try textDefault(name, text))
    case .string(.state(let slot)):
      _ = try stateID(slot)
      return .string(slot.initial.string)
    case .string(.number(_, let integerDigits, let decimals, let zeroPadded)):
      let format = try RemoteNumberFormat(
        integerDigits: integerDigits, decimals: decimals, zeroPadded: zeroPadded)
      return .string(operands[0].float.map(format.text))
    case .string(.concatenation):
      if let left = operands[0].textByteCount, let right = operands[1].textByteCount,
        case let byteCount = Self.joinedTextByteCount(left, right),
        byteCount > WireLimits.maxStringSize
      {
        return .oversizedText(byteCount: byteCount)
      }
      guard let left = operands[0].string, let right = operands[1].string else {
        return .string(nil)
      }
      return .string(left + right)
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
