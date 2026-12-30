import RcCreation
import RcCreationAppleUI
import RcCreationFoundation
import Testing

/// Which documents hold a theme's variable, where it may stand in them, and which are refused.
@Suite struct RemoteThemeLiveLengthWireTests {
  private static let start = LiveLengthSession.startLength
  private static let written = 20.0
  private static let authorsThickness: RemoteFloat = 3
  private static let iconSize = 24.0

  static let readers = LiveLengthReader.allCases
  static let labels = LiveLengthReader.labels
  static let viewsThatReadNothing = SpacingReader.viewsThatReadNothing

  @Test(arguments: readers)
  func aReadersDocumentDeclaresTheVariable(reader: LiveLengthReader) throws {
    let bytes = try SpacingDocument.bytes(
      reader.view.themed(reader.field, LiveLengthSession.variable()))

    #expect(
      try LiveLengthWire.variableNames(in: bytes) == [LiveLengthSession.variableName])
  }

  /// `RowLayout` uses the word raw in version 4: androidx 4cd983e99fe1, RowLayout.java:234 and 454.
  @Test(arguments: readers)
  func aRowsSpacingIsANumber(reader: LiveLengthReader) throws {
    let variable = LiveLengthSession.variable()

    for length in [variable, variable * 2] {
      let bytes = try SpacingDocument.bytes(reader.view.themed(reader.field, length))
      #expect(try LiveLengthWire.spacingsOfRows(in: bytes).allSatisfy { $0.isFinite })
    }
  }

  @Test(arguments: labels)
  func aLabelHasOneRowWhoseSpacingIsANumber(label: LiveLengthReader) throws {
    let bytes = try SpacingDocument.bytes(
      label.view.themed(.labelIconSpacing, LiveLengthSession.variable()))

    let spacings = try LiveLengthWire.spacingsOfRows(in: bytes)
    #expect(spacings.count == 1)
    #expect(spacings.allSatisfy { $0.isFinite })
  }

  /// The iPhone player draws a text at the start of its view, padding or not: the gap is a box.
  @Test(arguments: labels)
  func aLabelsVariableGapIsNoPaddingOfItsTitle(label: LiveLengthReader) throws {
    let bytes = try SpacingDocument.bytes(
      label.view.themed(.labelIconSpacing, LiveLengthSession.variable()))
    let withoutVariable = try SpacingDocument.bytes(label.view)

    #expect(
      try LiveLengthWire.paddingCount(in: bytes) == LiveLengthWire.paddingCount(in: withoutVariable)
    )
  }

  // MARK: The author's own length

  @Test(arguments: viewsThatReadNothing)
  func anAuthorsLengthLeavesTheVariableOut(reader: SpacingReader) throws {
    let variable = LiveLengthSession.variable()
    let bytes = try SpacingDocument.bytes(
      reader.view.themed(.stackSpacing, variable).themed(.defaultPadding, variable))

    #expect(try LiveLengthWire.variableNames(in: bytes).isEmpty)
    #expect(try bytes == SpacingDocument.bytes(reader.view))
  }

  @Test func anAuthorsZeroLeavesTheVariableOut() throws {
    let variable = LiveLengthSession.variable()
    let authored = RemoteHStack(spacing: 0) {
      SpacingReader.square().padding(0)
      SpacingReader.square()
    }

    let bytes = try SpacingDocument.bytes(
      authored.themed(.stackSpacing, variable).themed(.defaultPadding, variable))

    #expect(try LiveLengthWire.variableNames(in: bytes).isEmpty)
    #expect(try bytes == SpacingDocument.bytes(authored))
  }

  @Test func anAuthorsThicknessLeavesTheVariableOut() throws {
    for axis in [RemoteDivider.Axis.horizontal, .vertical] {
      let authored = RemoteDivider(axis, thickness: Self.authorsThickness)

      let bytes = try SpacingDocument.bytes(
        authored.themed(.dividerThickness, LiveLengthSession.variable()))

      #expect(try LiveLengthWire.variableNames(in: bytes).isEmpty)
      #expect(try bytes == SpacingDocument.bytes(authored))
    }
  }

  // MARK: The size of an icon

  @Test func anIconOfAVariableSizeIsRefused() {
    let variable = LiveLengthSession.variable()

    for size in [variable, variable * 2] {
      #expect(throws: RemoteEncodingError.self) {
        try SpacingDocument.bytes(
          RemoteIcon(.heartFill).environment(\.baseTheme.iconSize, size))
      }
      #expect(throws: RemoteEncodingError.self) {
        try SpacingDocument.bytes(
          RemoteIcon(.heartFill, size: nil).environment(\.baseTheme.iconSize, size))
      }
    }
  }

  @Test func aNearerNumberHidesAVariableIconSize() throws {
    let icon = RemoteIcon(.heartFill)
      .environment(\.baseTheme.iconSize, RemoteFloat(Self.iconSize))

    #expect(
      try SpacingDocument.bytes(
        icon.environment(\.baseTheme.iconSize, LiveLengthSession.variable()))
        == SpacingDocument.bytes(icon))
  }

  @Test(arguments: viewsThatReadNothing)
  func aViewWithoutAThemesIconEncodes(reader: SpacingReader) throws {
    let themed = reader.view.environment(\.baseTheme.iconSize, LiveLengthSession.variable())

    #expect(try SpacingDocument.bytes(themed) == SpacingDocument.bytes(reader.view))
  }

  @Test(arguments: readers)
  func aReaderOfAnotherLengthEncodes(reader: LiveLengthReader) throws {
    let themed = reader.view.environment(\.baseTheme.iconSize, LiveLengthSession.variable())

    #expect(try SpacingDocument.bytes(themed) == SpacingDocument.bytes(reader.view))
  }

  // MARK: A control that draws a divider

  @Test func aSteppersLineFollowsTheHost() throws {
    let line = ThemeFieldValue.nearest.color
    let session = try LiveLengthSession {
      ThemeReader.stepper.view
        .environment(\.appleTheme.stepperDivider, line.remoteColor)
        .themed(.dividerThickness, LiveLengthSession.variable())
    }
    func lineWidths() throws -> [Float] {
      try session.session.shownNodes(in: .light)
        .filter { $0.backgroundARGB == line.light.argb }.map(\.widthValue)
    }

    #expect(try lineWidths() == [Float(Self.start)])
    #expect(session.write(Self.written))
    #expect(try lineWidths() == [Float(Self.written)])
  }

  @Test func aListsLineFollowsTheHost() throws {
    let line = ThemeFieldValue.nearest.color
    let session = try LiveLengthSession {
      ThemeReader.list.view
        .environment(\.appleTheme.separator, line.remoteColor)
        .environment(\.appleTheme.separatorThickness, LiveLengthSession.variable())
    }
    func lineHeights() throws -> Set<Float> {
      Set(
        try session.session.shownNodes(in: .light)
          .filter { $0.backgroundARGB == line.light.argb }.map(\.heightValue))
    }

    #expect(try lineHeights() == [Float(Self.start)])
    #expect(session.write(Self.written))
    #expect(try lineHeights() == [Float(Self.written)])
  }
}
