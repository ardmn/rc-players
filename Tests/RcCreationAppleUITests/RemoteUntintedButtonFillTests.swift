import RcCreationAppleUI
import RcCreationFoundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

@testable import RcCreation

private let fixedRGB: UInt32 = 0x123456

private struct UntintedCell: Sendable, CustomTestStringConvertible {
  let role: ButtonRole
  let size: RemoteControlSize

  var testDescription: String { "\(role) \(size)" }

  static let all = ButtonRole.allCases.flatMap { role in
    RemoteControlSize.allCases.map { Self(role: role, size: $0) }
  }
}

/// With no tint around it a bordered button is grey and its label has the role's colour.
@Suite struct RemoteUntintedButtonFillTests {
  @Test(arguments: UntintedCell.all, DocumentAppearance.allCases)
  private func anUntintedButtonIsGrey(cell: UntintedCell, appearance: DocumentAppearance) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      cell.role.button.buttonStyle(.bordered).controlSize(cell.size)
    }

    #expect(drawn.fills == [appearance.pick(ButtonPalette.greyFill)])
    #expect(drawn.labels == [ButtonPalette.opaque(appearance.pick(cell.role.rgb))])
  }

  @Test(arguments: ButtonRole.allCases, DocumentAppearance.allCases)
  private func aForegroundStyleLeavesTheGreyFill(
    role: ButtonRole, appearance: DocumentAppearance
  ) throws {
    let drawn = try DrawnButtonColors(in: appearance) {
      RemoteVStack { role.button.buttonStyle(.bordered) }.foregroundStyle(.green)
    }

    #expect(drawn.fills == [appearance.pick(ButtonPalette.greyFill)])
  }

  @Test(arguments: DocumentAppearance.allCases)
  private func aReaderStillSeesTheDefaultBlueTint(appearance: DocumentAppearance) throws {
    let document = RemoteDocument(width: 100, height: 100) {
      RemoteEnvironmentReader { environment in
        environment.tint.frame(width: 10, height: 10)
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
    session.setRequestedTheme(appearance.theme)

    let backgrounds = try session.snapshot().root.shownNodes.compactMap(\.backgroundARGB)

    #expect(backgrounds == [ButtonPalette.opaque(appearance.pick(ButtonPalette.blue))])
  }

  @Test(arguments: ButtonRole.allCases, DocumentAppearance.allCases)
  private func anUntintedBorderlessButtonKeepsItsColors(
    role: ButtonRole, appearance: DocumentAppearance
  ) throws {
    let drawn = try DrawnButtonColors(in: appearance) { role.button.buttonStyle(.borderless) }

    #expect(drawn.fills.isEmpty)
    #expect(drawn.labels == [ButtonPalette.opaque(appearance.pick(role.rgb))])
  }

  @Test(arguments: ButtonRole.allCases, DocumentAppearance.allCases)
  private func anUntintedProminentButtonKeepsItsColors(
    role: ButtonRole, appearance: DocumentAppearance
  ) throws {
    let whiteRGB: UInt32 = 0xFFFFFF

    let drawn = try DrawnButtonColors(in: appearance) {
      role.button.buttonStyle(.borderedProminent)
    }

    #expect(drawn.fills == [ButtonPalette.opaque(appearance.pick(role.rgb))])
    #expect(drawn.labels == [ButtonPalette.opaque(whiteRGB)])
  }

  @Test(arguments: DocumentAppearance.allCases)
  private func tintedButtonsOfTheOtherStylesKeepTheirFill(appearance: DocumentAppearance) throws {
    let tint = RemoteColor.hex(fixedRGB)
    let button = ButtonRole.none.button

    let prominent = try DrawnButtonColors(in: appearance) {
      button.buttonStyle(.borderedProminent).tint(tint)
    }
    let borderless = try DrawnButtonColors(in: appearance) {
      button.buttonStyle(.borderless).tint(tint)
    }
    let plain = try DrawnButtonColors(in: appearance) { button.buttonStyle(.plain).tint(tint) }

    #expect(prominent.fills == [ButtonPalette.opaque(fixedRGB)])
    #expect(borderless.fills.isEmpty)
    #expect(plain.fills.isEmpty)
  }

  private static let lockScreenWidget = RemoteWidget(family: .accessoryRectangular) {
    RemoteButton("Go", action: .host("go")).buttonStyle(.bordered)
  }

  /// White at 15 %, as on main a4d7ce6d1; SwiftUI was not measured.
  private static let lockScreenFill: UInt32 = 0x26FF_FFFF

  @Test(arguments: DocumentAppearance.allCases)
  private func aLockScreenWidgetsButtonIsFilledAsOnMain(appearance: DocumentAppearance) throws {
    let drawn = try DrawnButtonColors(of: Self.lockScreenWidget.document, in: appearance)

    #expect(drawn.fills == [Self.lockScreenFill])
  }
}
