@testable import RcCreation

/// Where an expected opacity comes from, which decides how exactly it is known.
enum OpacitySource: Sendable {
  /// UIKit's own number, or a product of such numbers.
  case defined
  /// Read back from an iPhone's picture.
  case measured

  /// How many alpha levels of 255 a document may differ by, once `factor` multiplied the opacity:
  /// `nil` where the byte is known exactly.
  func alphaTolerance(multipliedBy factor: Double) -> Double? {
    let wireRounding = 0.5
    // SwiftUI drops the fraction of a level's alpha byte, and an opacity then multiplies the loss.
    let droppedFraction = 1.0
    return switch self {
    case .defined: nil
    case .measured: droppedFraction * factor + wireRounding
    }
  }
}

/// A colour as SwiftUI draws it: its hue and how opaque it is.
struct DrawnColor: Equatable, Sendable {
  let rgb: UInt32
  let opacity: Double
  var opacitySource = OpacitySource.defined
  /// The product of the opacities set on the colour since its opacity was read.
  var factor = 1.0

  var alphaTolerance: Double? { opacitySource.alphaTolerance(multipliedBy: factor) }

  /// AndroidX `Utils.toARGB` rounds a channel to its byte by adding a half and truncating.
  var alphaByte: UInt32 {
    let maxAlpha: Float = 255
    let byteRounding: Float = 0.5
    return UInt32(Float(min(max(opacity, 0), 1)) * maxAlpha + byteRounding)
  }

  /// A product that is no number, as infinity times zero, draws nothing: so an iPhone window shows.
  func faded(by newFactor: Double) -> DrawnColor {
    let product = opacity * newFactor
    guard !product.isNaN else { return DrawnColor(rgb: rgb, opacity: 0) }

    return DrawnColor(
      rgb: rgb, opacity: product, opacitySource: opacitySource, factor: factor * newFactor)
  }

  /// The colour seen where `usage` paints it. No alpha is above 1: what is left over makes the
  /// channels stronger in an author's canvas, and is dropped everywhere else.
  func painted(as usage: ColorUsage) -> DrawnColor {
    guard opacity > 1 else { return self }

    let strength = usage.isDrawnInACanvas ? opacity : 1
    return DrawnColor(rgb: Self.multiplyChannels(of: rgb, by: strength), opacity: 1)
  }

  private static func multiplyChannels(of rgb: UInt32, by factor: Double) -> UInt32 {
    let channelMask: UInt32 = 0xFF
    let channelShifts: [UInt32] = [16, 8, 0]
    // Enough to saturate any channel but 0, which an infinite factor would make NaN.
    let finiteFactor = min(factor, Double(channelMask))
    return channelShifts.reduce(0) { strongerRGB, shift in
      let channel = Double(rgb >> shift & channelMask) * finiteFactor
      return strongerRGB | UInt32(min(channel, Double(channelMask)).rounded()) << shift
    }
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

/// Opacities whose product depends on the order and on the type they are multiplied in.
enum OpacityChain: CaseIterable, Sendable {
  /// 0.2 in `Double`, by way of nearly the largest one. `1e-300` is 0 in `Float`.
  case hugeThenTiny
  /// 1 in `Double`, and past the largest `Float` at the second one.
  case hugeTwiceThenTinyTwice
  case pastFloat
  /// A secondary's alpha ends a hair under half a byte.
  case justBelowHalfAByte
  case notANumber, infinityTimesZero
  /// Past the largest `Float` after its small start, so the order of the later ones counts.
  case halvesThenHugeThenTiny
  /// The same opacities, and 0 in `Float` before the huge ones come.
  case halvesThenTinyThenHuge

  private static let halves = [0.5, 0.5]
  private static let hugeOpacity = 1e30
  private static let hugeTwice = [hugeOpacity, hugeOpacity]
  private static let tinyTwice = [1 / hugeOpacity, 1 / hugeOpacity]
  private static let pastFloatOpacity = 1e308
  private static let factorsByWayOfTheLargestDouble = [pastFloatOpacity, 2, 1e-300, 1e-9]
  private static let factorsJustBelowHalfAByte = [0.9, 0.9259258983311829]

  var opacities: [Double] {
    switch self {
    case .hugeThenTiny: Self.factorsByWayOfTheLargestDouble
    case .hugeTwiceThenTinyTwice: Self.hugeTwice + Self.tinyTwice
    case .pastFloat: [Self.pastFloatOpacity]
    case .justBelowHalfAByte: Self.factorsJustBelowHalfAByte
    case .notANumber: [.nan]
    case .infinityTimesZero: [.infinity, 0]
    case .halvesThenHugeThenTiny: Self.halves + Self.hugeTwice + Self.tinyTwice
    case .halvesThenTinyThenHuge: Self.halves + Self.tinyTwice + Self.hugeTwice
    }
  }
}

/// A foreground an author writes: a level with the opacities set on it, or a colour.
enum AuthoredStyle: Equatable, Sendable {
  /// `opacities` are the factors of its `.opacity(_:)` calls, in the order they are written.
  case level(LabelLevel, opacities: [Double] = [])
  case set(SetColor)

  static let halfOpacity = 0.5
  static let doubleOpacity = 2.0

  static let levels = LabelLevel.allCases.map { AuthoredStyle.level($0) }
  static let halfLevels = LabelLevel.allCases.map(AuthoredStyle.halfLevel)
  static let restoredLevels = LabelLevel.allCases.map(AuthoredStyle.restoredLevel)
  static let doubleLevels = LabelLevel.allCases.map(AuthoredStyle.doubleLevel)
  static let setColors = SetColor.allCases.map(AuthoredStyle.set)

  /// Secondaries whose product depends on the order and on `Float` or `Double`.
  static let chainedSecondaries = OpacityChain.allCases.map {
    AuthoredStyle.level(.secondary, opacities: $0.opacities)
  }

  static func halfLevel(_ level: LabelLevel) -> AuthoredStyle {
    .level(level, opacities: [halfOpacity])
  }

  /// A level at half its opacity, then at twice that: as opaque as the whole level.
  static func restoredLevel(_ level: LabelLevel) -> AuthoredStyle {
    .level(level, opacities: [halfOpacity, doubleOpacity])
  }

  static func doubleLevel(_ level: LabelLevel) -> AuthoredStyle {
    .level(level, opacities: [doubleOpacity])
  }

  var color: RemoteColor {
    switch self {
    case .level(let level, let opacities): opacities.reduce(level.color) { $0.opacity($1) }
    case .set(let setColor): setColor.color
    }
  }
}
