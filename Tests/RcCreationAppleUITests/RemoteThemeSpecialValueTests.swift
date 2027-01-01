import RcCreation
import RcCreationAppleUI
import RcCreationFoundation
import Testing

/// Levels, clear, zero and live values as values of a theme.
@Suite struct RemoteThemeSpecialValueTests {
  /// `.secondary` once, and the secondary of the secondary.
  private static let secondaryLevel = 0.6
  private static let secondaryTwiceLevel = 0.36

  private static let brandRGB: UInt32 = 0x00FF00
  private static let hostWritesRGB: UInt32 = 0x123456
  /// A bordered button's fill as a fraction of its accent.
  private static let borderedFillLevel = 0.15

  /// The word the player draws for `rgb` at `opacity`.
  private func word(_ rgb: UInt32, _ opacity: Double = 1) -> UInt32 {
    ExpectedColor.same(rgb, opacity).light.argb
  }

  private static let iOS18Label = ExpectedColor.pair(0x000000, dark: 0xFFFFFF)

  private func expectText(
    _ expected: ExpectedColor, in session: ThemeSession,
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    for appearance in ThemeAppearance.allCases {
      #expect(
        try session.textColors(in: appearance) == [expected.argb(in: appearance)],
        "\(appearance)", sourceLocation: sourceLocation)
    }
  }

  private func expectSameDrawing(
    _ themed: some RemoteView, _ authored: some RemoteView,
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let themedSession = try ThemeSession { themed }
    let authoredSession = try ThemeSession { authored }
    for appearance in ThemeAppearance.allCases {
      #expect(
        try themedSession.shownNodes(in: appearance).map(\.paintedColors)
          == authoredSession.shownNodes(in: appearance).map(\.paintedColors),
        "\(appearance)", sourceLocation: sourceLocation)
    }
  }

  @Test func secondaryAsTheLabelIsTheLabelDimmedOnce() throws {
    let session = try ThemeSession {
      RemoteText("Text").environment(\.baseTheme.label, .secondary)
    }

    try expectText(Self.iOS18Label.dimmed(by: Self.secondaryLevel), in: session)
  }

  @Test func secondaryAsTheLabelInsideVibrantIsWhiteDimmed() throws {
    let session = try ThemeSession {
      RemoteText("Text").environment(\.baseTheme.label, .secondary).appleTheme(.vibrant)
    }

    try expectText(.white(Self.secondaryLevel), in: session)
  }

  @Test func secondaryAsTheLabelOfAChangedCopyIsTheCopysLabelDimmed() throws {
    var dimmedVibrant = RemoteAppleTheme.vibrant
    dimmedVibrant.base.label = .secondary
    let session = try ThemeSession { RemoteText("Text").appleTheme(dimmedVibrant) }

    try expectText(.white(Self.secondaryLevel), in: session)
  }

  @Test func secondaryThroughTheAppleThemesLabelIsDimmedToo() throws {
    var dimmedVibrant = RemoteAppleTheme.vibrant
    dimmedVibrant.label = .secondary
    let session = try ThemeSession { RemoteText("Text").appleTheme(dimmedVibrant) }

    try expectText(.white(Self.secondaryLevel), in: session)
  }

  @Test func secondaryTwiceAsTheLabelDimsTwice() throws {
    let session = try ThemeSession {
      RemoteText("Text")
        .environment(\.baseTheme.label, .secondary)
        .environment(\.baseTheme.label, .secondary)
    }

    try expectText(Self.iOS18Label.dimmed(by: Self.secondaryTwiceLevel), in: session)
  }

  @Test func secondaryAsTheLabelDimsAControlsTitleToo() throws {
    let session = try ThemeSession {
      RemoteToggle("Wi-Fi", isOn: RemoteVariable("wifi", default: false))
        .environment(\.baseTheme.label, .secondary)
    }

    try expectText(Self.iOS18Label.dimmed(by: Self.secondaryLevel), in: session)
  }

  @Test func aClearLabelDrawsAsAClearForeground() throws {
    try expectSameDrawing(
      RemoteLabel("Text", symbol: .starFill).environment(\.baseTheme.label, .clear),
      RemoteLabel("Text", symbol: .starFill).foregroundStyle(.clear))
  }

  @Test(arguments: [ThemeReader.borderlessButton, .borderedButton, .linearProgress])
  func primaryAsTheAccentDrawsAsAPrimaryTint(reader: ThemeReader) throws {
    try expectSameDrawing(
      reader.view.environment(\.baseTheme.accent, .primary), reader.view.tint(.primary))
  }

  @Test func theLabelFollowsTheHostsVariable() throws {
    let brand = RemoteVariable("brand", default: RemoteColorValue.hex(Self.brandRGB))
    let session = try ThemeSession {
      RemoteVStack {
        RemoteText("Text")
        RemoteText("Dimmed").foregroundStyle(.secondary)
      }
      .environment(\.baseTheme.label, RemoteColor(brand))
    }
    #expect(
      try session.textColors(in: .light) == [
        word(Self.brandRGB), word(Self.brandRGB, Self.secondaryLevel),
      ])

    #expect(session.player.setColor(word(Self.hostWritesRGB), for: brand.name))

    #expect(
      try session.textColors(in: .light) == [
        word(Self.hostWritesRGB), word(Self.hostWritesRGB, Self.secondaryLevel),
      ])
  }

  @Test func theAccentFollowsTheHostsVariable() throws {
    let brand = RemoteVariable("brand", default: RemoteColorValue.hex(Self.brandRGB))
    let session = try ThemeSession {
      RemoteButton("Go", action: .host("go")).buttonStyle(.bordered)
        .environment(\.baseTheme.accent, RemoteColor(brand))
    }
    #expect(
      try session.colors(in: .light) == [
        word(Self.brandRGB), word(Self.brandRGB, Self.borderedFillLevel),
      ])

    #expect(session.player.setColor(word(Self.hostWritesRGB), for: brand.name))

    #expect(
      try session.colors(in: .light) == [
        word(Self.hostWritesRGB), word(Self.hostWritesRGB, Self.borderedFillLevel),
      ])
  }

  @Test func anAppleValueFollowsTheHostsVariable() throws {
    let track = RemoteVariable("track", default: RemoteColorValue.hex(Self.brandRGB))
    let session = try ThemeSession {
      RemoteToggle("Wi-Fi", isOn: RemoteVariable("wifi", default: false))
        .environment(\.appleTheme.toggleOff, RemoteColor(track))
    }
    #expect(try session.colors(in: .light).contains(word(Self.brandRGB)))

    #expect(session.player.setColor(word(Self.hostWritesRGB), for: track.name))

    #expect(try session.colors(in: .light).contains(word(Self.hostWritesRGB)))
  }
}
