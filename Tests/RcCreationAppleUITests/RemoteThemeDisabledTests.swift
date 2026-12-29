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
  private static let iOS27StepperLine = ExpectedColor.pair(0x3C3C43, 0.298, dark: 0xEBEBF5, 0.298)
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

  @Test(arguments: offTracks)
  func aDisabledSwitchThatIsOffKeepsItsTrack(
    appearance: ThemeAppearance, track: Int
  ) throws {
    let pixels = try screenPixels(of: .switchOff, in: appearance, system: .iOS18)

    #expect(pixels.contains(UInt32(track)))
  }

  /// A disabled switch's track in iOS 27.2 on an iPhone 17, measured.
  private static let iOS27Tracks: [(ThemeReader, ThemeAppearance, UInt32)] = [
    (.switchOff, .light, 0xE2E2E3), (.switchOff, .dark, 0x232325),
    (.switchOn, .light, 0x99E3AC), (.switchOn, .dark, 0x18692C),
  ]

  @Test(arguments: iOS27Tracks)
  func aDisabledSwitchOfIOS27HasTheMeasuredTrack(
    control: ThemeReader, appearance: ThemeAppearance, track: UInt32
  ) throws {
    let pixels = try screenPixels(of: control, in: appearance, system: .iOS27)

    withKnownIssue("A disabled switch is not its enabled look at half opacity; tracked separately")
    {
      #expect(pixels.contains(track))
    }
  }

  /// The middle of the knob on a black screen, measured with the tracks above: the whole switch is
  /// at half opacity, so the track does not show through the knob.
  @Test(arguments: [ThemeReader.switchOff, .switchOn])
  func aDisabledSwitchOfIOS27HasTheMeasuredKnob(control: ThemeReader) throws {
    let session = try ThemeSession { control.view.disabled().appleTheme(.iOS27) }
    let layers = try session.shownNodes(in: .dark).filter { $0.text == nil }
      .flatMap(\.paintedColors).filter(ThemePainting.isVisible)
    try #require(layers.count == 2, "the track and the knob")

    let knob = ScreenColor(layers[1], overRGB: ScreenColor(layers[0], over: .dark).rgb)

    withKnownIssue("A disabled switch is not its enabled look at half opacity; tracked separately")
    {
      #expect(knob.distance(to: 0x808080) <= 1, "\(String(knob.rgb, radix: 16))")
    }
  }

  /// The colours of a disabled `control` on a plain screen.
  private func screenPixels(
    of control: ThemeReader, in appearance: ThemeAppearance, system: SystemTheme
  ) throws -> [UInt32] {
    let session = try ThemeSession { control.view.disabled().appleTheme(system.theme) }
    return try session.colors(in: appearance).map { ScreenColor($0, over: appearance).rgb }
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
