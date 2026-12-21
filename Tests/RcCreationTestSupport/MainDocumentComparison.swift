import Foundation
import RcWireOperations

/// Compares a document RcCreation writes with the document main wrote for the same views, where
/// only integer expressions may differ: the toggle's expression and a Bool read.
public enum MainDocumentComparison {
  /// The first id a document hands out; every smaller integer is a plain value.
  private static let firstDocumentID = 42

  /// Whether the documents hold the same operations once integer expressions are left out. An id
  /// an expression or an Int variable defines (a Bool read is an expression over its variable)
  /// is one placeholder; other ids are renumbered by first appearance, so a shifted id matches.
  public static func equalExceptIntegerExpressions(_ ours: [UInt8], mainBase64: String) throws
    -> Bool
  {
    guard let main = Data(base64Encoded: mainBase64, options: .ignoreUnknownCharacters) else {
      return false
    }
    return try operationsWithoutExpressions(ours) == operationsWithoutExpressions([UInt8](main))
  }

  private static func operationsWithoutExpressions(_ bytes: [UInt8]) throws -> [String] {
    let operations = try WireDocument.load(from: bytes).operations
    let expressionIDs = Set(
      operations.compactMap { operation -> Int? in
        switch operation {
        case .integerExpression: documentIDs(in: String(describing: operation)).first?.number
        case .namedVariable(let variable) where variable.varType == NamedVariable.int:
          Int(variable.varId)
        default: nil
        }
      })
    var firstSeen: [Int: Int] = [:]
    return operations.compactMap { operation in
      if case .integerExpression = operation { return nil }
      var text = String(describing: operation)
      let idsInOperation = documentIDs(in: text)
      let labels = idsInOperation.map { id in
        if expressionIDs.contains(id.number) { return "#expression" }
        let index = firstSeen[id.number] ?? firstSeen.count
        firstSeen[id.number] = index
        return "#\(index)"
      }
      for (id, label) in zip(idsInOperation, labels).reversed() {
        text.replaceSubrange(id.range, with: label)
      }
      return text
    }
  }

  /// The integers in `text` that can be ids, in order: decimal ones, and the hexadecimal payload of
  /// a NaN, which is how a float field holds an id. A negative number is a component id.
  private static func documentIDs(in text: String) -> [(number: Int, range: Range<String.Index>)] {
    let pattern = #"(?<![\w.-])\d+(?![\w.])|(?<=snan\(0x)[0-9a-f]+"#
    var found: [(number: Int, range: Range<String.Index>)] = []
    var searchStart = text.startIndex
    while let range = text.range(
      of: pattern, options: .regularExpression, range: searchStart..<text.endIndex)
    {
      let isHexadecimal = text[..<range.lowerBound].hasSuffix("0x")
      if let number = Int(text[range], radix: isHexadecimal ? 16 : 10), number >= firstDocumentID {
        found.append((number, range))
      }
      searchStart = range.upperBound
    }
    return found
  }
}
