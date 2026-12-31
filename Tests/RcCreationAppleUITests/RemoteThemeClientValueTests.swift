import RcCreation
import RcCreationAppleUI
import RcCreationFoundation
import Testing

private struct RatingMetrics: Sendable {
  var starSize = 14.0
}

private struct RatingKey: RemoteEnvironmentKey {
  static let defaultValue = RatingMetrics()
}

/// The most stars a client shows, or `nil` for all of them.
private struct StarLimitKey: RemoteEnvironmentKey {
  static let defaultValue: Int? = 5
}

extension RemoteBaseTheme {
  fileprivate var starLimit: Int? {
    get { self[StarLimitKey.self] }
    set { self[StarLimitKey.self] = newValue }
  }
  fileprivate var rating: RatingMetrics {
    get { self[RatingKey.self] }
    set { self[RatingKey.self] = newValue }
  }
}

extension RemoteAppleTheme {
  /// A client's brand, as its own theme.
  fileprivate static let brand: RemoteAppleTheme = {
    var theme = iOS27
    theme.base.accent = .hex(RemoteThemeClientValueTests.brandRGB)
    theme.base.rating.starSize = RemoteThemeClientValueTests.brandStarSize
    return theme
  }()
}

private final class Sound: Sendable {}

/// A client's value that is an object.
private struct TapSoundKey: RemoteEnvironmentKey {
  static let defaultValue: Sound? = nil
}

/// A client's component: a star of the size and the accent the theme gives.
private struct Rating: RemoteView {
  var body: some RemoteView {
    RemoteEnvironmentReader { environment in
      environment.tint.frame(
        width: RemoteFloat(environment.baseTheme.rating.starSize), height: 1)
    }
  }
}

/// A client's own value lives in the theme beside the built-in ones and changes with it.
@Suite struct RemoteThemeClientValueTests {
  fileprivate static let brandRGB: UInt32 = 0x990044
  fileprivate static let brandStarSize = 26.0
  private static let defaultStarSize: Float = 14
  private static let changedStarSize = 31.0
  private static let changedThickness = 3.0

  /// The width and the colour of each star drawn in `view`.
  private func stars(_ view: some RemoteView) throws -> [ThemePainting.Line] {
    try ThemeSession { view }.shownNodes(in: .light).compactMap { node in
      node.backgroundARGB.map { ThemePainting.Line(argb: $0, thickness: node.widthValue) }
    }
  }

  private func sizes(_ view: some RemoteView) throws -> [Float] {
    try stars(view).map(\.thickness)
  }

  @Test(arguments: SystemTheme.allCases)
  func aThemeThatSetsNoClientsValueGivesItsDefault(system: SystemTheme) throws {
    #expect(try sizes(Rating()) == [Self.defaultStarSize])
    #expect(try sizes(Rating().appleTheme(system.theme)) == [Self.defaultStarSize])
  }

  @Test func anOptionalClientsValueHasItsDefaultUntilItIsSet() {
    let environment = RemoteEnvironmentValues()
    var unlimited = environment
    unlimited[StarLimitKey.self] = nil
    var unlimitedTheme = environment.baseTheme
    unlimitedTheme.starLimit = nil

    #expect(environment[StarLimitKey.self] == StarLimitKey.defaultValue)
    #expect(environment.baseTheme.starLimit == StarLimitKey.defaultValue)
    #expect(unlimited[StarLimitKey.self] == nil)
    #expect(unlimitedTheme.starLimit == nil)
  }

  @Test func aClientsThemeChangesItsComponentToo() throws {
    let star = ThemePainting.Line(
      argb: 0xFF00_0000 | Self.brandRGB, thickness: Float(Self.brandStarSize))

    #expect(try stars(Rating().appleTheme(.brand)) == [star])
  }

  @Test func aKeyPathSetsAClientsValue() throws {
    #expect(
      try sizes(Rating().environment(\.baseTheme.rating.starSize, Self.changedStarSize))
        == [Float(Self.changedStarSize)])
    #expect(
      try sizes(Rating().environment(\.appleTheme.base.rating.starSize, Self.changedStarSize))
        == [Float(Self.changedStarSize)])
  }

  @Test func aBuiltInValueSetInsideKeepsTheClients() throws {
    let brandSize = Float(Self.brandStarSize)
    #expect(
      try sizes(Rating().environment(\.appleTheme.toggleOff, .red).appleTheme(.brand))
        == [brandSize])
    #expect(
      try sizes(Rating().environment(\.baseTheme.accent, .red).appleTheme(.brand)) == [brandSize])
  }

  @Test func aLengthAndAClientsValueKeepEachOther() throws {
    let ratingAndLine = RemoteHStack(spacing: 0) {
      Rating()
      RemoteDivider(.vertical)
    }
    var lengthFirst = RemoteBaseTheme.iOS18
    lengthFirst.dividerThickness = RemoteFloat(Self.changedThickness)
    var both = lengthFirst
    both.rating.starSize = Self.changedStarSize
    var starFirst = RemoteBaseTheme.iOS18
    starFirst.rating.starSize = Self.changedStarSize
    starFirst.dividerThickness = RemoteFloat(Self.changedThickness)

    let changed = [Float(Self.changedStarSize), Float(Self.changedThickness)]
    #expect(try sizes(ratingAndLine.environment(\.baseTheme, both)) == changed)
    #expect(try sizes(ratingAndLine.environment(\.baseTheme, starFirst)) == changed)
    #expect(
      try sizes(ratingAndLine.environment(\.baseTheme, lengthFirst))
        == [Self.defaultStarSize, Float(Self.changedThickness)])
  }

  @Test func aWholeThemeReplacesTheClientsValueToo() throws {
    let ratings = RemoteVStack {
      Rating().appleTheme(.iOS18)
      Rating()
    }

    #expect(
      try sizes(ratings.appleTheme(.brand))
        == [Self.defaultStarSize, Float(Self.brandStarSize)])
  }

  @Test func aBaseThemeSetInsideReleasesTheObjectsOfTheOneBefore() {
    var environment = RemoteEnvironmentValues()
    weak var replacedSound: Sound?
    do {
      let sound = Sound()
      replacedSound = sound
      environment.appleTheme.base[TapSoundKey.self] = sound
    }
    #expect(replacedSound != nil)

    environment.baseTheme = .iOS27

    #expect(replacedSound == nil)
  }

  @Test func aCopyKeepsItsOwnClientsValue() throws {
    var copy = RemoteAppleTheme.brand
    copy.base.rating.starSize = Self.changedStarSize

    #expect(try sizes(Rating().appleTheme(copy)) == [Float(Self.changedStarSize)])
    #expect(try sizes(Rating().appleTheme(.brand)) == [Float(Self.brandStarSize)])
  }

  @Test func aCopyKeepsItsOwnBuiltInValues() throws {
    let changed = ThemeFieldValue.nearest.color
    var copy = RemoteAppleTheme.iOS27
    copy.base.accent = changed.remoteColor
    copy.toggleOff = changed.remoteColor
    let readers = RemoteVStack {
      ThemeReader.clientsTint.view
      ThemeReader.client(.toggleOff).view
    }

    let copysColors = try ThemeSession { readers.appleTheme(copy) }.colors(in: .light)
    let originalColors = try ThemeSession { readers.appleTheme(.iOS27) }.colors(in: .light)

    #expect(copysColors == [changed.light.argb])
    #expect(
      originalColors
        == [ExpectedTheme.iOS27.accent.light.argb, ExpectedTheme.iOS27.toggleOff.light.argb])
  }
}
