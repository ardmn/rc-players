import RcCreationAppleUI
import Testing

@testable import RcCreation

/// Where a `.bordered` button keeps the colours it had, and what a widget's own white is to it.
@Suite struct RemoteDestructiveButtonColorsTests {
  private let deleteButton = RemoteButton("Delete", role: .destructive, action: .host("delete"))
  /// 15 % of 255 is 38.25.
  private static let shareOfRed: UInt32 = 0x26

  private func expectRed(_ drawn: DrawnButtonColors, in appearance: DocumentAppearance) {
    let red = appearance.pick(ButtonPalette.red)
    #expect(drawn.fills == [Self.shareOfRed << alphaShift | red])
    #expect(drawn.labels == [ButtonPalette.opaque(red)])
  }

  /// SwiftUI takes the level, which is another strength there: red is nearer to it.
  @Test(
    arguments: [RemoteColor.primary, .secondary, .tertiary, .quaternary, .secondary.opacity(2)],
    DocumentAppearance.allCases)
  private func aDestructiveButtonTintedWithALevelStaysRed(
    level: RemoteColor, appearance: DocumentAppearance
  ) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      deleteButton.buttonStyle(.bordered).tint(level)
    }

    expectRed(drawn, in: appearance)
  }

  /// SwiftUI draws the label in the style around the button, which a label here ignores.
  @Test(arguments: [RemoteColor.green, .clear, .secondary], DocumentAppearance.allCases)
  private func aDestructiveButtonInAForegroundStyleStaysRed(
    tint: RemoteColor, appearance: DocumentAppearance
  ) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      deleteButton.buttonStyle(.bordered).tint(tint).foregroundStyle(.red)
    }

    expectRed(drawn, in: appearance)
  }
}

/// A widget on the Lock Screen has white controls where no tint is set.
@Suite struct RemoteWidgetButtonColorsTests {
  private static let whiteRGB: UInt32 = 0xFFFFFF

  private func buttonInTheSystemTheme(
    role: RemoteButtonRole? = nil, in appearance: DocumentAppearance
  ) throws -> DrawnButtonColors {
    let widget = RemoteWidget(family: .accessoryRectangular) {
      RemoteButton("Go", role: role, action: .host("go")).buttonStyle(.bordered)
        .appleTheme(.system)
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
}
