import Foundation
import RcCreationTestSupport
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// Spec at AndroidX be1fd5a015b8: `RemoteBoolean.kt` 214-224 (0 is false, non-zero true) and
/// `IntRpnLowering.kt` 625-660 (a duplicated operand is read by id).
@Suite struct RemoteConditionOperandTests {
  private static let canvasSize = 100.0

  /// The side of each condition marker, and the size of the button that toggles.
  private static let markerSide = RemoteFloat(10)  // lint-ok: R13 size
  private static let buttonWidth = RemoteFloat(40)  // lint-ok: R13 size
  private static let buttonHeight = RemoteFloat(20)  // lint-ok: R13 size

  private func components(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    node.children.flatMap { child in child.kind == .content ? components(child) : [child] }
  }

  private func visibilities(of session: NativeSwiftDocumentSession, count: Int) throws -> [Int?] {
    let stack = try #require(components(try session.snapshot().root).first)
    return components(stack).prefix(count).map(\.visibility)
  }

  private func tap(_ session: NativeSwiftDocumentSession) throws {
    let stack = try #require(components(try session.snapshot().root).first)
    let button = try #require(components(stack).last)
    _ = try session.click(componentID: button.componentID, timeSeconds: 0)
  }

  // MARK: Toggle of a host Bool

  /// Host Ints written to a Bool: 0 is false, every non-zero value is true (RemoteBoolean.kt:214-224).
  private static let isOnHostInts = [0, 1, 2, -1, Int(Int32.min), Int(Int32.max)]

  @Test(arguments: isOnHostInts)
  func toggleMakesAFalseBoolTrueAndAnyNonZeroBoolFalse(host: Int) throws {
    let isOn = RemoteVariable("isOn", default: false)
    let document = RemoteDocument(width: Self.canvasSize, height: Self.canvasSize) {
      RemoteVStack {
        RemoteColor.green.frame(width: Self.markerSide, height: Self.markerSide)
          .visible(if: RemoteBool(isOn))
        RemoteColor.red.frame(width: Self.markerSide, height: Self.markerSide).visible(if: !isOn)
        RemoteColor.blue.frame(width: Self.buttonWidth, height: Self.buttonHeight)
          .onTapGesture(.toggle(isOn))
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
    #expect(session.setInteger(host, for: isOn.name))

    try tap(session)

    let expectsOn = host == 0
    #expect(
      try visibilities(of: session, count: 2)
        == (expectsOn
          ? [NativeSwiftVisibility.visible, NativeSwiftVisibility.gone]
          : [NativeSwiftVisibility.gone, NativeSwiftVisibility.visible]))
  }

  // MARK: A view's own Bool state

  #if RemoteState
    private struct StateConditions: RemoteView {
      @RemoteState private var isOn = false
      let flag: RemoteVariable<Bool>

      var body: some RemoteView {
        RemoteVStack {
          RemoteColor.green.frame(
            width: RemoteConditionOperandTests.markerSide,
            height: RemoteConditionOperandTests.markerSide
          ).visible(if: isOn)
          RemoteColor.red.frame(
            width: RemoteConditionOperandTests.markerSide,
            height: RemoteConditionOperandTests.markerSide
          ).visible(if: !isOn)
          RemoteColor.orange.frame(
            width: RemoteConditionOperandTests.markerSide,
            height: RemoteConditionOperandTests.markerSide
          ).visible(
            if: isOn && RemoteBool(flag))
          RemoteColor.purple.frame(
            width: RemoteConditionOperandTests.markerSide,
            height: RemoteConditionOperandTests.markerSide
          ).visible(
            if: isOn || RemoteBool(flag))
          RemoteColor.blue.frame(
            width: RemoteConditionOperandTests.buttonWidth,
            height: RemoteConditionOperandTests.buttonHeight
          )
          .onTapGesture($isOn.toggle())
        }
      }
    }

    @Test func aStateBoolsNotAndOrGiveTheLogicalValues() throws {
      let flag = RemoteVariable("flag", default: false)
      let document = RemoteDocument(width: Self.canvasSize, height: Self.canvasSize) {
        StateConditions(flag: flag)
      }
      let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
      let (visible, gone) = (NativeSwiftVisibility.visible, NativeSwiftVisibility.gone)

      #expect(try visibilities(of: session, count: 4) == [gone, visible, gone, gone])
      try tap(session)
      #expect(try visibilities(of: session, count: 4) == [visible, gone, gone, visible])
      #expect(session.setInteger(1, for: flag.name))
      #expect(try visibilities(of: session, count: 4) == [visible, gone, visible, visible])
      try tap(session)
      #expect(try visibilities(of: session, count: 4) == [gone, visible, gone, visible])
    }

    /// A state seeded from an Int comparison is folded at load time: each seed below runs one of
    /// the load-time operators (`unsignedShiftRight`, `xor`, the id read).
    private struct SeededConditions: RemoteView {
      @RemoteState private var isNegative =
        RemoteInt(RemoteVariable("low", default: Int(Int32.min))) < 0
      @RemoteState private var isNotNegative =
        !(RemoteInt(RemoteVariable("low", default: Int(Int32.min))) < 0)
      @RemoteState private var isPositive =
        RemoteInt(RemoteVariable("low", default: Int(Int32.min))) > 0
      @RemoteState private var isBelowCompound =
        RemoteInt(RemoteVariable("high", default: Int(Int32.max))) * 1 + 0
        < RemoteInt(RemoteVariable("low", default: Int(Int32.min))) * 1 + 0
      @RemoteState private var isLeftCompoundBelow =
        RemoteInt(RemoteVariable("low", default: Int(Int32.min))) * 1 + 0
        < RemoteInt(RemoteVariable("high", default: Int(Int32.max))) * 1 + 0

      var body: some RemoteView {
        RemoteVStack {
          RemoteColor.green.frame(
            width: RemoteConditionOperandTests.markerSide,
            height: RemoteConditionOperandTests.markerSide
          ).visible(if: isNegative)
          RemoteColor.red.frame(
            width: RemoteConditionOperandTests.markerSide,
            height: RemoteConditionOperandTests.markerSide
          ).visible(if: isNotNegative)
          RemoteColor.blue.frame(
            width: RemoteConditionOperandTests.markerSide,
            height: RemoteConditionOperandTests.markerSide
          ).visible(if: isPositive)
          RemoteColor.orange.frame(
            width: RemoteConditionOperandTests.markerSide,
            height: RemoteConditionOperandTests.markerSide
          )
          .visible(if: isBelowCompound)
          RemoteColor.purple.frame(
            width: RemoteConditionOperandTests.markerSide,
            height: RemoteConditionOperandTests.markerSide
          )
          .visible(if: isLeftCompoundBelow)
        }
      }
    }

    @Test func aStateSeededFromAnIntComparisonHoldsTheExactResult() throws {
      let document = RemoteDocument(width: Self.canvasSize, height: Self.canvasSize) {
        SeededConditions()
      }
      let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
      let (visible, gone) = (NativeSwiftVisibility.visible, NativeSwiftVisibility.gone)

      // Int32.min < 0; not (Int32.min < 0); Int32.min > 0; Int32.max < Int32.min; Int32.min < Int32.max.
      #expect(try visibilities(of: session, count: 5) == [visible, gone, gone, gone, visible])
    }
  #endif

  // MARK: A compound operand is written once

  private let intX = RemoteVariable("intX", default: 0)
  private let intA = RemoteVariable("intA", default: 0)
  private let intB = RemoteVariable("intB", default: 0)
  private let intC = RemoteVariable("intC", default: 0)
  private let intD = RemoteVariable("intD", default: 0)
  private let intE = RemoteVariable("intE", default: 0)
  private let intF = RemoteVariable("intF", default: 0)

  /// `intA * intB + intC`: a compound operand, whose value is `intA` when `intB` is 1 and `intC` 0.
  private var compound: RemoteInt { RemoteInt(intA) * RemoteInt(intB) + RemoteInt(intC) }
  /// `intD * intE + intF`, a second compound operand.
  private var otherCompound: RemoteInt { RemoteInt(intD) * RemoteInt(intE) + RemoteInt(intF) }

  /// Writes that make `compound` (and `otherCompound`) evaluate to the given Ints.
  private func writes(compound compoundValue: Int, otherCompound otherValue: Int = 0) -> [(
    String, Int
  )] {
    [
      (intA.name, compoundValue), (intB.name, 1), (intC.name, 0),
      (intD.name, otherValue), (intE.name, 1), (intF.name, 0),
    ]
  }

  /// How many integer expressions the document writes.
  private func integerExpressionCount(in document: RemoteDocument) throws -> Int {
    try WireDocument.load(from: document.encode()).operations.count { operation in
      if case .integerExpression = operation { true } else { false }
    }
  }

  private func document(showing condition: RemoteBool) -> RemoteDocument {
    RemoteDocument(width: Self.canvasSize, height: Self.canvasSize) {
      RemoteVStack {
        RemoteColor.green.frame(width: Self.markerSide, height: Self.markerSide)
          .visible(if: condition)
      }
    }
  }

  private func isShown(
    _ condition: RemoteBool, writing hostWrites: [(String, Int)]
  ) throws -> Bool {
    let document = document(showing: condition)
    let declaredNames = try DeclaredVariableNames.names(in: document.encode())
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
    for (name, hostValue) in hostWrites where declaredNames.contains(name) {
      #expect(session.setInteger(hostValue, for: name))
    }
    return try visibilities(of: session, count: 1) == [NativeSwiftVisibility.visible]
  }

  /// The ordered comparisons with the value each has on exact integers.
  struct OrderedRule: CustomTestStringConvertible {
    let name: String
    let build: @Sendable (RemoteInt, RemoteInt) -> RemoteBool
    let holds: @Sendable (Int, Int) -> Bool
    var testDescription: String { name }
  }

  private static let orderedRules = [
    OrderedRule(name: "<", build: { $0 < $1 }, holds: { $0 < $1 }),
    OrderedRule(name: ">", build: { $0 > $1 }, holds: { $0 > $1 }),
    OrderedRule(name: "<=", build: { $0 <= $1 }, holds: { $0 <= $1 }),
    OrderedRule(name: ">=", build: { $0 >= $1 }, holds: { $0 >= $1 }),
  ]

  /// Int32 values at the edges where a difference overflows, and their neighbours.
  private static let int32Edges = [
    Int(Int32.min), Int(Int32.min) + 1, -1, 0, 1, Int(Int32.max) - 1, Int(Int32.max),
  ]

  @Test(arguments: orderedRules)
  func aCompoundOnTheRightComparesExactlyAndIsWrittenOnce(rule: OrderedRule) throws {
    let condition = rule.build(RemoteInt(intX), compound)

    #expect(try integerExpressionCount(in: document(showing: condition)) == 1)
    for hostX in Self.int32Edges {
      for compoundValue in Self.int32Edges {
        let shown = try isShown(
          condition, writing: writes(compound: compoundValue) + [(intX.name, hostX)])
        #expect(shown == rule.holds(hostX, compoundValue), "x=\(hostX) compound=\(compoundValue)")
      }
    }
  }

  @Test(arguments: orderedRules)
  func aCompoundOnTheLeftComparesExactlyAndIsWrittenOnce(rule: OrderedRule) throws {
    let condition = rule.build(compound, RemoteInt(intX))

    #expect(try integerExpressionCount(in: document(showing: condition)) == 1)
    for compoundValue in Self.int32Edges {
      for hostX in Self.int32Edges {
        let shown = try isShown(
          condition, writing: writes(compound: compoundValue) + [(intX.name, hostX)])
        #expect(shown == rule.holds(compoundValue, hostX), "compound=\(compoundValue) x=\(hostX)")
      }
    }
  }

  @Test(arguments: orderedRules)
  func aConstantAgainstACompoundComparesExactlyAndIsWrittenOnce(rule: OrderedRule) throws {
    for constant in Self.int32Edges {
      let condition = rule.build(RemoteInt(constant), compound)

      #expect(try integerExpressionCount(in: document(showing: condition)) == 1)
      for compoundValue in Self.int32Edges {
        let shown = try isShown(condition, writing: writes(compound: compoundValue))
        #expect(
          shown == rule.holds(constant, compoundValue), "\(constant) \(rule.name) \(compoundValue)")
      }
    }
  }

  @Test(arguments: orderedRules)
  func twoCompoundsCompareExactlyAndOneIsWrittenOnce(rule: OrderedRule) throws {
    let condition = rule.build(compound, otherCompound)

    // The compound read twice is its own expression; the other is inlined.
    #expect(try integerExpressionCount(in: document(showing: condition)) == 2)
    for left in Self.int32Edges {
      for right in Self.int32Edges {
        let shown = try isShown(condition, writing: writes(compound: left, otherCompound: right))
        #expect(shown == rule.holds(left, right), "\(left) \(rule.name) \(right)")
      }
    }
  }

  /// How many times the operator `word` appears in the integer expressions the document writes.
  private func integerOperatorCount(_ word: Int32, in document: RemoteDocument) throws -> Int {
    try WireDocument.load(from: document.encode()).operations.reduce(0) { count, operation in
      guard case .integerExpression(let expression) = operation else { return count }
      let operators = zip(expression.values, 0...).filter { value, index in
        expression.mask & (Int32(1) << Int32(index)) != 0 && value == word
      }
      return count + operators.count
    }
  }

  @Test(arguments: [true, false])
  func aComparisonWithZeroOnTheSideOfXIsSignAndMaxWithoutXorOrMin(isZeroOnTheLeft: Bool) throws {
    let condition = isZeroOnTheLeft ? RemoteInt(0) < RemoteInt(intX) : RemoteInt(intX) > 0
    let document = document(showing: condition)

    #expect(try integerOperatorCount(IntegerExpressionOperator.iSign, in: document) == 1)
    #expect(try integerOperatorCount(IntegerExpressionOperator.iMax, in: document) == 1)
    #expect(try integerOperatorCount(IntegerExpressionOperator.iXor, in: document) == 0)
    #expect(try integerOperatorCount(IntegerExpressionOperator.iMin, in: document) == 0)
  }

  @Test(arguments: [true, false])
  func aComparisonWithZeroIsExactAtTheInt32Edges(isZeroOnTheLeft: Bool) throws {
    let condition = isZeroOnTheLeft ? RemoteInt(0) < RemoteInt(intX) : RemoteInt(intX) > 0
    for hostX in Self.int32Edges {
      #expect(try isShown(condition, writing: [(intX.name, hostX)]) == (hostX > 0), "x=\(hostX)")
    }
  }

  // MARK: Int equality bytes (IntRpnLowering.kt:811-846 at be1fd5a015b8)

  /// A word of an integer expression, as the player reads it.
  enum Word: Equatable {
    case operation(Int32)
    case constant(Int32)
    case reference
  }

  /// `visible(if:)` adds the condition to `gone` (0), RemoteComponentVisibility.swift:42.
  private static let visibilityLift: [Word] = [
    .constant(0), .operation(IntegerExpressionOperator.iAdd),
  ]

  /// The words of the one integer expression the document writes for `condition`, without the
  /// lift that `visible(if:)` appends.
  private func integerExpressionWords(of condition: RemoteBool) throws -> [Word] {
    let expressions = try WireDocument.load(from: document(showing: condition).encode()).operations
      .compactMap { operation -> IntegerExpression? in
        if case .integerExpression(let expression) = operation { expression } else { nil }
      }
    let expression = try #require(expressions.first)
    #expect(expressions.count == 1)
    let words: [Word] = zip(expression.values, 0...).map { value, index in
      guard expression.mask & (Int32(1) << Int32(index)) != 0 else { return .constant(value) }
      return IntegerExpressionOperator.isOperatorCode(value) ? .operation(value) : .reference
    }
    #expect(words.suffix(Self.visibilityLift.count) == Self.visibilityLift[...])
    return Array(words.dropLast(Self.visibilityLift.count))
  }

  private static let xor = Word.operation(IntegerExpressionOperator.iXor)
  private static let sign = Word.operation(IntegerExpressionOperator.iSign)
  private static let absolute = Word.operation(IntegerExpressionOperator.iAbs)
  private static let one = Word.constant(1)

  /// `a b XOR SIGN ABS`: 1 when the operands differ.
  private static let xorDifference: [Word] = [.reference, .reference, xor, sign, absolute]
  /// `x SIGN ABS`: a 0 operand drops the XOR.
  private static let signMagnitude: [Word] = [.reference, sign, absolute]

  private var intY: RemoteInt { RemoteInt(intB) }

  @Test func notEqualIsTheMagnitudeOfTheSignOfTheXor() throws {
    #expect(try integerExpressionWords(of: RemoteInt(intX) != intY) == Self.xorDifference)
  }

  @Test func equalIsNotEqualXoredWithOne() throws {
    #expect(
      try integerExpressionWords(of: RemoteInt(intX) == intY)
        == Self.xorDifference + [Self.one, Self.xor])
  }

  @Test func theNegationOfEqualIsNotEqualAndTheReverse() throws {
    #expect(try integerExpressionWords(of: !(RemoteInt(intX) == intY)) == Self.xorDifference)
    #expect(
      try integerExpressionWords(of: !(RemoteInt(intX) != intY))
        == Self.xorDifference + [Self.one, Self.xor])
  }

  @Test(arguments: [true, false])
  func aComparisonOfEqualityWithZeroDropsTheXor(isZeroOnTheLeft: Bool) throws {
    let (zero, value) = (RemoteInt(0), RemoteInt(intX))
    let notEqual = isZeroOnTheLeft ? zero != value : value != zero
    let equal = isZeroOnTheLeft ? zero == value : value == zero

    #expect(try integerExpressionWords(of: notEqual) == Self.signMagnitude)
    #expect(try integerExpressionWords(of: equal) == Self.signMagnitude + [Self.one, Self.xor])
  }
}
