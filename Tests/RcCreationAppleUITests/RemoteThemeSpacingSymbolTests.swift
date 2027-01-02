import RcCreation
import RcCreationAppleUI
import RcCreationFoundation
import Testing

/// The side of an icon, and the symbol of a label beside its title.
@Suite struct RemoteThemeSpacingSymbolTests {
  private static let themesSpacing = 24.5
  private static let themesScale = 2.0
  private static let themesIconSize = 50.0
  private static let authorsIconSize = 11.0
  private static let systemSpacing = 8.0
  private static let systemScale = 1.2
  /// Sides are read to a thousandth of a point.
  private static let ratioTolerance = 0.001

  /// A font and its point size at the default text size (Apple HIG, Typography).
  struct SizedFont: CustomTestStringConvertible {
    let font: RemoteFont
    let pointSize: Double

    var testDescription: String { "\(pointSize) points" }
  }

  private static let largestFixedSize = 60.0
  static let fonts: [SizedFont] = [
    SizedFont(font: .largeTitle, pointSize: 34), SizedFont(font: .title3, pointSize: 20),
    SizedFont(font: .headline, pointSize: 17), SizedFont(font: .callout, pointSize: 16),
    SizedFont(font: .system(size: largestFixedSize), pointSize: largestFixedSize),
  ]

  private func boxes(@RemoteViewBuilder of content: () -> some RemoteView) throws -> SpacingBoxes {
    SpacingBoxes(drawnBy: try ThemeSession(content: content).root(in: .light), hasSymbol: true)
  }

  @Test(arguments: fonts)
  func aLabelsSymbolIsTheFontTimesTheThemesScale(sized: SizedFont) throws {
    let label = RemoteLabel("Favourites", symbol: .starFill).font(sized.font)

    let withoutTheme = try boxes { label }
    let themed = try boxes { label.environment(\.baseTheme.labelIconScale, Self.themesScale) }

    #expect(
      withoutTheme
        == SpacingBoxes(
          distances: [Self.systemSpacing], symbolSide: sized.pointSize * Self.systemScale))
    #expect(
      themed
        == SpacingBoxes(
          distances: [Self.systemSpacing], symbolSide: sized.pointSize * Self.themesScale))
  }

  @Test func aLabelReadsNeitherAnIconsSizeNorARowsSpacing() throws {
    let label = RemoteLabel("Favourites", symbol: .starFill)

    #expect(
      try SpacingDocument.bytes(
        label.environment(\.baseTheme.iconSize, RemoteFloat(Self.themesIconSize))
          .environment(\.baseTheme.stackSpacing, RemoteFloat(Self.themesSpacing)))
        == SpacingDocument.bytes(label))
  }

  enum ButtonStyle: CaseIterable {
    case plain, borderless, bordered, borderedProminent

    func applied(to button: RemoteButton<RemoteLabel>) -> AnyRemoteView {
      switch self {
      case .plain: AnyRemoteView(button.buttonStyle(.plain))
      case .borderless: AnyRemoteView(button.buttonStyle(.borderless))
      case .bordered: AnyRemoteView(button.buttonStyle(.bordered))
      case .borderedProminent: AnyRemoteView(button.buttonStyle(.borderedProminent))
      }
    }
  }

  @Test(arguments: ButtonStyle.allCases)
  func aButtonsSymbolStandsAsTheThemeSays(style: ButtonStyle) throws {
    let button = style.applied(
      to: RemoteButton("Favourites", symbol: .starFill, action: .host("open")))

    let withoutTheme = try boxes { button }
    let themed = try boxes {
      button.environment(\.baseTheme.labelIconSpacing, RemoteFloat(Self.themesSpacing))
        .environment(\.baseTheme.labelIconScale, Self.themesScale)
    }

    // The font is the style's own, so the scales are compared and not a side.
    #expect(themed.distances == [Self.themesSpacing])
    let sides = zip(themed.symbolSides, withoutTheme.symbolSides)
    #expect(themed.symbolSides.count == 2)
    for (themedSide, side) in sides {
      #expect(abs(themedSide / side - Self.themesScale / Self.systemScale) < Self.ratioTolerance)
    }
  }

  @Test func theAuthorsIconSizeWinsInsideATheme() throws {
    let icon = RemoteIcon(.heartFill)
    let authored = RemoteIcon(.heartFill, size: Self.authorsIconSize)
    let views = RemoteVStack {
      authored
      icon.iconSize(Self.authorsIconSize)
      RemoteIcon(.heartFill, size: Self.themesSpacing).iconSize(Self.authorsIconSize)
      icon
    }

    #expect(
      try SpacingDocument.bytes(
        views.environment(\.baseTheme.iconSize, RemoteFloat(Self.themesIconSize)))
        == SpacingDocument.bytes(
          RemoteVStack {
            authored
            authored
            authored
            RemoteIcon(.heartFill, size: Self.themesIconSize)
          }))
  }

  @Test func anIconOfNilSizeIsTheThemes() throws {
    let icon = RemoteIcon(.heartFill, size: nil)

    #expect(
      try SpacingDocument.bytes(
        icon.environment(\.baseTheme.iconSize, RemoteFloat(Self.themesIconSize)))
        == SpacingDocument.bytes(RemoteIcon(.heartFill, size: Self.themesIconSize)))
  }

  /// Not a number is no size: neither the theme's nor another one stands in for it.
  @Test func aSizeThatIsNotANumberIsRefused() {
    let icon = RemoteIcon(.heartFill, size: Self.authorsIconSize)
    let label = RemoteLabel("Favourites", symbol: .starFill)

    #expect(throws: RemoteEncodingError.nonFiniteValue) {
      try SpacingDocument.bytes(RemoteIcon(.heartFill, size: .nan))
    }
    #expect(throws: RemoteEncodingError.nonFiniteValue) {
      try SpacingDocument.bytes(icon.iconSize(.nan))
    }
    #expect(throws: RemoteEncodingError.nonFiniteValue) {
      try SpacingDocument.bytes(label.environment(\.baseTheme.labelIconScale, .nan))
    }
  }

  @Test func theFontDoesNotChangeAnIcon() throws {
    let icon = RemoteIcon(.heartFill).environment(
      \.baseTheme.iconSize, RemoteFloat(Self.themesIconSize))

    #expect(
      try SpacingDocument.bytes(icon.font(.largeTitle))
        == SpacingDocument.bytes(RemoteIcon(.heartFill, size: Self.themesIconSize)))
  }
}
