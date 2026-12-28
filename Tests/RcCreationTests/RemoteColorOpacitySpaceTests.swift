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
/// AndroidX `Utils.toARGB` rounds a channel to its byte by adding a half and truncating.
private let byteRounding: Float = 0.5

private let halfOpacity = 0.5
private let lightSideOpacity = 0.8
private let darkSideOpacity = 0.4
/// `.secondary`, `.tertiary` and `.quaternary` as fractions of the foreground.
private let secondaryOpacity = 0.6
private let tertiaryOpacity = 0.3
private let quaternaryOpacity = 0.18
/// `UIColor.quaternaryLabel` in a dark appearance.
private let darkQuaternaryLabelOpacity = 0.16
/// The grey of `UIColor`'s label colours below `label`.
private let labelGrey = (light: UInt32(0x3C3C43), dark: UInt32(0xEBEBF5))  // lint-ok: HIG values

private let brandRGB: UInt32 = 0x3D5AFE
private let lightRGB: UInt32 = 0x102030
private let darkRGB: UInt32 = 0xD0E0F0
private let variableRGB: UInt32 = 0x00FF00
private let blackRGB: UInt32 = 0x000000
private let whiteRGB: UInt32 = 0xFFFFFF
private let containerRGB: UInt32 = 0xFF0000
/// The HIG's system blue and system red.
private let higBlue = (light: UInt32(0x007AFF), dark: UInt32(0x0A84FF))  // lint-ok: HIG values
private let higRed = (light: UInt32(0xFF3B30), dark: UInt32(0xFF453A))  // lint-ok: HIG values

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
  (.gray, 0xFF8E_8E93), (.red, 0xFFFF_3B30), (.orange, 0xFFFF_9500),  // lint-ok: HIG words
  (.yellow, 0xFFFF_CC00),  // lint-ok: HIG words
  (.green, 0xFF34_C759), (.blue, 0xFF00_7AFF), (.purple, 0xFFAF_52DE),  // lint-ok: HIG words
]

private enum Appearance: CaseIterable, Sendable {
  case light, dark

  var theme: Int { self == .light ? NativeSwiftTheme.light : NativeSwiftTheme.dark }
}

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

  private var isLabelGrey: Bool {
    switch self {
    case .secondary(.inherited), .tertiary(.inherited), .quaternary(.inherited): true
    default: false
    }
  }

  /// In a shape SwiftUI moves a label grey's opacity above 1 into its channels: `.secondary` at 4
  /// is 144 144 161 in a light appearance, and at 10 white. In a text it keeps the grey.
  func drawnRGB(in appearance: Appearance, fadedBy chain: [Double], as usage: Usage) -> UInt32 {
    let paint = paint(in: appearance)
    let opacity = chain.reduce(paint.opacity, *)
    guard isLabelGrey, usage != .foregroundStyle, opacity > 1 else { return paint.rgb }
    return [16, 8, 0].reduce(0) { rgb, shift in  // lint-ok: the channels' places in a word
      let channel = Double(paint.rgb >> shift & UInt32(maxChannel))
      return rgb | UInt32(min(channel * opacity, maxChannel).rounded()) << shift
    }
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
      level(of: foreground, in: appearance, share: secondaryOpacity)
    case .tertiary(let foreground):
      level(of: foreground, in: appearance, share: tertiaryOpacity)
    case .quaternary(let foreground):
      level(
        of: foreground, in: appearance, share: quaternaryOpacity,
        darkLabelOpacity: darkQuaternaryLabelOpacity)
    }
  }

  /// A level below `.primary`: the set colour at `share`, or the label colour where none is set.
  private func level(
    of foreground: Foreground, in appearance: Appearance, share: Double,
    darkLabelOpacity: Double? = nil
  ) -> Paint {
    guard foreground == .inherited else {
      return dimmed(foreground.paint(in: appearance), by: share)
    }
    return appearance == .light
      ? Paint(rgb: labelGrey.light, opacity: share)
      : Paint(rgb: labelGrey.dark, opacity: darkLabelOpacity ?? share)
  }

  private func dimmed(_ paint: Paint, by level: Double) -> Paint {
    Paint(rgb: paint.rgb, opacity: paint.opacity * level)
  }
}

private enum Usage: CaseIterable, Sendable {
  case foregroundStyle, background, view
}

private struct Cell: Sendable, CustomTestStringConvertible {
  let kind: Kind
  let chain: [Double]
  let usage: Usage

  var testDescription: String { "\(kind) \(chain) \(usage)" }

  static let all = Kind.all.flatMap { kind in
    opacityChains.flatMap { chain in
      Usage.allCases.map { Cell(kind: kind, chain: chain, usage: $0) }
    }
  }
}

private struct VariableCell: Sendable, CustomTestStringConvertible {
  let defaultOpacity: Double
  let chain: [Double]
  let usage: Usage

  var testDescription: String { "variable(\(defaultOpacity)) \(chain) \(usage)" }

  static let all = [1, halfOpacity].flatMap { opacity in
    opacityChains.flatMap { chain in
      Usage.allCases.map { VariableCell(defaultOpacity: opacity, chain: chain, usage: $0) }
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

  private func document(
    _ color: RemoteColor, as usage: Usage, in container: RemoteColor?
  ) -> RemoteDocument {
    RemoteDocument(width: 100, height: 100) {
      if let container {
        RemoteVStack { subject(color, as: usage) }.foregroundStyle(container)
      } else {
        RemoteVStack { subject(color, as: usage) }
      }
    }
  }

  @RemoteViewBuilder private func subject(_ color: RemoteColor, as usage: Usage) -> some RemoteView
  {
    switch usage {
    case .foregroundStyle: RemoteText("text").foregroundStyle(color)
    case .background: RemoteText("text").background(color)
    case .view: color.frame(width: 10, height: 10)
    }
  }

  private func flatten(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    [node] + node.children.flatMap(flatten)
  }

  /// The one colour the subject is drawn in.
  private func drawnColor(
    _ session: NativeSwiftDocumentSession, as usage: Usage
  ) throws -> UInt32 {
    let nodes = try flatten(session.snapshot().root)
    let colors =
      usage == .foregroundStyle
      ? nodes.compactMap(\.text?.colorARGB) : nodes.compactMap(\.backgroundARGB)
    try #require(colors.count == 1)
    return colors[0]
  }

  private func expectColor(
    _ argb: UInt32, rgb: UInt32, opacity: Double, _ context: Comment
  ) {
    let alphaByte = UInt32(Float(opacity) * Float(maxChannel) + byteRounding)
    #expect(argb >> alphaShift == alphaByte, context)
    // A clear colour has no visible hue to compare.
    if opacity > 0 {
      #expect(argb & rgbMask == rgb, context)
    }
  }

  @Test(arguments: Cell.all)
  private func opacityMultiplies(cell: Cell) throws {
    let color = faded(cell.kind.color, by: cell.chain)
    let session = try NativeSwiftDocumentSession.open(
      data: document(color, as: cell.usage, in: cell.kind.container).encodedData())

    for appearance in Appearance.allCases {
      session.setRequestedTheme(appearance.theme)

      expectColor(
        try drawnColor(session, as: cell.usage),
        rgb: cell.kind.drawnRGB(in: appearance, fadedBy: cell.chain, as: cell.usage),
        opacity: cell.kind.drawnOpacity(in: appearance, fadedBy: cell.chain), "\(appearance)")
    }
  }

  @Test(arguments: VariableCell.all)
  private func opacityMultipliesTheLiveVariable(cell: VariableCell) throws {
    let accent = RemoteVariable(
      "accent", default: RemoteColorValue.hex(variableRGB, opacity: cell.defaultOpacity))
    let color = faded(RemoteColor(accent), by: cell.chain)
    let session = try NativeSwiftDocumentSession.open(
      data: document(color, as: cell.usage, in: nil).encodedData())

    let defaultByte = UInt32(Float(cell.defaultOpacity) * Float(maxChannel) + byteRounding)
    expectColor(
      try drawnColor(session, as: cell.usage), rgb: variableRGB,
      opacity: liveOpacity(alphaByte: defaultByte, by: cell.chain), "default")

    for written in hostWrites {
      #expect(session.setColor(written, for: accent.name))

      expectColor(
        try drawnColor(session, as: cell.usage), rgb: written & rgbMask,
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
