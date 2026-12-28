import RcCreationAppleUI
import Testing

@testable import RcCreation

/// ``RemoteAppleTheme/secondaryFill`` is the fill of a bordered button that has no tint.
@Suite struct RemoteThemeSecondaryFillTests {
  private static let themeFillRGB: UInt32 = 0x654321
  private static let tintRGB: UInt32 = 0x123456
  /// 15 % of the opaque tint: 38.25 of 255.
  private static let tintedFill: UInt32 = 0x2612_3456

  private let button = RemoteButton("Go", action: .host("go"))

  private var theme: RemoteAppleTheme {
    var theme = RemoteAppleTheme.system
    theme.secondaryFill = .hex(Self.themeFillRGB)
    return theme
  }

  @Test(arguments: DocumentAppearance.allCases)
  func theThemesSecondaryFillIsAnUntintedButtonsFill(appearance: DocumentAppearance) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      button.buttonStyle(.bordered).appleTheme(theme)
    }

    #expect(drawn.fills == [ButtonPalette.opaque(Self.themeFillRGB)])
  }

  @Test(arguments: DocumentAppearance.allCases)
  func aTintWinsOverTheThemesSecondaryFill(appearance: DocumentAppearance) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      button.buttonStyle(.bordered).tint(.hex(Self.tintRGB)).appleTheme(theme)
    }

    #expect(drawn.fills == [Self.tintedFill])
  }

  /// The system theme's own secondary fill is the grey of an iPhone window.
  @Test(arguments: DocumentAppearance.allCases)
  func theSystemThemesSecondaryFillIsGrey(appearance: DocumentAppearance) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      button.buttonStyle(.borderedProminent).tint(RemoteAppleTheme.system.secondaryFill)
    }

    #expect(drawn.fills == [appearance.pick(ButtonPalette.greyFill)])
  }
}
