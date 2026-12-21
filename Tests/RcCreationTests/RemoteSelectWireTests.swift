import RcWireOperations
import Testing

@testable import RcCreation

/// What `RemoteBool.select` on text writes. Expected shapes come from AndroidX `RemoteBoolean.kt`
/// at be1fd5a015b8: the id list before the index (360-368), `[ifFalse, ifTrue]`, constant and
/// equal-branch folds (327-341), and the negation unwrap (343-345).
@Suite struct RemoteSelectWireTests {
  private static let yesText = "yes"
  private static let noText = "no"
  private static let sameText = "same"
  private static let hostTextNames = ["hostYes", "hostNo"]
  private static let hostTextDefaults = ["yesDefault", "noDefault"]
  private static let constantThree = 3

  /// The mask of a three-word expression whose words are all ids or operators.
  private static let allThreeWordsAreReferences: Int32 = 0b111

  enum FloatComparison: CaseIterable, CustomTestStringConvertible {
    case lessThan, lessThanOrEqual, greaterThan, greaterThanOrEqual

    var testDescription: String {
      switch self {
      case .lessThan: "<"
      case .lessThanOrEqual: "<="
      case .greaterThan: ">"
      case .greaterThanOrEqual: ">="
      }
    }

    /// The integer expressions the comparison itself writes: 0 for a STEP, 1 for the `&&` of `<=`.
    var integerExpressionsOfItsOwn: Int {
      switch self {
      case .lessThan, .greaterThan: 0
      case .lessThanOrEqual, .greaterThanOrEqual: 1
      }
    }

    func condition(_ host: ConditionHost) -> RemoteBool {
      switch self {
      case .lessThan: host.f < host.g
      case .lessThanOrEqual: host.f <= host.g
      case .greaterThan: host.f > host.g
      case .greaterThanOrEqual: host.f >= host.g
      }
    }
  }

  private let host = ConditionHost()

  private func operations(of condition: RemoteBool) throws -> [WireOperation] {
    try operations(
      of: condition.select(
        ifTrue: RemoteString(Self.yesText), ifFalse: RemoteString(Self.noText)))
  }

  private func operations(of text: RemoteString) throws -> [WireOperation] {
    let document = ConditionReaders.document(RemoteVStack { RemoteText(text) })
    return try WireDocument.load(from: document.encode()).operations
  }

  private func count(_ opCode: OpCode, in operations: [WireOperation]) -> Int {
    operations.filter { $0.opCode == opCode }.count
  }

  @Test func theIdListIsWrittenBeforeTheIndexExpression() throws {
    let opCodes = try operations(of: host.x > RemoteInt(Self.constantThree)).map(\.opCode)

    let listPosition = try #require(opCodes.firstIndex(of: .idListData))
    let expressionPosition = try #require(opCodes.firstIndex(of: .integerExpression))
    #expect(listPosition < expressionPosition)
  }

  @Test func theListHoldsTheFalseTextThenTheTrueText() throws {
    let operations = try operations(of: host.a)
    let textIDs = Dictionary(
      operations.compactMap {
        if case .textData(let entry) = $0 { (entry.text, entry.textId) } else { nil }
      },
      uniquingKeysWith: { first, _ in first })
    let lists = operations.compactMap {
      if case .idListData(let list) = $0 { list.ids } else { nil }
    }

    #expect(lists == [[try #require(textIDs[Self.noText]), try #require(textIDs[Self.yesText])]])
  }

  private func hostText(_ index: Int) -> RemoteString {
    "\(RemoteVariable(Self.hostTextNames[index], default: Self.hostTextDefaults[index]))"
  }

  /// TextLookupInt keeps a stale text when an entry changes (TextLookupInt.java:84-88 at
  /// be1fd5a015b8); TextLookup follows it (TextLookup.java:84-97).
  @Test func aHostTextBranchIsFollowedByATextLookupNotATextLookupInt() throws {
    let operations = try operations(
      of: host.a.select(ifTrue: hostText(0), ifFalse: hostText(1)))

    #expect(count(.textLookup, in: operations) == 1)
    #expect(count(.textLookupInt, in: operations) == 0)
  }

  @Test func aLiteralBranchSelectIsReadByATextLookupNotATextLookupInt() throws {
    let operations = try operations(of: host.a)

    #expect(count(.textLookup, in: operations) == 1)
    #expect(count(.textLookupInt, in: operations) == 0)
  }

  /// The overload on the variable is the same select as on `RemoteBool(variable)`, with the
  /// branches in the same order.
  @Test func aBoolVariableSelectWritesWhatItsRemoteBoolSelectWrites() throws {
    let overload = host.boolA.select(
      ifTrue: RemoteString(Self.yesText), ifFalse: RemoteString(Self.noText))

    #expect(try operations(of: overload) == operations(of: host.a))
  }

  @Test func equalHostTextBranchesWriteNoListAndNoLookup() throws {
    let operations = try operations(of: host.a.select(ifTrue: hostText(0), ifFalse: hostText(0)))

    #expect(count(.idListData, in: operations) == 0)
    #expect(count(.textLookup, in: operations) == 0)
  }

  @Test(arguments: [true, false])
  func aConstantConditionWritesNoLookupAndNoList(constant: Bool) throws {
    let operations = try operations(of: RemoteBool(constant))

    #expect(count(.textLookup, in: operations) == 0)
    #expect(count(.idListData, in: operations) == 0)
  }

  @Test func aComparisonOfConstantsWritesNoLookup() throws {
    let operations = try operations(
      of: RemoteInt(Self.constantThree) == RemoteInt(Self.constantThree))

    #expect(count(.textLookup, in: operations) == 0)
  }

  @Test func equalLiteralBranchesWriteOneTextAndNoLookup() throws {
    let operations = try operations(
      of: host.a.select(ifTrue: RemoteString(Self.sameText), ifFalse: RemoteString(Self.sameText)))
    let texts = operations.compactMap {
      if case .textData(let entry) = $0 { entry.text } else { nil }
    }

    #expect(texts == [Self.sameText])
    #expect(count(.textLookup, in: operations) == 0)
  }

  /// RemoteBoolean.kt:343-345: `!c` selects on `c` with the branches swapped.
  @Test(arguments: ConditionKind.allCases)
  func aNegatedConditionWritesWhatTheConditionWithSwappedBranchesWrites(
    kind: ConditionKind
  ) throws {
    let condition = kind.condition(host)
    let negated = (!condition).select(
      ifTrue: RemoteString(Self.yesText), ifFalse: RemoteString(Self.noText))
    let swapped = condition.select(
      ifTrue: RemoteString(Self.noText), ifFalse: RemoteString(Self.yesText))

    #expect(try operations(of: negated) == operations(of: swapped))
  }

  @Test func aDoubleNegationWritesWhatTheConditionWrites() throws {
    #expect(try operations(of: !(!host.a)) == operations(of: host.a))
  }

  /// A strict comparison is a 0/1 STEP the index reads directly. `<=` and `>=` are
  /// `!(a > b) && isNumber`: its one integer AND is the condition's own, not one `select` adds.
  @Test(arguments: FloatComparison.allCases)
  func aFloatComparisonWritesNoIntegerExpressionBeyondItsOwn(kind: FloatComparison) throws {
    let condition = kind.condition(host)

    let operations = try operations(of: condition)

    #expect(count(.textLookup, in: operations) == 1)
    #expect(count(.integerExpression, in: operations) == kind.integerExpressionsOfItsOwn)
  }

  /// A host Bool reads as `h SIGN ABS` (0 or 1), so a non-zero host value is true; AndroidX
  /// indexes by the raw `h` (RemoteBoolean.kt:214-224 is the spec's non-zero rule).
  @Test func aHostBoolSelectIsIndexedByItsSignMagnitudeOverTheDeclaredVariable() throws {
    let operations = try operations(of: host.a)
    let variableID = try #require(
      operations.compactMap { operation -> Int32? in
        if case .namedVariable(let variable) = operation, variable.name == host.boolA.name {
          variable.varId
        } else {
          nil
        }
      }.first)
    let expressions = operations.compactMap { operation -> IntegerExpression? in
      if case .integerExpression(let expression) = operation { expression } else { nil }
    }
    let lookup = try #require(
      operations.compactMap { operation -> TextLookup? in
        if case .textLookup(let lookup) = operation { lookup } else { nil }
      }.first)

    let expression = try #require(expressions.first)
    #expect(expressions.count == 1)
    #expect(
      expression.values == [
        variableID, IntegerExpressionOperator.iSign, IntegerExpressionOperator.iAbs,
      ])
    #expect(expression.mask == Self.allThreeWordsAreReferences)
    #expect(IdEncoding.idFromNanBits(Int32(bitPattern: lookup.index.bitPattern)) == expression.id)
  }

  #if RemoteState
    private struct ToggledText: RemoteView {
      @RemoteState private var isOn = false

      var body: some RemoteView {
        RemoteText(isOn.select(ifTrue: "On", ifFalse: "Off"))
      }
    }

    /// A state holds 0 or 1, so the lookup reads the state's own storage id with no expression.
    @Test func aSelectOnAStateConditionIsIndexedByTheStateIdWithoutAnExpression() throws {
      let document = ConditionReaders.document(ToggledText())
      let operations = try WireDocument.load(from: document.encode()).operations
      let storageIDs = operations.compactMap { operation -> Int32? in
        if case .integerConstant(let constant) = operation { constant.id } else { nil }
      }
      let lookup = try #require(
        operations.compactMap { operation -> TextLookup? in
          if case .textLookup(let lookup) = operation { lookup } else { nil }
        }.first)

      #expect(storageIDs.count == 1)
      #expect(
        IdEncoding.idFromNanBits(Int32(bitPattern: lookup.index.bitPattern)) == storageIDs.first)
      #expect(count(.integerExpression, in: operations) == 0)
    }
  #endif
}
