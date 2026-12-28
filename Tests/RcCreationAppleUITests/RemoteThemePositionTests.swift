import RcCreation
import RcCreationAppleUI
import RcCreationFoundation
import Testing

/// Who wins: the author of a view, then the nearest theme, then iOS 18's.
@Suite struct RemoteThemePositionTests {
  private static let red = ExpectedColor.same(0xFF0000)
  private static let green = ExpectedColor.same(0x00AA00)
  private static let blue = ExpectedColor.same(0x0000EE)
  private static let iOS18Label = ExpectedColor.pair(0x000000, dark: 0xFFFFFF)
  /// `RemoteColor.systemOrange`, which iOS 27 draws as FF8D28.
  private static let systemOrange = ExpectedColor.pair(0xFF9500, dark: 0xFF9F0A)
  /// `systemBlue`, measured on iOS 27.2.
  private static let iOS27Accent = ExpectedColor.pair(0x0088FF, dark: 0x0091FF)

  private func expectTexts(
    _ expected: [ExpectedColor], in session: ThemeSession,
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    for appearance in ThemeAppearance.allCases {
      #expect(
        try session.textColors(in: appearance) == expected.map { $0.argb(in: appearance) },
        "\(appearance)", sourceLocation: sourceLocation)
    }
  }

  private func button() -> AnyRemoteView {
    AnyRemoteView(RemoteButton("Go", action: .host("go")).buttonStyle(.borderless))
  }

  @Test func aTextTakesTheNearestLabel() throws {
    let session = try ThemeSession {
      RemoteText("Text")
        .environment(\.baseTheme.label, Self.green.remoteColor)
        .environment(\.baseTheme.label, Self.red.remoteColor)
    }

    try expectTexts([Self.green], in: session)
  }

  @Test func aButtonTakesTheAccentOfAWholeTheme() throws {
    let session = try ThemeSession { button().appleTheme(.iOS27) }

    try expectTexts([Self.iOS27Accent], in: session)
  }

  @Test func anInnerWholeThemeReplacesAnOuterValue() throws {
    let session = try ThemeSession {
      button().appleTheme(.iOS27).environment(\.baseTheme.accent, Self.red.remoteColor)
    }

    try expectTexts([Self.iOS27Accent], in: session)
  }

  @Test func theBaseThemeAndTheAppleThemeAreOneOwner() throws {
    let label = Self.green.remoteColor
    let session = try ThemeSession {
      RemoteVStack {
        RemoteText("Base").environment(\.baseTheme.label, label)
        RemoteText("Apple's base").environment(\.appleTheme.base.label, label)
        RemoteText("Apple").environment(\.appleTheme.label, label)
      }
    }

    try expectTexts([Self.green, Self.green, Self.green], in: session)
  }

  @Test func anAppleValueKeepsTheBaseAroundIt() throws {
    let session = try ThemeSession {
      RemoteText("Text")
        .environment(\.appleTheme.toggleOn, Self.red.remoteColor)
        .environment(\.baseTheme.label, Self.green.remoteColor)
    }

    try expectTexts([Self.green], in: session)
  }

  @Test func aWholeBaseThemeReplacesEveryBaseValue() throws {
    let session = try ThemeSession {
      RemoteVStack {
        button()
        RemoteText("Text")
      }
      .environment(\.baseTheme, .iOS27)
      .environment(\.baseTheme.accent, Self.red.remoteColor)
      .environment(\.baseTheme.label, Self.red.remoteColor)
    }

    try expectTexts([Self.iOS27Accent, Self.iOS18Label], in: session)
  }

  @Test func theAuthorsTintWinsOnEitherSideOfATheme() throws {
    let tint = Self.red.remoteColor
    let session = try ThemeSession {
      RemoteVStack {
        button().tint(tint).appleTheme(.iOS27)
        button().appleTheme(.iOS27).tint(tint)
        button().appleTheme(.iOS27)
      }
    }

    try expectTexts([Self.red, Self.red, Self.iOS27Accent], in: session)
  }

  @Test func theAuthorsForegroundWinsOnEitherSideOfATheme() throws {
    let color = Self.red.remoteColor
    let session = try ThemeSession {
      RemoteVStack {
        RemoteText("Inside").foregroundStyle(color).appleTheme(.vibrant)
        RemoteText("Outside").appleTheme(.vibrant).foregroundStyle(color)
        RemoteText("Without").appleTheme(.vibrant)
      }
    }

    try expectTexts([Self.red, Self.red, .white()], in: session)
  }

  @Test func noTintReturnsToTheThemesAccentAtAnyDepth() throws {
    let session = try ThemeSession {
      RemoteVStack { button().tint(nil) }
        .tint(Self.red.remoteColor)
        .tint(Self.blue.remoteColor)
        .environment(\.baseTheme.accent, Self.green.remoteColor)
    }

    try expectTexts([Self.green], in: session)
  }

  @Test func aTintInsideNoTintIsTheAuthorsAgain() throws {
    let session = try ThemeSession {
      RemoteVStack {
        button().tint(Self.red.remoteColor)
        button()
      }
      .tint(nil)
      .tint(Self.blue.remoteColor)
      .environment(\.baseTheme.accent, Self.green.remoteColor)
    }

    try expectTexts([Self.red, Self.green], in: session)
  }

  @Test func aNamedColorStaysTheAuthorsInEveryTheme() throws {
    let session = try ThemeSession {
      RemoteVStack {
        button().tint(.systemOrange)
        button()
      }
      .appleTheme(.iOS27)
    }

    try expectTexts([Self.systemOrange, Self.iOS27Accent], in: session)
  }

  @Test func aLabelInsideABorderedButtonIsItsAccent() throws {
    let session = try ThemeSession {
      RemoteButton(action: .host("go")) {
        RemoteText("Go").environment(\.baseTheme.label, Self.red.remoteColor)
      }
      .buttonStyle(.bordered)
      .environment(\.baseTheme.accent, Self.green.remoteColor)
    }

    try expectTexts([Self.green], in: session)
  }

  @Test func theNearestThemeWinsInsideVibrant() throws {
    let session = try ThemeSession {
      RemoteVStack {
        RemoteText("Vibrant")
        RemoteText("iOS 18").appleTheme(.iOS18)
      }
      .appleTheme(.vibrant)
    }

    try expectTexts([.white(), Self.iOS18Label], in: session)
  }

  @Test func aLevelOutsideAThemeKeepsTheLabelItStandsUnder() throws {
    let label = Self.red.remoteColor
    let session = try ThemeSession {
      RemoteVStack {
        RemoteText("Level").environment(\.baseTheme.label, label).foregroundStyle(.primary)
        RemoteText("Theme").environment(\.baseTheme.label, label)
      }
    }

    try expectTexts([Self.iOS18Label, Self.red], in: session)
  }

  @Test func aViewsOwnColorWinsOverTheTheme() throws {
    let own = Self.red.remoteColor
    let row = RemoteNavigationRow(
      "VPN", symbol: .boltFill, iconBackground: own, action: .host("vpn"))
    let divider = ThemeReader.horizontalDivider

    for view in [
      AnyRemoteView(RemoteBadge(count: 3).background(own)), AnyRemoteView(row),
      AnyRemoteView(RemoteDivider(color: own)),
    ] {
      let session = try ThemeSession {
        view.inside([
          .theme(.iOS27), .field(.accent, .nearest), .field(.dividerColor, .nearest),
          .field(.destructive, .nearest),
        ])
      }

      for appearance in ThemeAppearance.allCases {
        let painting = try session.painting(of: divider, lineColors: [], in: appearance)
        #expect(painting.colors.contains(Self.red.argb(in: appearance)))
        #expect(!painting.colors.contains(ThemeFieldValue.nearest.color.argb(in: appearance)))
      }
    }
  }

  @Test func aWidgetsOwnBackgroundWinsOverTheTheme() throws {
    let session = try ThemeSession(
      RemoteWidget(family: .systemSmall, background: Self.red.remoteColor) { RemoteText("Hi") }
        .document)

    for appearance in ThemeAppearance.allCases {
      let label = ExpectedTheme.iOS18.label
      #expect(
        try session.colors(in: appearance)
          == [Self.red.argb(in: appearance), label.argb(in: appearance)])
    }
  }
}
