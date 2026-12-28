import RcCreation
import RcCreationAppleUI
import Testing

/// The controls that do not take an author's style yet: what they draw with one, and what SwiftUI
/// draws.
@Suite struct RemoteThemeAuthorGapTests {
  private static let red = ExpectedColor.same(0xFF0000)

  struct Cell: CustomTestStringConvertible {
    let reader: ThemeReader
    let style: ThemeReader.AuthorsStyle

    var testDescription: String { "\(style) on \(reader)" }
  }

  private func session(_ cell: Cell) throws -> ThemeSession {
    let color = Self.red.remoteColor
    return try ThemeSession {
      switch cell.style {
      case .foregroundStyle: cell.reader.view.foregroundStyle(color)
      case .tint: cell.reader.view.tint(color)
      }
    }
  }

  /// Where SwiftUI draws the style too, the known issues below state what is right.
  static let ignoringCells: [Cell] =
    [.switchOff, .stepper, .segments, .destructiveBorderedButton].map {
      Cell(reader: $0, style: .tint)
    }
    + [
      .segments, .navigationRow, .circularGauge, .capacityGauge, .linearGauge,
      .destructiveBorderlessButton, .destructiveBorderedButton, .destructiveProminentButton,
    ].map { Cell(reader: $0, style: .foregroundStyle) }

  @Test(arguments: ignoringCells)
  func aStyleAControlDoesNotTakeChangesNothing(cell: Cell) throws {
    let session = try self.session(cell)

    for appearance in ThemeAppearance.allCases {
      let expected = ThemePainting.expected(cell.reader, inside: [], in: appearance)
      let drawn = ThemePainting.drawn(
        by: try session.root(in: appearance), of: cell.reader,
        lineColors: Set(expected.lines.map(\.argb)))
      #expect(drawn == expected, "\(appearance)")
    }
  }

  static let titledControls: [ThemeReader] = [.switchOff, .stepper, .linearProgress]

  @Test(arguments: titledControls)
  func aControlsTitleTakesTheForegroundStyle(reader: ThemeReader) throws {
    let titleColor = try self.session(Cell(reader: reader, style: .foregroundStyle))
      .textColors(in: .light).first

    withKnownIssue("The titles of controls do not take foregroundStyle yet; tracked separately") {
      #expect(titleColor == Self.red.argb(in: .light))
    }
  }

  @Test func aSwitchThatIsOnTakesTheTint() throws {
    let colors = try self.session(Cell(reader: .switchOn, style: .tint)).colors(in: .light)

    withKnownIssue("A switch does not take tint yet; tracked separately") {
      #expect(colors.contains(Self.red.argb(in: .light)))
    }
  }
}
