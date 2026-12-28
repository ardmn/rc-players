import RcCreationAppleUI
import RcCreationFoundation
import Testing

@testable import RcCreation

private let fixedTintRGB: UInt32 = 0x123456
/// 18 % and 25 % of 255.
private let tintedFill: ColorByAppearance = (light: 0x2E12_3456, dark: 0x4012_3456)

/// A `.destructive` button in `.bordered` with a tint, as an iPhone draws it: the tint wins.
@Suite struct RemoteDestructiveButtonColorsTests {
  private let deleteButton = RemoteButton("Delete", role: .destructive, action: .host("delete"))
  private static let levels = [
    RemoteColor.primary, .secondary, .tertiary, .quaternary, .primary.opacity(0.5),
    .secondary.opacity(2),
  ]

  @Test(arguments: levels, DocumentAppearance.allCases)
  private func aLevelTintWinsOverTheRole(level: RemoteColor, appearance: DocumentAppearance) throws
  {
    let button = RemoteButton("Delete", action: .host("delete"))

    let destructive = try DrawnButtonColors(in: appearance) {
      deleteButton.buttonStyle(.bordered).tint(level)
    }
    let withoutARole = try DrawnButtonColors(in: appearance) {
      button.buttonStyle(.bordered).tint(level)
    }

    #expect(destructive.fills == withoutARole.fills)
    #expect(destructive.labels == withoutARole.labels)
  }

  /// SwiftUI draws the label in green too, which a button's label here does not take yet.
  @Test(arguments: DocumentAppearance.allCases)
  private func inAForegroundStyleTheFillIsTheTintsAndTheLabelStaysRed(
    appearance: DocumentAppearance
  ) throws {
    let accent = RemoteVariable("accent", default: RemoteColorValue.hex(fixedTintRGB))
    let red = ButtonPalette.opaque(appearance.pick(ButtonPalette.red))

    let fixed = try DrawnButtonColors(in: appearance) {
      deleteButton.buttonStyle(.bordered).tint(.hex(fixedTintRGB)).foregroundStyle(.green)
    }
    let ofTheHost = try DrawnButtonColors(in: appearance) {
      deleteButton.buttonStyle(.bordered).tint(RemoteColor(accent)).foregroundStyle(.green)
    }
    let invisible = try DrawnButtonColors(in: appearance) {
      deleteButton.buttonStyle(.bordered).tint(.clear).foregroundStyle(.green)
    }

    #expect(fixed.fills == [appearance.pick(tintedFill)])
    #expect(ofTheHost.fills == [tintedFill.light])
    #expect(invisible.fills.isEmpty)
    #expect([fixed, ofTheHost, invisible].map(\.labels) == [[red], [red], [red]])
  }

  /// The colour around the button may itself be a level, which is stronger here than in SwiftUI.
  @Test(arguments: levels, DocumentAppearance.allCases)
  private func aLevelTintInAForegroundStyleLeavesTheButtonRed(
    level: RemoteColor, appearance: DocumentAppearance
  ) throws {
    /// 15 % of 255 is 38.25.
    let shareOfRed: UInt32 = 0x26
    let red = appearance.pick(ButtonPalette.red)

    let drawn = try DrawnButtonColors(in: appearance) {
      deleteButton.buttonStyle(.bordered).tint(level).foregroundStyle(.green)
    }

    #expect(drawn.fills == [shareOfRed << alphaShift | red])
    #expect(drawn.labels == [ButtonPalette.opaque(red)])
  }
}

/// A widget on the Lock Screen has white controls where no tint is set.
@Suite struct RemoteWidgetButtonColorsTests {
  private static let whiteRGB: UInt32 = 0xFFFFFF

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

  @Test(arguments: [nil, RemoteButtonRole.destructive], DocumentAppearance.allCases)
  private func theAuthorsTintFillsAButtonInAWidget(
    role: RemoteButtonRole?, appearance: DocumentAppearance
  ) throws {
    let drawn = try buttonInTheSystemTheme(role: role, tint: .hex(fixedTintRGB), in: appearance)

    #expect(drawn.fills == [appearance.pick(tintedFill)])
  }

  /// The Lock Screen's own theme fills with 15 %.
  @Test(arguments: DocumentAppearance.allCases)
  private func theLockScreensThemeTakesItsShareOfTheAuthorsTint(
    appearance: DocumentAppearance
  ) throws {
    /// 15 % of 255 is 38.25.
    let fillAlpha: UInt32 = 0x26
    let widget = RemoteWidget(family: .accessoryRectangular) {
      RemoteButton("Go", action: .host("go")).buttonStyle(.bordered).tint(.hex(fixedTintRGB))
    }

    let drawn = try DrawnButtonColors(of: widget.document, in: appearance)

    #expect(drawn.fills == [fillAlpha << alphaShift | fixedTintRGB])
  }
}
