import RcNativePlayerCore
import Testing

@testable import RcCreation

private let hostWrittenRGB: UInt32 = 0x123456
private let hostWrittenARGB: UInt32 = 0xFF12_3456

/// Draws its label in the tint, as a borderless button does.
private struct TintedButtonStyle: RemoteButtonStyle {
  func makeBody(configuration: Configuration) -> some RemoteView {
    RemoteEnvironmentReader { environment in
      configuration.label.foregroundStyle(environment.tint)
    }
  }
}

/// Where a level stands and what changes around it after the document is loaded.
@Suite struct RemoteLabelLevelPlaceTests {
  @Test(arguments: AuthoredStyle.levels + AuthoredStyle.halfLevels, ColorUsage.allCases)
  func aLevelFollowsTheAppearanceAfterTheDocumentIsLoaded(
    style: AuthoredStyle, usage: ColorUsage
  ) throws {
    let player = try LabelPlayer(labelDocument(style, as: usage))

    try expectDrawn(
      player, as: usage, LabelLevelRules.drawnColors(of: [style]), in: [.light, .dark, .light])
  }

  @Test(arguments: AuthoredStyle.levels + AuthoredStyle.halfLevels)
  func aLevelInADocumentOpenedInTheDarkIsTheDarkLabelColor(style: AuthoredStyle) throws {
    let player = try LabelPlayer(labelDocument(style))

    try expectDrawn(player, LabelLevelRules.drawnColors(of: [style]), in: [.dark])
  }

  /// Setting the default foreground a reader found is not setting a colour.
  @Test(arguments: AuthoredStyle.levels + AuthoredStyle.halfLevels)
  func aLevelInsideAReaderThatSetTheDefaultItReadIsTheLabelColor(style: AuthoredStyle) throws {
    let document = labelDocument { RemoteText("Text").styled(style).settingTheForegroundItReads() }

    let player = try LabelPlayer(document)

    try expectDrawn(player, LabelLevelRules.drawnColors(of: [style]))
  }

  @Test(
    arguments: AuthoredStyle.levels + AuthoredStyle.halfLevels,
    AuthoredStyle.levels + AuthoredStyle.halfLevels)
  func aLevelInsideAReaderThatSetTheLevelItReadIsDrawnAsWithoutTheReader(
    style: AuthoredStyle, outer: AuthoredStyle
  ) throws {
    let document = labelDocument {
      RemoteText("Text").styled(style).styled(outer, setBy: .readerSettingWhatItRead)
    }

    let player = try LabelPlayer(document)

    try expectDrawn(player, LabelLevelRules.drawnColors(of: [outer, style]))
  }

  @Test func aLevelInsideALevelAtFullOpacityReplacesIt() throws {
    let document = labelDocument {
      RemoteText("Text").styled(.level(.tertiary)).foregroundStyle(.secondary.opacity(1))
    }

    let player = try LabelPlayer(document)

    try expectDrawn(player, LabelLevel.tertiary.labelColors)
  }

  @Test(arguments: LabelLevel.allCases)
  func aLevelInsideAVariableFollowsTheColorTheHostWrites(level: LabelLevel) throws {
    let player = try LabelPlayer(labelDocument(.level(level), inside: [.set(.variable)]))

    #expect(player.session.setColor(hostWrittenARGB, for: SetColor.accent.name))

    let drawn = DrawnColor(rgb: hostWrittenRGB, opacity: level.shareOfSetColor)
    try expectDrawn(player, AppearanceColors(light: drawn, dark: drawn))
  }

  @Test(arguments: LabelLevel.allCases, [false, true])
  func aPlainButtonDrawsItsLabelInTheLevelAround(level: LabelLevel, isDisabled: Bool) throws {
    let document = labelDocument {
      RemoteButton("Text", action: .host(id: 1)).disabled(isDisabled).styled(.level(level))
    }

    let player = try LabelPlayer(document)

    try expectDrawn(player, level.labelColors)
  }

  @Test(arguments: [false, true])
  func aButtonStyleThatSetsTheTintIgnoresTheLevelAround(isDisabled: Bool) throws {
    let tint = SetColor.red
    let document = labelDocument {
      RemoteButton("Text", action: .host(id: 1))
        .disabled(isDisabled)
        .buttonStyle(TintedButtonStyle())
        .tint(tint.color)
        .styled(.level(.tertiary))
    }

    let player = try LabelPlayer(document)

    try expectDrawn(player, tint.drawnColors)
  }
}
