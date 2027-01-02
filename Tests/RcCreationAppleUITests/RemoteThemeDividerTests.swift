import RcCreation
import RcCreationAppleUI
import RcCreationFoundation
import Testing

/// A divider's colour and thickness against a plain colour in a frame, as main draws a divider.
@Suite struct RemoteThemeDividerTests {
  /// Pixels a point: a Mac's, two iPhones', and an Android phone's fraction.
  static let displayScales = [1.0, 2.0, 2.625, 3.0]
  /// The thickness of a divider without a theme.
  private static let hairline = 0.5
  /// A theme's thickness no divider here asks for.
  private static let otherThickness = 7.0

  struct Cell: CustomTestStringConvertible {
    let axis: RemoteDivider.Axis
    let thickness: Double
    let displayScale: Double

    var testDescription: String { "\(axis) \(thickness) pt at \(displayScale)" }

    static let all = [RemoteDivider.Axis.horizontal, .vertical].flatMap { axis in
      [0.0, 0.5, 3.0].flatMap { thickness in
        displayScales.map { Cell(axis: axis, thickness: thickness, displayScale: $0) }
      }
    }
  }

  private func bytes(_ view: some RemoteView, displayScale: Double = 1) throws -> [UInt8] {
    try RemoteDocument(width: 100, height: 100, displayScale: displayScale) { view }.encode()
  }

  @RemoteViewBuilder private func line(
    _ axis: RemoteDivider.Axis, thickness: Double, color: RemoteColor = .separator
  ) -> some RemoteView {
    switch axis {
    case .horizontal: color.frame(maxWidth: .infinity, height: RemoteFloat(thickness))
    case .vertical: color.frame(width: RemoteFloat(thickness), maxHeight: .infinity)
    }
  }

  @Test(arguments: Cell.all)
  func aDividerIsAsThickAsTheTheme(cell: Cell) throws {
    let divider = RemoteDivider(cell.axis)
      .environment(\.baseTheme.dividerThickness, RemoteFloat(cell.thickness))

    #expect(
      try bytes(AnyRemoteView(divider), displayScale: cell.displayScale)
        == bytes(
          AnyRemoteView(line(cell.axis, thickness: cell.thickness)),
          displayScale: cell.displayScale))
  }

  @Test(arguments: Cell.all)
  func aDividersOwnThicknessWinsOverTheTheme(cell: Cell) throws {
    let divider = RemoteDivider(cell.axis, thickness: RemoteFloat(cell.thickness))
      .environment(\.baseTheme.dividerThickness, RemoteFloat(Self.otherThickness))

    #expect(
      try bytes(AnyRemoteView(divider), displayScale: cell.displayScale)
        == bytes(
          AnyRemoteView(line(cell.axis, thickness: cell.thickness)),
          displayScale: cell.displayScale))
  }

  @Test(arguments: displayScales)
  func aDividerWithoutAThemeIsMains(displayScale: Double) throws {
    for axis in [RemoteDivider.Axis.horizontal, .vertical] {
      #expect(
        try bytes(RemoteDivider(axis), displayScale: displayScale)
          == bytes(line(axis, thickness: Self.hairline), displayScale: displayScale))
    }
  }

  @Test func aDividersColorAndThicknessAreChosenApart() throws {
    let themesColor = ThemeFieldValue.nearest.color.remoteColor
    let own = ThemeLayer.authorsColor.remoteColor
    let thickness = 3.0

    let ownThickness = RemoteDivider(thickness: RemoteFloat(thickness))
      .environment(\.baseTheme.dividerColor, themesColor)
    let ownColor = RemoteDivider(color: own)
      .environment(\.baseTheme.dividerThickness, RemoteFloat(thickness))

    #expect(
      try bytes(ownThickness)
        == bytes(line(.horizontal, thickness: thickness, color: themesColor)))
    #expect(try bytes(ownColor) == bytes(line(.horizontal, thickness: thickness, color: own)))
  }

  /// A host changes it while the document plays: the theme's length, or the divider's own.
  @Test(arguments: [RemoteDivider.Axis.horizontal, .vertical])
  func aDividerIsAsThickAsAVariable(axis: RemoteDivider.Axis) throws {
    let thickness = RemoteFloat(RemoteVariable("lineWidth", default: Self.hairline))
    let color = RemoteColor.separator
    let expected = RemoteZStack {
      switch axis {
      case .horizontal: color.frame(maxWidth: .infinity, height: thickness)
      case .vertical: color.frame(width: thickness, maxHeight: .infinity)
      }
    }

    let ofTheme = RemoteZStack { RemoteDivider(axis) }
      .environment(\.baseTheme.dividerThickness, thickness)
    let ofItsOwn = RemoteZStack { RemoteDivider(axis, thickness: thickness) }

    #expect(try bytes(ofTheme) == bytes(expected))
    #expect(try bytes(ofItsOwn) == bytes(expected))
  }

  /// The lines of `reader` inside `layers`, in the literal colour of iOS 18's separators.
  private func lineThicknesses(
    _ reader: ThemeReader, inside layers: [ThemeLayer]
  ) throws -> [Float] {
    let separator = ExpectedColor.pair(0x3C3C43, 0.29, dark: 0x545458, 0.6)
    return try ThemeSession { reader.view.inside(layers) }.shownNodes(in: .light)
      .filter { $0.backgroundARGB == separator.light.argb }
      .map { reader.hasVerticalLine ? $0.widthValue : $0.heightValue }
  }

  @Test func theStepperLineIsAsThickAsADivider() throws {
    let thickness = ThemeFieldValue.nearest

    #expect(
      try lineThicknesses(.stepper, inside: [.field(.dividerThickness, thickness)])
        == [Float(thickness.length)])
  }

  @Test func aListsLineIsNotADivider() throws {
    let thickness = ThemeFieldValue.nearest

    #expect(
      try lineThicknesses(.list, inside: [.field(.dividerThickness, thickness)])
        == [Float(Self.hairline)])
    #expect(
      try lineThicknesses(.list, inside: [.field(.separatorThickness, thickness)])
        == [Float(thickness.length)])
    #expect(
      try lineThicknesses(.horizontalDivider, inside: [.field(.separatorThickness, thickness)])
        == [Float(Self.hairline)])
  }

  @Test(arguments: 1...3)
  func aListHasLinesOnlyBetweenItsRows(rowCount: Int) throws {
    let line = ThemeFieldValue.nearest.color
    let session = try ThemeSession {
      RemoteList {
        RemoteSection { for row in 1...rowCount { RemoteText("Row \(row)") } }
      }
      .environment(\.appleTheme.separator, line.remoteColor)
    }

    let lines = try session.shownNodes(in: .light).filter {
      $0.backgroundARGB == line.light.argb
    }

    #expect(lines.count == rowCount - 1)
  }
}
