@testable import RcCreation

/// What SwiftUI draws on the iPhone where no colour is set around: UIKit's `label` to
/// `quaternaryLabel`, and one fainter colour below them.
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
    case .secondaryLabel: Self.grey(lightOpacity: 0.600, darkOpacity: 0.600)
    case .tertiaryLabel: Self.grey(lightOpacity: 0.298, darkOpacity: 0.298)
    case .quaternaryLabel: Self.grey(lightOpacity: 0.176, darkOpacity: 0.157)
    case .belowQuaternaryLabel: Self.grey(lightOpacity: 0.086, darkOpacity: 0.078)
    }
  }

  /// The rank `level` has when it is counted from this one.
  func goingDown(by level: LabelLevel) -> LabelRank {
    LabelRank(rawValue: rawValue + level.labelRank.rawValue) ?? .belowQuaternaryLabel
  }

  private static func grey(lightOpacity: Double, darkOpacity: Double) -> AppearanceColors {
    AppearanceColors(
      light: DrawnColor(rgb: lightGrey, opacity: lightOpacity),
      dark: DrawnColor(rgb: darkGrey, opacity: darkOpacity))
  }
}

/// The rules of the specification: what nested styles draw, computed without RcCreation.
enum LabelLevelRules {
  /// What a level is counted from.
  private enum Base {
    case label(LabelRank, opacity: Double)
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
      case .level(let level):
        (drawn, base) = draw(level, on: base)
      case .halfLevel(let level):
        (drawn, base) = draw(level, fadedBy: AuthoredStyle.halfOpacity, on: base)
      }
    }
    return drawn
  }

  /// What `level` draws on `base`, and the base it leaves for the styles inside it.
  ///
  /// Where no colour is set, a whole level leaves `base` as it is and one with an opacity makes a
  /// new base.
  private static func draw(
    _ level: LabelLevel, fadedBy factor: Double? = nil, on base: Base
  ) -> (AppearanceColors, Base) {
    switch base {
    case .label(let baseRank, let baseOpacity):
      let rank = baseRank.goingDown(by: level)
      let opacity = baseOpacity * (factor ?? 1)
      let innerBase = factor == nil ? base : .label(rank, opacity: opacity)
      return (rank.colors.faded(by: opacity), innerBase)
    case .setColor(let around):
      let colors = around.faded(by: level.shareOfSetColor * (factor ?? 1))
      return (colors, .setColor(colors))
    }
  }
}
