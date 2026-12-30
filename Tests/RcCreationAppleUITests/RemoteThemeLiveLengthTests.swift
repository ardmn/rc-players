import RcCreation
import RcCreationAppleUI
import RcCreationFoundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

/// Lengths of a theme that a host changes while the document plays.
@Suite struct RemoteThemeLiveLengthTests {
  private static let start = LiveLengthSession.startLength
  private static let written = 20.0
  /// A length of another theme, unlike the others here and every system one.
  private static let otherLength = 7.0
  private static let factor = 2.0

  static let readers = LiveLengthReader.allCases
  static let displayScales = [1.0, 2.0, 3.0]

  private func numberDocument(
    _ reader: LiveLengthReader, _ length: Double, displayScale: Double = 1
  ) throws -> PlayedLengths {
    try LiveLengthSession(displayScale: displayScale) {
      reader.view.themed(reader.field, RemoteFloat(length))
    }.lengths(along: reader.axis)
  }

  /// Plays `themed`, then writes each length and expects what a number gives, times `factor`.
  private func expectReaderFollows(
    _ reader: LiveLengthReader, _ themed: some RemoteView, startingAt start: Double = start,
    writing writtenLengths: [Double], factor: Double = 1, displayScale: Double = 1,
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let session = try LiveLengthSession(displayScale: displayScale) { themed }

    for (index, length) in ([start] + writtenLengths).enumerated() {
      if index > 0 { #expect(session.write(length), sourceLocation: sourceLocation) }
      let played = try session.lengths(along: reader.axis)
      #expect(
        played == reader.expected(length * factor) * displayScale, "at \(length)",
        sourceLocation: sourceLocation)
      #expect(
        try played == numberDocument(reader, length * factor, displayScale: displayScale),
        "a number of \(length)", sourceLocation: sourceLocation)
    }
  }

  // MARK: Every reader

  @Test(arguments: readers, displayScales)
  func aReaderFollowsTheHost(reader: LiveLengthReader, displayScale: Double) throws {
    try expectReaderFollows(
      reader, reader.view.themed(reader.field, LiveLengthSession.variable()),
      writing: [Self.written, 0, Self.start], displayScale: displayScale)
  }

  @Test(arguments: readers, displayScales)
  func aReaderFollowsAnExpressionOfAVariable(
    reader: LiveLengthReader, displayScale: Double
  ) throws {
    let expression = LiveLengthSession.variable() * RemoteFloat(Self.factor)

    try expectReaderFollows(
      reader, reader.view.themed(reader.field, expression),
      writing: [Self.written, 0, Self.start], factor: Self.factor, displayScale: displayScale)
  }

  /// No gap stands at the start, yet the host can open one.
  @Test(arguments: readers)
  func aVariableThatStartsAtZeroCanGrow(reader: LiveLengthReader) throws {
    try expectReaderFollows(
      reader, reader.view.themed(reader.field, LiveLengthSession.variable(startingAt: 0)),
      startingAt: 0, writing: [Self.written, 0])
  }

  @Test(arguments: readers)
  func aWholeThemeCarriesAVariable(reader: LiveLengthReader) throws {
    var theme = RemoteBaseTheme.iOS18
    reader.field.set(LiveLengthSession.variable(), in: &theme)

    try expectReaderFollows(
      reader, reader.view.environment(\.baseTheme, theme), writing: [Self.written])
  }

  // MARK: Which theme

  @Test(arguments: readers)
  func aNearerNumberWinsOverAnOuterVariable(reader: LiveLengthReader) throws {
    let numbered = reader.view.themed(reader.field, RemoteFloat(Self.otherLength))

    let bytes = try SpacingDocument.bytes(
      numbered.themed(reader.field, LiveLengthSession.variable()))

    #expect(try bytes == SpacingDocument.bytes(numbered))
    #expect(try LiveLengthWire.variableNames(in: bytes).isEmpty)
  }

  @Test(arguments: readers)
  func aNearerVariableWinsOverAnOuterNumber(reader: LiveLengthReader) throws {
    try expectReaderFollows(
      reader,
      reader.view.themed(reader.field, LiveLengthSession.variable())
        .themed(reader.field, RemoteFloat(Self.otherLength)),
      writing: [Self.written])
  }

  @Test func eachRowFollowsTheVariableOfItsOwnTheme() throws {
    let innerName = "innerLength"
    let innerVariable = RemoteFloat(RemoteVariable(innerName, default: Self.otherLength))
    let session = try LiveLengthSession {
      RemoteHStack {
        SpacingReader.square()
        SpacingReader.row.view.themed(.stackSpacing, innerVariable)
      }
      .themed(.stackSpacing, LiveLengthSession.variable())
    }

    #expect(try session.lengths().empty == [0, Self.start, Self.otherLength, 0])

    #expect(session.write(Self.written, for: innerName))
    #expect(try session.lengths().empty == [0, Self.start, Self.written, 0])
  }

  // MARK: Where a gap stands

  static let members = RemoteThemeSpacingRowTests.Member.allCases

  @Test(arguments: members, members)
  func aGapStandsWhereANumberWouldMakeOne(
    first: RemoteThemeSpacingRowTests.Member, second: RemoteThemeSpacingRowTests.Member
  ) throws {
    let row = RemoteHStack {
      SpacingReader.square()
      first.view
      second.view
      SpacingReader.square()
    }
    let session = try LiveLengthSession {
      row.themed(.stackSpacing, LiveLengthSession.variable())
    }
    func numberLengths(_ length: Double) throws -> PlayedLengths {
      try LiveLengthSession { row.themed(.stackSpacing, RemoteFloat(length)) }.lengths()
    }

    let (atStart, afterWrite) = try (numberLengths(Self.start), numberLengths(Self.written))

    #expect(try session.lengths() == atStart)
    // A row without a gap reads no variable, so its document need not declare one.
    #expect(session.write(Self.written) || atStart == afterWrite)
    #expect(try session.lengths() == afterWrite)
  }

  @Test func aViewTheHostHidesLeavesTheGapsANumberLeaves() throws {
    func rowSession(_ length: RemoteFloat) throws -> LiveLengthSession {
      try LiveLengthSession {
        RemoteHStack {
          RemoteThemeSpacingRowTests.Member.squareShownWhilePlaying.view
          SpacingReader.square()
          SpacingReader.square()
        }
        .themed(.stackSpacing, length)
      }
    }
    let live = try rowSession(LiveLengthSession.variable())
    let numbered = try rowSession(RemoteFloat(Self.written))

    #expect(live.write(Self.written))
    for session in [live, numbered] { #expect(session.hide("isShown")) }

    #expect(try live.lengths() == numbered.lengths())
    #expect(try live.lengths().empty == [0, Self.written, 0])
  }

  @Test func aColumnWithoutASpacingReadsNoVariable() throws {
    let column = SpacingReader.column.view
    let themed = column.themed(.stackSpacing, LiveLengthSession.variable())

    #expect(try LiveLengthSession { themed }.lengths(along: .vertical).empty == [0, 0, 0])
    #expect(try SpacingDocument.bytes(themed) == SpacingDocument.bytes(column))
  }

  // MARK: Padding

  /// Every set of the four edges, the empty one too.
  static let edgeSets: [RemoteEdgeSet] = (0...RemoteEdgeSet.all.rawValue).map(
    RemoteEdgeSet.init(rawValue:))

  @Test(arguments: edgeSets)
  func onlyTheGivenEdgesFollowTheVariable(edges: RemoteEdgeSet) throws {
    let padded = SpacingReader.square().padding(edges)
    let numbered = try LiveLengthSession {
      padded.themed(.defaultPadding, RemoteFloat(Self.written))
    }
    let live = try LiveLengthSession {
      padded.themed(.defaultPadding, LiveLengthSession.variable())
    }

    // Without an edge nothing reads the variable, so the document need not declare it.
    #expect(live.write(Self.written) || edges.isEmpty)

    let expected = try numbered.session.shownNodes(in: .light).map(\.layoutModifiers)
    #expect(try live.session.shownNodes(in: .light).map(\.layoutModifiers) == expected)
  }

  @Test func onePaddingAndOneGapMayShareAVariable() throws {
    let variable = LiveLengthSession.variable()
    let session = try LiveLengthSession {
      RemoteHStack {
        SpacingReader.square().padding()
        SpacingReader.square()
      }
      .themed(.stackSpacing, variable)
      .themed(.defaultPadding, variable)
    }

    #expect(try session.lengths().empty == [Self.start, Self.start * 2, 0])
    #expect(session.write(Self.written))
    #expect(try session.lengths().empty == [Self.written, Self.written * 2, 0])
  }
}
