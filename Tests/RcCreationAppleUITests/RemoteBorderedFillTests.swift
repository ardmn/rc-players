import RcCreationAppleUI
import Testing

@testable import RcCreation

/// The alpha bytes of a bordered button: its label is the tint, its fill a share of the tint.
private struct BorderedAlphas {
  let label: UInt32
  let fill: ColorByAppearance

  /// 18 % and 25 % of 255 are 45.9 and 63.75.
  static let opaqueTint = Self(label: 0xFF, fill: (light: 0x2E, dark: 0x40))
  /// Half of them: 22.95 and 31.875. SwiftUI's `.secondary` of a colour is half of it too.
  static let halfOpaqueTint = Self(label: 0x80, fill: (light: 0x17, dark: 0x20))
  /// A host variable has one opacity for both appearances, the light one.
  static let hostVariableTint = Self(label: 0xFF, fill: (light: 0x2E, dark: 0x2E))
}

private let fixedRGB: UInt32 = 0x123456
private let sameFixedRGB: ColorByAppearance = (fixedRGB, fixedRGB)
private let accent = RemoteVariable("accent", default: RemoteColorValue.hex(fixedRGB))
private let halfOpacity = 0.5
private let adaptiveRGB: ColorByAppearance = (light: 0x102030, dark: 0xD0E0F0)
private let adaptiveTint = RemoteColor.adaptive(
  light: .hex(adaptiveRGB.light), dark: .hex(adaptiveRGB.dark))

private enum Tint: CaseIterable, Sendable {
  case red, systemBlue, adaptive, fixedHex, halfOpaqueHex, hostVariable

  var cell: (color: RemoteColor, rgb: ColorByAppearance, alphas: BorderedAlphas) {
    switch self {
    case .red: (.red, ButtonPalette.red, .opaqueTint)
    case .systemBlue: (.blue, ButtonPalette.blue, .opaqueTint)
    case .adaptive: (adaptiveTint, adaptiveRGB, .opaqueTint)
    case .fixedHex: (.hex(fixedRGB), sameFixedRGB, .opaqueTint)
    case .halfOpaqueHex: (.hex(fixedRGB, opacity: halfOpacity), sameFixedRGB, .halfOpaqueTint)
    case .hostVariable: (RemoteColor(accent), sameFixedRGB, .hostVariableTint)
    }
  }
}

/// `.bordered` fills a button with 18 % of the tint set around it in a light appearance and 25 %
/// in a dark one.
@Suite struct RemoteBorderedFillTests {
  private let button = RemoteButton("Go", action: .host("go"))
  private let deleteButton = RemoteButton("Delete", role: .destructive, action: .host("delete"))

  private func expectBordered(
    _ drawn: DrawnButtonColors, tint: Tint, in appearance: DocumentAppearance
  ) {
    let shownRGB = appearance.pick(tint.cell.rgb)
    let fillAlpha = appearance.pick(tint.cell.alphas.fill)
    #expect(drawn.fills == [fillAlpha << alphaShift | shownRGB])
    #expect(drawn.labels == [tint.cell.alphas.label << alphaShift | shownRGB])
  }

  @Test(arguments: Tint.allCases, DocumentAppearance.allCases)
  private func theFillIsAShareOfTheTint(tint: Tint, appearance: DocumentAppearance) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      button.buttonStyle(.bordered).tint(tint.cell.color)
    }

    expectBordered(drawn, tint: tint, in: appearance)
  }

  @Test(arguments: Tint.allCases, DocumentAppearance.allCases)
  private func aTintWinsOverTheDestructiveRole(tint: Tint, appearance: DocumentAppearance) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      deleteButton.buttonStyle(.bordered).tint(tint.cell.color)
    }

    expectBordered(drawn, tint: tint, in: appearance)
  }

  @Test(arguments: Tint.allCases, DocumentAppearance.allCases)
  private func aTintAroundAContainerIsTheButtonsTint(
    tint: Tint, appearance: DocumentAppearance
  ) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      RemoteVStack { button.buttonStyle(.bordered) }.tint(tint.cell.color)
    }

    expectBordered(drawn, tint: tint, in: appearance)
  }

  @Test(arguments: RemoteControlSize.allCases, DocumentAppearance.allCases)
  private func everyControlSizeHasTheShare(
    size: RemoteControlSize, appearance: DocumentAppearance
  ) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      button.buttonStyle(.bordered).controlSize(size).tint(Tint.fixedHex.cell.color)
    }

    expectBordered(drawn, tint: .fixedHex, in: appearance)
  }

  @Test(arguments: Tint.allCases, DocumentAppearance.allCases)
  private func aForegroundStyleLeavesTheTintedFill(
    tint: Tint, appearance: DocumentAppearance
  ) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      button.buttonStyle(.bordered).tint(tint.cell.color).foregroundStyle(.green)
    }

    let fillAlpha = appearance.pick(tint.cell.alphas.fill)
    #expect(drawn.fills == [fillAlpha << alphaShift | appearance.pick(tint.cell.rgb)])
  }

  /// `.primary` is the whole colour, so its fill has the whole share.
  @Test(arguments: DocumentAppearance.allCases)
  private func aPrimaryTintIsBlackOrWhite(appearance: DocumentAppearance) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      button.buttonStyle(.bordered).tint(.primary)
    }

    let blackOrWhite = appearance.pick((light: 0x000000, dark: 0xFFFFFF))
    let alphas = BorderedAlphas.opaqueTint
    #expect(drawn.fills == [appearance.pick(alphas.fill) << alphaShift | blackOrWhite])
    #expect(drawn.labels == [alphas.label << alphaShift | blackOrWhite])
  }

  /// The colour around the button may itself be a level, which is stronger here than in SwiftUI.
  @Test(arguments: DocumentAppearance.allCases)
  private func aPrimaryTintInAForegroundStyleKeepsItsFill(appearance: DocumentAppearance) throws {
    /// 15 % of 255 is 38.25.
    let keptFillAlpha: UInt32 = 0x26

    let drawn = try DrawnButtonColors(in: appearance) {
      RemoteVStack { button.buttonStyle(.bordered).tint(.primary) }
        .foregroundStyle(.hex(fixedRGB))
    }

    let alphas = BorderedAlphas.opaqueTint
    #expect(drawn.fills == [keptFillAlpha << alphaShift | fixedRGB])
    #expect(drawn.labels == [alphas.label << alphaShift | fixedRGB])
    withKnownIssue("A level is stronger here than in SwiftUI") {
      #expect(drawn.fills == [appearance.pick(alphas.fill) << alphaShift | fixedRGB])
    }
  }

  /// SwiftUI's opacity of a style is a factor of its own: half of `.primary` has the whole share.
  @Test(arguments: DocumentAppearance.allCases)
  private func aFadedPrimaryTintHasTheWholeShareOfWhatIsLeft(
    appearance: DocumentAppearance
  ) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      button.buttonStyle(.bordered).tint(.primary.opacity(halfOpacity))
    }

    let blackOrWhite = appearance.pick((light: 0x000000, dark: 0xFFFFFF))
    let alphas = BorderedAlphas.halfOpaqueTint
    #expect(drawn.fills == [appearance.pick(alphas.fill) << alphaShift | blackOrWhite])
    #expect(drawn.labels == [alphas.label << alphaShift | blackOrWhite])
  }

  private struct WeakerLevel: Sendable {
    let tint: RemoteColor
    let fillAlpha: UInt32

    static let all = [
      // 15 % of the 60, 30 and 18 % these levels are here: 22.95, 11.475 and 6.885 of 255.
      Self(tint: .secondary, fillAlpha: 0x17), Self(tint: .tertiary, fillAlpha: 0x0B),
      Self(tint: .quaternary, fillAlpha: 0x07),
      // A factor does not make another level of it: 15 % of 120 %, 45.9.
      Self(tint: .secondary.opacity(2), fillAlpha: 0x2E),
    ]
  }

  /// Not SwiftUI's fill, which has another strength for a level: it stays until the levels change.
  @Test(arguments: WeakerLevel.all, DocumentAppearance.allCases)
  private func aWeakerLevelKeepsItsFill(
    level: WeakerLevel, appearance: DocumentAppearance
  ) throws {
    let tinted = button.buttonStyle(.bordered).tint(level.tint)

    let inAColor = try DrawnButtonColors(in: appearance) {
      RemoteVStack { tinted }.foregroundStyle(.hex(fixedRGB))
    }
    let uncolored = try DrawnButtonColors(in: appearance) { tinted }

    let blackOrWhite = appearance.pick((light: 0x000000, dark: 0xFFFFFF))
    #expect(inAColor.fills == [level.fillAlpha << alphaShift | fixedRGB])
    #expect(uncolored.fills == [level.fillAlpha << alphaShift | blackOrWhite])
  }

  @Test(arguments: DocumentAppearance.allCases)
  private func aSecondaryTintIsHalfOfItsColor(appearance: DocumentAppearance) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      RemoteVStack { button.buttonStyle(.bordered).tint(.secondary) }
        .foregroundStyle(.hex(fixedRGB))
    }

    let alphas = BorderedAlphas.halfOpaqueTint
    withKnownIssue("A level is stronger here than in SwiftUI") {
      #expect(drawn.fills == [appearance.pick(alphas.fill) << alphaShift | fixedRGB])
    } when: {
      appearance == .dark
    }
    withKnownIssue("A level is stronger here than in SwiftUI") {
      #expect(drawn.labels == [alphas.label << alphaShift | fixedRGB])
    }
  }

  /// With no foreground set, SwiftUI's `.secondary` is the HIG's secondary label.
  @Test(arguments: DocumentAppearance.allCases)
  private func anUncoloredSecondaryTintIsTheSecondaryLabel(appearance: DocumentAppearance) throws {
    /// 3C3C43 and EBEBF5 at 60 %, then 18 % and 25 % of that: 27.54 and 38.25.
    let secondaryLabelFill: ColorByAppearance = (light: 0x1C3C_3C43, dark: 0x26EB_EBF5)

    let drawn = try DrawnButtonColors(in: appearance) {
      button.buttonStyle(.bordered).tint(.secondary)
    }

    withKnownIssue("An uncoloured level is of black or white here") {
      #expect(drawn.fills == [appearance.pick(secondaryLabelFill)])
    }
  }
}
