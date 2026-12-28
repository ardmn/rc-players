@testable import RcCreation

/// Where an expected opacity comes from, which decides how exactly it is known.
enum OpacitySource: Sendable {
  /// UIKit's own number, or a product of such numbers.
  case defined
  /// Read back from an iPhone's picture.
  case measured

  /// How many alpha levels of 255 a document may differ by.
  var alphaTolerance: Double {
    let wireRounding = 0.5
    // SwiftUI drops the fraction of the alpha byte, up to one level.
    let droppedFraction = 1.0
    return switch self {
    case .defined: wireRounding
    case .measured: droppedFraction + wireRounding
    }
  }
}

/// A colour as SwiftUI draws it: its hue and how opaque it is.
struct DrawnColor: Equatable, Sendable {
  let rgb: UInt32
  let opacity: Double
  var opacitySource = OpacitySource.defined

  func faded(by factor: Double) -> DrawnColor {
    DrawnColor(rgb: rgb, opacity: opacity * factor, opacitySource: opacitySource)
  }
}

/// One colour for each appearance.
struct AppearanceColors: Equatable, Sendable {
  let light: DrawnColor
  let dark: DrawnColor

  func faded(by factor: Double) -> AppearanceColors {
    AppearanceColors(light: light.faded(by: factor), dark: dark.faded(by: factor))
  }
}

/// SwiftUI's hierarchical levels.
enum LabelLevel: CaseIterable, Sendable {
  case primary, secondary, tertiary, quaternary

  var color: RemoteColor {
    switch self {
    case .primary: .primary
    case .secondary: .secondary
    case .tertiary: .tertiary
    case .quaternary: .quaternary
    }
  }

  var labelColors: AppearanceColors { labelRank.colors }

  var labelRank: LabelRank {
    switch self {
    case .primary: .label
    case .secondary: .secondaryLabel
    case .tertiary: .tertiaryLabel
    case .quaternary: .quaternaryLabel
    }
  }

  /// The share of a colour set around that main's documents draw the level at.
  var shareOfSetColor: Double {
    switch self {
    case .primary: 1
    case .secondary: 0.6
    case .tertiary: 0.3
    case .quaternary: 0.18
    }
  }
}

/// A colour the author names, as against a level.
enum SetColor: CaseIterable, Sendable {
  case red, white
  /// The colours the default foreground has, named by the author.
  case blackWhitePair
  case variable

  private static let redRGB: UInt32 = 0xFF0000
  private static let whiteRGB: UInt32 = 0xFFFFFF
  private static let blackRGB: UInt32 = 0x000000
  private static let variableRGB: UInt32 = 0x00FF00

  static let accent = RemoteVariable("accent", default: RemoteColorValue.hex(variableRGB))

  var color: RemoteColor {
    switch self {
    case .red: .hex(Self.redRGB)
    case .white: .white
    case .blackWhitePair: .adaptive(light: .black, dark: .white)
    case .variable: .variable(Self.accent)
    }
  }

  var drawnColors: AppearanceColors {
    switch self {
    case .red: Self.opaque(light: Self.redRGB, dark: Self.redRGB)
    case .white: Self.opaque(light: Self.whiteRGB, dark: Self.whiteRGB)
    case .blackWhitePair: Self.opaque(light: Self.blackRGB, dark: Self.whiteRGB)
    case .variable: Self.opaque(light: Self.variableRGB, dark: Self.variableRGB)
    }
  }

  private static func opaque(light: UInt32, dark: UInt32) -> AppearanceColors {
    AppearanceColors(
      light: DrawnColor(rgb: light, opacity: 1), dark: DrawnColor(rgb: dark, opacity: 1))
  }
}

/// A foreground an author writes: a level, a level at half its opacity, or a colour.
enum AuthoredStyle: Equatable, Sendable {
  case level(LabelLevel)
  case halfLevel(LabelLevel)
  case set(SetColor)

  static let halfOpacity = 0.5

  static let levels = LabelLevel.allCases.map(AuthoredStyle.level)
  static let halfLevels = LabelLevel.allCases.map(AuthoredStyle.halfLevel)
  static let setColors = SetColor.allCases.map(AuthoredStyle.set)
  static let all = levels + halfLevels + setColors

  var color: RemoteColor {
    switch self {
    case .level(let level): level.color
    case .halfLevel(let level): level.color.opacity(Self.halfOpacity)
    case .set(let setColor): setColor.color
    }
  }
}
