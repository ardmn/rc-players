import Foundation
import RcCreationAppleUI
import RcCreationFoundation
import RcCreationTestSupport
import RcWireOperations
import Testing

@testable import RcCreation

/// The comparison with main's documents reports every difference except the allowed expressions.
@Suite struct MainDocumentComparisonTests {
  /// The id main's document gives the variable `flag`: the first id a document hands out.
  private static let flagVariableID: Int32 = 42
  /// Mask bits of an `IntegerExpression` whose words are all ids or operators: `flag ABS` (two
  /// words) and a Bool read (three words).
  private static let twoWordReferenceMask: Int32 = 0b11
  private static let boolReadMask: Int32 = 0b111
  private static let unexpectedIntegerExpression = IntegerExpression(
    id: 4000, mask: twoWordReferenceMask, values: [flagVariableID, IntegerExpressionOperator.iAbs])
  private static let changedConstantValue: Int32 = 2000
  private static let changedWidth: Int32 = 391
  /// Where the unexpected expression goes: after the document's first two operations.
  private static let unexpectedExpressionPosition = 2

  /// The ids the two documents give the first inserted expression: they differ per document.
  private static let ourFirstExpressionID: Int32 = 4000
  private static let mainFirstExpressionID: Int32 = 5000

  /// Inserts the expression `flag ABS` with id `firstID`, then `reads ABS` with the next id.
  private func insertingExpressions(
    into document: WireDocument, firstID: Int32, reads: Int32
  ) -> WireDocument {
    var document = document
    let first = IntegerExpression(
      id: firstID, mask: Self.twoWordReferenceMask,
      values: [Self.flagVariableID, IntegerExpressionOperator.iAbs])
    let second = IntegerExpression(
      id: firstID + 1, mask: Self.twoWordReferenceMask,
      values: [reads, IntegerExpressionOperator.iAbs])
    document.operations.insert(
      contentsOf: [.integerExpression(first), .integerExpression(second)],
      at: Self.unexpectedExpressionPosition)
    return document
  }

  private func differencesWhenTheSecondExpressionReads(
    ourReference: Int32, mainReference: Int32
  ) throws -> [String] {
    let main = try WireDocument.load(
      from: Array(
        try #require(
          Data(
            base64Encoded: RemoteAppleUITests.mainToggleDocumentBase64,
            options: .ignoreUnknownCharacters))))
    let ours = insertingExpressions(
      into: try ourDocument(), firstID: Self.ourFirstExpressionID, reads: ourReference)
    let mainWithExpressions = insertingExpressions(
      into: main, firstID: Self.mainFirstExpressionID, reads: mainReference)
    return try MainDocumentComparison.differences(
      ours: try ours.save(),
      mainBase64: Data(try mainWithExpressions.save()).base64EncodedString())
  }

  @Test func anIDInsideAnIntegerExpressionIsMatchedByItsDefiningOperation() throws {
    #expect(
      try differencesWhenTheSecondExpressionReads(
        ourReference: Self.ourFirstExpressionID, mainReference: Self.mainFirstExpressionID) == [])
  }

  @Test func anIDInsideAnIntegerExpressionThatReadsAnotherExpressionIsReported() throws {
    #expect(
      try !differencesWhenTheSecondExpressionReads(
        ourReference: Self.flagVariableID, mainReference: Self.mainFirstExpressionID
      ).isEmpty)
  }

  private func ourDocument() throws -> WireDocument {
    let flag = RemoteVariable("flag", default: false)
    let bytes = try RemoteDocument(width: 390, height: 100) {
      RemoteToggle("Wi-Fi", isOn: flag)
    }.encode()
    return try WireDocument.load(from: bytes)
  }

  private func differences(of document: WireDocument) throws -> [String] {
    try MainDocumentComparison.differences(
      ours: try document.save(), mainBase64: RemoteAppleUITests.mainToggleDocumentBase64)
  }

  @Test func theDocumentOfTheToggleViewEqualsMainsExceptTheAllowedExpressions() throws {
    #expect(try differences(of: ourDocument()) == [])
  }

  @Test func aChangedDocumentSizeIsReported() throws {
    var document = try ourDocument()
    document.width = Self.changedWidth

    #expect(try !differences(of: document).isEmpty)
  }

  @Test func aChangedConstantValueIsReported() throws {
    var document = try ourDocument()
    let index = try #require(
      document.operations.firstIndex { if case .integerConstant = $0 { true } else { false } })
    document.operations[index] = .integerConstant(
      IntegerConstant(id: Self.flagVariableID, value: Self.changedConstantValue))

    #expect(try !differences(of: document).isEmpty)
  }

  @Test func anUnexpectedIntegerExpressionIsReported() throws {
    var document = try ourDocument()
    document.operations.insert(
      .integerExpression(Self.unexpectedIntegerExpression), at: Self.unexpectedExpressionPosition)

    #expect(try !differences(of: document).isEmpty)
  }

  @Test func aReferenceToTheWrongExpressionIsReported() throws {
    var document = try ourDocument()
    let index = try #require(
      document.operations.firstIndex { if case .stateLayout = $0 { true } else { false } })
    guard case .stateLayout(var layout) = document.operations[index] else {
      Issue.record("the operation at \(index) is not a state layout")
      return
    }
    layout.indexId += 1
    document.operations[index] = .stateLayout(layout)

    #expect(try !differences(of: document).isEmpty)
  }

  /// A literal that equals the id of an inserted expression is not that expression's variable:
  /// main holds the variable's id as a literal where ours holds the expression's.
  @Test func aLiteralEqualToAnInsertedExpressionsIDIsNotRewritten() throws {
    var document = try ourDocument()
    let boolRead = try #require(
      document.operations.lazy.compactMap { operation -> IntegerExpression? in
        if case .integerExpression(let expression) = operation, expression.mask == Self.boolReadMask
        {
          expression
        } else {
          nil
        }
      }.first)
    let constantIndex = try #require(
      document.operations.firstIndex { if case .integerConstant = $0 { true } else { false } })
    guard case .integerConstant(let constant) = document.operations[constantIndex] else {
      Issue.record("the operation at \(constantIndex) is not an integer constant")
      return
    }
    var main = try WireDocument.load(
      from: Array(
        try #require(
          Data(
            base64Encoded: RemoteAppleUITests.mainToggleDocumentBase64,
            options: .ignoreUnknownCharacters))))
    main.operations[constantIndex] = .integerConstant(
      IntegerConstant(id: constant.id, value: boolRead.values[0]))
    document.operations[constantIndex] = .integerConstant(
      IntegerConstant(id: constant.id, value: boolRead.id))

    let differences = try MainDocumentComparison.differences(
      ours: try document.save(), mainBase64: Data(try main.save()).base64EncodedString())

    #expect(!differences.isEmpty)
  }

  /// A write goes to the variable, never to the expression that reads it: a toggle whose target is
  /// the `flag SIGN ABS` expression changes nothing the document shows.
  @Test func aWriteTargetThatIsTheBoolReadExpressionIsReported() throws {
    var document = try ourDocument()
    let boolReadID = try #require(
      document.operations.lazy.compactMap { operation -> Int32? in
        if case .integerExpression(let expression) = operation, expression.mask == Self.boolReadMask
        {
          expression.id
        } else {
          nil
        }
      }.first)
    let index = try #require(
      document.operations.firstIndex {
        if case .valueIntegerExpressionChangeActionOperation = $0 { true } else { false }
      })
    guard case .valueIntegerExpressionChangeActionOperation(var toggle) = document.operations[index]
    else {
      Issue.record("the operation at \(index) is not a toggle")
      return
    }
    toggle.targetValueId = IdEncoding.longIdOffset + Int64(boolReadID)
    document.operations[index] = .valueIntegerExpressionChangeActionOperation(toggle)

    #expect(try !differences(of: document).isEmpty)
  }

  /// A toggle flips a Bool variable: one that is no variable of either document is reported even
  /// where both documents name it alike.
  @Test func aToggleOfAnIDThatIsNoVariableIsReported() throws {
    let notAVariable: Int32 = 3999
    var ours = try ourDocument()
    var main = try WireDocument.load(
      from: Array(
        try #require(
          Data(
            base64Encoded: RemoteAppleUITests.mainToggleDocumentBase64,
            options: .ignoreUnknownCharacters))))
    for index in ours.operations.indices {
      if case .integerExpression(var expression) = ours.operations[index],
        expression.values.last == IntegerExpressionOperator.iXor
      {
        expression.values[0] = notAVariable
        ours.operations[index] = .integerExpression(expression)
      }
    }
    for index in main.operations.indices {
      if case .integerExpression(var expression) = main.operations[index],
        expression.values.last == IntegerExpressionOperator.iSub
      {
        expression.values[1] = notAVariable
        main.operations[index] = .integerExpression(expression)
      }
    }

    let differences = try MainDocumentComparison.differences(
      ours: try ours.save(), mainBase64: Data(try main.save()).base64EncodedString())

    #expect(!differences.isEmpty)
  }
}
