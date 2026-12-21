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
}
