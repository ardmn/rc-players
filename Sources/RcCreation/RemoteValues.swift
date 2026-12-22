import RcNumerics
import RcWireOperations

/// A type a ``RemoteVariable`` can hold: `Double`, `Int`, `Bool`, `String`, ``RemoteColorValue``,
/// ``RemoteVisibility`` and a ``RemoteStateValue`` enum.
public protocol RemoteVariableValue: Hashable, Sendable {
  /// The value as a host writes it to the variable while the document plays.
  var remoteHostValue: RemoteHostValue { get }
}

/// A value a host writes to a named variable, in the kind of slot the document declared for it:
/// what a player's `setFloat`, `setInteger`, `setString` or `setColor` takes.
public enum RemoteHostValue: Hashable, Sendable {
  case float(Float)
  case integer(Int)
  case string(String)
  /// An ARGB colour.
  case color(UInt32)
}

extension Double: RemoteVariableValue {
  public var remoteHostValue: RemoteHostValue { .float(Float(self)) }
}

extension Int: RemoteVariableValue {
  public var remoteHostValue: RemoteHostValue { .integer(self) }
}

extension String: RemoteVariableValue {
  public var remoteHostValue: RemoteHostValue { .string(self) }
}

/// A value the host writes by name while the document plays, starting from a default.
///
/// An action writes only a variable (``RemoteAction``'s `set(_:to:)`) or a ``RemoteState``, so
/// writing to a constant or an expression is a type error rather than a document that ignores it.
///
/// ```swift
/// let progress = RemoteVariable("progress", default: 0.62)
/// let subtitle = RemoteVariable("subtitle", default: "Composed in Swift")
///
/// RemoteText("Upload \(progress * 100, decimals: 0)%")
/// RemoteText("\(subtitle)")
/// ```
///
/// Two variables with the same name must agree on their type and default; a document that has
/// both fails to encode with ``RemoteEncodingError/conflictingVariable(name:)``.
public struct RemoteVariable<Value: RemoteVariableValue>: Hashable, Sendable {
  /// The name the host writes the value by.
  public let name: String
  /// The value until the host writes one.
  public let defaultValue: Value

  public init(_ name: String, default defaultValue: Value) {
    self.name = name
    self.defaultValue = defaultValue
  }
}

/// A number the document holds: a constant, a ``RemoteVariable``, or arithmetic over those that
/// the player evaluates as it plays.
///
/// Literals convert, so `.frame(width: 48)` takes a constant and `.frame(width: progress * 328)`
/// a live width. Arithmetic on two constants is evaluated here and costs the document nothing.
///
/// Constants are equal by bits: `0` and `-0` differ, and two NaNs are equal when their bits are.
/// AndroidX dedups them by `RemoteConstantCacheKey` (`RemoteFloat.kt:1453`) but keeps NaN out of
/// constants (`RemoteFloat.kt:223-225`, `RemoteStateCacheKey.kt:572-575`, at be1fd5a015b8).
public struct RemoteFloat: Hashable, Sendable, ExpressibleByFloatLiteral,
  ExpressibleByIntegerLiteral
{
  indirect enum Node: Hashable, Sendable {
    case constant(BitExactFloat)
    case variable(name: String, defaultValue: Float)
    /// A value the player supplies, by its system id (`RemoteContextIds`).
    case system(Int32)
    /// A float the writer has already declared, by id.
    case declared(Int32)
    /// One axis of the size of the canvas being drawn, in points.
    case canvasSize(RemoteCanvasAxis)
    /// The same, in pixels: what the writer scales a size to.
    case canvasPixels(RemoteCanvasAxis)
    /// A scroll view's offset or how far it can scroll, in points.
    case scroll(RemoteScrollPosition, RemoteScrollPosition.Value)
    /// An integer read through its float view: the players keep each integer as a float as well.
    case integerView(RemoteInt.Node)
    /// The value an installed ``RemoteState``'s storage holds.
    case state(RemoteStateSlot)
    case unary(Operator, Node)
    case binary(Operator, Node, Node)
  }

  /// The `FloatExpression` operators this API writes.
  enum Operator: Hashable, Sendable {
    case add, subtract, multiply, divide, modulo, minimum, maximum, absolute, step

    var code: Int32 {
      switch self {
      case .add: FloatExpressionOperator.idAdd
      case .subtract: FloatExpressionOperator.idSub
      case .multiply: FloatExpressionOperator.idMul
      case .divide: FloatExpressionOperator.idDiv
      case .modulo: FloatExpressionOperator.idMod
      case .minimum: FloatExpressionOperator.idMin
      case .maximum: FloatExpressionOperator.idMax
      case .absolute: FloatExpressionOperator.idAbs
      case .step: FloatExpressionOperator.idStep
      }
    }
  }

  let node: Node

  init(node: Node) { self.node = node }

  public init(_ value: Double) { node = .constant(BitExactFloat(Float(value))) }
  public init(_ value: Float) { node = .constant(BitExactFloat(value)) }
  public init(_ value: Int) { node = .constant(BitExactFloat(Float(value))) }
  public init(floatLiteral value: Double) { node = .constant(BitExactFloat(Float(value))) }
  public init(integerLiteral value: Int) { node = .constant(BitExactFloat(Float(value))) }

  /// The variable's live value.
  public init(_ variable: RemoteVariable<Double>) {
    node = .variable(name: variable.name, defaultValue: Float(variable.defaultValue))
  }

  public static func + (lhs: RemoteFloat, rhs: RemoteFloat) -> RemoteFloat {
    fold(.add, lhs, rhs, +)
  }
  public static func - (lhs: RemoteFloat, rhs: RemoteFloat) -> RemoteFloat {
    fold(.subtract, lhs, rhs, -)
  }
  public static func * (lhs: RemoteFloat, rhs: RemoteFloat) -> RemoteFloat {
    fold(.multiply, lhs, rhs, *)
  }
  public static func / (lhs: RemoteFloat, rhs: RemoteFloat) -> RemoteFloat {
    fold(.divide, lhs, rhs, /)
  }
  /// The remainder of dividing by `rhs`, as `truncatingRemainder(dividingBy:)`.
  public static func % (lhs: RemoteFloat, rhs: RemoteFloat) -> RemoteFloat {
    fold(.modulo, lhs, rhs) { $0.truncatingRemainder(dividingBy: $1) }
  }
  public static prefix func - (operand: RemoteFloat) -> RemoteFloat { -1 * operand }

  public static func min(_ lhs: RemoteFloat, _ rhs: RemoteFloat) -> RemoteFloat {
    fold(.minimum, lhs, rhs, Swift.min)
  }
  public static func max(_ lhs: RemoteFloat, _ rhs: RemoteFloat) -> RemoteFloat {
    fold(.maximum, lhs, rhs, Swift.max)
  }

  /// The magnitude of this value.
  public var magnitude: RemoteFloat {
    if case .constant(let literal) = node { return RemoteFloat(literal.number.magnitude) }
    return RemoteFloat(node: .unary(.absolute, node))
  }

  /// This value, clamped to `range`.
  public func clamped(to range: ClosedRange<Double>) -> RemoteFloat {
    .min(.max(self, RemoteFloat(range.lowerBound)), RemoteFloat(range.upperBound))
  }

  // Comparisons the player evaluates, as a ``RemoteBool``: `RemoteFloat(.hour) < 12`. They are
  // IEEE 754: any comparison with NaN is false. There is no `==` on floats, as there is none a
  // float's rounding makes reliable.

  /// `rhs lhs STEP`: STEP is 1 when its first operand is greater, so NaN gives 0
  /// (FloatRpnLowering.kt:729-737 at be1fd5a015b8).
  public static func < (lhs: RemoteFloat, rhs: RemoteFloat) -> RemoteBool {
    if let folded = foldedOrdering(lhs, rhs, .less) { return folded }
    if let folded = comparedWithNonFiniteConstant(lhs, rhs, .less) { return folded }
    return rhs.isGreater(than: lhs)
  }

  /// `lhs rhs STEP`.
  public static func > (lhs: RemoteFloat, rhs: RemoteFloat) -> RemoteBool {
    if let folded = foldedOrdering(lhs, rhs, .greater) { return folded }
    if let folded = comparedWithNonFiniteConstant(lhs, rhs, .greater) { return folded }
    return lhs.isGreater(than: rhs)
  }

  /// STEP against this is 1 for any magnitude and 0 for NaN: it tells NaN from a number.
  private static let belowEveryMagnitude = RemoteFloat(-1)

  /// A finite constant limit is `limit.nextUp lhs STEP`; otherwise `!(lhs > rhs)` and neither side
  /// NaN. AndroidX gives true for NaN (FloatRpnLowering.kt:629-631), its own fold false
  /// (RemoteFloat.kt:905).
  public static func <= (lhs: RemoteFloat, rhs: RemoteFloat) -> RemoteBool {
    if let folded = foldedOrdering(lhs, rhs, .atMost) { return folded }
    if let folded = comparedWithNonFiniteConstant(lhs, rhs, .atMost) { return folded }
    if let limit = rhs.constant?.nextUp, limit.isFinite {
      return RemoteFloat(limit).isGreater(than: lhs)
    }
    if let limit = lhs.constant?.nextDown, limit.isFinite {
      return rhs.isGreater(than: RemoteFloat(limit))
    }
    let operandChecks = [lhs, rhs].compactMap(\.isNumber)
    return operandChecks.reduce(!(lhs > rhs)) { $0 && $1 }
  }

  public static func >= (lhs: RemoteFloat, rhs: RemoteFloat) -> RemoteBool { rhs <= lhs }

  private enum Comparison {
    case less, atMost, greater, atLeast

    /// The comparison with its operands swapped: `a < b` is `b > a`.
    var mirrored: Self {
      switch self {
      case .less: .greater
      case .atMost: .atLeast
      case .greater: .less
      case .atLeast: .atMost
      }
    }

    var isUpperBound: Bool { self == .less || self == .atMost }
    var isStrict: Bool { self == .less || self == .greater }

    /// Whether `left self right` holds for these two numbers, by IEEE 754.
    func holds(_ left: Float, _ right: Float) -> Bool {
      switch self {
      case .less: left < right
      case .atMost: left <= right
      case .greater: left > right
      case .atLeast: left >= right
      }
    }
  }

  /// A comparison with a NaN or infinite constant, built from finite constants only, since the
  /// writer refuses a non-finite literal; `nil` when neither side is one.
  private static func comparedWithNonFiniteConstant(
    _ lhs: RemoteFloat, _ rhs: RemoteFloat, _ comparison: Comparison
  ) -> RemoteBool? {
    if let limit = rhs.constant, !limit.isFinite {
      return lhs.compared(comparison, withNonFinite: limit)
    }
    if let limit = lhs.constant, !limit.isFinite {
      return rhs.compared(comparison.mirrored, withNonFinite: limit)
    }
    return nil
  }

  /// `self comparison limit` for a NaN or infinite `limit`, by IEEE 754: against NaN it is false;
  /// at the far end every number passes a non-strict bound and every one short of the limit a
  /// strict one; at the near end a strict bound fails and a non-strict one holds at the limit only.
  private func compared(_ comparison: Comparison, withNonFinite limit: Float) -> RemoteBool {
    if limit.isNaN { return false }
    let isLimitAbove = limit > 0
    let isFarEnd = comparison.isUpperBound == isLimitAbove
    let reachesLimit =
      isLimitAbove
      ? isGreater(than: RemoteFloat(Float.greatestFiniteMagnitude))
      : RemoteFloat(-Float.greatestFiniteMagnitude).isGreater(than: self)
    let isNotNaN = isNumber ?? RemoteBool(true)
    switch (isFarEnd, comparison.isStrict) {
    case (true, true): return !reachesLimit && isNotNaN
    case (true, false): return isNotNaN
    case (false, true): return false
    case (false, false): return reachesLimit
    }
  }

  /// The comparison when both are constants, or a strict one of a value with itself (false); a
  /// non-strict one is false for NaN, so it is not folded.
  private static func foldedOrdering(
    _ lhs: RemoteFloat, _ rhs: RemoteFloat, _ comparison: Comparison
  ) -> RemoteBool? {
    if let left = lhs.constant, let right = rhs.constant {
      return RemoteBool(comparison.holds(left, right))
    }
    if comparison.isStrict, lhs.node.isSameTree(as: rhs.node) { return RemoteBool(false) }
    return nil
  }

  /// Whether this is not NaN: `|x| -1 STEP`, which is 1 for any number and infinity; `nil` for
  /// a value that cannot be NaN: an integer's float view, a calendar or window value the player
  /// supplies (not the host's clock, which can be NaN), or the canvas size.
  private var isNumber: RemoteBool? {
    switch node {
    case .integerView, .canvasSize, .canvasPixels: nil
    case .system(let systemID) where !RemoteSystemValue.readsHostClock(systemID): nil
    default:
      constant.map { RemoteBool(!$0.isNaN) }
        ?? magnitude.isGreater(than: Self.belowEveryMagnitude)
    }
  }

  /// 1 when this is greater than `other`, else 0: STEP, read through its integer view.
  private func isGreater(than other: RemoteFloat) -> RemoteBool {
    RemoteBool(int: RemoteInt(truncating: step(other)))
  }

  /// STEP (AnimatedFloatExpression.java:1107): 1 when this is greater than `other`, else 0.
  private func step(_ other: RemoteFloat) -> RemoteFloat {
    RemoteFloat(node: .binary(.step, node, other.node))
  }

  /// Whether this reads the size of the canvas being drawn.
  var readsCanvasSize: Bool { node.readsCanvasSize }

  var constant: Float? {
    if case .constant(let literal) = node { return literal.number }
    return nil
  }

  private static func fold(
    _ operation: Operator, _ lhs: RemoteFloat, _ rhs: RemoteFloat,
    _ evaluate: (Float, Float) -> Float
  ) -> RemoteFloat {
    if let left = lhs.constant, let right = rhs.constant {
      return RemoteFloat(evaluate(left, right))
    }
    return RemoteFloat(node: .binary(operation, lhs.node, rhs.node))
  }
}

extension RemoteFloat.Node {
  var readsCanvasSize: Bool {
    switch self {
    case .canvasSize, .canvasPixels: true
    // A state reads its storage, a constant declared before the body.
    case .constant, .variable, .system, .declared, .scroll, .state: false
    case .integerView(let integer): integer.readsCanvasSize
    case .unary(_, let operand): operand.readsCanvasSize
    case .binary(_, let lhs, let rhs): lhs.readsCanvasSize || rhs.readsCanvasSize
    }
  }
}

extension RemoteInt.Node {
  /// Whether the integer reads the size of the canvas being drawn, through a float it truncates.
  var readsCanvasSize: Bool {
    switch self {
    case .constant, .variable, .state: false
    case .floatView(let float): float.readsCanvasSize
    case .unary(_, let operand), .byID(let operand): operand.readsCanvasSize
    case .binary(_, let lhs, let rhs): lhs.readsCanvasSize || rhs.readsCanvasSize
    }
  }
}

/// Arithmetic directly on a `Double` variable: `progress * 100`.
extension RemoteVariable where Value == Double {
  public static func + (lhs: Self, rhs: RemoteFloat) -> RemoteFloat { RemoteFloat(lhs) + rhs }
  public static func + (lhs: RemoteFloat, rhs: Self) -> RemoteFloat { lhs + RemoteFloat(rhs) }
  public static func - (lhs: Self, rhs: RemoteFloat) -> RemoteFloat { RemoteFloat(lhs) - rhs }
  public static func - (lhs: RemoteFloat, rhs: Self) -> RemoteFloat { lhs - RemoteFloat(rhs) }
  public static func * (lhs: Self, rhs: RemoteFloat) -> RemoteFloat { RemoteFloat(lhs) * rhs }
  public static func * (lhs: RemoteFloat, rhs: Self) -> RemoteFloat { lhs * RemoteFloat(rhs) }
  public static func / (lhs: Self, rhs: RemoteFloat) -> RemoteFloat { RemoteFloat(lhs) / rhs }
  public static func / (lhs: RemoteFloat, rhs: Self) -> RemoteFloat { lhs / RemoteFloat(rhs) }
  public static func + (lhs: Self, rhs: Self) -> RemoteFloat { RemoteFloat(lhs) + RemoteFloat(rhs) }
  public static func - (lhs: Self, rhs: Self) -> RemoteFloat { RemoteFloat(lhs) - RemoteFloat(rhs) }
  public static func * (lhs: Self, rhs: Self) -> RemoteFloat { RemoteFloat(lhs) * RemoteFloat(rhs) }
  public static func / (lhs: Self, rhs: Self) -> RemoteFloat { RemoteFloat(lhs) / RemoteFloat(rhs) }
  public static prefix func - (operand: Self) -> RemoteFloat { -RemoteFloat(operand) }

  public static func < (lhs: Self, rhs: RemoteFloat) -> RemoteBool { RemoteFloat(lhs) < rhs }
  public static func <= (lhs: Self, rhs: RemoteFloat) -> RemoteBool { RemoteFloat(lhs) <= rhs }
  public static func > (lhs: Self, rhs: RemoteFloat) -> RemoteBool { RemoteFloat(lhs) > rhs }
  public static func >= (lhs: Self, rhs: RemoteFloat) -> RemoteBool { RemoteFloat(lhs) >= rhs }

  /// The magnitude of the variable's live value.
  public var magnitude: RemoteFloat { RemoteFloat(self).magnitude }

  /// The variable's live value, clamped to `range`.
  public func clamped(to range: ClosedRange<Double>) -> RemoteFloat {
    RemoteFloat(self).clamped(to: range)
  }
}

/// Text the document holds: a constant, a ``RemoteVariable``, a number formatted as the
/// document plays, a text a condition chooses, or those joined. Write it with string interpolation:
///
/// ```swift
/// let count = RemoteVariable("count", default: 3.0)
/// RemoteText("Items: \(count, decimals: 0)")
/// ```
///
/// Constants are equal when the encoded value is identical, as AndroidX: the bytes, not the
/// Unicode canonical form. Variables are equal by name, and their defaults by value.
public struct RemoteString: Hashable, Sendable, ExpressibleByStringInterpolation {
  indirect enum Node: Hashable, Sendable {
    case constant(ByteExactText)
    case variable(name: String, defaultValue: String)
    case number(RemoteFloat.Node, integerDigits: Int, decimals: Int, zeroPadded: Bool)
    case concatenation(Node, Node)
    /// The value an installed ``RemoteState``'s storage holds.
    case state(RemoteStateSlot)
    /// `ifTrue` while `condition` is 1, `ifFalse` while 0.
    case select(condition: RemoteInt.Node, ifTrue: Node, ifFalse: Node)
  }

  let node: Node

  init(node: Node) { self.node = node }

  public init(_ value: String) { node = .constant(ByteExactText(value)) }
  public init(stringLiteral value: String) { node = .constant(ByteExactText(value)) }

  /// The variable's live value.
  public init(_ variable: RemoteVariable<String>) {
    node = .variable(name: variable.name, defaultValue: variable.defaultValue)
  }

  /// `number` as text, with up to `integerDigits` digits before the point and exactly `decimals`
  /// after it (`1.50` for 1.5 at two decimals). The player formats it as the value changes.
  ///
  /// With `zeroPadded`, the integer part is padded with zeros to `integerDigits` (`07` for 7 at
  /// two digits), as a clock shows minutes.
  ///
  /// Both counts are 0 to 16; outside that, encoding fails with
  /// ``RemoteEncodingError/invalidNumberFormat(integerDigits:decimals:)``.
  public init(
    _ number: RemoteFloat, decimals: Int = 0, integerDigits: Int = 9, zeroPadded: Bool = false
  ) {
    node = .number(
      number.node, integerDigits: integerDigits, decimals: decimals, zeroPadded: zeroPadded)
  }

  public init(stringInterpolation: StringInterpolation) {
    self = stringInterpolation.parts.reduce(RemoteString("")) { $0 + $1 }
  }

  public static func + (lhs: RemoteString, rhs: RemoteString) -> RemoteString {
    switch (lhs.node, rhs.node) {
    case (.constant(let left), .constant(let right)): return RemoteString(left.text + right.text)
    case (.constant(""), _): return rhs
    case (_, .constant("")): return lhs
    // A constant after a concatenation that ends in one joins it, so `"a\(x)b"` + "c" stays three
    // parts rather than four.
    case (.concatenation(let head, .constant(let left)), .constant(let right)):
      return RemoteString(
        node: .concatenation(head, .constant(ByteExactText(left.text + right.text))))
    default: return RemoteString(node: .concatenation(lhs.node, rhs.node))
    }
  }

  /// The pieces of an interpolated string, joined left to right.
  public struct StringInterpolation: StringInterpolationProtocol {
    var parts: [RemoteString] = []

    public init(literalCapacity: Int, interpolationCount: Int) {
      parts.reserveCapacity(2 * interpolationCount + 1)
    }

    public mutating func appendLiteral(_ literal: String) { parts.append(RemoteString(literal)) }

    public mutating func appendInterpolation(_ text: RemoteString) { parts.append(text) }

    public mutating func appendInterpolation(_ variable: RemoteVariable<String>) {
      parts.append(RemoteString(variable))
    }

    /// A number, formatted as ``RemoteString/init(_:decimals:integerDigits:)`` formats it.
    public mutating func appendInterpolation(
      _ number: RemoteFloat, decimals: Int = 0, integerDigits: Int = 9, zeroPadded: Bool = false
    ) {
      parts.append(
        RemoteString(
          number, decimals: decimals, integerDigits: integerDigits, zeroPadded: zeroPadded))
    }

    public mutating func appendInterpolation(
      _ variable: RemoteVariable<Double>, decimals: Int = 0, integerDigits: Int = 9
    ) {
      parts.append(
        RemoteString(RemoteFloat(variable), decimals: decimals, integerDigits: integerDigits))
    }

    /// An integer, as its digits: `"\(page + 1) of \(count)"`.
    public mutating func appendInterpolation(_ number: RemoteInt) {
      // Ten digits: every Int32, so none is cut to the formatter's default nine.
      parts.append(RemoteString(RemoteFloat(number), decimals: 0, integerDigits: 10))
    }

    /// An `Int` variable's live value, as its digits.
    public mutating func appendInterpolation(_ variable: RemoteVariable<Int>) {
      appendInterpolation(RemoteInt(variable))
    }

    /// A Swift string, as a constant.
    public mutating func appendInterpolation(_ text: String) { parts.append(RemoteString(text)) }

    /// A Swift integer, as a constant.
    @_disfavoredOverload
    public mutating func appendInterpolation(_ value: some BinaryInteger) {
      parts.append(RemoteString(String(value)))
    }
  }
}

/// Whether a view is shown, as AndroidX's `Visibility` writes it.
public enum RemoteVisibility: Hashable, Sendable, RemoteVariableValue {
  /// Shown.
  case visible
  /// Hidden, keeping its space in the layout.
  case invisible
  /// Hidden, taking no space.
  case gone

  public var remoteHostValue: RemoteHostValue { .integer(Int(wire)) }

  var wire: Int32 {
    switch self {
    case .visible: ComponentVisibility.visible
    case .invisible: ComponentVisibility.invisible
    case .gone: ComponentVisibility.gone
    }
  }
}

/// An axis of a canvas's size.
enum RemoteCanvasAxis: Hashable, Sendable {
  case width, height
}

/// How `TEXT_FROM_FLOAT` formats a ``RemoteString`` number: zeros after the point, so the fraction
/// always has `decimals` digits as `String(format: "%.2f")` prints it; before it, only when asked
/// (a clock's `07`).
struct RemoteNumberFormat {
  let digitsBefore: Int16
  let digitsAfter: Int16
  let flags: Int32

  /// Refuses counts outside 0 to 16.
  init(integerDigits: Int, decimals: Int, zeroPadded: Bool) throws(RemoteEncodingError) {
    guard (0...16).contains(integerDigits), (0...16).contains(decimals) else {
      throw RemoteEncodingError.invalidNumberFormat(
        integerDigits: integerDigits, decimals: decimals)
    }

    (digitsBefore, digitsAfter) = (Int16(integerDigits), Int16(decimals))
    flags =
      (zeroPadded ? TextFromFloat.padPreZero : TextFromFloat.padPreNone)
      | TextFromFloat.padAfterZero
  }

  /// `number` as the players format it.
  func text(_ number: Float) -> String {
    RcNumberFormatter.format(
      number, digitsBefore: Int(digitsBefore), digitsAfter: Int(digitsAfter), flags: Int(flags))
  }
}

/// A float constant that is equal to another only when its bits are, as the encoded word is: `0`
/// and `-0` differ, and a NaN equals itself. `FloatDefault` (variable defaults) compares by value.
struct BitExactFloat: Hashable, Sendable {
  let number: Float

  init(_ number: Float) { self.number = number }

  static func == (lhs: BitExactFloat, rhs: BitExactFloat) -> Bool {
    lhs.number.bitPattern == rhs.number.bitPattern
  }

  func hash(into hasher: inout Hasher) { hasher.combine(number.bitPattern) }
}

/// A text constant that is equal to another only when its UTF-8 bytes are, as the encoded text
/// is: `é` and `e` plus a combining accent differ.
struct ByteExactText: Hashable, Sendable, ExpressibleByStringLiteral {
  let text: String

  init(_ text: String) {
    var contiguousText = text  // lint-ok: makeContiguousUTF8 is mutating
    contiguousText.makeContiguousUTF8()
    self.text = contiguousText
  }

  init(stringLiteral text: String) { self.init(text) }

  /// Compares UTF-8 bytes a word at a time: 2.4x faster than `elementsEqual` on the buffers and
  /// 4.2x on the UTF-8 view at 1 MB. The stored text is contiguous, so the `var` copies do not
  /// allocate.
  static func == (lhs: ByteExactText, rhs: ByteExactText) -> Bool {
    var lhsText = lhs.text  // lint-ok: withUTF8 is mutating
    var rhsText = rhs.text  // lint-ok: withUTF8 is mutating
    return lhsText.withUTF8 { lhsBytes in
      rhsText.withUTF8 { rhsBytes in wordsAndTailEqual(lhsBytes, rhsBytes) }
    }
  }

  private static func wordsAndTailEqual(
    _ lhs: UnsafeBufferPointer<UInt8>, _ rhs: UnsafeBufferPointer<UInt8>
  ) -> Bool {
    guard lhs.count == rhs.count else { return false }
    let lhsRaw = UnsafeRawBufferPointer(lhs)
    let rhsRaw = UnsafeRawBufferPointer(rhs)
    let wordSize = MemoryLayout<UInt64>.size
    let wordCount = lhsRaw.count / wordSize
    for chunkIndex in 0..<wordCount
    where lhsRaw.loadUnaligned(fromByteOffset: chunkIndex * wordSize, as: UInt64.self)
      != rhsRaw.loadUnaligned(fromByteOffset: chunkIndex * wordSize, as: UInt64.self)
    { return false }
    return lhsRaw[(wordCount * wordSize)...].elementsEqual(rhsRaw[(wordCount * wordSize)...])
  }

  /// Hashes the byte count and raw UTF-8 bytes, so NFC and NFD forms of one text differ.
  func hash(into hasher: inout Hasher) {
    var hashedText = text  // lint-ok: withUTF8 is mutating
    hasher.combine(hashedText.utf8.count)
    hashedText.withUTF8 { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
  }
}
