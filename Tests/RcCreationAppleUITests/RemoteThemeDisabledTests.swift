import RcCreation
import RcCreationAppleUI
import Testing

/// What a disabled control draws in the themes of iOS 18 and iOS 27.
@Suite struct RemoteThemeDisabledTests {
  private static let systems: [SystemTheme] = [.iOS18, .iOS27]
  private static let tertiaryLabel = ExpectedColor.pair(0x3C3C43, 0.3, dark: 0xEBEBF5, 0.3)
  private static let tertiaryFill = ExpectedColor.pair(0x767680, 0.12, dark: 0x767680, 0.24)
  /// `systemFill`, which also tracks a progress view.
  private static let systemFill = ExpectedColor.pair(0x787880, 0.2, dark: 0x787880, 0.36)
  /// A stepper's in iOS 27.2, measured.
  private static let iOS27StepperFill = ExpectedColor.pair(0x3A3A46, 0.086, dark: 0xE5E5F2, 0.078)
  private static let iOS27StepperLine = ExpectedColor.pair(0x3C3C43, 0.357, dark: 0xEBEBF5, 0.353)
  private static let knob = ExpectedColor.white()

  private func expectColors(
    _ expected: [ExpectedColor], of view: some RemoteView,
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let session = try ThemeSession { view }
    for appearance in ThemeAppearance.allCases {
      let colors = try session.colors(in: appearance)
      #expect(
        colors == Set(expected.map { $0.argb(in: appearance) }),
        "\(appearance): \(colors.map { String($0, radix: 16) })", sourceLocation: sourceLocation)
    }
  }

  /// `systemFill` over white and over black, as a disabled switch is drawn on a plain screen.
  private static let offTracks = [(ThemeAppearance.light, 0xE4E4E6), (.dark, 0x2B2B2E)]

  @Test(arguments: systems, offTracks)
  func aDisabledSwitchThatIsOffKeepsItsTrack(
    system: SystemTheme, appearanceAndTrack: (ThemeAppearance, Int)
  ) throws {
    let (appearance, track) = appearanceAndTrack
    let session = try ThemeSession {
      ThemeReader.switchOff.view.disabled().appleTheme(system.theme)
    }

    let blended = try session.colors(in: appearance).map {
      ScreenColor($0, over: appearance).rgb
    }

    #expect(blended.contains(UInt32(track)))
  }

  @Test(arguments: systems)
  func aDisabledSwitchThatIsOnIsDimmed(system: SystemTheme) throws {
    try expectColors(
      [Self.tertiaryLabel, Self.tertiaryFill, Self.knob],
      of: ThemeReader.switchOn.view.disabled().appleTheme(system.theme))
  }

  @Test(arguments: [ThemeReader.borderedButton, .prominentButton, .destructiveProminentButton])
  func aDisabledButtonIsTertiaryLabelOnTertiaryFill(button: ThemeReader) throws {
    try expectColors(
      [Self.tertiaryLabel, Self.tertiaryFill], of: button.view.disabled().appleTheme(.iOS27))
  }

  @Test func aDisabledControlDrawsNoTint() throws {
    let tint = ThemeLayer.authorsColor.remoteColor

    try expectColors(
      [Self.tertiaryLabel, Self.systemFill],
      of: ThemeReader.linearProgress.view.tint(tint).disabled())
  }

  @Test func aDisabledSteppersFillAndLineAreNotDimmed() throws {
    try expectColors(
      [
        Self.tertiaryLabel, Self.iOS27StepperFill, Self.iOS27StepperLine,
      ],
      of: ThemeReader.stepper.view.disabled().appleTheme(.iOS27))
  }

  @Test func aDisabledTextAndDividerAreNotDimmed() throws {
    let label = ThemeFieldValue.nearest.color
    let line = ThemeFieldValue.farther.color

    try expectColors(
      [label, line],
      of: RemoteVStack {
        ThemeReader.text.view
        ThemeReader.horizontalDivider.view
      }
      .disabled()
      .environment(\.baseTheme.label, label.remoteColor)
      .environment(\.baseTheme.dividerColor, line.remoteColor))
  }

  /// The environment stays as it is: a client dims its component itself.
  @Test func aDisabledClientsComponentReadsTheThemesValues() throws {
    let label = ThemeFieldValue.nearest.color
    let component = ThemeReader.client(.label).view.disabled()
      .environment(\.baseTheme.label, label.remoteColor)

    try expectColors([label], of: component)
  }
}
