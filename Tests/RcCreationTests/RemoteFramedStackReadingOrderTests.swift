import RcCreation
import RcWireOperations
import Testing

/// A variable has the default of its first read, and a view's modifiers are read before its children.
@Suite struct RemoteFramedStackReadingOrderTests {
  /// Two spellings of one text, which Swift takes as equal.
  enum Spelling: String, CaseIterable {
    case composed = "\u{e9}"
    case decomposed = "e\u{301}"

    var other: Spelling { self == .composed ? .decomposed : .composed }
    var name: RemoteString { RemoteString(RemoteVariable("name", default: rawValue)) }
  }

  @Test(arguments: Spelling.allCases, [1, 2])
  func aFramedRowIsReadBeforeItsChildren(ofRow: Spelling, childCount: Int) throws {
    let row = RemoteHStack(spacing: 4) {
      RemoteForEach(0..<childCount, id: \.self) { _ in RemoteText(ofRow.other.name) }
    }
    .frame(width: 100)
    .accessibilityLabel(ofRow.name)

    #expect(try spellings(in: row) == [Array(ofRow.rawValue.utf8)])
  }

  @Test(arguments: Spelling.allCases, [1, 2])
  func aFramedColumnIsReadBeforeItsChildren(ofColumn: Spelling, childCount: Int) throws {
    let column = RemoteVStack(spacing: 4) {
      RemoteForEach(0..<childCount, id: \.self) { _ in RemoteText(ofColumn.other.name) }
    }
    .frame(height: 100)
    .accessibilityLabel(ofColumn.name)

    #expect(try spellings(in: column) == [Array(ofColumn.rawValue.utf8)])
  }

  /// The bytes of each spelling the document of `view` declares.
  private func spellings(in view: some RemoteView) throws -> [[UInt8]] {
    let bytes = try RemoteDocument(width: 200, height: 200) { view }.encode()
    return try WireDocument.load(from: bytes).operations.compactMap { operation in
      guard case .textData(let data) = operation, data.text == Spelling.composed.rawValue else {
        return nil
      }
      return Array(data.text.utf8)
    }
  }
}
