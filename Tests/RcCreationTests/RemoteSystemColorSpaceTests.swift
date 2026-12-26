import Foundation
import RcCreationFoundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

@testable import RcCreation

private struct AppleColor {
  let light: UInt32
  let dark: UInt32

  func rgb(in appearance: Appearance) -> UInt32 { appearance == .light ? light : dark }
}

// Apple's HIG "Color" table of June 9, 2025; system gray's dark side is the iOS one.
private let red = AppleColor(light: 0xFF383C, dark: 0xFF4245)  // lint-ok: HIG values
private let orange = AppleColor(light: 0xFF8D28, dark: 0xFF9230)  // lint-ok: HIG values
private let yellow = AppleColor(light: 0xFFCC00, dark: 0xFFD600)  // lint-ok: HIG values
private let green = AppleColor(light: 0x34C759, dark: 0x30D158)  // lint-ok: HIG values
private let blue = AppleColor(light: 0x0088FF, dark: 0x0091FF)  // lint-ok: HIG values
private let purple = AppleColor(light: 0xCB30E0, dark: 0xDB34F2)  // lint-ok: HIG values
private let gray = AppleColor(light: 0x8E8E93, dark: 0x8E8E93)  // lint-ok: HIG values
private let mint = AppleColor(light: 0x00C8B3, dark: 0x00DAC3)  // lint-ok: HIG values
private let teal = AppleColor(light: 0x00C3D0, dark: 0x00D2E0)  // lint-ok: HIG values
private let cyan = AppleColor(light: 0x00C0E8, dark: 0x3CD3FE)  // lint-ok: HIG values
private let indigo = AppleColor(light: 0x6155F5, dark: 0x6D7CFF)  // lint-ok: HIG values
private let pink = AppleColor(light: 0xFF2D55, dark: 0xFF375F)  // lint-ok: HIG values
private let brown = AppleColor(light: 0xAC7F5E, dark: 0xB78A66)  // lint-ok: HIG values

private let opaqueAlpha: UInt32 = 0xFF00_0000
private let halfOpacity = 0.5
private let opacities = [1, halfOpacity]
/// `.secondary` as a fraction of the foreground.
private let secondaryOpacity = 0.6

private enum NamedColor: CaseIterable, Sendable {
  case red, orange, yellow, green, blue, purple, gray
  case systemRed, systemOrange, systemYellow, systemGreen, systemBlue, systemPurple, systemGray
  case systemMint, systemTeal, systemCyan, systemIndigo, systemPink, systemBrown

  var color: RemoteColor {
    switch self {
    case .red: .red
    case .orange: .orange
    case .yellow: .yellow
    case .green: .green
    case .blue: .blue
    case .purple: .purple
    case .gray: .gray
    case .systemRed: .systemRed
    case .systemOrange: .systemOrange
    case .systemYellow: .systemYellow
    case .systemGreen: .systemGreen
    case .systemBlue: .systemBlue
    case .systemPurple: .systemPurple
    case .systemGray: .systemGray
    case .systemMint: .systemMint
    case .systemTeal: .systemTeal
    case .systemCyan: .systemCyan
    case .systemIndigo: .systemIndigo
    case .systemPink: .systemPink
    case .systemBrown: .systemBrown
    }
  }

  var apple: AppleColor {
    switch self {
    case .red, .systemRed: RcCreationTests.red
    case .orange, .systemOrange: RcCreationTests.orange
    case .yellow, .systemYellow: RcCreationTests.yellow
    case .green, .systemGreen: RcCreationTests.green
    case .blue, .systemBlue: RcCreationTests.blue
    case .purple, .systemPurple: RcCreationTests.purple
    case .gray, .systemGray: RcCreationTests.gray
    case .systemMint: mint
    case .systemTeal: teal
    case .systemCyan: cyan
    case .systemIndigo: indigo
    case .systemPink: pink
    case .systemBrown: brown
    }
  }
}

private enum Value: CaseIterable, Sendable {
  case red, orange, yellow, green, blue, purple, gray

  var value: RemoteColorValue {  // lint-ok: a Value's value
    switch self {
    case .red: .red
    case .orange: .orange
    case .yellow: .yellow
    case .green: .green
    case .blue: .blue
    case .purple: .purple
    case .gray: .gray
    }
  }

  var apple: AppleColor {
    switch self {
    case .red: RcCreationTests.red
    case .orange: RcCreationTests.orange
    case .yellow: RcCreationTests.yellow
    case .green: RcCreationTests.green
    case .blue: RcCreationTests.blue
    case .purple: RcCreationTests.purple
    case .gray: RcCreationTests.gray
    }
  }
}

/// Named colours hold the values SwiftUI has on iOS 26.
@Suite struct RemoteSystemColorSpaceTests {
  private func expectDrawn(
    _ document: RemoteDocument, as usage: ColorUsage, in apple: AppleColor, opacity: Double,
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())

    for appearance in Appearance.allCases {
      session.setRequestedTheme(appearance.theme)

      expectColor(
        try session.drawnColor(as: usage), rgb: apple.rgb(in: appearance), opacity: opacity,
        "\(appearance)", sourceLocation: sourceLocation)
    }
  }

  /// A document drawing the tint its environment holds, with `tint` set on it when there is one.
  private func tintDocument(
    _ tint: RemoteColor?, as usage: ColorUsage, opacity: Double
  ) -> RemoteDocument {
    RemoteDocument(width: 100, height: 100) {
      if let tint {
        tintReader(as: usage, opacity: opacity).tint(tint)
      } else {
        tintReader(as: usage, opacity: opacity)
      }
    }
  }

  private func tintReader(as usage: ColorUsage, opacity: Double) -> some RemoteView {
    RemoteEnvironmentReader { environment in
      colorSubject(environment.tint.opacity(opacity), as: usage)
    }
  }

  @Test(arguments: NamedColor.allCases, ColorUsage.allCases)
  private func aNamedColorIsDrawnInApplesValue(name: NamedColor, usage: ColorUsage) throws {
    for opacity in opacities {
      let document = colorDocument(name.color.opacity(opacity), as: usage)

      try expectDrawn(document, as: usage, in: name.apple, opacity: opacity)
    }
  }

  @Test(arguments: NamedColor.allCases, ColorUsage.allCases)
  private func aNamedTintReachesItsReaderInApplesValue(
    name: NamedColor, usage: ColorUsage
  ) throws {
    for opacity in opacities {
      let document = tintDocument(name.color, as: usage, opacity: opacity)

      try expectDrawn(document, as: usage, in: name.apple, opacity: opacity)
    }
  }

  @Test(arguments: ColorUsage.allCases, opacities)
  private func theUnsetTintIsSystemBlue(usage: ColorUsage, opacity: Double) throws {
    let document = tintDocument(nil, as: usage, opacity: opacity)

    try expectDrawn(document, as: usage, in: blue, opacity: opacity)
  }

  @Test(arguments: ColorUsage.allCases)
  private func blueIgnoresTheTint(usage: ColorUsage) throws {
    let document = RemoteDocument(width: 100, height: 100) {
      colorSubject(.blue, as: usage).tint(.green)
    }

    try expectDrawn(document, as: usage, in: blue, opacity: 1)
  }

  @Test(arguments: ColorUsage.allCases)
  private func secondaryDimsABlueForeground(usage: ColorUsage) throws {
    let document = colorDocument(.secondary, as: usage, in: .blue)

    try expectDrawn(document, as: usage, in: blue, opacity: secondaryOpacity)
  }

  @Test(arguments: Value.allCases)
  private func aNamedValueIsApplesLightColor(name: Value) {
    #expect(UInt32(bitPattern: name.value.argb) == opaqueAlpha | name.apple.light)
  }
}
