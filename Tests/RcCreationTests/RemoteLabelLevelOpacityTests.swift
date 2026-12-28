import Testing

@testable import RcCreation

/// `secondaryLabel`'s hue, which every fainter label colour shares.
private let lightGrey: UInt32 = 0x3C3C43
private let darkGrey: UInt32 = 0xEBEBF5

/// What SwiftUI drew on the iPhone for a level inside `.secondary.opacity(0.5).opacity(2)`.
private struct LevelInsideRestoredSecondary: Sendable, CustomTestStringConvertible {
  let inner: LabelLevel
  let lightOpacity: Double
  let darkOpacity: Double

  var testDescription: String { "\(inner)" }

  var drawnColors: AppearanceColors {
    AppearanceColors(
      light: DrawnColor(rgb: lightGrey, opacity: lightOpacity, opacitySource: .measured),
      dark: DrawnColor(rgb: darkGrey, opacity: darkOpacity, opacitySource: .measured))
  }

  static let all = [
    LevelInsideRestoredSecondary(inner: .primary, lightOpacity: 0.6, darkOpacity: 0.6),
    LevelInsideRestoredSecondary(inner: .secondary, lightOpacity: 0.298, darkOpacity: 0.298),
    LevelInsideRestoredSecondary(inner: .tertiary, lightOpacity: 0.176, darkOpacity: 0.157),
    LevelInsideRestoredSecondary(inner: .quaternary, lightOpacity: 0.086, darkOpacity: 0.078),
  ]
}

/// What SwiftUI drew on the iPhone for `.secondary.opacity(2)`.
private enum DoubleSecondary {
  static let text = opaque(light: lightGrey, dark: darkGrey)
  static let shape = opaque(light: strongerLightGrey, dark: white)

  static let shapes = [ColorUsage.background, .border, .canvasFill, .view]

  /// 72, 72 and 80 of 255.
  private static let strongerLightGrey: UInt32 = 0x484850
  private static let white: UInt32 = 0xFFFFFF

  private static func opaque(light: UInt32, dark: UInt32) -> AppearanceColors {
    AppearanceColors(
      light: DrawnColor(rgb: light, opacity: 1), dark: DrawnColor(rgb: dark, opacity: 1))
  }
}

/// Levels with two opacities and with an opacity above 1.
@Suite struct RemoteLabelLevelOpacityTests {
  private static let textAndOneShape = [ColorUsage.text, .background]

  @Test(arguments: LabelLevel.allCases, textAndOneShape)
  func opacitiesThatCancelOutDrawTheWholeLevel(level: LabelLevel, usage: ColorUsage) throws {
    let player = try LabelPlayer(labelDocument(.restoredLevel(level), as: usage))

    try expectDrawn(player, as: usage, level.labelColors)
  }

  @Test(arguments: LevelInsideRestoredSecondary.all, textAndOneShape)
  private func aLevelInsideOpacitiesThatCancelOutCountsOnFromTheLevel(
    measured: LevelInsideRestoredSecondary, usage: ColorUsage
  ) throws {
    let player = try LabelPlayer(
      labelDocument(.level(measured.inner), as: usage, inside: [.restoredLevel(.secondary)]))

    try expectDrawn(player, as: usage, measured.drawnColors)
  }

  @Test(arguments: LabelLevel.allCases, textAndOneShape)
  func aLevelInsideALevelAtFullOpacityReplacesIt(level: LabelLevel, usage: ColorUsage) throws {
    let secondaryAtFullOpacity = AuthoredStyle.level(.secondary, opacities: [1])

    let player = try LabelPlayer(
      labelDocument(.level(level), as: usage, inside: [secondaryAtFullOpacity]))

    try expectDrawn(player, as: usage, level.labelColors)
  }

  @Test func aTextAboveFullOpacityKeepsTheChannelsOfTheGrey() throws {
    let player = try LabelPlayer(labelDocument(.doubleLevel(.secondary)))

    try expectDrawn(player, DoubleSecondary.text)
  }

  @Test(arguments: DoubleSecondary.shapes)
  func aShapeAboveFullOpacityDrawsStrongerChannels(usage: ColorUsage) throws {
    let player = try LabelPlayer(labelDocument(.doubleLevel(.secondary), as: usage))

    try expectDrawn(player, as: usage, DoubleSecondary.shape)
  }

  @Test func aPrimaryTextInAForegroundAboveFullOpacityKeepsTheChannelsOfTheGrey() throws {
    let player = try LabelPlayer(
      labelDocument(.level(.primary), inside: [.doubleLevel(.secondary)]))

    try expectDrawn(player, DoubleSecondary.text)
  }

  @Test(arguments: DoubleSecondary.shapes)
  func aPrimaryShapeInAForegroundAboveFullOpacityDrawsStrongerChannels(usage: ColorUsage) throws {
    let player = try LabelPlayer(
      labelDocument(.level(.primary), as: usage, inside: [.doubleLevel(.secondary)]))

    try expectDrawn(player, as: usage, DoubleSecondary.shape)
  }
}
