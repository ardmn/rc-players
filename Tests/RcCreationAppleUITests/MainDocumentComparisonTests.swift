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
  private static let unexpectedIntegerExpression = IntegerExpression(
    id: 4000, mask: 0b11, values: [flagVariableID, IntegerExpressionOperator.iAbs])
  private static let changedConstantValue: Int32 = 2000
  private static let changedWidth: Int32 = 391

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
      .integerExpression(Self.unexpectedIntegerExpression), at: 2)

    #expect(try !differences(of: document).isEmpty)
  }

  @Test func aReferenceToTheWrongExpressionIsReported() throws {
    var document = try ourDocument()
    let index = try #require(
      document.operations.firstIndex { if case .stateLayout = $0 { true } else { false } })
    guard case .stateLayout(var layout) = document.operations[index] else { return }
    layout.indexId += 1
    document.operations[index] = .stateLayout(layout)

    #expect(try !differences(of: document).isEmpty)
  }
}
