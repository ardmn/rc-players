import RcCreationAppleUI
import RcCreationFoundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

@testable import RcCreation

private enum Appearance: CaseIterable, Sendable {
  case light, dark

  var theme: Int { self == .light ? NativeSwiftTheme.light : NativeSwiftTheme.dark }
  func pick(_ colors: ByAppearance) -> UInt32 { self == .light ? colors.light : colors.dark }
}

private typealias ByAppearance = (light: UInt32, dark: UInt32)

/// The alpha bytes of a bordered button: its label is the tint, its fill a share of the tint.
private struct BorderedAlphas {
  let label: UInt32
  let fill: ByAppearance
  /// 18 % and 25 % of 255 are 45.9 and 63.75.
  static let opaqueTint = Self(label: 0xFF, fill: (light: 0x2E, dark: 0x40))
  /// Half of them: 22.95 and 31.875.
  static let halfOpaqueTint = Self(label: 0x80, fill: (light: 0x17, dark: 0x20))
  /// 60 % of them, `.secondary`'s own share: 27.54 and 38.25.
  static let secondaryTint = Self(label: 0x99, fill: (light: 0x1C, dark: 0x26))
  /// A host variable has one opacity for both appearances, the light one.
  static let hostVariableTint = Self(label: 0xFF, fill: (light: 0x2E, dark: 0x2E))
}

private let fixedRGB: UInt32 = 0x123456
private let sameFixedRGB: ByAppearance = (fixedRGB, fixedRGB)
private let accent = RemoteVariable("accent", default: RemoteColorValue.hex(fixedRGB))
private let halfOpacity = 0.5
private let adaptiveRGB: ByAppearance = (light: 0x102030, dark: 0xD0E0F0)
private let adaptiveTint = RemoteColor.adaptive(
  light: .hex(adaptiveRGB.light), dark: .hex(adaptiveRGB.dark))
private let higRed: ByAppearance = (light: 0xFF3B30, dark: 0xFF453A)
private let higBlue: ByAppearance = (light: 0x007AFF, dark: 0x0A84FF)
/// What `.primary` is with no foreground set.
private let primaryRGB: ByAppearance = (light: 0x000000, dark: 0xFFFFFF)
/// The untinted fill in an iPhone window: 787880 at 16 % and at 32 %.
private let untintedFill: ByAppearance = (light: 0x2978_7880, dark: 0x5278_7880)
/// The disabled fill, which stays the HIG's tertiary fill: 767680 at 12 % and at 24 %.
private let disabledFill: ByAppearance = (light: 0x1F76_7680, dark: 0x3D76_7680)
private let alphaShift: UInt32 = 24

private enum Tint: CaseIterable, Sendable {
  case red, systemBlue, adaptive, fixedHex, halfOpaqueHex, hostVariable, secondary,
    secondaryOfFixedHex

  var cell: (color: RemoteColor, rgb: ByAppearance, alphas: BorderedAlphas) {
    switch self {
    case .red: (.red, higRed, .opaqueTint)
    case .systemBlue: (.blue, higBlue, .opaqueTint)
    case .adaptive: (adaptiveTint, adaptiveRGB, .opaqueTint)
    case .fixedHex: (.hex(fixedRGB), sameFixedRGB, .opaqueTint)
    case .halfOpaqueHex: (.hex(fixedRGB, opacity: halfOpacity), sameFixedRGB, .halfOpaqueTint)
    case .hostVariable: (RemoteColor(accent), sameFixedRGB, .hostVariableTint)
    case .secondary: (.secondary, primaryRGB, .secondaryTint)
    case .secondaryOfFixedHex: (.secondary, sameFixedRGB, .secondaryTint)
    }
  }

  var foreground: RemoteColor { self == .secondaryOfFixedHex ? .hex(fixedRGB) : .primary }
}

/// `.bordered` fills a button with 18 % of its tint in a light appearance and 25 % in a dark one.
@Suite struct RemoteBorderedFillTests {
  private let button = RemoteButton("Go", action: .host("go"))
  /// The colours of the button's visible fills and of its label.
  private typealias Drawn = (fills: [UInt32], labels: [UInt32])
  private func drawn(
    in appearance: Appearance, @RemoteViewBuilder _ content: () -> some RemoteView
  ) throws -> Drawn {
    let document = RemoteDocument(width: 390, height: 100) { content() }
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
    session.setRequestedTheme(appearance.theme)
    let nodes = try session.snapshot().root.shownNodes
    let fills = nodes.flatMap(\.commands).map(\.colorARGB).filter { $0 >> alphaShift > 0 }
    return (fills, nodes.compactMap(\.text?.colorARGB))
  }

  private func expectBordered(
    _ drawn: Drawn, rgb: ByAppearance, alphas: BorderedAlphas, in appearance: Appearance
  ) {
    let shownRGB = appearance.pick(rgb)
    #expect(drawn.fills == [appearance.pick(alphas.fill) << alphaShift | shownRGB])
    #expect(drawn.labels == [alphas.label << alphaShift | shownRGB])
  }

  @Test(arguments: Tint.allCases, Appearance.allCases)
  private func theFillIsAShareOfTheTint(tint: Tint, appearance: Appearance) throws {
    let drawn = try drawn(in: appearance) {
      button.buttonStyle(.bordered).tint(tint.cell.color).foregroundStyle(tint.foreground)
    }

    expectBordered(drawn, rgb: tint.cell.rgb, alphas: tint.cell.alphas, in: appearance)
  }

  @Test(arguments: [RemoteColor.white, .black], Appearance.allCases)
  private func aSecondaryTintIgnoresThePage(page: RemoteColor, appearance: Appearance) throws {
    let drawn = try drawn(in: appearance) {
      RemoteVStack { button.buttonStyle(.bordered).tint(.secondary) }.background(page)
    }

    expectBordered(drawn, rgb: primaryRGB, alphas: .secondaryTint, in: appearance)
  }

  @Test(arguments: Appearance.allCases)
  private func aDestructiveButtonIsFilledWithRed(appearance: Appearance) throws {
    let drawn = try drawn(in: appearance) {
      RemoteButton("Delete", role: .destructive, action: .host("go")).buttonStyle(.bordered)
    }

    expectBordered(drawn, rgb: higRed, alphas: .opaqueTint, in: appearance)
  }

  @Test(arguments: [RemoteControlSize.mini, .small, .regular, .large], Appearance.allCases)
  private func everyControlSizeHasTheShare(size: RemoteControlSize, appearance: Appearance) throws {
    let drawn = try drawn(in: appearance) {
      button.buttonStyle(.bordered).controlSize(size).tint(.hex(fixedRGB))
    }

    expectBordered(drawn, rgb: sameFixedRGB, alphas: .opaqueTint, in: appearance)
  }

  @Test(arguments: Appearance.allCases)
  private func anUntintedButtonIsGrey(appearance: Appearance) throws {
    let untinted = try drawn(in: appearance) { button.buttonStyle(.bordered) }

    withKnownIssue("An untinted button is filled with blue; SwiftUI's is grey") {
      #expect(untinted.fills == [appearance.pick(untintedFill)])
    }
  }

  @Test(arguments: Appearance.allCases)
  private func theOtherLooksKeepTheirFill(appearance: Appearance) throws {
    let tint = RemoteColor.hex(fixedRGB)
    let disabled = try drawn(in: appearance) { button.buttonStyle(.bordered).tint(tint).disabled() }
    let prominent = try drawn(in: appearance) { button.buttonStyle(.borderedProminent).tint(tint) }
    let borderless = try drawn(in: appearance) { button.buttonStyle(.borderless).tint(tint) }
    let plain = try drawn(in: appearance) { button.buttonStyle(.plain).tint(tint) }

    #expect(disabled.fills == [appearance.pick(disabledFill)])
    #expect(prominent.fills == [BorderedAlphas.opaqueTint.label << alphaShift | fixedRGB])
    #expect(borderless.fills.isEmpty)
    #expect(plain.fills.isEmpty)
  }
}
