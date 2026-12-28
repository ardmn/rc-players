@testable import RcCreation

/// What SwiftUI draws where no colour is set around: UIKit's `label` to `quaternaryLabel`, and one
/// fainter colour below them, which UIKit does not name and the iPhone was measured for.
enum LabelRank: Int, CaseIterable, Sendable {
  case label, secondaryLabel, tertiaryLabel, quaternaryLabel, belowQuaternaryLabel

  private static let black: UInt32 = 0x000000
  private static let white: UInt32 = 0xFFFFFF
  private static let lightGrey: UInt32 = 0x3C3C43
  private static let darkGrey: UInt32 = 0xEBEBF5

  var colors: AppearanceColors {
    switch self {
    case .label:
      AppearanceColors(
        light: DrawnColor(rgb: Self.black, opacity: 1),
        dark: DrawnColor(rgb: Self.white, opacity: 1))
    case .secondaryLabel: Self.grey(lightOpacity: 0.6, darkOpacity: 0.6)
    case .tertiaryLabel: Self.grey(lightOpacity: 0.3, darkOpacity: 0.3)
    case .quaternaryLabel: Self.grey(lightOpacity: 0.18, darkOpacity: 0.16)
    case .belowQuaternaryLabel:
      Self.grey(lightOpacity: 0.086, darkOpacity: 0.078, opacitySource: .measured)
    }
  }

  /// The rank `level` has when it is counted from this one.
  func goingDown(by level: LabelLevel) -> LabelRank {
    LabelRank(rawValue: rawValue + level.labelRank.rawValue) ?? .belowQuaternaryLabel
  }

  private static func grey(
    lightOpacity: Double, darkOpacity: Double, opacitySource: OpacitySource = .defined
  ) -> AppearanceColors {
    AppearanceColors(
      light: DrawnColor(rgb: lightGrey, opacity: lightOpacity, opacitySource: opacitySource),
      dark: DrawnColor(rgb: darkGrey, opacity: darkOpacity, opacitySource: opacitySource))
  }
}

/// The rules of the specification: what nested styles draw, computed without RcCreation.
enum LabelLevelRules {
  /// What a level is counted from.
  private enum Base {
    /// SwiftUI keeps the product of the opacities in `Float`.
    case label(LabelRank, opacity: Float)
    case setColor(AppearanceColors)
  }

  /// The colours drawn by `styles`, the outermost first.
  static func drawnColors(of styles: [AuthoredStyle]) -> AppearanceColors {
    var base = Base.label(.label, opacity: 1)
    var drawn = LabelRank.label.colors
    for style in styles {
      switch style {
      case .set(let setColor):
        drawn = setColor.drawnColors
        base = .setColor(drawn)
      case .level(let level, let opacities):
        (drawn, base) = draw(level, opacities: opacities, on: base)
      }
    }
    return drawn
  }

  /// What `level` draws on `base`, and the base it leaves for the styles inside it.
  ///
  /// Where no colour is set, a whole level leaves `base` as it is and one with an opacity makes a
  /// new base, even if its opacities cancel out. An opacity of 1 leaves a level whole.
  private static func draw(
    _ level: LabelLevel, opacities: [Double], on base: Base
  ) -> (AppearanceColors, Base) {
    let isWhole = opacities.allSatisfy { $0 == 1 }
    switch base {
    case .label(let baseRank, let baseOpacity):
      let rank = baseRank.goingDown(by: level)
      let product = opacities.reduce(baseOpacity) { $0 * Float($1) }
      // Infinity times zero: an iPhone window shows nothing.
      let opacity = product.isNaN ? 0 : product
      let innerBase = isWhole ? base : .label(rank, opacity: opacity)
      return (rank.colors.faded(by: Double(opacity)), innerBase)
    case .setColor(let around):
      // Main multiplies in `Double`, from the level's share on.
      let colors = around.faded(by: opacities.reduce(level.shareOfSetColor, *))
      return (colors, .setColor(colors))
    }
  }
}
