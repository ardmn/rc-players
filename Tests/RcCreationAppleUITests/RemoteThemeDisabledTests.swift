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
  private static let systemGreen = ExpectedColor.pair(0x34C759, dark: 0x30D158)  // lint-ok: iOS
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

  /// A disabled switch's track, measured: in iOS 26.4 in an application with the look from before
  /// iOS 26, and in iOS 27.2.
  private static let offTracks: [(SystemTheme, ThemeAppearance, UInt32)] = [
    (.iOS18, .light, 0xF4F4F4), (.iOS18, .dark, 0x131315),
    (.iOS27, .light, 0xE2E2E3), (.iOS27, .dark, 0x232325),
  ]

  @Test(arguments: offTracks)
  func aDisabledSwitchThatIsOffHasTheMeasuredTrack(
    system: SystemTheme, appearance: ThemeAppearance, track: UInt32
  ) throws {
    let layers = try switchLayers(.switchOff, in: appearance, system: system)

    // The player keeps an opacity in a byte, the system in a float.
    #expect(ScreenColor(layers.track, over: appearance).distance(to: track) <= 1)
  }

  /// The same in both systems, measured with ``offTracks``.
  private static let onTracks: [(ThemeAppearance, UInt32)] = [
    (.light, 0x99E3AC), (.dark, 0x18692C),  // lint-ok: measured tracks
  ]

  @Test(arguments: systems, onTracks)
  func aDisabledSwitchThatIsOnHasTheMeasuredTrack(
    system: SystemTheme, measured: (appearance: ThemeAppearance, track: UInt32)
  ) throws {
    let layers = try switchLayers(.switchOn, in: measured.appearance, system: system)

    #expect(ScreenColor(layers.track, over: measured.appearance).distance(to: measured.track) <= 1)
  }

  /// In light a white knob at half opacity is white on a white screen.
  @Test(arguments: systems, [ThemeReader.switchOff, .switchOn])
  func aDisabledSwitchHasAWhiteKnobInLight(system: SystemTheme, control: ThemeReader) throws {
    let layers = try switchLayers(control, in: .light, system: system)

    #expect(ScreenColor(layers.knob, over: .light).rgb == 0xFFFFFF)  // lint-ok: white
  }

  /// The middle of the knob on a black screen, measured with the tracks above: the whole switch is
  /// at half opacity, so the track does not show through the knob.
  @Test(arguments: [ThemeReader.switchOff, .switchOn])
  func aDisabledSwitchOfIOS27HasTheMeasuredKnob(control: ThemeReader) throws {
    let layers = try switchLayers(control, in: .dark, system: .iOS27)

    let knob = ScreenColor(layers.knob, overRGB: ScreenColor(layers.track, over: .dark).rgb)

    withKnownIssue("A disabled switch is not its enabled look at half opacity; tracked separately")
    {
      #expect(knob.distance(to: 0x808080) <= 1, "\(String(knob.rgb, radix: 16))")
    }
  }

  /// SwiftUI dims the switch and leaves its title in the label's colour.
  @Test(arguments: systems, ThemeAppearance.allCases)
  func aDisabledSwitchKeepsTheColourOfItsTitle(
    system: SystemTheme, appearance: ThemeAppearance
  ) throws {
    let label = ExpectedColor.pair(0x000000, dark: 0xFFFFFF)  // lint-ok: black, white
    let session = try ThemeSession {
      ThemeReader.switchOn.view.disabled().appleTheme(system.theme)
    }

    let titles = try session.textColors(in: appearance)

    withKnownIssue("A disabled switch dims its title") {
      #expect(titles == [label.argb(in: appearance)])
    }
  }

  /// What a disabled switch paints, from the back to the front.
  private func switchLayers(
    _ control: ThemeReader, in appearance: ThemeAppearance, system: SystemTheme
  ) throws -> (track: UInt32, knob: UInt32) {
    let session = try ThemeSession { control.view.disabled().appleTheme(system.theme) }
    let layers = try session.shownNodes(in: appearance).filter { $0.text == nil }
      .flatMap(\.paintedColors).filter(ThemePainting.isVisible)
    try #require(layers.count == 2, "the track and the knob")
    return (layers[0], layers[1])
  }

  @Test(arguments: systems)
  func aDisabledSwitchThatIsOnIsDimmed(system: SystemTheme) throws {
    try expectColors(
      [Self.tertiaryLabel, Self.systemGreen.dimmed(by: 0.5), Self.knob],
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
