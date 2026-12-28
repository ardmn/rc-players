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

/// A disabled button is grey whatever its tint and its role, and its label takes the style around it.
@Suite struct RemoteDisabledButtonColorsTests {
  @RemoteViewBuilder private func disabledButton(_ cell: DisabledCell) -> some RemoteView {
    if cell.isProminent {
      cell.role.button.buttonStyle(.borderedProminent).disabled()
    } else {
      cell.role.button.buttonStyle(.bordered).disabled()
    }
  }

  @Test(arguments: DisabledCell.all, DocumentAppearance.allCases)
  private func aDisabledButtonIsGrey(cell: DisabledCell, appearance: DocumentAppearance) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      if let tint = cell.tint {
        disabledButton(cell).tint(tint.color)
      } else {
        disabledButton(cell)
      }
    }

    #expect(drawn.fills == [appearance.pick(ButtonPalette.greyFill)])
  }

  private static let whitePage: UInt32 = 0xFFFFFF
  private static let blackPage: UInt32 = 0x000000
  /// The label of a disabled button on its fill, read from an iPhone's window (iOS 27.2).
  private static let disabledLabels: [(page: UInt32, shown: ColorByAppearance)] = [
    (whitePage, (light: 0xC2C2C5, dark: 0xD9D9DD)), (blackPage, (light: 0x1C1C1E, dark: 0x525257)),
  ]

  @Test(arguments: [false, true], DocumentAppearance.allCases)
  private func aDisabledLabelIsTheIPhonesOnItsFill(
    isProminent: Bool, appearance: DocumentAppearance
  ) throws {
    let cell = DisabledCell(role: .none, tint: nil, isProminent: isProminent)

    let drawn = try DrawnButtonColors(in: appearance) { disabledButton(cell) }

    let fill = try #require(drawn.fills.first)
    let label = try #require(drawn.labels.first)
    for (page, shown) in Self.disabledLabels {
      let drawnLabel = label.drawn(over: fill.drawn(over: page))
      #expect(drawnLabel.greatestDifference(from: appearance.pick(shown)) <= 1)
    }
  }

  /// What SwiftUI draws in an iPhone's window (iOS 27.2): 75 % of the style around the button.
  @Test(arguments: [false, true], DocumentAppearance.allCases)
  private func aDisabledLabelIsThreeQuartersOfTheStyleAroundIt(
    isProminent: Bool, appearance: DocumentAppearance
  ) throws {
    let cell = DisabledCell(role: .none, tint: nil, isProminent: isProminent)
    /// 191 of 255.
    let threeQuartersOfWhite: UInt32 = 0xBFFF_FFFF

    let drawn = try DrawnButtonColors(in: appearance) {
      RemoteVStack { disabledButton(cell) }.foregroundStyle(.white)
    }

    #expect(drawn.fills == [appearance.pick(ButtonPalette.greyFill)])
    #expect(drawn.labels == [threeQuartersOfWhite])
  }

  /// SwiftUI draws a grey of its own; until the levels here are that grey, the button is main's.
  @Test(arguments: [RemoteColor.secondary, .tertiary, .quaternary], DocumentAppearance.allCases)
  private func aDisabledButtonInALevelKeepsItsColors(
    level: RemoteColor, appearance: DocumentAppearance
  ) throws {
    let cell = DisabledCell(role: .none, tint: nil, isProminent: false)
    /// `tertiarySystemFill` and `tertiaryLabel` of the HIG: 12, 24 and 30 % of 255.
    let fill: ColorByAppearance = (light: 0x1F76_7680, dark: 0x3D76_7680)
    let label: ColorByAppearance = (light: 0x4D3C_3C43, dark: 0x4DEB_EBF5)

    let once = try DrawnButtonColors(in: appearance) {
      RemoteVStack { disabledButton(cell) }.foregroundStyle(level)
    }
    let inPrimary = try DrawnButtonColors(in: appearance) {
      RemoteVStack { disabledButton(cell).foregroundStyle(.primary) }.foregroundStyle(level)
    }

    for drawn in [once, inPrimary] {
      #expect(drawn.fills == [appearance.pick(fill)])
      #expect(drawn.labels == [appearance.pick(label)])
    }
  }

  @Test(arguments: DocumentAppearance.allCases)
  private func aSetColorEndsTheLevelAroundADisabledButton(appearance: DocumentAppearance) throws {
    let cell = DisabledCell(role: .none, tint: nil, isProminent: false)
    let threeQuartersOfWhite: UInt32 = 0xBFFF_FFFF

    let drawn = try DrawnButtonColors(in: appearance) {
      RemoteVStack { disabledButton(cell).foregroundStyle(.white) }.foregroundStyle(.secondary)
    }

    #expect(drawn.fills == [appearance.pick(ButtonPalette.greyFill)])
    #expect(drawn.labels == [threeQuartersOfWhite])
  }

  @Test(arguments: DocumentAppearance.allCases)
  private func aDisabledButtonInAStyleTakesTheThemesSecondaryFill(
    appearance: DocumentAppearance
  ) throws {
    let cell = DisabledCell(role: .none, tint: nil, isProminent: false)
    let theme = RemoteAppleTheme(secondaryFill: .hex(fixedRGB))

    let drawn = try DrawnButtonColors(in: appearance) {
      RemoteVStack { disabledButton(cell) }.foregroundStyle(.white).appleTheme(theme)
    }

    #expect(drawn.fills == [ButtonPalette.opaque(fixedRGB)])
  }

  @Test(arguments: DocumentAppearance.allCases)
  private func aDisabledBorderlessLabelIsTheWholeTertiaryLabel(
    appearance: DocumentAppearance
  ) throws {
    /// `tertiaryLabel` of the HIG at 30 %, as SwiftUI draws it on the page.
    let label: ColorByAppearance = (light: 0x4D3C_3C43, dark: 0x4DEB_EBF5)

    let drawn = try DrawnButtonColors(in: appearance) {
      ButtonRole.none.button.buttonStyle(.borderless).disabled()
    }

    #expect(drawn.fills.isEmpty)
    #expect(drawn.labels == [appearance.pick(label)])
  }

  /// White at 15 %, as on main a4d7ce6d1; SwiftUI was not measured.
  private static let lockScreenFill: UInt32 = 0x26FF_FFFF

  /// Everything a widget on the Lock Screen draws is white: ``RemoteAppleTheme/vibrant``.
  @Test(arguments: DocumentAppearance.allCases)
  private func aDisabledButtonOnTheLockScreenIsWhite(appearance: DocumentAppearance) throws {
    let widget = RemoteWidget(family: .accessoryRectangular) {
      RemoteButton("Go", action: .host("go")).buttonStyle(.bordered).disabled()
    }

    let inAWidget = try DrawnButtonColors(of: widget.document, in: appearance)
    let inTheThemeAlone = try DrawnButtonColors(in: appearance) {
      RemoteButton("Go", action: .host("go")).buttonStyle(.bordered).disabled()
        .appleTheme(.vibrant)
    }

    /// The theme's `tertiaryLabel`, white at 45 %: 114.75 of 255.
    let lockScreenLabel: UInt32 = 0x73FF_FFFF
    for drawn in [inAWidget, inTheThemeAlone] {
      #expect(drawn.fills == [Self.lockScreenFill])
      #expect(drawn.labels == [lockScreenLabel])
    }
  }
}
