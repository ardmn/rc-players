import RcCreation
import RcCreationAppleUI
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

/// The theme a widget gives its content, and a theme set inside that content.
@Suite struct RemoteThemeWidgetTests {
  private static let white = ExpectedColor.white().light.argb
  private static let black = ExpectedColor.black.light.argb
  /// Vibrant's dividers: white at 30%.
  private static let whiteLine = ExpectedColor.white(0.3)

  /// A text, a button and a divider: a label, an accent and a line.
  @RemoteViewBuilder private var content: some RemoteView {
    ThemeReader.text.view
    ThemeReader.borderlessButton.view
    ThemeReader.horizontalDivider.view
  }

  private func accessory(@RemoteViewBuilder content: () -> some RemoteView) throws -> ThemeSession {
    try ThemeSession(RemoteWidget(family: .accessoryRectangular, content: content).document)
  }

  private func backgrounds(
    _ session: ThemeSession, in appearance: ThemeAppearance
  ) throws -> [UInt32] {
    try session.shownNodes(in: appearance).compactMap(\.backgroundARGB)
      .filter(ThemePainting.isVisible)
  }

  @Test(arguments: ThemeAppearance.allCases)
  func anAccessoryWidgetDrawsInWhiteOnClear(appearance: ThemeAppearance) throws {
    let session = try accessory { RemoteVStack { content } }

    #expect(try session.textColors(in: appearance) == [Self.white, Self.white])
    #expect(
      try session.colors(in: appearance) == [Self.white, Self.whiteLine.argb(in: appearance)])
  }

  @Test(arguments: ThemeAppearance.allCases)
  func aThemeInsideAnAccessoryWidgetReplacesItsWhite(appearance: ThemeAppearance) throws {
    let iOS18 = ExpectedTheme.iOS18
    let session = try accessory {
      RemoteVStack {
        RemoteVStack { content }.appleTheme(.iOS18)
        content
      }
    }

    #expect(
      try session.textColors(in: appearance)
        == [iOS18.label, iOS18.accent, .white(), .white()].map { $0.argb(in: appearance) })
    #expect(
      try backgrounds(session, in: appearance)
        == [iOS18.dividerColor, Self.whiteLine].map { $0.argb(in: appearance) })
  }

  @Test func aHomeScreenWidgetIsDrawnOnItsBackground() throws {
    let session = try ThemeSession(
      RemoteWidget(family: .systemSmall) { ThemeReader.text.view }.document)

    #expect(try session.colors(in: .light) == [Self.white, Self.black])
    #expect(try session.colors(in: .dark) == [Self.black, Self.white])
  }
}
