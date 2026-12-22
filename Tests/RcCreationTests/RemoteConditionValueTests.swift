@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// The value the native player shows for a `RemoteBool` condition in every reader of it.
/// Expected values come from the spec only: AndroidX `RemoteBoolean.kt` at be1fd5a015b8 (54-70,
/// 161-185, 214-224), exact Int32 math, and IEEE 754 for floats.
@Suite struct RemoteConditionValueTests {
  private let host = ConditionHost()

  private func expectedTexts(_ holds: Bool) -> [String] { ConditionReaders.expectedTexts(holds) }

  // MARK: Bool logic (RemoteBoolean.kt:54-70, 161-185)

  struct BoolRule: CustomTestStringConvertible {
    let name: String
    let build: @Sendable (RemoteBool, RemoteBool) -> RemoteBool
    let holds: @Sendable (Bool, Bool) -> Bool
    /// Whether the condition reads `b`; the player only knows the variables a document reads.
    var readsB = false
    /// Whether a fold drops `a` from the document, so the player does not know its name.
    var foldsAwayA = false
    var testDescription: String { name }
  }

  private static let boolRules: [BoolRule] = [
    BoolRule(name: "!a", build: { a, _ in !a }, holds: { a, _ in !a }),
    BoolRule(name: "!!a", build: { a, _ in !(!a) }, holds: { a, _ in a }),
    BoolRule(name: "a && b", build: { a, b in a && b }, holds: { a, b in a && b }, readsB: true),
    BoolRule(name: "a || b", build: { a, b in a || b }, holds: { a, b in a || b }, readsB: true),
    BoolRule(
      name: "!a && b", build: { a, b in !a && b }, holds: { a, b in !a && b }, readsB: true),
    BoolRule(
      name: "a || !b", build: { a, b in a || !b }, holds: { a, b in a || !b }, readsB: true),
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

  private static let minusOneHostInt = -1

  /// Host Ints for a Bool's name: 0, 1 and the non-zero values outside the 0/1 contract, which
  /// read as true (RemoteBoolean.kt:214-224).
  private static let hostBools =
    [ConditionFixtures.zeroHostInt, ConditionFixtures.oneHostInt]
    + ConditionFixtures.nonZeroHostInts

  /// The second operand of a two-Bool condition: false, true, and a non-zero out-of-contract value.
  private static let secondHostBools = [
    ConditionFixtures.zeroHostInt, ConditionFixtures.oneHostInt, minusOneHostInt,
  ]

  private static let hostBoolPairs = hostBools.flatMap { hostA in
    secondHostBools.map { hostB in IntPair(first: hostA, second: hostB) }
  }

  @Test(arguments: boolRules, hostBoolPairs)
  func aBoolConditionIsTheLogicalFunctionOfItsOperands(rule: BoolRule, hosts: IntPair) throws {
    let (hostA, hostB) = (hosts.first, hosts.second)
    let condition = rule.build(host.a, host.b)
    let hostWrites =
      [ReaderHostWrite.integer(host.boolA.name, hostA)]
      + (rule.readsB ? [ReaderHostWrite.integer(host.boolB.name, hostB)] : [])
    let removed: Set<String> = rule.foldsAwayA ? [host.boolA.name] : []

    let texts = try ConditionReaders.shown(
      condition, after: hostWrites, namesTheFoldNeverReads: removed)

    #expect(
      texts
        == expectedTexts(
          rule.holds(hostA != ConditionFixtures.zeroHostInt, hostB != ConditionFixtures.zeroHostInt)
        ))
  }

  // MARK: Out-of-contract Bool (spec RemoteBoolean.kt:214-224: 0 is false, non-zero is true;
  // AndroidX's raw read gives `b` and `!b` both true for a host 2, RemoteBoolean.kt:233-251)

  struct NonZeroRule: CustomTestStringConvertible {
    let name: String
    let build: @Sendable (RemoteBool) -> RemoteBool
    let holds: Bool
    /// Whether a fold drops the Bool from the document, so the player does not know its name.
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
    NonZeroRule(name: "true && b", build: { RemoteBool(true) && $0 }, holds: true),
    NonZeroRule(name: "false || b", build: { RemoteBool(false) || $0 }, holds: true),
    NonZeroRule(
      name: "b || true", build: { $0 || RemoteBool(true) }, holds: true, foldsAwayB: true),
    NonZeroRule(name: "b && b", build: { $0 && $0 }, holds: true),
    NonZeroRule(name: "b || !b", build: { $0 || !$0 }, holds: true, foldsAwayB: true),
    NonZeroRule(name: "b && !b", build: { $0 && !$0 }, holds: false, foldsAwayB: true),
  ]

  @Test(arguments: nonZeroRules, ConditionFixtures.nonZeroHostInts)
  func aHostIntThatIsNotZeroInABoolNameReadsAsTrue(rule: NonZeroRule, hostInt: Int) throws {
    let condition = rule.build(host.a)

    let removed: Set<String> = rule.foldsAwayB ? [host.boolA.name] : []

    let texts = try ConditionReaders.shown(
      condition, after: [.integer(host.boolA.name, hostInt)], namesTheFoldNeverReads: removed)

    #expect(texts == expectedTexts(rule.holds))
  }

  @Test(arguments: ConditionFixtures.nonZeroHostInts)
  func aBoolStillFollowsTheHostAfterAnOutOfContractIntWasWritten(hostInt: Int) throws {
    let session = try ConditionReaders.hosted(showing: host.a)

    #expect(session.player.setInteger(hostInt, for: host.boolA.name))
    #expect(try session.player.readerTexts() == expectedTexts(true))
    #expect(session.player.setInteger(ConditionFixtures.zeroHostInt, for: host.boolA.name))
    #expect(try session.player.readerTexts() == expectedTexts(false))
    #expect(session.player.setInteger(ConditionFixtures.oneHostInt, for: host.boolA.name))
    #expect(try session.player.readerTexts() == expectedTexts(true))
  }

  @Test(arguments: ConditionFixtures.nonZeroHostInts)
  func anOutOfContractBoolInAnAndWithAnotherBoolFollowsTheOther(hostInt: Int) throws {
    let condition = host.a && host.b
    let session = try ConditionReaders.hosted(showing: condition)

    session.apply([
      .integer(host.boolA.name, hostInt), .integer(host.boolB.name, ConditionFixtures.zeroHostInt),
    ])
    #expect(try session.player.readerTexts() == expectedTexts(false))
    session.apply([.integer(host.boolB.name, ConditionFixtures.oneHostInt)])
    #expect(try session.player.readerTexts() == expectedTexts(true))
  }

  // MARK: Int comparisons (exact math on Int32)

  @Test(arguments: ConditionFixtures.intRules)
  func intComparisonOfTwoVariablesIsExact(rule: IntRule) throws {
    let session = try ConditionReaders.hosted(showing: rule.build(host.x, host.y))

    for hostX in ConditionFixtures.hostInts {
      for hostY in ConditionFixtures.hostInts {
        session.apply([.integer(host.intX.name, hostX), .integer(host.intY.name, hostY)])
        #expect(
          try session.player.readerTexts() == expectedTexts(rule.holds(hostX, hostY)),
          "x \(rule.name) y with x=\(hostX), y=\(hostY)")
      }
    }
  }

  /// Two constants compare as exact integers, as the constants fold on `main`, even where a
  /// folded one is beyond Int32 (`50_000 * 50_000`): no operator word is written for them.
  @Test(arguments: ConditionFixtures.intRules.filter { $0.name == "==" || $0.name == "!=" })
  func equalityOfTwoConstantsIsFoldedEvenBeyondInt32(rule: IntRule) throws {
    // The product is beyond Int32, which a 32-bit platform cannot hold.
    guard let productValue = Int(exactly: Self.factorSquared) else { return }

    let product = RemoteInt(Self.factor) * RemoteInt(Self.factor)
    let unequalValue = 1

    let unequal = try ConditionReaders.shown(
      rule.build(product, RemoteInt(unequalValue)), after: [])
    let unequalReversed = try ConditionReaders.shown(
      rule.build(RemoteInt(unequalValue), product), after: [])
    let equal = try ConditionReaders.shown(rule.build(product, RemoteInt(productValue)), after: [])
    let equalReversed = try ConditionReaders.shown(
      rule.build(RemoteInt(productValue), product), after: [])

    #expect(unequal == expectedTexts(rule.holds(productValue, unequalValue)))
    #expect(unequalReversed == expectedTexts(rule.holds(unequalValue, productValue)))
    #expect(equal == expectedTexts(rule.holds(productValue, productValue)))
    #expect(equalReversed == expectedTexts(rule.holds(productValue, productValue)))
  }

  /// A factor whose square is beyond Int32 (2_500_000_000 > 2_147_483_647).
  private static let factor = 50_000
  private static let factorSquared = Int64(factor) * Int64(factor)

  @Test(arguments: ConditionFixtures.intRules, ConditionFixtures.hostInts)
  func intComparisonOfAVariableWithAConstantIsExact(rule: IntRule, constant: Int) throws {
    let session = try ConditionReaders.hosted(showing: rule.build(host.x, RemoteInt(constant)))
    for hostX in ConditionFixtures.hostInts {
      session.apply([.integer(host.intX.name, hostX)])
      #expect(
        try session.player.readerTexts() == expectedTexts(rule.holds(hostX, constant)),
        "x \(rule.name) \(constant) with x=\(hostX)")
    }
  }

  @Test(arguments: ConditionFixtures.intRules, ConditionFixtures.hostInts)
  func intComparisonOfAConstantWithAVariableIsExact(rule: IntRule, constant: Int) throws {
    let session = try ConditionReaders.hosted(showing: rule.build(RemoteInt(constant), host.x))
    for hostX in ConditionFixtures.hostInts {
      session.apply([.integer(host.intX.name, hostX)])
      #expect(
        try session.player.readerTexts() == expectedTexts(rule.holds(constant, hostX)),
        "\(constant) \(rule.name) x with x=\(hostX)")
    }
  }

  @Test(arguments: ConditionFixtures.intRules)
  func intComparisonOfAVariableWithItselfIsExact(rule: IntRule) throws {
    // Every Int comparison of a value with itself folds to a constant (AndroidX
    // IntMathPeepholes.kt:369-381).
    let session = try ConditionReaders.hosted(
      showing: rule.build(host.x, host.x), namesTheFoldNeverReads: [host.intX.name])

    for hostX in ConditionFixtures.hostInts {
      session.apply([.integer(host.intX.name, hostX)])
      #expect(
        try session.player.readerTexts() == expectedTexts(rule.holds(hostX, hostX)),
        "x \(rule.name) x with x=\(hostX)")
    }
  }

  @Test(arguments: ConditionFixtures.hostInts)
  func anIntEqualToItselfIsFoldedToTrueWithoutAnExpression(hostX: Int) throws {
    let session = try ConditionReaders.hosted(
      showing: host.x == host.x, namesTheFoldNeverReads: [host.intX.name])

    session.apply([.integer(host.intX.name, hostX)])

    #expect(!session.declaredNames.contains(host.intX.name))
    #expect(try session.player.readerTexts() == expectedTexts(true), "x=\(hostX)")
  }

  @Test(arguments: ConditionFixtures.hostInts)
  func anIntNotEqualToItselfIsFoldedToFalseWithoutAnExpression(hostX: Int) throws {
    let session = try ConditionReaders.hosted(
      showing: host.x != host.x, namesTheFoldNeverReads: [host.intX.name])

    session.apply([.integer(host.intX.name, hostX)])

    #expect(!session.declaredNames.contains(host.intX.name))
    #expect(try session.player.readerTexts() == expectedTexts(false), "x=\(hostX)")
  }

  @Test(arguments: ConditionFixtures.intRules)
  func aNegatedIntComparisonIsTheNegationOfItsExactValue(rule: IntRule) throws {
    let session = try ConditionReaders.hosted(showing: !rule.build(host.x, host.y))

    for hostX in ConditionFixtures.hostInts {
      for hostY in ConditionFixtures.hostInts {
        session.apply([.integer(host.intX.name, hostX), .integer(host.intY.name, hostY)])
        #expect(
          try session.player.readerTexts() == expectedTexts(!rule.holds(hostX, hostY)),
          "!(x \(rule.name) y) with x=\(hostX), y=\(hostY)")
      }
    }
  }

  // MARK: Float comparisons (IEEE 754)
  // The DSL has `<`, `<=`, `>`, `>=` on RemoteFloat only; `==` and `!=` are not in the public
  // API (docs/design/RC_SWIFT_CREATION.md, Conditions), so they are not specified here.

  /// The names of the host float operand `f`, which a fold of a comparison on it removes.
  private var hostFloatNames: Set<String> { [host.floatF.name, host.divisorF.name] }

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
    [constant, constant.nextUp, constant.nextDown] + ConditionFixtures.hostFloats
  }

  @Test(arguments: ConditionFixtures.floatRules)
  func floatComparisonOfTwoVariablesFollowsIEEE(rule: FloatRule) throws {
    let session = try ConditionReaders.hosted(showing: rule.build(host.f, host.g))

    for hostF in ConditionFixtures.hostFloats {
      for hostG in ConditionFixtures.hostFloats {
        session.apply(host.floatWrites(hostF) + host.floatWrites(hostG, toG: true))
        #expect(
          try session.player.readerTexts() == expectedTexts(rule.holds(hostF, hostG)),
          "f \(rule.name) g with f=\(hostF), g=\(hostG)")
      }
    }
  }

  @Test(arguments: ConditionFixtures.floatRules, ConditionFixtures.constantFloats)
  func floatComparisonOfAVariableWithAConstantFollowsIEEE(rule: FloatRule, constant: Float) throws {
    let session = try ConditionReaders.hosted(
      showing: rule.build(host.f, RemoteFloat(Double(constant))),
      namesTheFoldNeverReads: neverHolds(rule, variableIsLeft: true, constant: constant)
        ? hostFloatNames : [])
    for hostF in floatHosts(around: constant) {
      session.apply(host.floatWrites(hostF))
      #expect(
        try session.player.readerTexts() == expectedTexts(rule.holds(hostF, constant)),
        "f \(rule.name) \(constant) with f=\(hostF)")
    }
  }

  @Test(arguments: ConditionFixtures.floatRules, ConditionFixtures.constantFloats)
  func floatComparisonOfAConstantWithAVariableFollowsIEEE(rule: FloatRule, constant: Float) throws {
    let session = try ConditionReaders.hosted(
      showing: rule.build(RemoteFloat(Double(constant)), host.f),
      namesTheFoldNeverReads: neverHolds(rule, variableIsLeft: false, constant: constant)
        ? hostFloatNames : [])
    for hostF in floatHosts(around: constant) {
      session.apply(host.floatWrites(hostF))
      #expect(
        try session.player.readerTexts() == expectedTexts(rule.holds(constant, hostF)),
        "\(constant) \(rule.name) f with f=\(hostF)")
    }
  }

  @Test(arguments: ConditionFixtures.floatRules)
  func floatComparisonOfAVariableWithItselfFollowsIEEE(rule: FloatRule) throws {
    let removed = rule.foldsOnItself ? hostFloatNames : []
    let session = try ConditionReaders.hosted(
      showing: rule.build(host.f, host.f), namesTheFoldNeverReads: removed)

    for hostF in ConditionFixtures.hostFloats {
      session.apply(host.floatWrites(hostF))
      #expect(
        try session.player.readerTexts() == expectedTexts(rule.holds(hostF, hostF)),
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
  private static let nonStrictRules = ConditionFixtures.floatRules.filter { $0.name.contains("=") }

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
    words >= Self.hostOperandWords ? ConditionFixtures.hostFloats : Self.finiteHostFloats
  }

  private static let finiteHostFloats: [Float] = [-2, 0, 1]

  /// A plain-variable operand (under 3 words) never reads its divisor, so the document does not
  /// declare it.
  private func unusedDivisors(leftWords: Int, rightWords: Int) -> Set<String> {
    let leftUnused: Set = leftWords < Self.hostOperandWords ? [host.divisorF.name] : []
    let rightUnused: Set = rightWords < Self.hostOperandWords ? [host.divisorG.name] : []
    return leftUnused.union(rightUnused)
  }

  private func expectIEEEResults(
    of rule: FloatRule, leftWords: Int, rightWords: Int,
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let left = operand(host.floatF, over: host.divisorF, words: leftWords, padding: "leftPad")
    let right = operand(host.floatG, over: host.divisorG, words: rightWords, padding: "rightPad")
    let session = try ConditionReaders.hosted(
      showing: rule.build(left, right),
      namesTheFoldNeverReads: unusedDivisors(leftWords: leftWords, rightWords: rightWords))

    for hostF in hostValues(words: leftWords) {
      for hostG in hostValues(words: rightWords) {
        session.apply(host.floatWrites(hostF) + host.floatWrites(hostG, toG: true))
        #expect(
          try session.player.readerTexts()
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

  @Test(arguments: ConditionFixtures.floatRules)
  func floatComparisonOfTheLongestOperandsMainPlaysFollowsIEEE(rule: FloatRule) throws {
    try expectIEEEResults(
      of: rule, leftWords: Self.leftWordsOfMainsLongest,
      rightWords: Self.longestOperandWordsMainPlays - Self.leftWordsOfMainsLongest)
  }

  @Test(arguments: ConditionFixtures.floatRules)
  func floatComparisonOfTheLongestSumOfOperandsFollowsIEEE(rule: FloatRule) throws {
    try expectIEEEResults(
      of: rule, leftWords: Self.longestSideOfNonStrict,
      rightWords: Self.longestSumOfNonStrict - Self.longestSideOfNonStrict)
  }

  /// `|a| -1 STEP` is the operand's words and three more.
  @Test(arguments: nonStrictRules)
  func nonStrictComparisonOfASideOneWordPastTheLongestIsRefused(rule: FloatRule) {
    let leftWords = Self.longestSideOfNonStrict + 1
    let left = operand(host.floatF, over: host.divisorF, words: leftWords, padding: "leftPad")
    let right = operand(host.floatG, over: host.divisorG, words: 1, padding: "rightPad")

    #expect(
      throws: RemoteEncodingError.expressionTooLong(
        terms: leftWords + 3, limit: WireLimits.maxExpressionSize)
    ) {
      try ConditionReaders.hosted(showing: rule.build(left, right))
    }
  }

  private static let leftWordsOfTheRefusedSum = 15

  /// Both operands and the STEP word are written once, so a sum of operand words past the longest
  /// is refused: 15 + 17 is one word more than `longestSumOfNonStrict`.
  @Test(arguments: ConditionFixtures.floatRules)
  func aComparisonOfOperandsOneWordPastTheLongestSumIsRefused(rule: FloatRule) {
    let leftWords = Self.leftWordsOfTheRefusedSum
    let rightWords = Self.longestSumOfNonStrict + 1 - leftWords
    let left = operand(host.floatF, over: host.divisorF, words: leftWords, padding: "leftPad")
    let right = operand(host.floatG, over: host.divisorG, words: rightWords, padding: "rightPad")

    #expect(
      throws: RemoteEncodingError.expressionTooLong(
        terms: leftWords + rightWords + 1, limit: WireLimits.maxExpressionSize)
    ) {
      try ConditionReaders.hosted(showing: rule.build(left, right))
    }
  }

  /// Each float expression the document of `condition` declares, as its words with an operator
  /// spelled by id and a reference as `ref`: ids shift between documents, shapes do not.
  private func floatExpressionShapes(of condition: RemoteBool) throws -> [[String]] {
    let document = ConditionReaders.document(RemoteText("shown").visible(if: condition))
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
  @Test(arguments: ConditionFixtures.floatRules, [hostOperandWords, longestSideOfNonStrict])
  func everyFloatAComparisonWritesByIDEndsInStep(rule: FloatRule, leftWords: Int) throws {
    let left = operand(host.floatF, over: host.divisorF, words: leftWords, padding: "leftPad")
    let right = operand(host.floatG, over: host.divisorG, words: 2, padding: "rightPad")
    var written = try floatExpressionShapes(of: rule.build(left, right))
    for baseline in try floatExpressionShapes(of: host.a) {
      written.firstIndex(of: baseline).map { _ = written.remove(at: $0) }
    }

    let step = "op\(FloatExpressionOperator.idStep)"
    #expect(!written.isEmpty)
    #expect(written.allSatisfy { $0.last == step }, "\(written)")
  }

  @Test(arguments: ConditionFixtures.floatRules)
  func aNegatedFloatComparisonIsTheNegationOfItsIEEEValue(rule: FloatRule) throws {
    let session = try ConditionReaders.hosted(showing: !rule.build(host.f, host.g))

    for hostF in ConditionFixtures.hostFloats {
      for hostG in ConditionFixtures.hostFloats {
        session.apply(host.floatWrites(hostF) + host.floatWrites(hostG, toG: true))
        #expect(
          try session.player.readerTexts() == expectedTexts(!rule.holds(hostF, hostG)),
          "!(f \(rule.name) g) with f=\(hostF), g=\(hostG)")
      }
    }
  }

  // MARK: Conditions combined

  @Test(arguments: hostBools, ConditionFixtures.hostIntPairs)
  func aBoolAndedWithAnIntComparisonAtTheEdgesIsTheLogicalAnd(hostA: Int, hosts: IntPair)
    throws
  {
    let (hostX, hostY) = (hosts.first, hosts.second)
    let condition = host.a && (host.x < host.y)
    let writes: [ReaderHostWrite] = [
      .integer(host.boolA.name, hostA), .integer(host.intX.name, hostX),
      .integer(host.intY.name, hostY),
    ]

    let texts = try ConditionReaders.shown(condition, after: writes)

    #expect(texts == expectedTexts(hostA != ConditionFixtures.zeroHostInt && hostX < hostY))
  }

  @Test(arguments: hostBools, ConditionFixtures.hostFloatPairs)
  func aBoolOredWithAFloatComparisonWithNaNIsTheLogicalOr(hostA: Int, hosts: FloatPair) throws {
    let (hostF, hostG) = (hosts.first, hosts.second)
    let condition = host.a || (host.f <= host.g)
    let hostWrites =
      [ReaderHostWrite.integer(host.boolA.name, hostA)] + host.floatWrites(hostF)
      + host.floatWrites(hostG, toG: true)

    let texts = try ConditionReaders.shown(condition, after: hostWrites)

    #expect(texts == expectedTexts(hostA != ConditionFixtures.zeroHostInt || hostF <= hostG))
  }

  @Test(
    arguments: [ConditionFixtures.zeroHostInt, ConditionFixtures.oneHostInt],
    ConditionFixtures.hostIntPairs)
  func aNegatedBoolOredWithAnIntEqualityIsTheNegatedLogicalOr(hostA: Int, hosts: IntPair) throws {
    let condition = !(host.a || (host.x == host.y))
    let writes: [ReaderHostWrite] = [
      .integer(host.boolA.name, hostA), .integer(host.intX.name, hosts.first),
      .integer(host.intY.name, hosts.second),
    ]

    let texts = try ConditionReaders.shown(condition, after: writes)

    #expect(
      texts
        == expectedTexts(!(hostA != ConditionFixtures.zeroHostInt || hosts.first == hosts.second)))
  }

  private static let hostIntAndFloatPairs = ConditionFixtures.hostInts.flatMap { hostX in
    ConditionFixtures.hostFloats.map { hostF in IntAndFloat(hostInt: hostX, hostFloat: hostF) }
  }

  struct IntAndFloat: CustomTestStringConvertible {
    let hostInt: Int
    let hostFloat: Float
    var testDescription: String { "\(hostInt),\(hostFloat)" }
  }

  @Test(arguments: hostIntAndFloatPairs)
  func anIntegersFloatViewAtMostAFloatWithNaNIsIEEE(hosts: IntAndFloat) throws {
    let condition = RemoteFloat(host.x) <= host.f
    let hostWrites =
      [ReaderHostWrite.integer(host.intX.name, hosts.hostInt)]
      + host.floatWrites(hosts.hostFloat)

    let texts = try ConditionReaders.shown(condition, after: hostWrites)

    #expect(texts == expectedTexts(Float(hosts.hostInt) <= hosts.hostFloat))
  }

  /// An integer's float view cannot be NaN, so only the float side is checked: one expression
  /// fewer than a float variable on that side, which is checked too.
  @Test func anIntegersFloatViewAtMostAFloatWritesOneExpressionFewerThanAFloatVariable() throws {
    let withIntegerView = try floatExpressionShapes(of: RemoteFloat(host.x) <= host.f)
    let withFloatVariable = try floatExpressionShapes(of: RemoteFloat(host.floatG) <= host.f)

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
    let withSystemValue = try floatExpressionShapes(of: RemoteFloat(value) <= host.f)
    let withFloatVariable = try floatExpressionShapes(of: RemoteFloat(host.floatG) <= host.f)

    #expect(withSystemValue.count == withFloatVariable.count - 1)
  }

  /// The Swift player writes the host's clock into the animation time and, with no wall clock,
  /// into `continuousSecondOfHour`, so a NaN clock makes `<=` false: both keep the NaN check.
  @Test(arguments: [RemoteSystemValue.animationTime, .continuousSecondOfHour])
  func aHostClockedSystemValueAtMostALimitIsFalseForANaNClock(value: RemoteSystemValue) throws {
    let hosted = try ConditionReaders.hosted(showing: RemoteFloat(value) <= host.f)
    hosted.apply(host.floatWrites(Self.clockLimit))

    #expect(try hosted.player.readerTexts() == expectedTexts(true))
    #expect(try hosted.player.readerTexts(timeSeconds: .nan) == expectedTexts(false))
  }

  /// A limit above any clock the test sets.
  private static let clockLimit: Float = 1_000

  // MARK: Constant conditions (RemoteBoolean.kt:214-224: a constant is 0 or non-zero)

  @Test(arguments: [true, false])
  func aConstantConditionShowsItsBranch(constant: Bool) throws {
    let texts = try ConditionReaders.shown(RemoteBool(constant), after: [])

    #expect(texts == expectedTexts(constant))
  }

  struct ConstantComparison: CustomTestStringConvertible {
    let label: String
    let condition: RemoteBool
    let holds: Bool
    var testDescription: String { label }
  }

  private static let constantA = 3
  private static let constantB = 4

  private static let constantComparisons = [
    ConstantComparison(
      label: "3 == 3", condition: RemoteInt(constantA) == RemoteInt(constantA), holds: true),
    ConstantComparison(
      label: "3 == 4", condition: RemoteInt(constantA) == RemoteInt(constantB), holds: false),
    ConstantComparison(
      label: "3 < 4", condition: RemoteInt(constantA) < RemoteInt(constantB), holds: true),
    ConstantComparison(
      label: "4 < 3", condition: RemoteInt(constantB) < RemoteInt(constantA), holds: false),
    ConstantComparison(
      label: "!(3 == 3)", condition: !(RemoteInt(constantA) == RemoteInt(constantA)), holds: false),
  ]

  @Test(arguments: constantComparisons)
  func aComparisonOfConstantsShowsItsBranch(comparison: ConstantComparison) throws {
    let texts = try ConditionReaders.shown(comparison.condition, after: [])

    #expect(texts == expectedTexts(comparison.holds))
  }

  @Test(arguments: ConditionFixtures.intRules, ConditionFixtures.hostIntPairs)
  func anIntComparisonOfTwoConstantsIsExactAtTheInt32Edges(rule: IntRule, pair: IntPair) throws {
    let condition = rule.build(RemoteInt(pair.first), RemoteInt(pair.second))

    let texts = try ConditionReaders.shown(condition, after: [])

    #expect(texts == expectedTexts(rule.holds(pair.first, pair.second)))
  }

  @Test(arguments: ConditionFixtures.floatRules, ConditionFixtures.constantFloatPairs)
  func aFloatComparisonOfTwoConstantsFollowsIEEE(rule: FloatRule, pair: FloatPair) throws {
    let condition = rule.build(RemoteFloat(Double(pair.first)), RemoteFloat(Double(pair.second)))

    let texts = try ConditionReaders.shown(condition, after: [])

    #expect(texts == expectedTexts(rule.holds(pair.first, pair.second)))
  }

  // MARK: @RemoteState Bool before and after a tap toggle

  #if RemoteState
    private struct ToggledCondition: RemoteView {
      @RemoteState private var isOn: RemoteBool
      let negated: Bool

      init(initially: Bool, negated: Bool) {
        _isOn = RemoteState(wrappedValue: RemoteBool(initially))
        self.negated = negated
      }

      var body: some RemoteView {
        RemoteVStack {
          ConditionReadersView(condition: negated ? !isOn : isOn)
          RemoteColor.blue.frame(
            width: ConditionReaders.tapBoxSide,
            height: ConditionReaders.tapBoxSide
          )
          .onTapGesture($isOn.toggle())
        }
      }
    }

    /// The condition holds when the state's current value is true (false when negated); the first
    /// cell is the load-time value, then after each tap.
    @Test(arguments: [true, false], [true, false])
    func aStateConditionIsReadByEveryReaderBeforeAndAfterEachToggle(
      initially: Bool, negated: Bool
    ) throws {
      let tapsToCheck = 3
      let session = try ConditionReaders.open(
        ToggledCondition(initially: initially, negated: negated))
      var current = initially

      for tap in 0..<tapsToCheck {
        #expect(
          try session.readerTexts() == expectedTexts(current != negated),
          "after \(tap) taps")
        try ConditionReaders.tapTheOnlyButton(in: session, at: Double(tap))
        current.toggle()
      }
      #expect(
        try session.readerTexts() == expectedTexts(current != negated),
        "after \(tapsToCheck) taps")
    }
  #endif

  // MARK: What counts as shown

  /// Gone removes a subtree from layout and semantics; invisible keeps its layout but draws nothing
  /// (AndroidX `Component.java` visibility). Texts under invisible stay among those the player
  /// shows and leave those a person sees.
  @Test func goneAndInvisibleSubtreesAreSkippedByTheirOwnWalks() throws {
    let shownText = "shown"
    let underInvisible = "underInvisible"
    let underGone = "underGone"
    let session = try ConditionReaders.open(
      RemoteVStack {
        RemoteText(shownText)
        RemoteVStack { RemoteText(underInvisible) }.hidden()
        RemoteVStack { RemoteText(underGone) }.visible(if: host.a)
      })

    #expect(try session.shownTexts() == [shownText, underInvisible])
    #expect(try session.seenTexts() == [shownText])
  }

  // MARK: Conditions that differ only in the sign of a zero (IEEE 754, 1 / +0.0 is +infinity and
  // 1 / -0.0 is -infinity)

  private static let positiveZero: Float = 0
  private static let negativeZero: Float = -0.0

  /// Host values of the numerator: below zero, above zero, and zero (0 / 0 is NaN).
  private static let signedNumerators: [Float] = [-1, 1, 0]

  /// `x / +0.0 > 0` and `x / -0.0 > 0`: two conditions whose operands encode differently.
  private var overPositiveZero: RemoteBool {
    RemoteFloat(host.floatF) / RemoteFloat(Self.positiveZero) > 0
  }
  private var overNegativeZero: RemoteBool {
    RemoteFloat(host.floatF) / RemoteFloat(Self.negativeZero) > 0
  }

  private func holdsOverPositiveZero(_ numerator: Float) -> Bool {
    numerator / Self.positiveZero > 0
  }
  private func holdsOverNegativeZero(_ numerator: Float) -> Bool {
    numerator / Self.negativeZero > 0
  }

  @Test(arguments: signedNumerators)
  func anAndOfConditionsDifferingInTheSignOfAZeroIsNotFoldedToOne(numerator: Float) throws {
    let texts = try ConditionReaders.shown(
      overPositiveZero && overNegativeZero, after: [.float(host.floatF.name, numerator)])

    #expect(
      texts
        == expectedTexts(holdsOverPositiveZero(numerator) && holdsOverNegativeZero(numerator)),
      "numerator=\(numerator)")
  }

  @Test(arguments: signedNumerators)
  func anOrOfConditionsDifferingInTheSignOfAZeroIsNotFoldedToOne(numerator: Float) throws {
    let texts = try ConditionReaders.shown(
      overPositiveZero || overNegativeZero, after: [.float(host.floatF.name, numerator)])

    #expect(
      texts
        == expectedTexts(holdsOverPositiveZero(numerator) || holdsOverNegativeZero(numerator)),
      "numerator=\(numerator)")
  }

  @Test(arguments: signedNumerators)
  func anAndWithTheNegationOfADifferingZeroConditionIsNotFoldedToFalse(numerator: Float) throws {
    let texts = try ConditionReaders.shown(
      overPositiveZero && !overNegativeZero, after: [.float(host.floatF.name, numerator)])

    #expect(
      texts
        == expectedTexts(holdsOverPositiveZero(numerator) && !holdsOverNegativeZero(numerator)),
      "numerator=\(numerator)")
  }

  @Test(arguments: signedNumerators)
  func anOrderingOfValuesDifferingInTheSignOfAZeroIsNotFoldedAsASelfComparison(numerator: Float)
    throws
  {
    let below = RemoteFloat(host.floatF) / RemoteFloat(Self.positiveZero)
    let above = RemoteFloat(host.floatF) / RemoteFloat(Self.negativeZero)

    let texts = try ConditionReaders.shown(
      below < above, after: [.float(host.floatF.name, numerator)])

    #expect(
      texts == expectedTexts(numerator / Self.positiveZero < numerator / Self.negativeZero),
      "numerator=\(numerator)")
  }
}
