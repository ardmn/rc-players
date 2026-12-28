import RcCreationAppleUI
import RcCreationFoundation
import Testing

@testable import RcCreation

private let tintRGB: UInt32 = 0x123456
private let accent = RemoteVariable("accent", default: RemoteColorValue.hex(tintRGB))

private struct TintedCell: Sendable, CustomTestStringConvertible {
  enum Tint: CaseIterable { case fixed, sameAsTheDefault, hostVariable }

  let role: ButtonRole
  let tint: Tint
  let isAroundAStack: Bool

  static let all = ButtonRole.allCases.flatMap { role in
    Tint.allCases.flatMap { tint in
      [false, true].map { Self(role: role, tint: tint, isAroundAStack: $0) }
    }
  }

  var testDescription: String { "\(role) \(tint)\(isAroundAStack ? " around a stack" : "")" }

  var tintColor: RemoteColor {
    switch tint {
    case .fixed: .hex(tintRGB)
    case .sameAsTheDefault: .blue
    case .hostVariable: RemoteColor(accent)
    }
  }

  /// A destructive button is red under any tint.
  var shownRGB: ColorByAppearance {
    if role == .destructive { return ButtonPalette.red }
    return tint == .sameAsTheDefault ? ButtonPalette.blue : (tintRGB, tintRGB)
  }
}

/// A `.bordered` button with a tint keeps the colours of main a4d7ce6d1: 15 % of its label's.
@Suite struct RemoteTintedButtonColorsTests {
  /// 15 % of 255 is 38.25.
  private static let fillAlpha: UInt32 = 0x26

  @Test(arguments: TintedCell.all, DocumentAppearance.allCases)
  private func aTintedButtonKeepsItsColors(cell: TintedCell, appearance: DocumentAppearance) throws
  {
    let button = cell.role.button.buttonStyle(.bordered)

    let drawn = try DrawnButtonColors(in: appearance) {
      if cell.isAroundAStack {
        RemoteVStack { button }.tint(cell.tintColor)
      } else {
        button.tint(cell.tintColor)
      }
    }

    let shownRGB = appearance.pick(cell.shownRGB)
    #expect(drawn.fills == [Self.fillAlpha << alphaShift | shownRGB])
    #expect(drawn.labels == [ButtonPalette.opaque(shownRGB)])
  }

  @Test(arguments: DocumentAppearance.allCases)
  private func aLevelTintKeepsItsFill(appearance: DocumentAppearance) throws {
    /// 15 % of 60 %: 22.95 of 255.
    let shareOfSecondary: UInt32 = 0x17

    let drawn = try DrawnButtonColors(in: appearance) {
      RemoteVStack { ButtonRole.none.button.buttonStyle(.bordered).tint(.secondary) }
        .foregroundStyle(.hex(tintRGB))
    }

    #expect(drawn.fills == [shareOfSecondary << alphaShift | tintRGB])
  }
}
