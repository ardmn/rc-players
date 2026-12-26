import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

@testable import RcCreation

private let opacityChains: [[Double]] = [
  [], [1], [0.5], [0], [0.5, 0.5], [0.3, 3], [0.42],  // lint-ok: rounding edges
  [2], [2, 0.5], [-1], [-1, -1], [.nan],
  [1e40], [.infinity],  // lint-ok: factors past a wire float's range
]

private let maxChannel = 255.0
private let rgbMask: UInt32 = 0x00FF_FFFF
/// One level of each of red, green and blue.
private let greyStep: UInt32 = 0x01_0101
private let alphaShift: UInt32 = 24

private let halfOpacity = 0.5
private let lightSideOpacity = 0.8
private let darkSideOpacity = 0.4
/// `.secondary`, `.tertiary` and `.quaternary` as fractions of the foreground.
private let secondaryOpacity = 0.6
private let tertiaryOpacity = 0.3
private let quaternaryOpacity = 0.18

private let brandRGB: UInt32 = 0x3D5AFE
private let lightRGB: UInt32 = 0x102030
private let darkRGB: UInt32 = 0xD0E0F0
private let variableRGB: UInt32 = 0x00FF00
private let blackRGB: UInt32 = 0x000000
private let whiteRGB: UInt32 = 0xFFFFFF
private let containerRGB: UInt32 = 0xFF0000
/// The HIG's system blue and system red.
private let higBlue = (light: UInt32(0x0088FF), dark: UInt32(0x0091FF))  // lint-ok: HIG values
private let higRed = (light: UInt32(0xFF383C), dark: UInt32(0xFF4245))  // lint-ok: HIG values

/// What the host writes: opaque, 128/255 opaque, and 25/255, which 0.42 takes to a rounding edge.
private let hostWrites: [UInt32] = [0xFF12_3456, 0x8065_4321, 0x1912_3456]

private func clampedToUnit(_ opacity: Double) -> Double {
  opacity.isNaN ? 0 : min(max(opacity, 0), 1)
}

/// SwiftUI's rule: the plain product, clamped as it is drawn, and NaN reads as 0.
private func multipliedClampingAtTheEnd(_ opacity: Double, by chain: [Double]) -> Double {
  clampedToUnit(chain.reduce(opacity, *))
}

/// A live variable's alpha as AndroidX computes it, in Float: `ColorAttribute` normalises the
/// byte and `AnimatedFloatExpression` multiplies it.
private func liveOpacity(alphaByte: UInt32, by chain: [Double]) -> Double {
  let product = Float(alphaByte) / Float(maxChannel) * Float(chain.reduce(1, *))
  return product.isNaN ? 0 : Double(min(max(product, 0), 1))
}

private struct Paint: Sendable {
  let rgb: UInt32
  let opacity: Double
}

/// `RemoteColorValue`'s named colours and their words.
private let namedColors: [(RemoteColorValue, UInt32)] = [
  (.black, 0xFF00_0000), (.white, 0xFFFF_FFFF), (.clear, 0),  // lint-ok: HIG words
  (.gray, 0xFF8E_8E93), (.red, 0xFFFF_383C), (.orange, 0xFFFF_8D28),  // lint-ok: HIG words
  (.yellow, 0xFFFF_CC00),  // lint-ok: HIG words
  (.green, 0xFF34_C759), (.blue, 0xFF00_88FF), (.purple, 0xFFCB_30E0),  // lint-ok: HIG words
]

private enum Foreground: CaseIterable, Sendable {
  case inherited, hex, halfOpaqueHex, systemRed

  var color: RemoteColor? {
    switch self {
    case .inherited: nil
    case .hex: .hex(containerRGB)
    case .halfOpaqueHex: .hex(containerRGB, opacity: halfOpacity)
    case .systemRed: .red
    }
  }

  func paint(in appearance: Appearance) -> Paint {
    let isLight = appearance == .light
    return switch self {
    case .inherited: Paint(rgb: isLight ? blackRGB : whiteRGB, opacity: 1)
    case .hex: Paint(rgb: containerRGB, opacity: 1)
    case .halfOpaqueHex: Paint(rgb: containerRGB, opacity: halfOpacity)
    case .systemRed: Paint(rgb: isLight ? higRed.light : higRed.dark, opacity: 1)
    }
  }
}

private enum Kind: Sendable {
  case hex, halfOpaqueHex, white, clear, systemBlue, adaptive
  case primary(Foreground)
  case secondary(Foreground)
  case tertiary(Foreground)
  case quaternary(Foreground)

  static let all: [Kind] =
    [.hex, .halfOpaqueHex, .white, .clear, .systemBlue, .adaptive]
    + Foreground.allCases.flatMap {
      [.primary($0), .secondary($0), .tertiary($0), .quaternary($0)]
    }

  var color: RemoteColor {
    switch self {
    case .hex: .hex(brandRGB)
    case .halfOpaqueHex: .hex(brandRGB, opacity: halfOpacity)
    case .white: .white
    case .clear: .clear
    case .systemBlue: .blue
    case .adaptive:
      .adaptive(
        light: .hex(lightRGB, opacity: lightSideOpacity),
        dark: .hex(darkRGB, opacity: darkSideOpacity))
    case .primary: .primary
    case .secondary: .secondary
    case .tertiary: .tertiary
    case .quaternary: .quaternary
    }
  }

  var container: RemoteColor? {
    switch self {
    case .primary(let foreground), .secondary(let foreground), .tertiary(let foreground),
      .quaternary(let foreground):
      foreground.color
    default: nil
    }
  }

  func drawnOpacity(in appearance: Appearance, fadedBy chain: [Double]) -> Double {
    multipliedClampingAtTheEnd(paint(in: appearance).opacity, by: chain)
  }

  func paint(in appearance: Appearance) -> Paint {
    let isLight = appearance == .light
    return switch self {
    case .hex: Paint(rgb: brandRGB, opacity: 1)
    case .halfOpaqueHex: Paint(rgb: brandRGB, opacity: halfOpacity)
    case .white: Paint(rgb: whiteRGB, opacity: 1)
    case .clear: Paint(rgb: blackRGB, opacity: 0)
    case .systemBlue: Paint(rgb: isLight ? higBlue.light : higBlue.dark, opacity: 1)
    case .adaptive:
      Paint(
        rgb: isLight ? lightRGB : darkRGB,
        opacity: isLight ? lightSideOpacity : darkSideOpacity)
    case .primary(let foreground): foreground.paint(in: appearance)
    case .secondary(let foreground):
      dimmed(foreground.paint(in: appearance), by: secondaryOpacity)
    case .tertiary(let foreground):
      dimmed(foreground.paint(in: appearance), by: tertiaryOpacity)
    case .quaternary(let foreground):
      dimmed(foreground.paint(in: appearance), by: quaternaryOpacity)
    }
  }

  private func dimmed(_ paint: Paint, by level: Double) -> Paint {
    Paint(rgb: paint.rgb, opacity: paint.opacity * level)
  }
}

private struct Cell: Sendable, CustomTestStringConvertible {
  let kind: Kind
  let chain: [Double]
  let usage: ColorUsage

  var testDescription: String { "\(kind) \(chain) \(usage)" }

  static let all = Kind.all.flatMap { kind in
    opacityChains.flatMap { chain in
      ColorUsage.allCases.map { Cell(kind: kind, chain: chain, usage: $0) }
    }
  }
}

private struct VariableCell: Sendable, CustomTestStringConvertible {
  let defaultOpacity: Double
  let chain: [Double]
  let usage: ColorUsage

  var testDescription: String { "variable(\(defaultOpacity)) \(chain) \(usage)" }

  static let all = [1, halfOpacity].flatMap { opacity in
    opacityChains.flatMap { chain in
      ColorUsage.allCases.map { VariableCell(defaultOpacity: opacity, chain: chain, usage: $0) }
    }
  }
}

private enum ValueKind: CaseIterable, Sendable {
  case hex, halfOpaqueHex, components, white, clear

  var value: RemoteColorValue {  // lint-ok: a ValueKind's value
    switch self {
    case .hex: .hex(brandRGB)
    case .halfOpaqueHex: .hex(brandRGB, opacity: halfOpacity)
    case .components: RemoteColorValue(red: 1, green: 0, blue: 0, opacity: darkSideOpacity)
    case .white: .white
    case .clear: .clear
    }
  }

  var opacity: Double {
    switch self {
    case .hex, .white: 1
    case .halfOpaqueHex: halfOpacity
    case .components: darkSideOpacity
    case .clear: 0
    }
  }
}

/// `.opacity(_:)` multiplies, as SwiftUI's `Color.opacity(_:)` does, for every kind of colour.
@Suite struct RemoteColorOpacitySpaceTests {
  private func faded(_ color: RemoteColor, by chain: [Double]) -> RemoteColor {
    chain.reduce(color) { $0.opacity($1) }
  }

  @Test(arguments: Cell.all)
  private func opacityMultiplies(cell: Cell) throws {
    let color = faded(cell.kind.color, by: cell.chain)
    let session = try NativeSwiftDocumentSession.open(
      data: colorDocument(color, as: cell.usage, in: cell.kind.container).encodedData())

    for appearance in Appearance.allCases {
      session.setRequestedTheme(appearance.theme)

      let paint = cell.kind.paint(in: appearance)
      expectColor(
        try session.drawnColor(as: cell.usage), rgb: paint.rgb,
        opacity: cell.kind.drawnOpacity(in: appearance, fadedBy: cell.chain), "\(appearance)")
    }
  }

  @Test(arguments: VariableCell.all)
  private func opacityMultipliesTheLiveVariable(cell: VariableCell) throws {
    let accent = RemoteVariable(
      "accent", default: RemoteColorValue.hex(variableRGB, opacity: cell.defaultOpacity))
    let color = faded(RemoteColor(accent), by: cell.chain)
    let session = try NativeSwiftDocumentSession.open(
      data: colorDocument(color, as: cell.usage).encodedData())

    let defaultByte = channelByte(cell.defaultOpacity)
    expectColor(
      try session.drawnColor(as: cell.usage), rgb: variableRGB,
      opacity: liveOpacity(alphaByte: defaultByte, by: cell.chain), "default")

    for written in hostWrites {
      #expect(session.setColor(written, for: accent.name))

      expectColor(
        try session.drawnColor(as: cell.usage), rgb: written & rgbMask,
        opacity: liveOpacity(alphaByte: written >> alphaShift, by: cell.chain),
        "after writing \(String(written, radix: 16))")
    }
  }

  @Test(arguments: ValueKind.allCases, opacityChains)
  private func valueOpacityMultiplies(kind: ValueKind, chain: [Double]) {
    let faded = chain.reduce(kind.value) { $0.opacity($1) }

    #expect(!faded.opacity.isNaN)
    #expect(
      clampedToUnit(faded.opacity) == multipliedClampingAtTheEnd(kind.opacity, by: chain))
    #expect(
      [faded.red, faded.green, faded.blue] == [kind.value.red, kind.value.green, kind.value.blue])
  }

  @Test(arguments: UInt32(0)...UInt32(maxChannel))
  private func everyByteLevelPacksToItself(level: UInt32) {
    let rgb = level * greyStep
    let grey = RemoteColorValue.hex(rgb, opacity: Double(level) / maxChannel)

    #expect(UInt32(bitPattern: grey.argb) == level << alphaShift | rgb)
  }

  @Test(arguments: namedColors)
  private func aNamedColorPacksToItsWord(color: RemoteColorValue, word: UInt32) {
    #expect(UInt32(bitPattern: color.argb) == word)
  }
}
