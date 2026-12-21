import Foundation
import RcCreationTestSupport
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// The value the native player shows for a `RemoteBool` condition in every reader of it.
/// Expected values come from the spec only: AndroidX `RemoteBoolean.kt` at be1fd5a015b8 (54-70,
/// 161-185, 214-224), exact Int32 math, and IEEE 754 for floats.
@Suite struct RemoteConditionValueTests {
  // MARK: Named values

  /// The host's whole in-contract Bool range: a Bool is written as 0 or 1.
  private static let hostBools = [0, 1]

  /// Int32 values at the edges where a subtraction-based comparison overflows, and their
  /// neighbours (the Int32 range is the Int type of the AndroidX player).
  private static let int32Min = Int(Int32.min)
  private static let int32Max = Int(Int32.max)
  private static let hostInts = [
    int32Min, int32Min + 1, -1, 0, 1, int32Max - 1, int32Max,
  ]

  /// Float values a host can write, in the order: NaN, both infinities, both zeros, the largest
  /// finite magnitude, a subnormal (the smallest positive one), and one of each sign.
  private static let hostFloats: [Float] = [
    .nan, .infinity, -.infinity, 0, -0.0, .greatestFiniteMagnitude, -.greatestFiniteMagnitude,
    .leastNonzeroMagnitude, 1, -1,
  ]

  /// Finite constants written in the document (a non-finite constant is refused at encoding, see
  /// `RemoteDocumentRoundTripTests.nonFiniteValuesFailToEncode`); each is tried with itself, its
  /// neighbours and the non-finite host values.
  private static let constantFloats: [Float] = [
    0, -0.0, 1, -1, .greatestFiniteMagnitude, -.greatestFiniteMagnitude,
    .leastNonzeroMagnitude, -.leastNonzeroMagnitude,
  ]

  /// Host Ints written into a Bool's name, outside the 0/1 contract.
  private static let nonZeroHostInts = [-2, -1, 2, 3, int32Min, int32Max]

  private static let zeroHostInt = 0
  private static let oneHostInt = 1

  /// What each reader shows for a true and a false condition.
  private static let shownWhenTrue = ["if", "switch", "visible"]
  private static let shownWhenFalse = ["ifNot", "switchNot"]

  // MARK: Host and observation

  private enum HostWrite: CustomTestStringConvertible {
    case integer(String, Int)
    case float(String, Float)
    var testDescription: String {
      switch self {
      case .integer(let name, let hostInt): "\(name)=\(hostInt)"
      case .float(let name, let hostFloat): "\(name)=\(hostFloat)"
      }
    }
  }

  private let boolA = RemoteVariable("boolA", default: false)
  private let boolB = RemoteVariable("boolB", default: false)
  private let intX = RemoteVariable("intX", default: 0)
  private let intY = RemoteVariable("intY", default: 0)
  private let floatF = RemoteVariable("floatF", default: 0.0)
  private let floatG = RemoteVariable("floatG", default: 0.0)
  private let divisorF = RemoteVariable("divisorF", default: 1.0)
  private let divisorG = RemoteVariable("divisorG", default: 1.0)

  private var a: RemoteBool { RemoteBool(boolA) }
  private var b: RemoteBool { RemoteBool(boolB) }
  private var x: RemoteInt { RemoteInt(intX) }
  private var y: RemoteInt { RemoteInt(intY) }
  /// A host float operand: the player refuses to write NaN or infinity into a float (`setFloat`
  /// returns false), so a host reaches them as `value / divisor`; a finite one has divisor 1.
  private var f: RemoteFloat { RemoteFloat(floatF) / RemoteFloat(divisorF) }
  private var g: RemoteFloat { RemoteFloat(floatG) / RemoteFloat(divisorG) }

  /// The writes that make operand `f` (or `g`) evaluate to `value`, which is 0/0, 1/0 or -1/0 for
  /// a NaN or an infinity.
  private func writes(_ value: Float, toG: Bool = false) -> [HostWrite] {
    let (valueName, divisorName) = toG ? (floatG.name, divisorG.name) : (floatF.name, divisorF.name)
    let (numerator, divisor): (Float, Float) =
      value.isNaN ? (0, 0) : value.isInfinite ? (value.sign == .minus ? -1 : 1, 0) : (value, 1)
    return [.float(valueName, numerator), .float(divisorName, divisor)]
  }

  /// The side of the square canvas every condition is shown on.
  private static let canvasSize = 200.0

  /// The player running a condition's document, and the variable names that document declares.
  private struct HostedCondition {
    let player: NativeSwiftDocumentSession
    let declaredNames: Set<String>
  }

  private func session(showing condition: RemoteBool) throws -> HostedCondition {
    let document = RemoteDocument(width: Self.canvasSize, height: Self.canvasSize) {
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
    return HostedCondition(
      player: try NativeSwiftDocumentSession.open(data: document.encodedData()),
      declaredNames: try DeclaredVariableNames.names(in: document.encode()))
  }

  /// The texts the player shows: those not under a gone node.
  private func shownTexts(_ session: HostedCondition) throws -> [String] {
    func walk(_ node: NativeSwiftNodeSnapshot) -> [String] {
      if node.visibility == NativeSwiftVisibility.gone { return [] }
      return (node.text.map { [$0.value] } ?? []) + node.children.flatMap(walk)
    }
    return walk(try session.player.snapshot().root)
  }

  /// Writes each value; a name the document declares must accept it. A name a fold removed from
  /// the document is not declared, so the player does not know it and nothing is asserted.
  private func apply(_ writes: [HostWrite], to session: HostedCondition) {
    for write in writes {
      switch write {
      case .integer(let name, let hostInt):
        let isAccepted = session.player.setInteger(hostInt, for: name)
        #expect(isAccepted || !session.declaredNames.contains(name), "\(write.testDescription)")
      case .float(let name, let hostFloat):
        let isAccepted = session.player.setFloat(hostFloat, for: name)
        #expect(isAccepted || !session.declaredNames.contains(name), "\(write.testDescription)")
      }
    }
  }

  /// The texts every reader of `condition` shows after the host writes `writes`.
  private func shown(_ condition: RemoteBool, after writes: [HostWrite]) throws -> [String] {
    let session = try session(showing: condition)
    apply(writes, to: session)
    return try shownTexts(session)
  }

  private func expectedTexts(_ holds: Bool) -> [String] {
    holds ? Self.shownWhenTrue : Self.shownWhenFalse
  }

  // MARK: Bool logic (RemoteBoolean.kt:54-70, 161-185)

  struct BoolRule: CustomTestStringConvertible {
    let name: String
    let build: @Sendable (RemoteBool, RemoteBool) -> RemoteBool
    let holds: @Sendable (Bool, Bool) -> Bool
    /// Whether the condition reads `b`; the player only knows the variables a document reads.
    var readsB = false
    var testDescription: String { name }
  }

  private static let boolRules: [BoolRule] = [
    BoolRule(name: "!a", build: { a, _ in !a }, holds: { a, _ in !a }),
    BoolRule(name: "!!a", build: { a, _ in !(!a) }, holds: { a, _ in a }),
    BoolRule(name: "a && b", build: { a, b in a && b }, holds: { a, b in a && b }, readsB: true),
    BoolRule(name: "a || b", build: { a, b in a || b }, holds: { a, b in a || b }, readsB: true),
    BoolRule(
      name: "!(a && b)", build: { a, b in !(a && b) }, holds: { a, b in !(a && b) }, readsB: true),
    BoolRule(
      name: "!(a || b)", build: { a, b in !(a || b) }, holds: { a, b in !(a || b) }, readsB: true),
    BoolRule(name: "a && true", build: { a, _ in a && RemoteBool(true) }, holds: { a, _ in a }),
    BoolRule(
      name: "a && false", build: { a, _ in a && RemoteBool(false) }, holds: { _, _ in false }),
    BoolRule(name: "a || true", build: { a, _ in a || RemoteBool(true) }, holds: { _, _ in true }),
    BoolRule(name: "a || false", build: { a, _ in a || RemoteBool(false) }, holds: { a, _ in a }),
    BoolRule(name: "true && a", build: { a, _ in RemoteBool(true) && a }, holds: { a, _ in a }),
    BoolRule(
      name: "false && a", build: { a, _ in RemoteBool(false) && a }, holds: { _, _ in false }),
    BoolRule(name: "true || a", build: { a, _ in RemoteBool(true) || a }, holds: { _, _ in true }),
    BoolRule(name: "false || a", build: { a, _ in RemoteBool(false) || a }, holds: { a, _ in a }),
    BoolRule(name: "a && a", build: { a, _ in a && a }, holds: { a, _ in a }),
    BoolRule(name: "a || a", build: { a, _ in a || a }, holds: { a, _ in a }),
    BoolRule(name: "a && !a", build: { a, _ in a && !a }, holds: { _, _ in false }),
    BoolRule(name: "a || !a", build: { a, _ in a || !a }, holds: { _, _ in true }),
  ]

  /// Every pair of host Bools.
  private static let hostBoolPairs = hostBools.flatMap { hostA in
    hostBools.map { hostB in HostPair(first: hostA, second: hostB) }
  }

  struct HostPair: CustomTestStringConvertible {
    let first: Int
    let second: Int
    var testDescription: String { "\(first),\(second)" }
  }

  @Test(arguments: boolRules, hostBoolPairs)
  func aBoolConditionIsTheLogicalFunctionOfItsOperands(rule: BoolRule, hosts: HostPair) throws {
    let (hostA, hostB) = (hosts.first, hosts.second)
    let condition = rule.build(a, b)
    let hostWrites =
      [HostWrite.integer(boolA.name, hostA)]
      + (rule.readsB ? [HostWrite.integer(boolB.name, hostB)] : [])

    let texts = try shown(condition, after: hostWrites)

    #expect(texts == expectedTexts(rule.holds(hostA == Self.oneHostInt, hostB == Self.oneHostInt)))
  }

  // MARK: Out-of-contract Bool (spec RemoteBoolean.kt:214-224: 0 is false, non-zero is true;
  // AndroidX's raw read gives `b` and `!b` both true for a host 2, RemoteBoolean.kt:233-251)

  struct NonZeroRule: CustomTestStringConvertible {
    let name: String
    let build: @Sendable (RemoteBool) -> RemoteBool
    let holds: Bool
    var testDescription: String { name }
  }

  private static let nonZeroRules: [NonZeroRule] = [
    NonZeroRule(name: "b", build: { $0 }, holds: true),
    NonZeroRule(name: "!b", build: { !$0 }, holds: false),
    NonZeroRule(name: "!!b", build: { !(!$0) }, holds: true),
    NonZeroRule(name: "b && true", build: { $0 && RemoteBool(true) }, holds: true),
    NonZeroRule(name: "b && false", build: { $0 && RemoteBool(false) }, holds: false),
    NonZeroRule(name: "b || false", build: { $0 || RemoteBool(false) }, holds: true),
    NonZeroRule(name: "b || true", build: { $0 || RemoteBool(true) }, holds: true),
    NonZeroRule(name: "b && b", build: { $0 && $0 }, holds: true),
    NonZeroRule(name: "b || !b", build: { $0 || !$0 }, holds: true),
    NonZeroRule(name: "b && !b", build: { $0 && !$0 }, holds: false),
  ]

  @Test(arguments: nonZeroRules, nonZeroHostInts)
  func aHostIntThatIsNotZeroInABoolNameReadsAsTrue(rule: NonZeroRule, hostInt: Int) throws {
    let condition = rule.build(a)

    let texts = try shown(condition, after: [.integer(boolA.name, hostInt)])

    #expect(texts == expectedTexts(rule.holds))
  }

  @Test(arguments: nonZeroHostInts)
  func aBoolStillFollowsTheHostAfterAnOutOfContractIntWasWritten(hostInt: Int) throws {
    let session = try session(showing: a)

    #expect(session.player.setInteger(hostInt, for: boolA.name))
    #expect(try shownTexts(session) == expectedTexts(true))
    #expect(session.player.setInteger(Self.zeroHostInt, for: boolA.name))
    #expect(try shownTexts(session) == expectedTexts(false))
    #expect(session.player.setInteger(Self.oneHostInt, for: boolA.name))
    #expect(try shownTexts(session) == expectedTexts(true))
  }

  @Test(arguments: nonZeroHostInts)
  func anOutOfContractBoolInAnAndWithAnotherBoolFollowsTheOther(hostInt: Int) throws {
    let condition = a && b
    let session = try session(showing: condition)

    apply([.integer(boolA.name, hostInt), .integer(boolB.name, Self.zeroHostInt)], to: session)
    #expect(try shownTexts(session) == expectedTexts(false))
    apply([.integer(boolB.name, Self.oneHostInt)], to: session)
    #expect(try shownTexts(session) == expectedTexts(true))
  }

  // MARK: Int comparisons (exact math on Int32)

  struct IntRule: CustomTestStringConvertible {
    let name: String
    let build: @Sendable (RemoteInt, RemoteInt) -> RemoteBool
    let holds: @Sendable (Int, Int) -> Bool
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

  @Test(arguments: intRules)
  func intComparisonOfTwoVariablesIsExact(rule: IntRule) throws {
    let session = try session(showing: rule.build(x, y))

    for hostX in Self.hostInts {
      for hostY in Self.hostInts {
        apply([.integer(intX.name, hostX), .integer(intY.name, hostY)], to: session)
        #expect(
          try shownTexts(session) == expectedTexts(rule.holds(hostX, hostY)),
          "x \(rule.name) y with x=\(hostX), y=\(hostY)")
      }
    }
  }

  @Test(arguments: intRules, hostInts)
  func intComparisonOfAVariableWithAConstantIsExact(rule: IntRule, constant: Int) throws {
    let session = try session(showing: rule.build(x, RemoteInt(constant)))
    for hostX in Self.hostInts {
      apply([.integer(intX.name, hostX)], to: session)
      #expect(
        try shownTexts(session) == expectedTexts(rule.holds(hostX, constant)),
        "x \(rule.name) \(constant) with x=\(hostX)")
    }
  }

  @Test(arguments: intRules, hostInts)
  func intComparisonOfAConstantWithAVariableIsExact(rule: IntRule, constant: Int) throws {
    let session = try session(showing: rule.build(RemoteInt(constant), x))
    for hostX in Self.hostInts {
      apply([.integer(intX.name, hostX)], to: session)
      #expect(
        try shownTexts(session) == expectedTexts(rule.holds(constant, hostX)),
        "\(constant) \(rule.name) x with x=\(hostX)")
    }
  }

  @Test(arguments: intRules)
  func intComparisonOfAVariableWithItselfIsExact(rule: IntRule) throws {
    let session = try session(showing: rule.build(x, x))

    for hostX in Self.hostInts {
      apply([.integer(intX.name, hostX)], to: session)
      #expect(
        try shownTexts(session) == expectedTexts(rule.holds(hostX, hostX)),
        "x \(rule.name) x with x=\(hostX)")
    }
  }

  @Test(arguments: hostInts)
  func anIntEqualToItselfIsFoldedToTrueWithoutAnExpression(hostX: Int) throws {
    let session = try session(showing: x == x)

    apply([.integer(intX.name, hostX)], to: session)

    #expect(!session.declaredNames.contains(intX.name))
    #expect(try shownTexts(session) == expectedTexts(true), "x=\(hostX)")
  }

  @Test(arguments: hostInts)
  func anIntNotEqualToItselfIsFoldedToFalseWithoutAnExpression(hostX: Int) throws {
    let session = try session(showing: x != x)

    apply([.integer(intX.name, hostX)], to: session)

    #expect(!session.declaredNames.contains(intX.name))
    #expect(try shownTexts(session) == expectedTexts(false), "x=\(hostX)")
  }

  @Test(arguments: intRules)
  func aNegatedIntComparisonIsTheNegationOfItsExactValue(rule: IntRule) throws {
    let session = try session(showing: !rule.build(x, y))

    for hostX in Self.hostInts {
      for hostY in Self.hostInts {
        apply([.integer(intX.name, hostX), .integer(intY.name, hostY)], to: session)
        #expect(
          try shownTexts(session) == expectedTexts(!rule.holds(hostX, hostY)),
          "!(x \(rule.name) y) with x=\(hostX), y=\(hostY)")
      }
    }
  }

  // MARK: Float comparisons (IEEE 754)
  // The DSL has `<`, `<=`, `>`, `>=` on RemoteFloat only; `==` and `!=` are not in the public
  // API (docs/design/RC_SWIFT_CREATION.md, Conditions), so they are not specified here.

  struct FloatRule: CustomTestStringConvertible {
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

  private func floatHosts(around constant: Float) -> [Float] {
    [constant, constant.nextUp, constant.nextDown] + Self.hostFloats
  }

  @Test(arguments: floatRules)
  func floatComparisonOfTwoVariablesFollowsIEEE(rule: FloatRule) throws {
    let session = try session(showing: rule.build(f, g))

    for hostF in Self.hostFloats {
      for hostG in Self.hostFloats {
        apply(writes(hostF) + writes(hostG, toG: true), to: session)
        #expect(
          try shownTexts(session) == expectedTexts(rule.holds(hostF, hostG)),
          "f \(rule.name) g with f=\(hostF), g=\(hostG)")
      }
    }
  }

  @Test(arguments: floatRules, constantFloats)
  func floatComparisonOfAVariableWithAConstantFollowsIEEE(rule: FloatRule, constant: Float) throws {
    let session = try session(showing: rule.build(f, RemoteFloat(Double(constant))))
    for hostF in floatHosts(around: constant) {
      apply(writes(hostF), to: session)
      #expect(
        try shownTexts(session) == expectedTexts(rule.holds(hostF, constant)),
        "f \(rule.name) \(constant) with f=\(hostF)")
    }
  }

  @Test(arguments: floatRules, constantFloats)
  func floatComparisonOfAConstantWithAVariableFollowsIEEE(rule: FloatRule, constant: Float) throws {
    let session = try session(showing: rule.build(RemoteFloat(Double(constant)), f))
    for hostF in floatHosts(around: constant) {
      apply(writes(hostF), to: session)
      #expect(
        try shownTexts(session) == expectedTexts(rule.holds(constant, hostF)),
        "\(constant) \(rule.name) f with f=\(hostF)")
    }
  }

  @Test(arguments: floatRules)
  func floatComparisonOfAVariableWithItselfFollowsIEEE(rule: FloatRule) throws {
    let session = try session(showing: rule.build(f, f))

    for hostF in Self.hostFloats {
      apply(writes(hostF), to: session)
      #expect(
        try shownTexts(session) == expectedTexts(rule.holds(hostF, hostF)),
        "f \(rule.name) f with f=\(hostF)")
    }
  }

  // MARK: Operand length
  //
  // A float expression holds `WireLimits.maxExpressionSize` words. Main writes a float `<` as
  // `b a SUB SIGN 0 MAX`, that is |a| + |b| + 4 words (RemoteValues.swift:169-173 at de488a340),
  // so it plays operands of 28 words together and throws `expressionTooLong` at 29.

  /// The words of the host float operand `f`: `floatF divisorF /`.
  private static let hostOperandWords = 3
  /// The words one `+ pad` adds to an operand: the variable and the `ADD`.
  private static let paddingTermWords = 2
  /// The most operand words, both sides together, that main plays for a float comparison.
  private static let longestOperandWordsMainPlays = 28
  /// `<=` is `a b STEP` and `|a| |b| ADD -1 STEP`, the second |a| + |b| + 5 words.
  private static let wordsBesideTheOperandsOfNonStrict = 5
  private static let longestOperandWordsOfNonStrict =
    WireLimits.maxExpressionSize - wordsBesideTheOperandsOfNonStrict
  /// `<` is `a b STEP`: one word beside the operands.
  private static let longestOperandWordsOfStrict = WireLimits.maxExpressionSize - 1
  private static let strictRules = floatRules.filter { !$0.name.contains("=") }
  private static let nonStrictRules = floatRules.filter { $0.name.contains("=") }

  /// Both sides `totalWords` long. The left is `f` and zero-valued host terms (odd length); the
  /// right is `g` likewise, under one `abs` when the total is odd, so its value is `|g|`.
  private func sides(totalWords: Int) -> (left: RemoteFloat, right: RemoteFloat) {
    func terms(_ words: Int, to base: RemoteFloat, named prefix: String) -> RemoteFloat {
      let count = (words - Self.hostOperandWords) / Self.paddingTermWords
      return (0..<count).reduce(base) { sum, index in
        sum + RemoteFloat(RemoteVariable("\(prefix)\(index)", default: 0.0))
      }
    }
    let leftWords = totalWords / 2 % 2 == 1 ? totalWords / 2 : totalWords / 2 - 1
    let rightWords = totalWords - leftWords
    let isRightAbsolute = rightWords % 2 == 0
    let right = isRightAbsolute ? g.magnitude : g
    return (
      terms(leftWords, to: f, named: "leftPad"),
      terms(rightWords - (isRightAbsolute ? 1 : 0), to: right, named: "rightPad")
    )
  }

  /// The value `sides(totalWords:)`'s right operand has when the host's `g` is `hostG`.
  private func rightValue(_ hostG: Float, totalWords: Int) -> Float {
    totalWords % 2 == 1 ? hostG.magnitude : hostG
  }

  private func expectIEEEResults(
    of rule: FloatRule, operandWords totalWords: Int, sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let operands = sides(totalWords: totalWords)
    let session = try session(showing: rule.build(operands.left, operands.right))

    for hostF in Self.hostFloats {
      for hostG in Self.hostFloats {
        apply(writes(hostF) + writes(hostG, toG: true), to: session)
        #expect(
          try shownTexts(session)
            == expectedTexts(rule.holds(hostF, rightValue(hostG, totalWords: totalWords))),
          "f \(rule.name) g, \(totalWords) operand words, f=\(hostF), g=\(hostG)",
          sourceLocation: sourceLocation)
      }
    }
  }

  @Test(arguments: floatRules)
  func floatComparisonOfTheLongestOperandsAnyFormPlaysFollowsIEEE(rule: FloatRule) throws {
    try expectIEEEResults(of: rule, operandWords: Self.longestOperandWordsOfNonStrict)
  }

  @Test(arguments: strictRules)
  func strictFloatComparisonOfTheLongestOperandsFollowsIEEE(rule: FloatRule) throws {
    try expectIEEEResults(of: rule, operandWords: Self.longestOperandWordsOfStrict)
  }

  /// Main plays `<=` of 28 operand words; this form is one word longer, so it throws there.
  @Test(arguments: nonStrictRules)
  func nonStrictComparisonOfTheLongestOperandsMainPlaysFollowsIEEE(rule: FloatRule) throws {
    withKnownIssue("rc-players#533: |a| + |b| + 5 words, one past main's bound") {
      try expectIEEEResults(of: rule, operandWords: Self.longestOperandWordsMainPlays)
    }
  }

  @Test(arguments: nonStrictRules)
  func nonStrictComparisonPastMainsBoundThrows(rule: FloatRule) {
    let totalWords = Self.longestOperandWordsMainPlays + 1
    let operands = sides(totalWords: totalWords)
    let terms = totalWords + Self.wordsBesideTheOperandsOfNonStrict

    #expect(
      throws: RemoteEncodingError.expressionTooLong(
        terms: terms, limit: WireLimits.maxExpressionSize)
    ) {
      try session(showing: rule.build(operands.left, operands.right))
    }
  }

  /// Each float expression the document of `condition` declares, as its words with an operator
  /// spelled by id and a reference as `ref`: ids shift between documents, shapes do not.
  private func floatExpressionShapes(of condition: RemoteBool) throws -> [[String]] {
    let document = RemoteDocument(width: Self.canvasSize, height: Self.canvasSize) {
      RemoteText("shown").visible(if: condition)
    }
    return try WireDocument.load(from: document.encode()).operations.compactMap { operation in
      guard case .floatExpression(let expression) = operation else { return nil }
      return expression.expression.map { word in
        if FloatExpressionOperator.isOperator(word) {
          "op\(FloatExpressionOperator.operatorId(word))"
        } else {
          word.isNaN ? "ref" : "\(word)"
        }
      }
    }
  }

  /// The float expressions a comparison writes by id are all STEPs, which are 0 or 1: the Swift
  /// player refuses a float expression whose result is NaN or infinite
  /// (NativeSwiftExpressions.swift:392-395). The layout's own expressions are in the baseline.
  @Test(arguments: floatRules, [2 * hostOperandWords, longestOperandWordsOfNonStrict])
  func everyFloatAComparisonWritesByIDEndsInStep(rule: FloatRule, operandWords: Int) throws {
    let operands = sides(totalWords: operandWords)
    var written = try floatExpressionShapes(of: rule.build(operands.left, operands.right))
    for baseline in try floatExpressionShapes(of: a) {
      written.firstIndex(of: baseline).map { _ = written.remove(at: $0) }
    }

    let step = "op\(FloatExpressionOperator.idStep)"
    #expect(!written.isEmpty)
    #expect(written.allSatisfy { $0.last == step }, "\(written)")
  }

  @Test(arguments: floatRules)
  func aNegatedFloatComparisonIsTheNegationOfItsIEEEValue(rule: FloatRule) throws {
    let session = try session(showing: !rule.build(f, g))

    for hostF in Self.hostFloats {
      for hostG in Self.hostFloats {
        apply(writes(hostF) + writes(hostG, toG: true), to: session)
        #expect(
          try shownTexts(session) == expectedTexts(!rule.holds(hostF, hostG)),
          "!(f \(rule.name) g) with f=\(hostF), g=\(hostG)")
      }
    }
  }

  // MARK: Conditions combined

  private static let hostIntPairs = hostInts.flatMap { hostX in
    hostInts.map { hostY in HostPair(first: hostX, second: hostY) }
  }

  struct FloatPair: CustomTestStringConvertible {
    let first: Float
    let second: Float
    var testDescription: String { "\(first),\(second)" }
  }

  private static let hostFloatPairs = hostFloats.flatMap { hostF in
    hostFloats.map { hostG in FloatPair(first: hostF, second: hostG) }
  }

  @Test(arguments: hostBools, hostIntPairs)
  func aBoolAndedWithAnIntComparisonAtTheEdgesIsTheLogicalAnd(hostA: Int, hosts: HostPair)
    throws
  {
    let (hostX, hostY) = (hosts.first, hosts.second)
    let condition = a && (x < y)
    let writes: [HostWrite] = [
      .integer(boolA.name, hostA), .integer(intX.name, hostX), .integer(intY.name, hostY),
    ]

    let texts = try shown(condition, after: writes)

    #expect(texts == expectedTexts(hostA == Self.oneHostInt && hostX < hostY))
  }

  @Test(arguments: hostBools, hostFloatPairs)
  func aBoolOredWithAFloatComparisonWithNaNIsTheLogicalOr(hostA: Int, hosts: FloatPair) throws {
    let (hostF, hostG) = (hosts.first, hosts.second)
    let condition = a || (f <= g)
    let hostWrites =
      [HostWrite.integer(boolA.name, hostA)] + writes(hostF) + writes(hostG, toG: true)

    let texts = try shown(condition, after: hostWrites)

    #expect(texts == expectedTexts(hostA == Self.oneHostInt || hostF <= hostG))
  }

  // MARK: Conditions that differ only in the sign of a zero (IEEE 754, 1 / +0.0 is +infinity and
  // 1 / -0.0 is -infinity)

  private static let positiveZero: Float = 0
  private static let negativeZero: Float = -0.0

  /// Host values of the numerator: below zero, above zero, and zero (0 / 0 is NaN).
  private static let signedNumerators: [Float] = [-1, 1, 0]

  /// `x / +0.0 > 0` and `x / -0.0 > 0`: two conditions whose operands encode differently.
  private var overPositiveZero: RemoteBool {
    RemoteFloat(floatF) / RemoteFloat(Self.positiveZero) > 0
  }
  private var overNegativeZero: RemoteBool {
    RemoteFloat(floatF) / RemoteFloat(Self.negativeZero) > 0
  }

  private func holdsOverPositiveZero(_ numerator: Float) -> Bool {
    numerator / Self.positiveZero > 0
  }
  private func holdsOverNegativeZero(_ numerator: Float) -> Bool {
    numerator / Self.negativeZero > 0
  }

  @Test(arguments: signedNumerators)
  func anAndOfConditionsDifferingInTheSignOfAZeroIsNotFoldedToOne(numerator: Float) throws {
    let texts = try shown(
      overPositiveZero && overNegativeZero, after: [.float(floatF.name, numerator)])

    #expect(
      texts
        == expectedTexts(holdsOverPositiveZero(numerator) && holdsOverNegativeZero(numerator)),
      "numerator=\(numerator)")
  }

  @Test(arguments: signedNumerators)
  func anOrOfConditionsDifferingInTheSignOfAZeroIsNotFoldedToOne(numerator: Float) throws {
    let texts = try shown(
      overPositiveZero || overNegativeZero, after: [.float(floatF.name, numerator)])

    #expect(
      texts
        == expectedTexts(holdsOverPositiveZero(numerator) || holdsOverNegativeZero(numerator)),
      "numerator=\(numerator)")
  }

  @Test(arguments: signedNumerators)
  func anAndWithTheNegationOfADifferingZeroConditionIsNotFoldedToFalse(numerator: Float) throws {
    let texts = try shown(
      overPositiveZero && !overNegativeZero, after: [.float(floatF.name, numerator)])

    #expect(
      texts
        == expectedTexts(holdsOverPositiveZero(numerator) && !holdsOverNegativeZero(numerator)),
      "numerator=\(numerator)")
  }

  @Test(arguments: signedNumerators)
  func anOrderingOfValuesDifferingInTheSignOfAZeroIsNotFoldedAsASelfComparison(numerator: Float)
    throws
  {
    let below = RemoteFloat(floatF) / RemoteFloat(Self.positiveZero)
    let above = RemoteFloat(floatF) / RemoteFloat(Self.negativeZero)

    let texts = try shown(below < above, after: [.float(floatF.name, numerator)])

    #expect(
      texts == expectedTexts(numerator / Self.positiveZero < numerator / Self.negativeZero),
      "numerator=\(numerator)")
  }
}
