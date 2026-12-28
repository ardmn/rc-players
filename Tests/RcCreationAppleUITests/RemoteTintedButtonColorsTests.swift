import RcCreationAppleUI
import RcCreationFoundation
import Testing

@testable import RcCreation

/// A `.bordered` button with a tint keeps the colours of main a4d7ce6d1: 15 % of its label's.
@Suite struct RemoteTintedButtonColorsTests {
  private static let tintRGB: UInt32 = 0x123456
  private static let accent = RemoteVariable("accent", default: RemoteColorValue.hex(tintRGB))
  /// The default accent itself, set as a tint, is a tint too.
  private static let tints: [(color: RemoteColor, rgb: ColorByAppearance)] = [
    (.hex(tintRGB), (tintRGB, tintRGB)), (.blue, ButtonPalette.blue),
    (RemoteColor(accent), (tintRGB, tintRGB)),
  ]
  /// 15 % of 255 is 38.25.
  private static let fillAlpha: UInt32 = 0x26

  @Test(arguments: ButtonRole.allCases, DocumentAppearance.allCases)
  private func aTintedButtonKeepsItsColors(role: ButtonRole, appearance: DocumentAppearance) throws
  {
    for (tint, tintRGB) in Self.tints {
      let onTheButton = try DrawnButtonColors(in: appearance) {
        role.button.buttonStyle(.bordered).tint(tint)
      }
      let aroundAStack = try DrawnButtonColors(in: appearance) {
        RemoteVStack { role.button.buttonStyle(.bordered) }.tint(tint)
      }

      let shownRGB = appearance.pick(role == .destructive ? ButtonPalette.red : tintRGB)
      for drawn in [onTheButton, aroundAStack] {
        #expect(drawn.fills == [Self.fillAlpha << alphaShift | shownRGB])
        #expect(drawn.labels == [ButtonPalette.opaque(shownRGB)])
      }
    }
  }

  @Test(arguments: DocumentAppearance.allCases)
  private func aLevelTintKeepsItsFill(appearance: DocumentAppearance) throws {
    /// 15 % of 60 %: 22.95 of 255.
    let shareOfSecondary: UInt32 = 0x17

    let drawn = try DrawnButtonColors(in: appearance) {
      RemoteVStack { ButtonRole.none.button.buttonStyle(.bordered).tint(.secondary) }
        .foregroundStyle(.hex(Self.tintRGB))
    }

    #expect(drawn.fills == [shareOfSecondary << alphaShift | Self.tintRGB])
  }
}
