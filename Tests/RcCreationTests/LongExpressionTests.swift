import RcCreation
import RcNativePlayerCore
import RcWireOperations
import Testing

/// An expression of the wire holds 32 words (`Limits.java:66`); a longer one is written in parts.
@Suite struct LongExpressionTests {
  private static let limit = 32
  private static let start: Double = 3
  private static let name = "start"
  private static let variable = RemoteFloat(RemoteVariable(name, default: start))

  /// `additions` ones added to the variable: a sum of `2 * additions + 1` words.
  private static func sum(additions: Int) -> RemoteFloat {
    (0..<additions).reduce(variable) { sum, _ in sum + 1 }
  }

  struct Expression: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let length: RemoteFloat
    /// What it is when the variable is `$0`.
    let value: @Sendable (Double) -> Double
  }

  static let expressions = [
    Expression(testDescription: "the longest sum in one part", length: sum(additions: 15)) {
      $0 + 15
    },
    Expression(testDescription: "one addition more", length: sum(additions: 16)) { $0 + 16 },
    Expression(testDescription: "a hundred additions", length: sum(additions: 100)) { $0 + 100 },
    Expression(testDescription: "a long right side", length: 100 - sum(additions: 15)) {
      100 - ($0 + 15)
    },
    Expression(testDescription: "two long sides", length: sum(additions: 15) * sum(additions: 15)) {
      ($0 + 15) * ($0 + 15)
    },
    Expression(
      testDescription: "a magnitude of 32 words", length: (0 - sum(additions: 14)).magnitude
    ) { abs(0 - ($0 + 14)) },
    Expression(
      testDescription: "a magnitude of 33 words",
      length: (sum(additions: 14).magnitude + 1).magnitude
    ) { $0 + 15 },
  ]

  /// The width of a view is the value of its expression, also after the host writes the variable.
  @Test(arguments: expressions, [1, 2.0])
  func aLongExpressionKeepsItsValue(expression: Expression, displayScale: Double) throws {
    let document = Self.document(width: expression.length, displayScale: displayScale)
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())

    for written in [Self.start, 2 * Self.start] {
      #expect(session.setFloat(Float(written), for: Self.name))
      let views = Self.views(under: try session.snapshot().root)
      let sized = views.filter { $0.widthType == NativeSwiftDimensionType.exact }

      #expect(sized.map(\.widthValue) == [Float(expression.value(written) * displayScale)])
    }
  }

  /// Every part but the last holds 31 words, 15 additions, and a short operand stays where it is.
  @Test(arguments: [(sum(additions: 300), 20), (100 - sum(additions: 15), 2)])
  func aLongExpressionIsWrittenInFewParts(length: RemoteFloat, parts: Int) throws {
    let document = Self.document(width: length, displayScale: 1)

    let lengths = try WireDocument.load(from: document.encode()).operations.compactMap {
      if case .floatExpression(let part) = $0 { part.expression.count } else { nil }
    }

    #expect(lengths.count == parts)
    #expect(lengths.allSatisfy { $0 <= Self.limit })
  }

  /// A number that the wire can't hold is refused wherever a part ends.
  @Test(arguments: [Double.nan, .infinity, -.infinity], 13...17)
  func aLongExpressionRefusesANumberThatIsNotFinite(number: Double, additions: Int) {
    let length = Self.sum(additions: additions) + RemoteFloat(number) + 1

    #expect(throws: RemoteEncodingError.nonFiniteValue) {
      try Self.document(width: length, displayScale: 1).encode()
    }
  }

  private static func document(width: RemoteFloat, displayScale: Double) -> RemoteDocument {
    RemoteDocument(width: 4000, height: 100, displayScale: displayScale) {
      RemoteColor.red.frame(width: width, height: 10)
    }
  }

  private static func views(under node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    [node] + node.children.flatMap(views)
  }
}
