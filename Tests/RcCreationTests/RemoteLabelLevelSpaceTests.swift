import Testing

@testable import RcCreation

private struct NestedCell: Sendable, CustomTestStringConvertible {
  let outer: AuthoredStyle
  let inner: AuthoredStyle

  var testDescription: String { "\(inner) inside \(outer)" }

  static func all(of inner: [AuthoredStyle], inside outer: [AuthoredStyle]) -> [NestedCell] {
    outer.flatMap { around in inner.map { NestedCell(outer: around, inner: $0) } }
  }
}

/// How opaque SwiftUI drew a nest of levels on the iPhone.
private struct MeasuredNest: Sendable, CustomTestStringConvertible {
  /// The outermost first.
  let styles: [AuthoredStyle]
  let lightOpacity: Double
  let darkOpacity: Double
  /// A label colour of the same hue: every one below `label` is the same grey.
  let hue: LabelRank

  init(
    _ styles: AuthoredStyle..., light: Double, dark: Double, hue: LabelRank = .secondaryLabel
  ) {
    self.styles = styles
    lightOpacity = light
    darkOpacity = dark
    self.hue = hue
  }

  var drawnColors: AppearanceColors {
    AppearanceColors(
      light: DrawnColor(rgb: hue.colors.light.rgb, opacity: lightOpacity, opacitySource: .measured),
      dark: DrawnColor(rgb: hue.colors.dark.rgb, opacity: darkOpacity, opacitySource: .measured))
  }

  var testDescription: String { "\(styles)" }

  static let twoLevels = [
    MeasuredNest(.halfLevel(.primary), .level(.secondary), light: 0.301, dark: 0.299),
    MeasuredNest(.halfLevel(.secondary), .level(.primary), light: 0.301, dark: 0.299),
    MeasuredNest(.halfLevel(.secondary), .level(.secondary), light: 0.149, dark: 0.149),
    MeasuredNest(.halfLevel(.secondary), .level(.tertiary), light: 0.088, dark: 0.078),
    MeasuredNest(.halfLevel(.secondary), .level(.quaternary), light: 0.043, dark: 0.039),
    MeasuredNest(.halfLevel(.tertiary), .level(.tertiary), light: 0.043, dark: 0.039),
    MeasuredNest(.halfLevel(.secondary), .halfLevel(.secondary), light: 0.075, dark: 0.075),
  ]

  static let threeLevels = [
    MeasuredNest(
      .halfLevel(.secondary), .level(.secondary), .level(.tertiary), light: 0.088, dark: 0.078),
    MeasuredNest(
      .halfLevel(.secondary), .level(.secondary), .level(.primary), light: 0.301, dark: 0.299),
    MeasuredNest(
      .halfLevel(.primary), .level(.secondary), .level(.secondary), light: 0.301, dark: 0.299),
    MeasuredNest(
      .halfLevel(.secondary), .level(.secondary), .halfLevel(.secondary), light: 0.075, dark: 0.075),
    MeasuredNest(
      .halfLevel(.primary), .level(.secondary), .level(.primary), light: 0.498, dark: 0.502,
      hue: .label),
    MeasuredNest(
      .level(.secondary), .halfLevel(.secondary), .level(.secondary), light: 0.149, dark: 0.149),
    MeasuredNest(
      .level(.secondary), .level(.tertiary), .level(.tertiary), light: 0.298, dark: 0.298),
    MeasuredNest(
      .halfLevel(.secondary), .halfLevel(.secondary), .level(.secondary), light: 0.046, dark: 0.039),
  ]
}

/// A level draws UIKit's label colour where nothing is set around, and a share of a set colour.
@Suite struct RemoteLabelLevelSpaceTests {
  @Test(arguments: LabelLevel.allCases, ColorUsage.allCases)
  func aLevelWithNothingSetIsTheLabelColor(level: LabelLevel, usage: ColorUsage) throws {
    let player = try LabelPlayer(labelDocument(.level(level), as: usage))

    try expectDrawn(player, as: usage, level.labelColors)
  }

  @Test(arguments: LabelLevel.allCases, ColorUsage.allCases)
  func anOpacityOnALevelMultipliesItsAlpha(level: LabelLevel, usage: ColorUsage) throws {
    let player = try LabelPlayer(labelDocument(.halfLevel(level), as: usage))

    try expectDrawn(player, as: usage, level.labelColors.faded(by: AuthoredStyle.halfOpacity))
  }

  @Test(arguments: AuthoredStyle.chainedSecondaries, ColorUsage.allCases)
  func aChainOfOpacitiesWithNothingSetFollowsTheRules(style: AuthoredStyle, usage: ColorUsage)
    throws
  {
    let player = try LabelPlayer(labelDocument(style, as: usage))

    try expectDrawn(player, as: usage, LabelLevelRules.drawnColors(of: [style]))
  }

  @Test(arguments: AuthoredStyle.levels + AuthoredStyle.halfLevels, StyleSetter.allCases)
  func everySetterOfALevelDrawsTheSameColor(style: AuthoredStyle, setter: StyleSetter) throws {
    for usage in ColorUsage.allCases where usage.drawsInTheForeground {
      let player = try LabelPlayer(labelDocument(style, as: usage, setBy: setter))

      try expectDrawn(player, as: usage, LabelLevelRules.drawnColors(of: [style]))
    }
  }

  @Test(
    arguments: NestedCell.all(
      of: AuthoredStyle.levels + AuthoredStyle.halfLevels, inside: AuthoredStyle.levels),
    ColorUsage.allCases)
  private func aLevelInsideALevelReplacesIt(cell: NestedCell, usage: ColorUsage) throws {
    let player = try LabelPlayer(labelDocument(cell.inner, as: usage, inside: [cell.outer]))

    try expectDrawn(player, as: usage, LabelLevelRules.drawnColors(of: [cell.inner]))
  }

  @Test(
    arguments: NestedCell.all(
      of: AuthoredStyle.levels + AuthoredStyle.halfLevels, inside: AuthoredStyle.halfLevels),
    ColorUsage.allCases)
  private func aLevelInsideAFadedLevelGoesDownFromItByItsRank(cell: NestedCell, usage: ColorUsage)
    throws
  {
    let player = try LabelPlayer(labelDocument(cell.inner, as: usage, inside: [cell.outer]))

    try expectDrawn(player, as: usage, LabelLevelRules.drawnColors(of: [cell.outer, cell.inner]))
  }

  /// The opacities SwiftUI drew, so the rules in this test cannot drift from the iPhone.
  @Test(arguments: MeasuredNest.twoLevels + MeasuredNest.threeLevels)
  private func aNestOfLevelsIsDrawnAsOnTheIPhone(nest: MeasuredNest) throws {
    let own = try #require(nest.styles.last)

    let player = try LabelPlayer(labelDocument(own, inside: nest.styles.dropLast()))

    try expectDrawn(player, nest.drawnColors)
  }

  @Test(
    arguments: NestedCell.all(
      of: AuthoredStyle.levels + AuthoredStyle.halfLevels + AuthoredStyle.chainedSecondaries,
      inside: AuthoredStyle.setColors),
    ColorUsage.allCases)
  private func aLevelInsideASetColorIsAShareOfIt(cell: NestedCell, usage: ColorUsage) throws {
    let player = try LabelPlayer(labelDocument(cell.inner, as: usage, inside: [cell.outer]))

    try expectDrawn(player, as: usage, LabelLevelRules.drawnColors(of: [cell.outer, cell.inner]))
  }

  @Test(
    arguments: NestedCell.all(
      of: AuthoredStyle.setColors, inside: AuthoredStyle.levels + AuthoredStyle.halfLevels),
    ColorUsage.allCases)
  private func aSetColorInsideALevelIsDrawnAsSet(cell: NestedCell, usage: ColorUsage) throws {
    let player = try LabelPlayer(labelDocument(cell.inner, as: usage, inside: [cell.outer]))

    try expectDrawn(player, as: usage, LabelLevelRules.drawnColors(of: [cell.inner]))
  }

  @Test(arguments: LabelScene.all)
  func randomlyNestedStylesFollowTheRules(scene: LabelScene) throws {
    let player = try LabelPlayer(scene.document)

    try expectDrawn(player, as: scene.usage, scene.expectedColors)
  }
}
