import RcCreationAppleUI
import RcCreationFoundation
import Testing

@testable import RcCreation

private let fixedRGB: UInt32 = 0x123456

private struct DisabledCell: Sendable, CustomTestStringConvertible {
  enum Tint: CaseIterable, Sendable {
    case hex, systemBlue, translucent, secondary, hostVariable

    var color: RemoteColor {
      switch self {
      case .hex: .hex(fixedRGB)
      case .systemBlue: .blue
      case .translucent: .hex(fixedRGB, opacity: 0.5)
      case .secondary: .secondary
      case .hostVariable:
        RemoteColor(RemoteVariable("accent", default: RemoteColorValue.hex(fixedRGB)))
      }
    }
  }

  let role: ButtonRole
  let tint: Tint?
  let isProminent: Bool

  var testDescription: String {
    "\(isProminent ? "prominent" : "bordered") \(role) \(tint.map { "\($0)" } ?? "untinted")"
  }

  static let all = ButtonRole.allCases.flatMap { role in
    ([nil] + Tint.allCases).flatMap { tint in
      [false, true].map { Self(role: role, tint: tint, isProminent: $0) }
    }
  }
}

/// A disabled button keeps the colours of main a4d7ce6d1, whatever its tint, its role and the style
/// around it. SwiftUI's differ, and follow in a change of their own.
@Suite struct RemoteDisabledButtonColorsTests {
  @RemoteViewBuilder private func disabledButton(_ cell: DisabledCell) -> some RemoteView {
    if cell.isProminent {
      cell.role.button.buttonStyle(.borderedProminent).disabled()
    } else {
      cell.role.button.buttonStyle(.bordered).disabled()
    }
  }

  /// The HIG's `tertiarySystemFill`, 12 % and 24 %, and `tertiaryLabel`, 30 % of 255.
  private static let fill: ColorByAppearance = (light: 0x1F76_7680, dark: 0x3D76_7680)
  private static let label: ColorByAppearance = (light: 0x4D3C_3C43, dark: 0x4DEB_EBF5)

  @Test(arguments: DisabledCell.all, DocumentAppearance.allCases)
  private func aDisabledButtonKeepsItsColors(
    cell: DisabledCell, appearance: DocumentAppearance
  ) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      if let tint = cell.tint {
        disabledButton(cell).tint(tint.color)
      } else {
        disabledButton(cell)
      }
    }

    #expect(drawn.fills == [appearance.pick(Self.fill)])
    #expect(drawn.labels == [appearance.pick(Self.label)])
  }

  @Test(arguments: [RemoteColor.white, .primary, .secondary], DocumentAppearance.allCases)
  private func aForegroundStyleLeavesADisabledButtonItsColors(
    style: RemoteColor, appearance: DocumentAppearance
  ) throws {
    let cell = DisabledCell(role: .none, tint: nil, isProminent: false)

    let drawn = try DrawnButtonColors(in: appearance) {
      RemoteVStack { disabledButton(cell) }.foregroundStyle(style)
    }

    #expect(drawn.fills == [appearance.pick(Self.fill)])
    #expect(drawn.labels == [appearance.pick(Self.label)])
  }

  @Test(arguments: DocumentAppearance.allCases)
  private func aDisabledBorderlessButtonKeepsItsLabel(appearance: DocumentAppearance) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      ButtonRole.none.button.buttonStyle(.borderless).disabled()
    }

    #expect(drawn.fills.isEmpty)
    #expect(drawn.labels == [appearance.pick(Self.label)])
  }

  /// Everything a widget on the Lock Screen draws is white: ``RemoteAppleTheme/vibrant``.
  @Test(arguments: DocumentAppearance.allCases)
  private func aDisabledButtonOnTheLockScreenIsWhite(appearance: DocumentAppearance) throws {
    let widget = RemoteWidget(family: .accessoryRectangular) {
      RemoteButton("Go", action: .host("go")).buttonStyle(.bordered).disabled()
    }
    /// The theme's white at 15 % and at 45 % of 255.
    let lockScreenFill: UInt32 = 0x26FF_FFFF
    let lockScreenLabel: UInt32 = 0x73FF_FFFF

    let drawn = try DrawnButtonColors(of: widget.document, in: appearance)

    #expect(drawn.fills == [lockScreenFill])
    #expect(drawn.labels == [lockScreenLabel])
  }
}
