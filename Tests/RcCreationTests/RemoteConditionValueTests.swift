import Foundation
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

  /// Constants written in the document, non-finite ones included: a comparison with one folds or
  /// is written from finite constants only. Each is tried with itself, its neighbours and the
  /// host values above.
  private static let constantFloats: [Float] = [
    .nan, .infinity, -.infinity, 0, -0.0, 1, -1, .greatestFiniteMagnitude,
    -.greatestFiniteMagnitude, .leastNonzeroMagnitude, -.leastNonzeroMagnitude,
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

  /// Writes each value. The player accepts a write to a name the document declares and refuses
  /// one to any other, so a name is accepted unless the cell lists it in `foldedAway`: the names
  /// its condition folds out of the document.
  private func apply(
    _ writes: [HostWrite], foldedAway: Set<String> = [], to session: HostedCondition
  ) {
    for write in writes {
      let (name, isAccepted) =
        switch write {
        case .integer(let name, let hostInt): (name, session.player.setInteger(hostInt, for: name))
        case .float(let name, let hostFloat): (name, session.player.setFloat(hostFloat, for: name))
        }
      #expect(isAccepted == !foldedAway.contains(name), "\(write.testDescription)")
      #expect(session.declaredNames.contains(name) != foldedAway.contains(name), "\(name)")
    }
  }

  /// The texts every reader of `condition` shows after the host writes `writes`.
  private func shown(
    _ condition: RemoteBool, after writes: [HostWrite], foldedAway: Set<String> = []
  ) throws -> [String] {
    let session = try session(showing: condition)
    apply(writes, foldedAway: foldedAway, to: session)
    return try session.player.shownTexts()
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
    /// Whether the condition is constant whatever `a` is, so it folds `a` out of the document.
    var foldsAwayA = false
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
      name: "a && false", build: { a, _ in a && RemoteBool(false) }, holds: { _, _ in false },
      foldsAwayA: true),
    BoolRule(
      name: "a || true", build: { a, _ in a || RemoteBool(true) }, holds: { _, _ in true },
      foldsAwayA: true),
    BoolRule(name: "a || false", build: { a, _ in a || RemoteBool(false) }, holds: { a, _ in a }),
    BoolRule(name: "true && a", build: { a, _ in RemoteBool(true) && a }, holds: { a, _ in a }),
    BoolRule(
      name: "false && a", build: { a, _ in RemoteBool(false) && a }, holds: { _, _ in false },
      foldsAwayA: true),
    BoolRule(
      name: "true || a", build: { a, _ in RemoteBool(true) || a }, holds: { _, _ in true },
      foldsAwayA: true),
    BoolRule(name: "false || a", build: { a, _ in RemoteBool(false) || a }, holds: { a, _ in a }),
    BoolRule(name: "a && a", build: { a, _ in a && a }, holds: { a, _ in a }),
    BoolRule(name: "a || a", build: { a, _ in a || a }, holds: { a, _ in a }),
    BoolRule(
      name: "a && !a", build: { a, _ in a && !a }, holds: { _, _ in false }, foldsAwayA: true),
    BoolRule(
      name: "a || !a", build: { a, _ in a || !a }, holds: { _, _ in true }, foldsAwayA: true),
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

    let texts = try shown(
      condition, after: hostWrites, foldedAway: rule.foldsAwayA ? [boolA.name] : [])

    #expect(texts == expectedTexts(rule.holds(hostA == Self.oneHostInt, hostB == Self.oneHostInt)))
  }

  // MARK: Out-of-contract Bool (spec RemoteBoolean.kt:214-224: 0 is false, non-zero is true;
  // AndroidX's raw read gives `b` and `!b` both true for a host 2, RemoteBoolean.kt:233-251)

  struct NonZeroRule: CustomTestStringConvertible {
    let name: String
    let build: @Sendable (RemoteBool) -> RemoteBool
    let holds: Bool
    /// Whether the condition is constant whatever `b` is, so it folds `b` out of the document.
    var foldsAwayB = false
    var testDescription: String { name }
  }

  private static let nonZeroRules: [NonZeroRule] = [
    NonZeroRule(name: "b", build: { $0 }, holds: true),
    NonZeroRule(name: "!b", build: { !$0 }, holds: false),
    NonZeroRule(name: "!!b", build: { !(!$0) }, holds: true),
    NonZeroRule(name: "b && true", build: { $0 && RemoteBool(true) }, holds: true),
    NonZeroRule(
      name: "b && false", build: { $0 && RemoteBool(false) }, holds: false, foldsAwayB: true),
    NonZeroRule(name: "b || false", build: { $0 || RemoteBool(false) }, holds: true),
    NonZeroRule(
      name: "b || true", build: { $0 || RemoteBool(true) }, holds: true, foldsAwayB: true),
    NonZeroRule(name: "b && b", build: { $0 && $0 }, holds: true),
    NonZeroRule(name: "b || !b", build: { $0 || !$0 }, holds: true, foldsAwayB: true),
    NonZeroRule(name: "b && !b", build: { $0 && !$0 }, holds: false, foldsAwayB: true),
  ]

  @Test(arguments: nonZeroRules, nonZeroHostInts)
  func aHostIntThatIsNotZeroInABoolNameReadsAsTrue(rule: NonZeroRule, hostInt: Int) throws {
    let condition = rule.build(a)

    let texts = try shown(
      condition, after: [.integer(boolA.name, hostInt)],
      foldedAway: rule.foldsAwayB ? [boolA.name] : [])

    #expect(texts == expectedTexts(rule.holds))
  }

  @Test(arguments: nonZeroHostInts)
  func aBoolStillFollowsTheHostAfterAnOutOfContractIntWasWritten(hostInt: Int) throws {
    let session = try session(showing: a)

    #expect(session.player.setInteger(hostInt, for: boolA.name))
    #expect(try session.player.shownTexts() == expectedTexts(true))
    #expect(session.player.setInteger(Self.zeroHostInt, for: boolA.name))
    #expect(try session.player.shownTexts() == expectedTexts(false))
    #expect(session.player.setInteger(Self.oneHostInt, for: boolA.name))
    #expect(try session.player.shownTexts() == expectedTexts(true))
  }

  @Test(arguments: nonZeroHostInts)
  func anOutOfContractBoolInAnAndWithAnotherBoolFollowsTheOther(hostInt: Int) throws {
    let condition = a && b
    let session = try session(showing: condition)

    apply([.integer(boolA.name, hostInt), .integer(boolB.name, Self.zeroHostInt)], to: session)
    #expect(try session.player.shownTexts() == expectedTexts(false))
    apply([.integer(boolB.name, Self.oneHostInt)], to: session)
    #expect(try session.player.shownTexts() == expectedTexts(true))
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
          try session.player.shownTexts() == expectedTexts(rule.holds(hostX, hostY)),
          "x \(rule.name) y with x=\(hostX), y=\(hostY)")
      }
    }
  }

  /// Two constants compare as exact integers, as the constants fold on `main`, even where a
  /// folded one is beyond Int32 (`50_000 * 50_000`): no operator word is written for them.
  @Test(arguments: intRules.filter { $0.name == "==" || $0.name == "!=" })
  func equalityOfTwoConstantsIsFoldedEvenBeyondInt32(rule: IntRule) throws {
    // The product is beyond Int32, which a 32-bit platform cannot hold.
    guard let productValue = Int(exactly: Self.factorSquared) else { return }

    let product = RemoteInt(Self.factor) * RemoteInt(Self.factor)
    let unequalValue = 1

    let unequal = try shownByConstants(rule.build(product, RemoteInt(unequalValue)))
    let unequalReversed = try shownByConstants(rule.build(RemoteInt(unequalValue), product))
    let equal = try shownByConstants(rule.build(product, RemoteInt(productValue)))
    let equalReversed = try shownByConstants(rule.build(RemoteInt(productValue), product))

    #expect(unequal == expectedTexts(rule.holds(productValue, unequalValue)))
    #expect(unequalReversed == expectedTexts(rule.holds(unequalValue, productValue)))
    #expect(equal == expectedTexts(rule.holds(productValue, productValue)))
    #expect(equalReversed == expectedTexts(rule.holds(productValue, productValue)))
  }

  /// A factor whose square is beyond Int32 (2_500_000_000 > 2_147_483_647).
  private static let factor = 50_000
  private static let factorSquared = Int64(factor) * Int64(factor)

  private func shownByConstants(_ condition: RemoteBool) throws -> [String] {
    try shown(condition, after: [])
  }

  @Test(arguments: intRules, hostInts)
  func intComparisonOfAVariableWithAConstantIsExact(rule: IntRule, constant: Int) throws {
    let session = try session(showing: rule.build(x, RemoteInt(constant)))
    for hostX in Self.hostInts {
      apply([.integer(intX.name, hostX)], to: session)
      #expect(
        try session.player.shownTexts() == expectedTexts(rule.holds(hostX, constant)),
        "x \(rule.name) \(constant) with x=\(hostX)")
    }
  }

  @Test(arguments: intRules, hostInts)
  func intComparisonOfAConstantWithAVariableIsExact(rule: IntRule, constant: Int) throws {
    let session = try session(showing: rule.build(RemoteInt(constant), x))
    for hostX in Self.hostInts {
      apply([.integer(intX.name, hostX)], to: session)
      #expect(
        try session.player.shownTexts() == expectedTexts(rule.holds(constant, hostX)),
        "\(constant) \(rule.name) x with x=\(hostX)")
    }
  }

  @Test(arguments: intRules)
  func intComparisonOfAVariableWithItselfIsExact(rule: IntRule) throws {
    let session = try session(showing: rule.build(x, x))

    for hostX in Self.hostInts {
      apply([.integer(intX.name, hostX)], foldedAway: [intX.name], to: session)
      #expect(
        try session.player.shownTexts() == expectedTexts(rule.holds(hostX, hostX)),
        "x \(rule.name) x with x=\(hostX)")
    }
  }

  @Test(arguments: hostInts)
  func anIntEqualToItselfIsFoldedToTrueWithoutAnExpression(hostX: Int) throws {
    let session = try session(showing: x == x)

    apply([.integer(intX.name, hostX)], foldedAway: [intX.name], to: session)

    #expect(!session.declaredNames.contains(intX.name))
    #expect(try session.player.shownTexts() == expectedTexts(true), "x=\(hostX)")
  }

  @Test(arguments: hostInts)
  func anIntNotEqualToItselfIsFoldedToFalseWithoutAnExpression(hostX: Int) throws {
    let session = try session(showing: x != x)

    apply([.integer(intX.name, hostX)], foldedAway: [intX.name], to: session)

    #expect(!session.declaredNames.contains(intX.name))
    #expect(try session.player.shownTexts() == expectedTexts(false), "x=\(hostX)")
  }

  @Test(arguments: intRules)
  func aNegatedIntComparisonIsTheNegationOfItsExactValue(rule: IntRule) throws {
    let session = try session(showing: !rule.build(x, y))

    for hostX in Self.hostInts {
      for hostY in Self.hostInts {
        apply([.integer(intX.name, hostX), .integer(intY.name, hostY)], to: session)
        #expect(
          try session.player.shownTexts() == expectedTexts(!rule.holds(hostX, hostY)),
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
    var isLess: Bool { name == "<" }
    var isGreater: Bool { name == ">" }
    /// Whether a variable compared with itself folds to false: only the strict comparisons.
    var isStrict: Bool { isLess || isGreater }
  }

  private static let floatRules: [FloatRule] = [
    FloatRule(name: "<", build: { $0 < $1 }, holds: { $0 < $1 }),
    FloatRule(name: "<=", build: { $0 <= $1 }, holds: { $0 <= $1 }),
    FloatRule(name: ">", build: { $0 > $1 }, holds: { $0 > $1 }),
    FloatRule(name: ">=", build: { $0 >= $1 }, holds: { $0 >= $1 }),
  ]

  /// The names of the host float operand `f`, which a fold of a comparison on it removes.
  private var hostFloatNames: Set<String> { [floatF.name, divisorF.name] }

  /// Whether `f OP constant` (or `constant OP f` when `variableIsLeft` is false) is false for
  /// every `f`: a NaN constant, or a strict comparison past the end of the float line. The
  /// document then holds the constant false and no `f`.
  private func neverHolds(_ rule: FloatRule, variableIsLeft: Bool, constant: Float) -> Bool {
    let (variableBelow, variableAbove) =
      variableIsLeft ? (rule.isLess, rule.isGreater) : (rule.isGreater, rule.isLess)
    return constant.isNaN || (variableBelow && constant == -.infinity)
      || (variableAbove && constant == .infinity)
  }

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
          try session.player.shownTexts() == expectedTexts(rule.holds(hostF, hostG)),
          "f \(rule.name) g with f=\(hostF), g=\(hostG)")
      }
    }
  }

  @Test(arguments: floatRules, constantFloats)
  func floatComparisonOfAVariableWithAConstantFollowsIEEE(rule: FloatRule, constant: Float) throws {
    let session = try session(showing: rule.build(f, RemoteFloat(Double(constant))))
    let foldedAway =
      neverHolds(rule, variableIsLeft: true, constant: constant) ? hostFloatNames : []
    for hostF in floatHosts(around: constant) {
      apply(writes(hostF), foldedAway: foldedAway, to: session)
      #expect(
        try session.player.shownTexts() == expectedTexts(rule.holds(hostF, constant)),
        "f \(rule.name) \(constant) with f=\(hostF)")
    }
  }

  @Test(arguments: floatRules, constantFloats)
  func floatComparisonOfAConstantWithAVariableFollowsIEEE(rule: FloatRule, constant: Float) throws {
    let session = try session(showing: rule.build(RemoteFloat(Double(constant)), f))
    let foldedAway =
      neverHolds(rule, variableIsLeft: false, constant: constant) ? hostFloatNames : []
    for hostF in floatHosts(around: constant) {
      apply(writes(hostF), foldedAway: foldedAway, to: session)
      #expect(
        try session.player.shownTexts() == expectedTexts(rule.holds(constant, hostF)),
        "\(constant) \(rule.name) f with f=\(hostF)")
    }
  }

  @Test(arguments: floatRules)
  func floatComparisonOfAVariableWithItselfFollowsIEEE(rule: FloatRule) throws {
    let session = try session(showing: rule.build(f, f))
    let foldedAway = rule.isStrict ? hostFloatNames : []

    for hostF in Self.hostFloats {
      apply(writes(hostF), foldedAway: foldedAway, to: session)
      #expect(
        try session.player.shownTexts() == expectedTexts(rule.holds(hostF, hostF)),
        "f \(rule.name) f with f=\(hostF)")
    }
  }

  // MARK: Operand length

  // Main writes a float `<` as `b a SUB SIGN 0 MAX`: |a| + |b| + 4 words (RemoteValues.swift:169-173
  // at de488a340), so it plays 28 operand words together and throws at 29.

  /// The words of the host float operand `f`: `floatF divisorF /`.
  private static let hostOperandWords = 3
  /// The words one `+ pad` adds to an operand: the variable and the `ADD`.
  private static let paddingTermWords = 2
  /// The most operand words, both sides together, that main plays for a float comparison.
  private static let longestOperandWordsMainPlays = 28
  /// `<=` is `a b STEP`, `|a| -1 STEP` and `|b| -1 STEP`: one word beside both operands in the
  /// first, three beside one operand in each other, so each side holds at most 32 - 3 words.
  private static let longestSideOfNonStrict = WireLimits.maxExpressionSize - 3
  private static let longestSumOfNonStrict = WireLimits.maxExpressionSize - 1
  private static let nonStrictRules = floatRules.filter { $0.name.contains("=") }

  /// An operand of exactly `words` words whose value is `variable / divisor` for a computed one
  /// (3 or more words), else `variable`; with an even count it is under one `abs`.
  private func operand(
    _ variable: RemoteVariable<Double>, over divisor: RemoteVariable<Double>, words: Int,
    padding prefix: String
  ) -> RemoteFloat {
    let isAbsolute = words % 2 == 0
    let isComputed = words >= Self.hostOperandWords
    let base = isComputed ? RemoteFloat(variable) / RemoteFloat(divisor) : RemoteFloat(variable)
    let start = isAbsolute ? base.magnitude : base
    let baseWords = (isComputed ? Self.hostOperandWords : 1) + (isAbsolute ? 1 : 0)
    return (0..<((words - baseWords) / Self.paddingTermWords)).reduce(start) { sum, index in
      sum + RemoteFloat(RemoteVariable("\(prefix)\(index)", default: 0.0))
    }
  }

  /// The value of an `operand(words:)` when the host's variable is `host`.
  private func operandValue(_ host: Float, words: Int) -> Float {
    words % 2 == 0 ? host.magnitude : host
  }

  /// The host values an operand of `words` words can take: a one- or two-word operand is a plain
  /// variable, which cannot be NaN or infinite.
  private func hostValues(words: Int) -> [Float] {
    words >= Self.hostOperandWords ? Self.hostFloats : Self.finiteHostFloats
  }

  private static let finiteHostFloats: [Float] = [-2, 0, 1]

  private func expectIEEEResults(
    of rule: FloatRule, leftWords: Int, rightWords: Int, foldedAway: Set<String> = [],
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let left = operand(floatF, over: divisorF, words: leftWords, padding: "leftPad")
    let right = operand(floatG, over: divisorG, words: rightWords, padding: "rightPad")
    let session = try session(showing: rule.build(left, right))

    for hostF in hostValues(words: leftWords) {
      for hostG in hostValues(words: rightWords) {
        apply(writes(hostF) + writes(hostG, toG: true), foldedAway: foldedAway, to: session)
        #expect(
          try session.player.shownTexts()
            == expectedTexts(
              rule.holds(
                operandValue(hostF, words: leftWords), operandValue(hostG, words: rightWords))),
          "\(leftWords) words \(rule.name) \(rightWords) words, f=\(hostF), g=\(hostG)",
          sourceLocation: sourceLocation)
      }
    }
  }

  /// Odd, so that neither side of the 28-word sum is under an `abs`.
  private static let leftWordsOfMainsLongest = 13

  @Test(arguments: floatRules)
  func floatComparisonOfTheLongestOperandsMainPlaysFollowsIEEE(rule: FloatRule) throws {
    try expectIEEEResults(
      of: rule, leftWords: Self.leftWordsOfMainsLongest,
      rightWords: Self.longestOperandWordsMainPlays - Self.leftWordsOfMainsLongest)
  }

  @Test(arguments: floatRules)
  func floatComparisonOfTheLongestSumOfOperandsFollowsIEEE(rule: FloatRule) throws {
    // The right side is the two words `floatG ABS`, so `divisorG` is not read.
    try expectIEEEResults(
      of: rule, leftWords: Self.longestSideOfNonStrict,
      rightWords: Self.longestSumOfNonStrict - Self.longestSideOfNonStrict,
      foldedAway: [divisorG.name])
  }

  /// `|a| -1 STEP` is the operand's words and three more.
  @Test(arguments: nonStrictRules)
  func nonStrictComparisonOfASideOneWordPastTheLongestIsRefused(rule: FloatRule) {
    let leftWords = Self.longestSideOfNonStrict + 1
    let left = operand(floatF, over: divisorF, words: leftWords, padding: "leftPad")
    let right = operand(floatG, over: divisorG, words: 1, padding: "rightPad")

    #expect(
      throws: RemoteEncodingError.expressionTooLong(
        terms: leftWords + 3, limit: WireLimits.maxExpressionSize)
    ) {
      try session(showing: rule.build(left, right))
    }
  }

  private static let leftWordsOfTheRefusedSum = 15

  /// Both operands and the STEP word are written once, so a sum of operand words past the longest
  /// is refused: 15 + 17 is one word more than `longestSumOfNonStrict`.
  @Test(arguments: floatRules)
  func aComparisonOfOperandsOneWordPastTheLongestSumIsRefused(rule: FloatRule) {
    let leftWords = Self.leftWordsOfTheRefusedSum
    let rightWords = Self.longestSumOfNonStrict + 1 - leftWords
    let left = operand(floatF, over: divisorF, words: leftWords, padding: "leftPad")
    let right = operand(floatG, over: divisorG, words: rightWords, padding: "rightPad")

    #expect(
      throws: RemoteEncodingError.expressionTooLong(
        terms: leftWords + rightWords + 1, limit: WireLimits.maxExpressionSize)
    ) {
      try session(showing: rule.build(left, right))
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
  @Test(arguments: floatRules, [hostOperandWords, longestSideOfNonStrict])
  func everyFloatAComparisonWritesByIDEndsInStep(rule: FloatRule, leftWords: Int) throws {
    let left = operand(floatF, over: divisorF, words: leftWords, padding: "leftPad")
    let right = operand(floatG, over: divisorG, words: 2, padding: "rightPad")
    var written = try floatExpressionShapes(of: rule.build(left, right))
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
          try session.player.shownTexts() == expectedTexts(!rule.holds(hostF, hostG)),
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

  private static let hostIntAndFloatPairs = hostInts.flatMap { hostX in
    hostFloats.map { hostF in IntAndFloat(hostInt: hostX, hostFloat: hostF) }
  }

  struct IntAndFloat: CustomTestStringConvertible {
    let hostInt: Int
    let hostFloat: Float
    var testDescription: String { "\(hostInt),\(hostFloat)" }
  }

  @Test(arguments: hostIntAndFloatPairs)
  func anIntegersFloatViewAtMostAFloatWithNaNIsIEEE(hosts: IntAndFloat) throws {
    let condition = RemoteFloat(x) <= f
    let hostWrites = [HostWrite.integer(intX.name, hosts.hostInt)] + writes(hosts.hostFloat)

    let texts = try shown(condition, after: hostWrites)

    #expect(texts == expectedTexts(Float(hosts.hostInt) <= hosts.hostFloat))
  }

  /// An integer's float view cannot be NaN, so only the float side is checked: one expression
  /// fewer than a float variable on that side, which is checked too.
  @Test func anIntegersFloatViewAtMostAFloatWritesOneExpressionFewerThanAFloatVariable() throws {
    let withIntegerView = try floatExpressionShapes(of: RemoteFloat(x) <= f)
    let withFloatVariable = try floatExpressionShapes(of: RemoteFloat(floatG) <= f)

    #expect(withIntegerView.count == withFloatVariable.count - 1)
  }

  /// The values the player derives from a calendar or its window, never from the host's clock.
  private static let systemValues: [RemoteSystemValue] = [
    .hour, .minuteOfDay, .secondOfHour, .dayOfMonth, .month, .weekday, .windowWidth, .windowHeight,
  ]

  /// Such a value is never NaN either: `<=` skips its NaN check, so the document holds one float
  /// expression fewer than for a host float on that side.
  @Test(arguments: systemValues)
  func aSystemValueAtMostAFloatWritesOneExpressionFewerThanAFloatVariable(
    value: RemoteSystemValue
  ) throws {
    let withSystemValue = try floatExpressionShapes(of: RemoteFloat(value) <= f)
    let withFloatVariable = try floatExpressionShapes(of: RemoteFloat(floatG) <= f)

    #expect(withSystemValue.count == withFloatVariable.count - 1)
  }

  /// The Swift player writes the host's clock into the animation time and, with no wall clock,
  /// into `continuousSecondOfHour`, so a NaN clock makes `<=` false: both keep the NaN check.
  @Test(arguments: [RemoteSystemValue.animationTime, .continuousSecondOfHour])
  func aHostClockedSystemValueAtMostALimitIsFalseForANaNClock(value: RemoteSystemValue) throws {
    let hosted = try session(showing: RemoteFloat(value) <= f)
    apply(writes(Self.clockLimit), to: hosted)

    #expect(try hosted.player.shownTexts() == expectedTexts(true))
    #expect(try hosted.player.shownTexts(timeSeconds: .nan) == expectedTexts(false))
  }

  /// A limit above any clock the test sets.
  private static let clockLimit: Float = 1_000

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
