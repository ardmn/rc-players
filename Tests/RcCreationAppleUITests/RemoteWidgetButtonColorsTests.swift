import RcCreationAppleUI
import RcCreationFoundation
import Testing

@testable import RcCreation

/// A widget on the Lock Screen has white controls where no tint is set.
@Suite struct RemoteWidgetButtonColorsTests {
  private static let whiteRGB: UInt32 = 0xFFFFFF
  private static let tintRGB: UInt32 = 0x123456
  /// 15 % of 255 is 38.25.
  private static let tintedFill: UInt32 = 0x2612_3456

  private func buttonInTheSystemTheme(
    role: RemoteButtonRole? = nil, tint: RemoteColor? = nil, in appearance: DocumentAppearance
  ) throws -> DrawnButtonColors {
    let widget = RemoteWidget(family: .accessoryRectangular) {
      let button = RemoteButton("Go", role: role, action: .host("go")).buttonStyle(.bordered)
        .appleTheme(.system)
      if let tint { button.tint(tint) } else { button }
    }
    return try DrawnButtonColors(of: widget.document, in: appearance)
  }

  @Test(arguments: DocumentAppearance.allCases)
  private func theWidgetsWhiteIsNoTintToAButtonInTheSystemTheme(
    appearance: DocumentAppearance
  ) throws {
    let drawn = try buttonInTheSystemTheme(in: appearance)

    #expect(drawn.fills == [appearance.pick(ButtonPalette.greyFill)])
    #expect(drawn.labels == [ButtonPalette.opaque(Self.whiteRGB)])
  }

  @Test(arguments: DocumentAppearance.allCases)
  private func aDestructiveButtonInTheSystemThemeHasARedLabel(
    appearance: DocumentAppearance
  ) throws {
    let drawn = try buttonInTheSystemTheme(role: .destructive, in: appearance)

    #expect(drawn.fills == [appearance.pick(ButtonPalette.greyFill)])
    #expect(drawn.labels == [ButtonPalette.opaque(appearance.pick(ButtonPalette.red))])
  }

  @Test(arguments: DocumentAppearance.allCases)
  private func theAuthorsTintFillsAButtonInAWidget(appearance: DocumentAppearance) throws {
    let drawn = try buttonInTheSystemTheme(tint: .hex(Self.tintRGB), in: appearance)

    #expect(drawn.fills == [Self.tintedFill])
  }

  @Test(arguments: DocumentAppearance.allCases)
  private func theLockScreensThemeTakesItsShareOfTheAuthorsTint(
    appearance: DocumentAppearance
  ) throws {
    let widget = RemoteWidget(family: .accessoryRectangular) {
      RemoteButton("Go", action: .host("go")).buttonStyle(.bordered).tint(.hex(Self.tintRGB))
    }

    let drawn = try DrawnButtonColors(of: widget.document, in: appearance)

    #expect(drawn.fills == [Self.tintedFill])
  }
}
