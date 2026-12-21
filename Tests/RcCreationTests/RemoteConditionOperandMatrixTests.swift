import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

@testable import RcCreation

/// Every operator over every kind of operand on both sides encodes and shows the spec value.
/// The canvas size is no operand (the writer refuses it outside a canvas); an Int constant beyond
/// Int32 paired with a non-constant is refused with `integerOutOfRange`, as `main` refuses it.
@Suite struct RemoteConditionOperandMatrixTests {
  private static let intVariable = RemoteVariable("matrixInt", default: 0)
  private static let floatVariable = RemoteVariable("matrixFloat", default: 0.0)
  private static let boolVariable = RemoteVariable("matrixBool", default: false)

  /// 1970-01-01T00:00:00 UTC, a Thursday: the calendar the time-fed values read.
  private static let wallClock = NativeSwiftWallClock(epochMillis: 0)
  private static let isoThursday: Float = 4

  /// A product whose value is beyond Int32 (2_500_000_000 > 2_147_483_647).
  private static let beyondInt32Factor: Int64 = 50_000
  private static let beyondInt32 = beyondInt32Factor * beyondInt32Factor
  private static let beyondInt32Neighbour = beyondInt32 + 1
  /// That product in 32 bits, as AndroidX's Kotlin `Int` and both players hold it.
  private static let productWrappedToInt32: Int64 = -1_794_967_296
  /// Creation folds a constant product in `Int`: beyond Int32 on 64 bits, wrapped on a 32-bit `Int`.
  private static let productIsFoldedIn64Bits = Int.bitWidth > Int32.bitWidth

  private static let hostInts = [-1, 7]
  private static let hostFloats: [Float] = [-1, 1000]
  private static let smallInt = 3

  /// Two operands, the left and the right of an operator.
  struct Sides<Operand: Sendable>: CustomTestStringConvertible, Sendable {
    let left: Operand
    let right: Operand
    let name: String
    var testDescription: String { name }
  }

  /// Every ordered pair of `operands`, a name of each included.
  private static func allSides<Operand: Sendable>(
    of operands: [Operand], named name: @Sendable (Operand) -> String
  ) -> [Sides<Operand>] {
    operands.flatMap { left in
      operands.map { Sides(left: left, right: $0, name: "\(name(left)), \(name($0))") }
    }
  }

  // MARK: Int

  struct IntOperand: CustomTestStringConvertible, Sendable {
    let name: String
    let make: @Sendable () -> RemoteInt
    /// The operand's value for a host Int.
    let operandValue: @Sendable (Int) -> Int64
    var isConstant = false
    var isBeyondInt32 = false
    /// A constant that creation folds in 64 bits where AndroidX folds it in 32.
    var isFoldedIn64Bits = false
    var testDescription: String { name }
  }

  private static let intOperands: [IntOperand] = allIntOperands.filter {
    // An Int beyond Int32 does not exist on a 32-bit platform.
    !$0.isBeyondInt32 || Int(exactly: beyondInt32) != nil
  }

  private static let allIntOperands: [IntOperand] = [
    IntOperand(
      name: "constant", make: { RemoteInt(smallInt) }, operandValue: { _ in Int64(smallInt) },
      isConstant: true),
    IntOperand(
      name: "negative constant", make: { RemoteInt(-1) }, operandValue: { _ in -1 },
      isConstant: true),
    IntOperand(
      name: "product beyond Int32",
      make: {
        RemoteInt(Int(clamping: beyondInt32Factor)) * RemoteInt(Int(clamping: beyondInt32Factor))
      },
      operandValue: { _ in productWrappedToInt32 }, isConstant: true,
      isFoldedIn64Bits: productIsFoldedIn64Bits),
    IntOperand(
      name: "constant beyond Int32", make: { RemoteInt(Int(clamping: beyondInt32Neighbour)) },
      operandValue: { _ in beyondInt32Neighbour }, isConstant: true, isBeyondInt32: true),
    IntOperand(
      name: "host variable", make: { RemoteInt(intVariable) }, operandValue: { Int64($0) }),
    IntOperand(
      name: "compound", make: { RemoteInt(intVariable) * 2 + 1 },
      operandValue: { Int64($0) * 2 + 1 }),
  ]

  struct IntRule: CustomTestStringConvertible, Sendable {
    let name: String
    let build: @Sendable (RemoteInt, RemoteInt) -> RemoteBool
    let holds: @Sendable (Int64, Int64) -> Bool
    var testDescription: String { name }
  }

  private static let intRules: [IntRule] = [
    IntRule(name: "<", build: { $0 < $1 }, holds: { $0 < $1 }),
    IntRule(name: "<=", build: { $0 <= $1 }, holds: { $0 <= $1 }),
    IntRule(name: ">", build: { $0 > $1 }, holds: { $0 > $1 }),
    IntRule(name: ">=", build: { $0 >= $1 }, holds: { $0 >= $1 }),
    IntRule(name: "==", build: { $0 == $1 }, holds: { $0 == $1 }),
    IntRule(name: "!=", build: { $0 != $1 }, holds: { $0 != $1 }),
  ]

  @Test(arguments: intRules, allSides(of: intOperands, named: { $0.name }))
  func intComparisonOfAnyTwoOperandsEncodesAndIsExact(
    rule: IntRule, sides: Sides<IntOperand>
  ) throws {
    let (left, right) = (sides.left, sides.right)
    let condition = rule.build(left.make(), right.make())
    // The product is refused beside a non-constant, where AndroidX wraps it and encodes.
    let isRefusedProduct =
      (left.isFoldedIn64Bits && !right.isConstant) || (right.isFoldedIn64Bits && !left.isConstant)
    if let refusedValue = refusedConstant(left, right) {
      #expect(throws: RemoteEncodingError.integerOutOfRange(refusedValue)) {
        try Hosted(showing: condition)
      }
      return
    }
    if isRefusedProduct {
      try withKnownIssue("creation folds Int constants in 64 bits; tracked separately") {
        let hosted = try Hosted(showing: condition)
        for hostInt in Self.hostInts {
          try hosted.write(.integer(Self.intVariable.name, hostInt))
          let expected = holds(rule, left, right, hostInt: hostInt, wrapsTo32Bits: true)
          #expect(try hosted.shown() == hosted.texts(whenTrue: expected))
        }
      } matching: { issue in
        issue.error as? RemoteEncodingError == .integerOutOfRange(Int(Self.beyondInt32))
      }
      return
    }
    let hosted = try Hosted(showing: condition)

    for hostInt in Self.hostInts {
      try hosted.write(.integer(Self.intVariable.name, hostInt))
      let shown = try hosted.shown()
      let androidxExpected = holds(rule, left, right, hostInt: hostInt, wrapsTo32Bits: true)
      let isFoldedDifferently =
        androidxExpected != holds(rule, left, right, hostInt: hostInt, wrapsTo32Bits: false)
      let label = "\(left.name) \(rule.name) \(right.name) with host \(hostInt)"
      if isFoldedDifferently {
        withKnownIssue("creation folds Int constants in 64 bits; tracked separately") {
          #expect(shown == hosted.texts(whenTrue: androidxExpected), Comment(rawValue: label))
        }
      } else {
        #expect(shown == hosted.texts(whenTrue: androidxExpected), Comment(rawValue: label))
      }
    }
  }

  /// The rule over the operands' values; a folded product is wrapped to 32 bits or kept in 64.
  private func holds(
    _ rule: IntRule, _ left: IntOperand, _ right: IntOperand, hostInt: Int, wrapsTo32Bits: Bool
  ) -> Bool {
    func value(_ operand: IntOperand) -> Int64 {
      operand.isFoldedIn64Bits && !wrapsTo32Bits ? Self.beyondInt32 : operand.operandValue(hostInt)
    }
    return rule.holds(value(left), value(right))
  }

  /// The value of a constant beyond Int32 that sits beside a non-constant, which is refused.
  private func refusedConstant(_ left: IntOperand, _ right: IntOperand) -> Int? {
    if left.isBeyondInt32 && !right.isConstant {
      Int(clamping: left.operandValue(0))
    } else if right.isBeyondInt32 && !left.isConstant {
      Int(clamping: right.operandValue(0))
    } else {
      nil
    }
  }

  // MARK: Float

  struct FloatOperand: CustomTestStringConvertible, Sendable {
    let name: String
    let make: @Sendable () -> RemoteFloat
    /// The operand's value for the host Int and Float, with the host's time NaN and the wall
    /// clock above; the window size reads 0, as the Swift player supplies none.
    let operandValue: @Sendable (_ hostInt: Int, _ hostFloat: Float) -> Float
    var testDescription: String { name }
  }

  private static func constant(_ name: String, _ literal: Float) -> FloatOperand {
    FloatOperand(
      name: name, make: { RemoteFloat(Double(literal)) }, operandValue: { _, _ in literal })
  }

  private static func system(_ name: String, _ systemValue: RemoteSystemValue, _ read: Float)
    -> FloatOperand
  {
    FloatOperand(name: name, make: { RemoteFloat(systemValue) }, operandValue: { _, _ in read })
  }

  private static let floatOperands: [FloatOperand] = [
    constant("finite constant", 0.5), constant("NaN", .nan), constant("+infinity", .infinity),
    constant("-infinity", -.infinity), constant("greatest finite", .greatestFiniteMagnitude),
    constant("-greatest finite", -.greatestFiniteMagnitude),
    FloatOperand(
      name: "host variable", make: { RemoteFloat(floatVariable) }, operandValue: { _, host in host }
    ),
    FloatOperand(
      name: "compound", make: { RemoteFloat(floatVariable) + 1 },
      operandValue: { _, host in host + 1 }),
    FloatOperand(
      name: "integer view", make: { RemoteFloat(RemoteInt(intVariable)) },
      operandValue: { hostInt, _ in Float(hostInt) }),
    system("animation time", .animationTime, .nan),
    system("continuous second", .continuousSecondOfHour, 0),
    system("hour", .hour, 0), system("minute of day", .minuteOfDay, 0),
    system("second of hour", .secondOfHour, 0), system("day of month", .dayOfMonth, 1),
    system("month", .month, 1), system("weekday", .weekday, isoThursday),
    system("window width", .windowWidth, 0), system("window height", .windowHeight, 0),
  ]

  struct FloatRule: CustomTestStringConvertible, Sendable {
    let name: String
    let build: @Sendable (RemoteFloat, RemoteFloat) -> RemoteBool
    let holds: @Sendable (Float, Float) -> Bool
    var testDescription: String { name }
  }

  private static let floatRules: [FloatRule] = [
    FloatRule(name: "<", build: { $0 < $1 }, holds: { $0 < $1 }),
    FloatRule(name: "<=", build: { $0 <= $1 }, holds: { $0 <= $1 }),
    FloatRule(name: ">", build: { $0 > $1 }, holds: { $0 > $1 }),
    FloatRule(name: ">=", build: { $0 >= $1 }, holds: { $0 >= $1 }),
  ]

  @Test(arguments: floatRules, allSides(of: floatOperands, named: { $0.name }))
  func floatComparisonOfAnyTwoOperandsEncodesAndFollowsIEEE(
    rule: FloatRule, sides: Sides<FloatOperand>
  ) throws {
    let (left, right) = (sides.left, sides.right)
    let hosted = try Hosted(showing: rule.build(left.make(), right.make()))

    for hostFloat in Self.hostFloats {
      let hostInt = Self.hostInts[1]
      try hosted.write(.float(Self.floatVariable.name, hostFloat))
      try hosted.write(.integer(Self.intVariable.name, hostInt))
      let leftValue = left.operandValue(hostInt, hostFloat)
      let rightValue = right.operandValue(hostInt, hostFloat)
      #expect(
        try hosted.shown(timeSeconds: .nan, wallClock: Self.wallClock)
          == hosted.texts(whenTrue: rule.holds(leftValue, rightValue)),
        "\(left.name) \(rule.name) \(right.name) with host \(hostFloat)")
    }
  }

  // MARK: Bool

  struct BoolOperand: CustomTestStringConvertible, Sendable {
    let name: String
    let make: @Sendable () -> RemoteBool
    let operandValue: @Sendable (Bool) -> Bool
    var testDescription: String { name }
  }

  private static let boolOperands: [BoolOperand] = allBoolOperands.filter {
    // Its folded product is beyond Int32, which a 32-bit platform cannot hold.
    $0.name != "folded comparison" || Int(exactly: beyondInt32) != nil
  }

  private static let allBoolOperands: [BoolOperand] = [
    BoolOperand(name: "true", make: { RemoteBool(true) }, operandValue: { _ in true }),
    BoolOperand(name: "false", make: { RemoteBool(false) }, operandValue: { _ in false }),
    BoolOperand(name: "host variable", make: { RemoteBool(boolVariable) }, operandValue: { $0 }),
    BoolOperand(
      name: "folded comparison",
      make: {
        RemoteInt(Int(clamping: beyondInt32Factor)) * RemoteInt(Int(clamping: beyondInt32Factor))
          != RemoteInt(1)
      },
      operandValue: { _ in productWrappedToInt32 != 1 }),
    BoolOperand(
      name: "negated variable", make: { !RemoteBool(boolVariable) }, operandValue: { !$0 }),
    BoolOperand(
      name: "float comparison",
      make: { RemoteFloat(.animationTime) <= RemoteFloat(floatVariable) },
      operandValue: { _ in false }),
  ]

  struct BoolRule: CustomTestStringConvertible, Sendable {
    let name: String
    let build: @Sendable (RemoteBool, RemoteBool) -> RemoteBool
    let holds: @Sendable (Bool, Bool) -> Bool
    var testDescription: String { name }
  }

  private static let boolRules: [BoolRule] = [
    BoolRule(name: "!", build: { left, _ in !left }, holds: { left, _ in !left }),
    BoolRule(name: "&&", build: { $0 && $1 }, holds: { $0 && $1 }),
    BoolRule(name: "||", build: { $0 || $1 }, holds: { $0 || $1 }),
  ]

  @Test(arguments: boolRules, allSides(of: boolOperands, named: { $0.name }))
  func boolOperatorOfAnyTwoOperandsEncodesAndIsExact(
    rule: BoolRule, sides: Sides<BoolOperand>
  ) throws {
    let (left, right) = (sides.left, sides.right)
    let hosted = try Hosted(showing: rule.build(left.make(), right.make()))

    for hostBool in [false, true] {
      try hosted.write(.integer(Self.boolVariable.name, hostBool ? 1 : 0))
      try hosted.write(.float(Self.floatVariable.name, Self.hostFloats[1]))
      #expect(
        try hosted.shown(timeSeconds: .nan)
          == hosted.texts(
            whenTrue: rule.holds(left.operandValue(hostBool), right.operandValue(hostBool))),
        "\(left.name) \(rule.name) \(right.name) with host \(hostBool)")
    }
  }

  // MARK: Host

  private enum HostWrite {
    case integer(String, Int)
    case float(String, Float)
  }

  /// A document showing the condition through `RemoteIf`, `RemoteSwitch` and `visible(if:)`,
  /// played natively.
  private struct Hosted {
    /// The side of the square canvas the condition is shown on.
    private let canvasSide = 200.0

    let player: NativeSwiftDocumentSession
    let declaredNames: Set<String>

    init(showing condition: RemoteBool) throws {
      let document = RemoteDocument(
        width: canvasSide,
        height: canvasSide
      ) {
        RemoteVStack {
          RemoteIf(condition) {
            RemoteText("if")
          } else: {
            RemoteText("ifNot")
          }
          RemoteSwitch(condition) { isTrue in
            if isTrue { RemoteText("switch") } else { RemoteText("switchNot") }
          }
          RemoteText("visible").visible(if: condition)
        }
      }
      let encoded = try document.encode()
      player = try NativeSwiftDocumentSession.open(data: Data(encoded))
      declaredNames = try DeclaredVariableNames.names(in: encoded)
    }

    /// A write to a name the document declares must be accepted; a name a fold removed is not
    /// declared, so nothing is written.
    func write(_ write: HostWrite) throws {
      switch write {
      case .integer(let name, let written) where declaredNames.contains(name):
        #expect(player.setInteger(written, for: name), "\(name) = \(written)")
      case .float(let name, let written) where declaredNames.contains(name):
        #expect(player.setFloat(written, for: name), "\(name) = \(written)")
      default: break
      }
    }

    func shown(timeSeconds: Double = 0, wallClock: NativeSwiftWallClock? = nil) throws -> [String] {
      try player.shownTexts(timeSeconds: timeSeconds, wallClock: wallClock)
    }

    /// The texts every reader of the condition shows: all agree with the rule.
    func texts(whenTrue holds: Bool) -> [String] {
      holds ? ["if", "switch", "visible"] : ["ifNot", "switchNot"]
    }
  }
}
