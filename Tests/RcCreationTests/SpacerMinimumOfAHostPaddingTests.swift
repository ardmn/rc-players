import RcCreation
import RcNativePlayerCore
import RcWireOperations
import Testing

/// A flexible spacer in a row is at least its least length plus the padding inside it, also while
/// the host changes that padding.
@Suite struct SpacerMinimumOfAHostPaddingTests {
  /// SwiftUI's least length of a `Spacer()`.
  private static let swiftUIMinLength: Double = 8
  private static let retinaDisplayScale: Double = 2
  private static let scales = [1, retinaDisplayScale]
  private static let startPadding: Double = 2
  private static let paddingName = "inset"
  private static let hostPadding = RemoteFloat(
    RemoteVariable(paddingName, default: startPadding))

  @Test(arguments: [0, swiftUIMinLength], scales)
  func theMinimumFollowsThePadding(minLength: Double, displayScale: Double) throws {
    let spacer = RemoteSpacer(minLength: minLength).padding(.horizontal, Self.hostPadding)

    try expectMinimum(of: spacer, displayScale: displayScale) { minLength + 2 * $0 }
  }

  /// SwiftUI keeps 20 empty points for a `Spacer(minLength: 0)` with a padding of 10 on both sides
  /// in a row without room (`ImageRenderer`, macOS 27.2).
  @Test func aSpacerWithoutALeastLengthIsAtLeastItsPadding() throws {
    let padding: Double = 10
    let padded = RemoteSpacer(minLength: 0).padding(.horizontal, RemoteFloat(padding))
    let paddedInTheme = RemoteSpacer().padding(.horizontal, RemoteFloat(padding))
      .environment(\.baseTheme.stackSpacing, 0)

    #expect(try Self.minimumWidth(of: padded) == Float(2 * padding))
    #expect(try Self.minimumWidth(of: paddedInTheme) == Float(2 * padding))
    #expect(try Self.minimumWidth(of: RemoteSpacer(minLength: 0)) == 0)
  }

  /// A least size is never below 0 (`RemoteDocument`).
  @Test func aNegativePaddingGivesNoLeastLengthBelowZero() throws {
    let spacer = RemoteSpacer(minLength: 0).padding(.horizontal, RemoteFloat(-10))

    #expect(try Self.minimumWidth(of: spacer) == 0)
  }

  @Test(arguments: [0, swiftUIMinLength], scales)
  func theHostCannotTakeTheLeastLengthBelowZero(minLength: Double, displayScale: Double) throws {
    let spacer = RemoteSpacer(minLength: minLength).padding(.horizontal, Self.hostPadding)
    let session = try NativeSwiftDocumentSession.open(
      data: Self.document(spacer, displayScale: displayScale).encodedData())

    #expect(session.setFloat(-10, for: Self.paddingName))

    #expect(try Self.minimumWidth(in: session) == 0)
  }

  /// The room of `Spacer(minLength:).padding(.horizontal, inner).padding(.horizontal, outer)` in a
  /// row without room, recorded in SwiftUI (`ImageRenderer`, macOS 27.2).
  struct PaddingInAPadding {
    let minLength: Double
    let inner: Double
    let outer: Double
    let room: Float
  }

  @Test(arguments: [
    PaddingInAPadding(minLength: 8, inner: -20, outer: 10, room: 20),
    PaddingInAPadding(minLength: 8, inner: -10, outer: 10, room: 20),
    PaddingInAPadding(minLength: 0, inner: -10, outer: 10, room: 20),
    PaddingInAPadding(minLength: 8, inner: -20, outer: 15, room: 30),
    PaddingInAPadding(minLength: 8, inner: 10, outer: -20, room: 0),
  ])
  func aNegativePaddingTakesNothingFromThePaddingAroundIt(scene: PaddingInAPadding) throws {
    func spacer(_ inner: RemoteFloat) -> some RemoteView {
      RemoteSpacer(minLength: scene.minLength).padding(.horizontal, inner)
        .padding(.horizontal, RemoteFloat(scene.outer))
    }
    let session = try NativeSwiftDocumentSession.open(
      data: Self.document(spacer(Self.hostPadding), displayScale: 1).encodedData())

    #expect(session.setFloat(Float(scene.inner), for: Self.paddingName))

    #expect(try Self.minimumWidth(in: session) == scene.room)
    #expect(try Self.minimumWidth(of: spacer(RemoteFloat(scene.inner))) == scene.room)
  }

  /// Its sides cancel each other, so there is nothing to limit at 0.
  @Test func aPaddingThatAddsNothingWritesNothingMore() throws {
    let spacer = RemoteSpacer().environment(\.baseTheme.stackSpacing, Self.hostPadding)
    let moved = RemoteSpacer().padding(RemoteEdgeInsets(leading: -1, trailing: 1))
      .environment(\.baseTheme.stackSpacing, Self.hostPadding)

    #expect(try Self.expressionWords(in: moved) == Self.expressionWords(in: spacer))
  }

  /// One limit at 0 for the sum, not another for the host's length alone.
  @Test func aNumberOutsideAHostLengthIsLimitedWithIt() throws {
    let spacer = RemoteSpacer().environment(\.baseTheme.stackSpacing, Self.hostPadding)
    let moved = RemoteSpacer().padding(.leading, -10)
      .environment(\.baseTheme.stackSpacing, Self.hostPadding)

    let limits = try Self.expressionWords(in: spacer).joined().count
    let numberAndSum = 2

    #expect(try Self.expressionWords(in: moved).joined().count == limits + numberAndSum)
  }

  @Test func numbersBetweenTwoHostPaddingsAreWrittenAsOne() throws {
    let inside = RemoteSpacer().padding(.leading, Self.hostPadding)
    let oneByOne = inside.padding(.leading, -1).padding(.leading, -2).padding(.leading, -3)
    let atOnce = inside.padding(.leading, -6)

    let words = try Self.expressionWords(in: oneByOne.padding(.leading, Self.hostPadding))

    #expect(try words == Self.expressionWords(in: atOnce.padding(.leading, Self.hostPadding)))
  }

  /// Only the padding of -10 that stands inside can take all that is there: then 10 are left.
  @Test func theOrderOfTheNumbersBetweenTwoHostPaddingsCounts() throws {
    let inside = RemoteSpacer(minLength: 0).padding(.leading, Self.hostPadding)
    let lessThenMore = inside.padding(.leading, -10).padding(.leading, 10)
    let moreThenLess = inside.padding(.leading, 10).padding(.leading, -10)

    try expectMinimum(of: lessThenMore.padding(.leading, Self.hostPadding), displayScale: 1) {
      10 + $0
    }
    try expectMinimum(of: moreThenLess.padding(.leading, Self.hostPadding), displayScale: 1) {
      $0 + $0
    }
  }

  /// The words of each expression as bits: an operator is a NaN, which equals nothing.
  private static func expressionWords(in spacer: some RemoteView) throws -> [[UInt32]] {
    try WireDocument.load(from: document(spacer, displayScale: 1).encode()).operations
      .compactMap {
        if case .floatExpression(let part) = $0 { part.expression.map(\.bitPattern) } else { nil }
      }
  }

  /// SwiftUI: 34 points for two squares of 10, the gap of 7 on each side and no spacer.
  @Test func aNegativePaddingLeavesTheGapOfTheRow() throws {
    let gap: Double = 7
    let document = RemoteDocument(width: 100, height: 100) {
      RemoteHStack(spacing: gap) {
        RemoteColor.red.frame(width: 10, height: 10)
        RemoteSpacer(minLength: Self.swiftUIMinLength).padding(.leading, Self.hostPadding)
        RemoteColor.red.frame(width: 10, height: 10)
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())

    #expect(session.setFloat(-20, for: Self.paddingName))

    let row = try #require(Self.shownChildren(of: try session.snapshot().root).first)
    #expect(Self.shownChildren(of: row)[1].minimumWidth == Float(gap))
  }

  /// The gap of a row stands inside the spacer's box: SwiftUI keeps it beside a spacer that has
  /// shrunk to nothing.
  @Test func aSpacerWithoutALeastLengthKeepsTheGapOfItsRow() throws {
    let gap: Double = 7
    let document = RemoteDocument(width: 100, height: 100) {
      RemoteHStack(spacing: gap) {
        RemoteColor.red.frame(width: 10, height: 10)
        RemoteSpacer(minLength: 0)
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
    let row = try #require(Self.shownChildren(of: try session.snapshot().root).first)

    #expect(Self.shownChildren(of: row).last?.minimumWidth == Float(gap))
  }

  /// One padding fits the 32 words of an expression (`Limits.java:66`), both sides do not.
  @Test(arguments: scales)
  func theMinimumFollowsAPaddingThatIsALongExpression(displayScale: Double) throws {
    let additions = 7
    let padding = (0..<additions).reduce(Self.hostPadding) { sum, _ in sum + 1 }
    let spacer = RemoteSpacer(minLength: Self.swiftUIMinLength).padding(.horizontal, padding)

    try expectMinimum(of: spacer, displayScale: displayScale) {
      Self.swiftUIMinLength + 2 * ($0 + Double(additions))
    }
  }

  @Test(arguments: scales)
  func theMinimumFollowsManyPaddings(displayScale: Double) throws {
    let padding = Self.hostPadding
    let spacer = RemoteSpacer(minLength: Self.swiftUIMinLength)
      .padding(padding).padding(padding).padding(padding).padding(padding).padding(padding)
      .padding(padding).padding(padding).padding(padding).padding(padding)
    let paddings = 9

    try expectMinimum(of: spacer, displayScale: displayScale) {
      Self.swiftUIMinLength + Double(2 * paddings) * $0
    }
  }

  /// The theme's gap is the least length of a spacer that names none.
  @Test func theMinimumFollowsALongGapOfTheTheme() throws {
    let additions = 15
    let gap = (0..<additions).reduce(Self.hostPadding) { sum, _ in sum + 1 }
    let sidePadding: Double = 3
    let spacer = RemoteSpacer().padding(.horizontal, RemoteFloat(sidePadding))
      .environment(\.baseTheme.stackSpacing, gap)

    try expectMinimum(of: spacer, displayScale: 1) {
      $0 + Double(additions) + 2 * sidePadding
    }
  }

  /// An exact width leaves no minimum to write: the one expression is the padding in pixels.
  @Test func aSpacerWithAnExactWidthWritesOnlyItsPadding() throws {
    let framed = RemoteSpacer().padding(.horizontal, Self.hostPadding + 1).frame(width: 100)
    let document = Self.document(framed, displayScale: Self.retinaDisplayScale)

    let expressions = try WireDocument.load(from: document.encode()).operations.filter {
      if case .floatExpression = $0 { true } else { false }
    }

    #expect(expressions.count == 1)
  }

  /// `0` and `-0` are one variable, declared with the default that the document reads first: the
  /// padding's top is written before its trailing edge.
  @Test func theFirstReadOfAVariableGivesItsDefault() throws {
    func read(_ defaultValue: Double) -> RemoteFloat {
      RemoteFloat(RemoteVariable(Self.paddingName, default: defaultValue))
    }
    let spacer = RemoteSpacer().padding(RemoteEdgeInsets(top: read(0), trailing: read(-0.0)))

    let operations = try WireDocument.load(from: Self.document(spacer, displayScale: 1).encode())
      .operations
    let defaults = operations.compactMap { operation -> Float? in
      if case .floatConstant(let constant) = operation { constant.value } else { nil }
    }

    #expect(defaults.map(\.sign) == [.plus])
  }

  private static func document(_ spacer: some RemoteView, displayScale: Double) -> RemoteDocument {
    RemoteDocument(width: 100, height: 100, displayScale: displayScale) {
      RemoteHStack { spacer }
    }
  }

  /// Plays `spacer`, then lets the host double the padding.
  private func expectMinimum(
    of spacer: some RemoteView, displayScale: Double,
    sourceLocation: SourceLocation = #_sourceLocation, isPoints points: (Double) -> Double
  ) throws {
    let session = try NativeSwiftDocumentSession.open(
      data: Self.document(spacer, displayScale: displayScale).encodedData())

    for padding in [Self.startPadding, 2 * Self.startPadding] {
      #expect(session.setFloat(Float(padding), for: Self.paddingName))

      #expect(
        try Self.minimumWidth(in: session) == Float(points(padding) * displayScale),
        "a padding of \(padding)", sourceLocation: sourceLocation)
    }
  }

  private static func minimumWidth(of spacer: some RemoteView) throws -> Float {
    try minimumWidth(
      in: NativeSwiftDocumentSession.open(
        data: document(spacer, displayScale: 1).encodedData()))
  }

  private static func minimumWidth(in session: NativeSwiftDocumentSession) throws -> Float {
    let row = try #require(shownChildren(of: try session.snapshot().root).first)
    return try #require(shownChildren(of: row).first).minimumWidth
  }

  /// The children of `node`, past the player's own `content` node.
  private static func shownChildren(of node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    node.children.flatMap { $0.kind == .content ? $0.children : [$0] }
  }
}
