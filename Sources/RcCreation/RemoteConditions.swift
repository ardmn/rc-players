import RcWireOperations

extension Bool: RemoteVariableValue {
  /// 1 or 0: an integer variable, as AndroidX stores a boolean.
  public var remoteHostValue: RemoteHostValue { .integer(self ? 1 : 0) }
}

/// An integer the document holds: a constant, a `RemoteVariable<Int>`, or arithmetic over those
/// that the player evaluates as it plays (`IntegerExpression`).
public struct RemoteInt: Hashable, Sendable, ExpressibleByIntegerLiteral {
  /// What a variable of an integer kind was declared as. The kind is part of a variable's identity:
  /// an `Int` variable and a `Bool` variable with one name are two variables, and a conflict.
  enum Declaration: Hashable, Sendable {
    case int(Int)
    case bool(Bool)
    case visibility(RemoteVisibility)
    /// A case of a ``RemoteStateValue`` enum, by type name and position.
    case state(type: String, ordinal: Int)

    /// The declaration the writer checks other uses of the name against.
    var variableDeclaration: RemoteWriter.VariableDeclaration {
      switch self {
      case .int(let int): .int(int)
      case .bool(let bool): .bool(bool)
      case .state(let type, let ordinal): .state(type: type, ordinal: ordinal)
      case .visibility(let visibility): .visibility(visibility)
      }
    }

    /// The variable's default as its integer slot holds it.
    func wireValue() throws(RemoteEncodingError) -> Int32 {
      switch self {
      case .int(let int): try RemoteWriter.int32(int)
      case .bool(let bool): bool ? 1 : 0
      case .visibility(let visibility): visibility.wire
      case .state(_, let ordinal): try RemoteWriter.int32(ordinal)
      }
    }
  }

  /// Values are `Int` while the document is written and checked against 32 bits when it is
  /// encoded (``RemoteEncodingError/integerOutOfRange(_:)``), so nothing clamps silently.
  indirect enum Node: Hashable, Sendable {
    case constant(Int)
    case variable(name: String, declaration: Declaration)
    /// A float read through its integer view: truncated toward zero, as the players read one.
    case floatView(RemoteFloat.Node)
    /// The value an installed ``RemoteState``'s storage holds.
    case state(RemoteStateSlot)
    case unary(Operator, Node)
    case binary(Operator, Node, Node)
    /// An operand read twice: written once as an expression of its own, then read by its id.
    case byID(Node)
  }

  /// The `IntegerExpression` operators this API writes.
  enum Operator: Hashable, Sendable {
    case add, subtract, multiply, divide, remainder, minimum, maximum, absolute, sign
    case and, or, xor, unsignedShiftRight

    /// The operator's word in an expression, `IntegerExpressionOperator.offset` included.
    var code: Int32 {
      switch self {
      case .add: IntegerExpressionOperator.iAdd
      case .subtract: IntegerExpressionOperator.iSub
      case .multiply: IntegerExpressionOperator.iMul
      case .divide: IntegerExpressionOperator.iDiv
      case .remainder: IntegerExpressionOperator.iMod
      case .minimum: IntegerExpressionOperator.iMin
      case .maximum: IntegerExpressionOperator.iMax
      case .absolute: IntegerExpressionOperator.iAbs
      case .sign: IntegerExpressionOperator.iSign
      case .and: IntegerExpressionOperator.iAnd
      case .or: IntegerExpressionOperator.iOr
      case .xor: IntegerExpressionOperator.iXor
      case .unsignedShiftRight: IntegerExpressionOperator.iUshr
      }
    }

    /// The operation on two constants, or `nil` where only the player decides it (a division by
    /// zero, or `Int.min / -1`), so the expression is written rather than folded.
    func evaluate(_ lhs: Int, _ rhs: Int) -> Int? {
      switch self {
      case .add: lhs &+ rhs
      case .subtract: lhs &- rhs
      case .multiply: lhs &* rhs
      case .divide:
        rhs == 0 ? nil : lhs.dividedReportingOverflow(by: rhs).overflow ? nil : lhs / rhs
      case .remainder:
        rhs == 0 ? nil : lhs.remainderReportingOverflow(dividingBy: rhs).overflow ? nil : lhs % rhs
      case .minimum: Swift.min(lhs, rhs)
      case .maximum: Swift.max(lhs, rhs)
      case .absolute: lhs == .min ? .max : Swift.abs(lhs)
      case .sign: lhs.signum()
      case .and, .or, .xor, .unsignedShiftRight:
        // The player's bit operators are 32-bit: a wider operand is left for the encoder to refuse.
        if let left = Int32(exactly: lhs), let right = Int32(exactly: rhs) {
          Int(valueAtLoad(left, right))
        } else {
          nil
        }
      }
    }
  }

  /// The shift that moves an Int32's sign bit to bit 0.
  private static let signBitShift = 31

  let node: Node

  init(node: Node) { self.node = node }

  public init(_ value: Int) { node = .constant(value) }
  public init(integerLiteral value: Int) { self.init(value) }

  /// A value the player supplies, as an integer: `RemoteInt(.hour)`, `RemoteInt(.weekday)`.
  public init(_ value: RemoteSystemValue) {
    node = .floatView(.system(value.id))
  }

  /// `value` truncated toward zero, as `Int(_:)` truncates: a float expression's result as an
  /// integer the player keeps live, to switch on or compare.
  public init(truncating value: RemoteFloat) {
    if let constant = value.constant, constant.isFinite,
      let integer = Int(exactly: constant.rounded(.towardZero))
    {
      node = .constant(integer)
    } else {
      node = .floatView(value.node)
    }
  }

  /// The variable's live value.
  public init(_ variable: RemoteVariable<Int>) {
    node = .variable(name: variable.name, declaration: .int(variable.defaultValue))
  }

  public static func + (lhs: RemoteInt, rhs: RemoteInt) -> RemoteInt { fold(.add, lhs, rhs) }
  public static func - (lhs: RemoteInt, rhs: RemoteInt) -> RemoteInt { fold(.subtract, lhs, rhs) }
  public static func * (lhs: RemoteInt, rhs: RemoteInt) -> RemoteInt { fold(.multiply, lhs, rhs) }

  /// Integer division, truncating toward zero. The player reads a division by zero as 0.
  public static func / (lhs: RemoteInt, rhs: RemoteInt) -> RemoteInt { fold(.divide, lhs, rhs) }

  /// The remainder of integer division, with the sign of `lhs`, as Swift's `%`. The player reads a
  /// remainder by zero as 0.
  public static func % (lhs: RemoteInt, rhs: RemoteInt) -> RemoteInt {
    fold(.remainder, lhs, rhs)
  }

  public static func min(_ lhs: RemoteInt, _ rhs: RemoteInt) -> RemoteInt {
    fold(.minimum, lhs, rhs)
  }
  public static func max(_ lhs: RemoteInt, _ rhs: RemoteInt) -> RemoteInt {
    fold(.maximum, lhs, rhs)
  }

  /// The magnitude of this value.
  public var magnitude: RemoteInt { unary(.absolute) }

  /// -1 when negative, 0 when zero, 1 when positive, as `Int.signum()`.
  public func signum() -> RemoteInt { unary(.sign) }

  private func unary(_ operation: Operator) -> RemoteInt {
    if case .constant(let value) = node, let result = operation.evaluate(value, 0) {
      return RemoteInt(node: .constant(result))
    }
    return RemoteInt(node: .unary(operation, node))
  }

  /// This value, clamped to `range`.
  public func clamped(to range: ClosedRange<Int>) -> RemoteInt {
    .min(.max(self, RemoteInt(range.lowerBound)), RemoteInt(range.upperBound))
  }

  public static func == (lhs: RemoteInt, rhs: RemoteInt) -> RemoteBool {
    !(lhs != rhs)
  }

  public static func != (lhs: RemoteInt, rhs: RemoteInt) -> RemoteBool {
    if case .constant(let left) = lhs.node, case .constant(let right) = rhs.node {
      return RemoteBool(left != right)
    }
    // A value is never unequal to itself (IntMathPeepholes.kt:369-381 at be1fd5a015b8).
    if lhs.node.isSameTree(as: rhs.node) { return RemoteBool(false) }
    // 0 when equal, else 1 (IntRpnLowering.kt:811-846 at be1fd5a015b8): the magnitude of the sign
    // of `lhs xor rhs`, which is 0 only when the values are equal and exact at `Int32.min`. A 0
    // operand is its own xor.
    return RemoteBool(int: xorSkippingZero(lhs, rhs).signum().magnitude)
  }

  /// `lhs xor rhs`, or the other operand alone when one is the constant 0.
  private static func xorSkippingZero(_ lhs: RemoteInt, _ rhs: RemoteInt) -> RemoteInt {
    if lhs.node == .constant(0) { return rhs }
    if rhs.node == .constant(0) { return lhs }
    return fold(.xor, lhs, rhs)
  }

  // Ordered comparisons match AndroidX's overflow-free lowering in value, not in words
  // (IntRpnLowering.kt:563-578, 607-688 at be1fd5a015b8): `min`/`max` xor, forming no difference.

  public static func < (lhs: RemoteInt, rhs: RemoteInt) -> RemoteBool {
    if let folded = foldedOrdering(lhs, rhs, { $0 < $1 }) { return folded }
    if rhs.node == .constant(0) { return RemoteBool(int: lhs.signBit) }
    if lhs.node == .constant(0) { return RemoteBool(int: rhs.positiveFlag) }
    return RemoteBool(int: lhs.orderedFlag(rhs, comparing: .smaller))
  }

  public static func > (lhs: RemoteInt, rhs: RemoteInt) -> RemoteBool {
    if let folded = foldedOrdering(lhs, rhs, { $0 > $1 }) { return folded }
    if rhs.node == .constant(0) { return RemoteBool(int: lhs.positiveFlag) }
    if lhs.node == .constant(0) { return RemoteBool(int: rhs.signBit) }
    return RemoteBool(int: lhs.orderedFlag(rhs, comparing: .larger))
  }

  public static func <= (lhs: RemoteInt, rhs: RemoteInt) -> RemoteBool { !(lhs > rhs) }
  public static func >= (lhs: RemoteInt, rhs: RemoteInt) -> RemoteBool { !(lhs < rhs) }

  /// The comparison when both are constants or one value (IntMathPeepholes.kt:369-381 at
  /// be1fd5a015b8: a strict comparison of a value with itself is false), else `nil`.
  private static func foldedOrdering(
    _ lhs: RemoteInt, _ rhs: RemoteInt, _ compare: (Int, Int) -> Bool
  ) -> RemoteBool? {
    if case .constant(let left) = lhs.node, case .constant(let right) = rhs.node {
      return RemoteBool(compare(left, right))
    }
    return lhs.node.isSameTree(as: rhs.node) ? RemoteBool(false) : nil
  }

  /// 1 when negative, else 0: the sign bit (IntRpnLowering.kt:573).
  private var signBit: RemoteInt {
    Self.fold(.unsignedShiftRight, self, RemoteInt(Self.signBitShift))
  }

  /// 1 when positive, else 0: `sign` is exact at `Int32.min`, where a difference would not be.
  private var positiveFlag: RemoteInt {
    Self.max(signum(), RemoteInt(0))
  }

  /// Which of `self < other` and `self > other` an ordered flag answers.
  private enum Direction { case smaller, larger }

  /// 1 when `self < other` (`.smaller`) or `self > other` (`.larger`), else 0: the smaller (larger)
  /// value differs from the duplicated operand exactly then (IntRpnLowering.kt:654-686). Only the
  /// duplicated operand is written once and read by its id; the other is inlined.
  private func orderedFlag(_ other: RemoteInt, comparing direction: Direction) -> RemoteInt {
    let isDuplicatingRight: Bool
    switch (node.isConstant, other.node.isConstant) {
    case (_, true): isDuplicatingRight = true
    case (true, false): isDuplicatingRight = false
    case (false, false): isDuplicatingRight = node.isCompound || !other.node.isCompound
    }
    let duplicated = isDuplicatingRight ? other.readOnceByID : readOnceByID
    let (left, right) = isDuplicatingRight ? (self, duplicated) : (duplicated, other)
    let extreme =
      switch (direction, isDuplicatingRight) {
      case (.smaller, true), (.larger, false): Self.min(left, right)
      case (.smaller, false), (.larger, true): Self.max(left, right)
      }
    return Self.fold(.xor, extreme, duplicated).signum().magnitude
  }

  /// A compound operand read twice is written once and read by its id (IntRpnLowering.kt:625-660).
  private var readOnceByID: RemoteInt {
    node.isCompound ? RemoteInt(node: .byID(node)) : self
  }

  fileprivate static func fold(_ operation: Operator, _ lhs: RemoteInt, _ rhs: RemoteInt)
    -> RemoteInt
  {
    if case .constant(let left) = lhs.node, case .constant(let right) = rhs.node,
      let result = operation.evaluate(left, right)
    {
      return RemoteInt(node: .constant(result))
    }
    return RemoteInt(node: .binary(operation, lhs.node, rhs.node))
  }
}

extension RemoteInt.Node {
  var isConstant: Bool {
    if case .constant = self { return true }
    return false
  }

  /// Whether this is an expression of several words, not a constant, variable or state read.
  var isCompound: Bool {
    switch self {
    case .unary, .binary: true
    case .constant, .variable, .state, .floatView, .byID: false
    }
  }
}

extension RemoteVariable where Value == Int {
  /// Compares the variable's live value: `selection == 2`.
  public static func == (lhs: Self, rhs: Int) -> RemoteBool { RemoteInt(lhs) == RemoteInt(rhs) }

  public static func != (lhs: Self, rhs: Int) -> RemoteBool { RemoteInt(lhs) != RemoteInt(rhs) }
  public static func < (lhs: Self, rhs: Int) -> RemoteBool { RemoteInt(lhs) < RemoteInt(rhs) }
  public static func <= (lhs: Self, rhs: Int) -> RemoteBool { RemoteInt(lhs) <= RemoteInt(rhs) }
  public static func > (lhs: Self, rhs: Int) -> RemoteBool { RemoteInt(lhs) > RemoteInt(rhs) }
  public static func >= (lhs: Self, rhs: Int) -> RemoteBool { RemoteInt(lhs) >= RemoteInt(rhs) }
}

/// A condition the player evaluates as it plays: a `RemoteVariable<Bool>`, a comparison of
/// integers or floats, or `!`, `&&` and `||` over those. It is an integer, 1 or 0, on the wire.
/// Readers of a condition are `RemoteIf`, `RemoteSwitch`, `visible(if:)` and
/// ``select(ifTrue:ifFalse:)``.
///
/// ```swift
/// let isOn = RemoteVariable("wifi", default: true)
/// RemoteText("Connected").visible(if: RemoteBool(isOn))
/// ```
///
/// A condition that folds to a constant (`a && !a`, `x != x`) no longer reads its variables, so a
/// variable nothing else reads is not declared and a host write to it returns false, as in
/// AndroidX.
public struct RemoteBool: Hashable, Sendable, ExpressibleByBooleanLiteral {
  let int: RemoteInt

  init(int: RemoteInt) { self.int = int }

  public init(_ value: Bool) { int = RemoteInt(value ? 1 : 0) }
  public init(booleanLiteral value: Bool) { self.init(value) }

  /// The variable's live value. Spec: an int read as a Bool is 0 = false, non-zero = true
  /// (RemoteBoolean.kt:214-224). AndroidX's raw read (:233-251, BooleanPeepholes.kt:43) makes a
  /// host 2 give both `b` and `!b` true, so the value is read as 0 or 1 here.
  public init(_ variable: RemoteVariable<Bool>) {
    int = RemoteInt(node: Self.hostSlot(variable)).signum().magnitude
  }

  /// The variable as the host writes it, the target of a write, never read as a condition.
  static func hostSlot(_ variable: RemoteVariable<Bool>) -> RemoteInt.Node {
    .variable(name: variable.name, declaration: .bool(variable.defaultValue))
  }

  /// `operand 1 XOR` (RemoteBoolean.kt:301-311); a second `!` cancels it (BooleanPeepholes.kt:163).
  public static prefix func ! (operand: RemoteBool) -> RemoteBool {
    if case .binary(.xor, let inner, .constant(Self.trueValue)) = operand.int.node {
      return RemoteBool(int: RemoteInt(node: inner))
    }
    return RemoteBool(int: RemoteInt.fold(.xor, operand.int, RemoteInt(Self.trueValue)))
  }

  /// `lhs rhs AND`; the folds are RemoteBoolean.kt:598-640 at be1fd5a015b8.
  public static func && (lhs: RemoteBool, rhs: RemoteBool) -> RemoteBool {
    if lhs.isConstant(false) || rhs.isConstant(false) || lhs.isComplement(of: rhs) { return false }
    if lhs.isConstant(true) || lhs.isSameCondition(as: rhs) { return rhs }
    if rhs.isConstant(true) { return lhs }
    return RemoteBool(int: RemoteInt.fold(.and, lhs.int, rhs.int))
  }

  /// `lhs rhs OR`; the folds are RemoteBoolean.kt:598-640 at be1fd5a015b8.
  public static func || (lhs: RemoteBool, rhs: RemoteBool) -> RemoteBool {
    if lhs.isConstant(true) || rhs.isConstant(true) || lhs.isComplement(of: rhs) { return true }
    if lhs.isConstant(false) || lhs.isSameCondition(as: rhs) { return rhs }
    if rhs.isConstant(false) { return lhs }
    return RemoteBool(int: RemoteInt.fold(.or, lhs.int, rhs.int))
  }

  /// A text that shows one of two texts, chosen by this condition.
  ///
  /// - Parameters:
  ///   - ifTrue: The text shown while this condition is true.
  ///   - ifFalse: The text shown otherwise.
  /// - Returns: A text that shows `ifTrue` while this condition is true and `ifFalse` otherwise,
  ///   updating when the condition or the shown text changes.
  public func select(ifTrue: RemoteString, ifFalse: RemoteString) -> RemoteString {
    if case .constant(let constant) = int.node { return constant != 0 ? ifTrue : ifFalse }
    if ifTrue.node.isSameTree(as: ifFalse.node) { return ifTrue }
    if case .binary(.xor, let inner, .constant(Self.trueValue)) = int.node {
      return RemoteBool(int: RemoteInt(node: inner)).select(ifTrue: ifFalse, ifFalse: ifTrue)
    }
    return RemoteString(
      node: .select(condition: int.node, ifTrue: ifTrue.node, ifFalse: ifFalse.node))
  }

  private static let trueValue = 1

  private func isConstant(_ value: Bool) -> Bool {
    int.node == .constant(value ? Self.trueValue : 0)
  }

  private func isComplement(of other: RemoteBool) -> Bool {
    (!self).isSameCondition(as: other) || (!other).isSameCondition(as: self)
  }

  private func isSameCondition(as other: RemoteBool) -> Bool {
    int.node.isSameTree(as: other.int.node)
  }
}

extension RemoteVariable where Value == Bool {
  /// The variable's live value, negated: `!isOn`.
  public static prefix func ! (operand: Self) -> RemoteBool { !RemoteBool(operand) }

  /// A text chosen by the variable's live value; see ``RemoteBool/select(ifTrue:ifFalse:)``.
  public func select(ifTrue: RemoteString, ifFalse: RemoteString) -> RemoteString {
    RemoteBool(self).select(ifTrue: ifTrue, ifFalse: ifFalse)
  }
}

/// A value the player supplies as it plays: the clock, the calendar, the display.
public enum RemoteSystemValue: Hashable, Sendable {
  /// The hour of the day, 0 to 23.
  case hour
  /// Minutes since midnight: `hour * 60 + minute`.
  case minuteOfDay
  /// Seconds within the hour, whole: `minute * 60 + second`.
  case secondOfHour
  /// Seconds within the hour, with the fraction, for smooth motion.
  case continuousSecondOfHour
  /// The day of the month, 1 to 31.
  case dayOfMonth
  /// The month, 1 to 12.
  case month
  /// The ISO day of the week, 1 (Monday) to 7 (Sunday).
  case weekday
  /// Seconds since the document started playing.
  case animationTime
  /// The width and height of the window the document plays in, in pixels.
  case windowWidth, windowHeight

  /// Whether the player writes the host's own clock into the value with no finiteness check: the
  /// animation time, and the continuous second when there is no wall clock.
  static func readsHostClock(_ id: Int32) -> Bool {
    id == animationTime.id || id == continuousSecondOfHour.id
  }

  var id: Int32 {
    switch self {
    case .hour: RemoteContextIds.idTimeInHr
    case .minuteOfDay: RemoteContextIds.idTimeInMin
    case .secondOfHour: RemoteContextIds.idTimeInSec
    case .continuousSecondOfHour: RemoteContextIds.idContinuousSec
    case .dayOfMonth: RemoteContextIds.idDayOfMonth
    case .month: RemoteContextIds.idCalendarMonth
    case .weekday: RemoteContextIds.idWeekDay
    case .animationTime: RemoteContextIds.idAnimationTime
    case .windowWidth: RemoteContextIds.idWindowWidth
    case .windowHeight: RemoteContextIds.idWindowHeight
    }
  }
}

extension RemoteFloat {
  /// A value the player supplies, live: `RemoteFloat(.hour)`.
  public init(_ value: RemoteSystemValue) { self.init(node: .system(value.id)) }

  /// `value` as a float, live: to format an integer, or use it in float arithmetic. The players
  /// keep every integer as a float as well, so this reads that float rather than converting. A
  /// float holds integers exactly up to 2^24 (16,777,216).
  public init(_ value: RemoteInt) {
    if case .constant(let constant) = value.node {
      self.init(Float(constant))
    } else {
      self.init(node: .integerView(value.node))
    }
  }
}
