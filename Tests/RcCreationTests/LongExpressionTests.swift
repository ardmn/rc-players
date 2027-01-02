import RcCreation
import RcNativePlayerCore
import RcWireOperations
import Testing

/// An expression of the wire holds 32 words (`Limits.java:66`); a longer one is written in parts.
@Suite struct LongExpressionTests {
  private static let limit = 32
  private static let start: Double = 3
  private static let pressed: Double = 10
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
      #expect(
        try Self.exactWidths(in: session) == [Float(expression.value(written) * displayScale)])
    }
  }

  /// Every part but the last holds 31 words, 15 additions, and a short operand stays where it is.
  @Test(arguments: [(sum(additions: 300), 20), (100 - sum(additions: 15), 2)])
  func aLongExpressionIsWrittenInFewParts(length: RemoteFloat, parts: Int) throws {
    let document = Self.document(width: length, displayScale: 1)

    let expressions = try Self.wordsOfExpressions(in: document)

    #expect(expressions.count == parts)
    #expect(expressions.allSatisfy { $0.count <= Self.limit })
  }

  /// The first part of the longer sum has the words of the shorter one.
  @Test(arguments: [[15, 16], [16, 15]])
  func aPartWithTheWordsOfAnotherExpressionIsNotWrittenAgain(additions: [Int]) throws {
    let document = RemoteDocument(width: 4000, height: 100, displayScale: 1) {
      RemoteColor.red.frame(width: Self.sum(additions: additions[0]), height: 10)
      RemoteColor.red.frame(width: Self.sum(additions: additions[1]), height: 10)
    }

    let expressions = try Self.wordsOfExpressions(in: document)

    #expect(expressions.count == 2)
    #expect(Set(expressions).count == 2)
  }

  /// 17 doublings are 131,072 reads of the variable, and the players take 200,000 words at most.
  @Test func anExpressionThatRepeatsItsPartsWritesEachOnce() throws {
    let doublings = 17
    let length = (0..<doublings).reduce(Self.variable) { doubled, _ in doubled + doubled }
    let start = 1.0 / 4096

    let document = Self.document(width: length, displayScale: 1)
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())

    #expect(session.setFloat(Float(start), for: Self.name))
    #expect(try Self.exactWidths(in: session) == [32])
  }

  /// A press evaluates only the expression that its action names, so a part would still hold the
  /// value of the last frame (`CoreDocument.java:716-723`).
  @Test func anActionReadsWhatTheActionBeforeItWrote() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: Self.document(writing: Self.sum(additions: 15)).encodedData())
    let row = try #require(Self.views(under: try session.snapshot().root).first { $0.isClickable })

    _ = try session.click(componentID: row.componentID, timeSeconds: 0)

    #expect(try Self.exactWidths(in: session) == [Float(Self.pressed + 15)])
  }

  @Test func anActionRefusesAnExpressionOfSeveralParts() {
    #expect(throws: RemoteEncodingError.expressionTooLong(terms: 33, limit: Self.limit)) {
      try Self.document(writing: Self.sum(additions: 16)).encode()
    }
  }

  /// An action of each kind whose value holds `sum(additions: 16)`.
  static let longWrites: [RemoteAction] = {
    let sum = Self.sum(additions: 16)
    let count = RemoteVariable("count", default: 0)
    return [
      .set(RemoteVariable("width", default: 2.0), to: RemoteFloat(RemoteInt(truncating: sum))),
      .set(count, to: RemoteInt(truncating: sum)),
      .set(count, to: RemoteInt(truncating: sum) + 1),
      .host("number", value: sum),
      .host("text", value: RemoteString(sum, decimals: 0)),
      .host("text", value: "about " + RemoteString(sum, decimals: 0)),
      .host(
        "text", value: (RemoteInt(truncating: sum) > 3).select(ifTrue: "some", ifFalse: "none")),
    ]
  }()

  /// Also inside a conversion or a text, and when a view has declared the parts.
  @Test(arguments: longWrites, [false, true])
  func anActionRefusesALongExpressionInsideItsValue(write: RemoteAction, isShownByAView: Bool) {
    let document = RemoteDocument(width: 4000, height: 100, displayScale: 1) {
      if isShownByAView { RemoteColor.red.frame(width: Self.sum(additions: 16), height: 10) }
      RemoteColor.red.frame(width: 10, height: 10).onTapGesture(write)
    }

    #expect(throws: RemoteEncodingError.expressionTooLong(terms: 33, limit: Self.limit)) {
      try document.encode()
    }
  }

  /// Its press writes `pressed` to the variable, and then `length` to the width.
  private static func document(writing length: RemoteFloat) -> RemoteDocument {
    let width = RemoteVariable("width", default: 2.0)
    return RemoteDocument(width: 4000, height: 100, displayScale: 1) {
      RemoteColor.red.frame(width: RemoteFloat(width), height: 10)
        .onTapGesture(
          .set(RemoteVariable(name, default: start), to: pressed), .set(width, to: length))
    }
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

  /// As bits: a reference is a NaN, which equals nothing.
  private static func wordsOfExpressions(in document: RemoteDocument) throws -> [[UInt32]] {
    try WireDocument.load(from: document.encode()).operations.compactMap {
      if case .floatExpression(let part) = $0 { part.expression.map(\.bitPattern) } else { nil }
    }
  }

  private static func exactWidths(in session: NativeSwiftDocumentSession) throws -> [Float] {
    views(under: try session.snapshot().root)
      .filter { $0.widthType == NativeSwiftDimensionType.exact }.map(\.widthValue)
  }

  private static func views(under node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    [node] + node.children.flatMap(views)
  }
}
